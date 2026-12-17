#!/usr/bin/env python3
"""A 题 UDP 验收，Python 3.9+，仅用标准库。

python3 verify_fpga.py                        # 功能、异常、60 秒基本模式
python3 verify_fpga.py --suite perf           # 单独测帧率
python3 verify_fpga.py --suite perf --perf-mode 1  # 多缺陷模式连续运行，不计分
python3 verify_fpga.py --suite visual         # 慢速交替两种模式，观察 HDMI
python3 verify_fpga.py --bind 192.168.1.2     # 指定电脑有线网口地址
"""

import argparse
import csv
import json
import math
import random
import socket
import statistics
import struct
import sys
import time
import zlib
from dataclasses import dataclass, replace
from pathlib import Path

W, H = 320, 240
START, DATA, END, STATUS, RESULT = range(1, 6)
READY, BUSY, BAD, INCOMPLETE, TIMEOUT, UNSUPPORTED = range(6)
NAMES = ["READY", "BUSY", "BAD", "INCOMPLETE", "TIMEOUT", "UNSUPPORTED"]
HEADER = struct.Struct("!HBBIHHHH")
PARAM = struct.Struct("!4H4BI")
FIXED = struct.Struct("!II6HI")
RECORD = struct.Struct("!I4H")
WHOLE = (0, 0, W - 1, H - 1)
EMPTY = (65535,) * 4
now = time.perf_counter


@dataclass(frozen=True)
class Config:
    roi: tuple = WHOLE
    threshold: int = 100
    mode: int = 0
    amin: int = 1
    polarity: int = 0
    reserved: int = 0

    def pack(self):
        return PARAM.pack(
            *self.roi,
            self.threshold,
            self.mode,
            self.polarity,
            self.reserved,
            self.amin,
        )


def packet(
    kind,
    fid,
    data=b"",
    index=0,
    count=None,
    magic=0x4858,
    version=1,
    flags=0,
    length=None,
):
    if count is None:
        count = index if kind == DATA else H
    return (
        HEADER.pack(
            magic,
            version,
            kind,
            fid,
            index,
            count,
            len(data) if length is None else length,
            flags,
        )
        + data
    )


def reference(im, cfg):
    """按原图计算固定字段。仅模式 1 做四邻域搜索和排序。"""
    x0, y0, x1, y1 = cfg.roi
    lut = bytes(int(v < cfg.threshold) for v in range(256))
    width = x1 - x0 + 1
    # 在 ROI 四周补一圈零，防止相邻两行的首尾像素相连。
    pitch = width + 2
    mask = bytearray(pitch * (y1 - y0 + 3))
    left, top, right, bottom = W, H, -1, -1
    for y in range(y0, y1 + 1):
        start = y * W + x0
        row = im[start : start + width].translate(lut)
        first = row.find(b"\1")
        if first < 0:
            continue
        left = min(left, x0 + first)
        right = max(right, x0 + row.rfind(b"\1"))
        top = min(top, y)
        bottom = y
        p = (y - y0 + 1) * pitch + 1
        mask[p : p + width] = row
    area = mask.count(1)
    bbox = (left, top, right, bottom) if area else EMPTY
    records = []
    if cfg.mode:
        seed = mask.find(b"\1")
        while seed >= 0:
            todo = [seed]
            mask[seed] = 0
            l, t, r, b = W, H, -1, -1
            for p in todo:
                y, x = divmod(p, pitch)
                x += x0 - 1
                y += y0 - 1
                l, t, r, b = min(l, x), min(t, y), max(r, x), max(b, y)
                for q in (p - 1, p + 1, p - pitch, p + pitch):
                    if mask[q]:
                        mask[q] = 0
                        todo.append(q)
            if len(todo) >= cfg.amin:
                records.append((len(todo), l, t, r, b))
            seed = mask.find(b"\1", seed + 1)
        records.sort(key=lambda a: (-a[0], a[2], a[1]))
    return zlib.crc32(im), area, bbox, records


def rect(im, x, y, w, h, v):
    for row in range(y, y + h):
        p = row * W + x
        im[p : p + w] = bytes([v]) * w


def picture(*shapes, bg=205):
    im = bytearray([bg]) * (W * H)
    for shape in shapes:
        rect(im, *shape)
    return bytes(im)


def moving(i, mode=0):
    # 明亮渐变背景、运动方块、圆和十字。顶部条码记录序号，变化可由 CRC 验证。
    band = bytes(150 + (x + i) % 90 for x in range(W))
    im = bytearray(band * H)

    def bounce(k, n):
        return n - abs(k % (2 * n) - n)

    rect(im, 16 + bounce(4 * i, 239), 35 + bounce(2 * i, 145), 40 + i % 8, 24, 24)
    cx, cy = 38 + bounce(3 * i + 95, 238), 52 + bounce(3 * i, 122)
    for dy in range(-15, 16):
        dx = math.isqrt(225 - dy * dy)
        rect(im, cx - dx, cy + dy, 2 * dx + 1, 1, 55)
    x = 30 + bounce(2 * i + 77, 236)
    rect(im, x - 10, 190, 21, 5, 85)
    rect(im, x - 2, 182, 5, 21, 85)
    for bit in range(16):
        rect(im, 8 + bit * 9, 4, 7, 6, 250 if (i >> bit) & 1 else 120)
    for j in range(9):
        rect(im, 22 + j * 29, 213 + i % 4, 1, 1, 10)
    cfg = Config((10 + i % 20, 16, 309 - i % 17, 222), 80 + i % 50, mode, 8)
    return bytes(im), cfg


def patterns(seed):
    yield "空图", picture(), Config()
    yield "单像素", picture((319, 239, 1, 1, 0)), Config()
    yield "全图缺陷", picture(bg=0), Config(amin=0xFFFFFFFF)
    yield "G等于T", picture(bg=100), Config()
    yield (
        "阈值两侧",
        picture((8, 9, 3, 4, 99), (30, 31, 5, 6, 100), (40, 41, 2, 3, 101)),
        Config(),
    )
    yield "ROI含端点", picture((9, 9, 7, 7, 2)), Config((10, 10, 14, 14))
    yield "单点ROI", picture(bg=1), Config((150, 120, 150, 120))
    yield "阈值0", picture(bg=0), Config(threshold=0)
    yield (
        "阈值255",
        picture((0, 0, 1, 1, 254), (310, 220, 10, 20, 3), bg=255),
        Config(threshold=255),
    )
    yield (
        "分离区域",
        picture((1, 3, 9, 2, 25), (220, 182, 12, 7, 0)),
        Config(reserved=0xA5),
    )
    yield "运动图", *moving(13)
    yield "对角分离", picture((30, 30, 3, 3, 1), (33, 33, 3, 3, 1)), Config()
    yield "行尾行首分离", picture((319, 8, 1, 1, 0), (0, 9, 1, 1, 0)), Config()
    yield (
        "U形合并",
        picture((50, 40, 4, 40, 0), (90, 40, 4, 40, 0), (50, 79, 44, 4, 0)),
        Config(),
    )
    yield (
        "环形与内部孤点",
        picture((20, 20, 51, 51, 0), (21, 21, 49, 49, 200), (40, 40, 5, 5, 0)),
        Config(),
    )
    yield (
        "ROI外连接",
        picture((39, 39, 25, 10, 0), (39, 75, 25, 10, 0), (39, 40, 1, 40, 0)),
        Config((40, 39, 80, 84)),
    )
    yield (
        "同面积排序",
        picture(
            (80, 50, 2, 5, 0),
            (40, 50, 5, 2, 0),
            (100, 10, 1, 10, 0),
            (190, 120, 9, 9, 0),
        ),
        Config(),
    )
    yield (
        "Amin等号与噪点",
        picture((4, 5, 4, 1, 0), (40, 5, 5, 1, 0), (70, 60, 3, 2, 0)),
        Config(amin=5),
    )
    yield "全部过滤", picture((101, 106, 2, 2, 0), (82, 70, 1, 1, 0)), Config(amin=5)
    yield "32位Amin", picture(bg=0), Config(amin=65537)
    yield (
        "100个孤点",
        picture(*((10 + 30 * x, 10 + 22 * y, 1, 1, 0) for y in range(10) for x in range(10))),
        Config(),
    )

    # 两种模式用同一批可复现的随机图，覆盖相交、遮挡、ROI 裁剪和小面积过滤。
    rng = random.Random(seed)
    for i in range(10):
        im = bytearray([240]) * (W * H)
        for _ in range(36):
            w, h = rng.randint(1, 50), rng.randint(1, 40)
            rect(im, rng.randint(0, W - w), rng.randint(0, H - h), w, h, rng.randrange(240))
        roi = (rng.randrange(80), rng.randrange(60), rng.randrange(240, W), rng.randrange(180, H))
        yield f"随机图 {i + 1}", bytes(im), Config(roi, rng.randint(50, 200), amin=rng.randint(1, 128))


def png(path, im, width=W, height=H, rgb=False):
    def chunk(tag, body):
        return struct.pack("!I", len(body)) + tag + body + struct.pack("!I", zlib.crc32(tag + body))

    stride = width * (3 if rgb else 1)
    rows = b"".join(b"\0" + im[i : i + stride] for i in range(0, len(im), stride))
    path.write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack("!IIBBBBB", width, height, 8, 2 if rgb else 0, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(rows, 1))
        + chunk(b"IEND", b"")
    )


def previews(path, im, cfg, expected):
    """按 video_top 的显示比例和配色生成 HDMI 中央 640×480 区域。"""

    def border(box):
        x0, y0, x1, y1 = box
        left, top, right, bottom = 2 * x0, 2 * y0, 2 * x1 + 1, 2 * y1 + 1
        for y in (top, bottom):
            for x in range(left, right + 1):
                yield y * 2 * W + x
        for x in (left, right):
            for y in range(top, bottom + 1):
                yield y * 2 * W + x

    _, area, box, records = expected
    boxes = [r[1:] for r in records] if cfg.mode else ([box] if area else [])
    roi = set(border(cfg.roi))
    defects = {p for b in boxes for p in border(b)}
    x0, y0, x1, y1 = cfg.roi
    binary = bytearray(W * H)
    lut = bytes(255 if v < cfg.threshold else 0 for v in range(256))
    for y in range(y0, y1 + 1):
        s = slice(y * W + x0, y * W + x1 + 1)
        binary[s] = im[s].translate(lut)
    double = [bytes([v]) * 6 for v in range(256)]
    for label, source in (("gray", im), ("binary", binary)):
        pixels = bytearray()
        for i in range(0, len(source), W):
            pixels.extend(b"".join(double[v] for v in source[i : i + W]) * 2)
        for p in roi | defects:
            color = (
                b"\xcc\x66\xff"
                if p in roi and p in defects
                else (b"\x66\xcc\xff" if p in roi else b"\xee\x00\x00")
            )
            pixels[3 * p : 3 * p + 3] = color
        png(path.with_name(f"{path.stem}-{label}.png"), pixels, 2 * W, 2 * H, rgb=True)


class Failure(Exception):
    pass


def require(ok, msg):
    if not ok:
        raise Failure(msg)


def decode(raw):
    require(len(raw) >= 16, "回包头不足16字节")
    magic, v, kind, fid, idx, count, n, flags = HEADER.unpack_from(raw)
    require(
        (magic, v, idx, count, flags) == (0x4858, 1, 0, 0, 0),
        f"回包头非法 {raw[:16].hex()}",
    )
    require(n == len(raw) - 16, f"回包长度声明 {n}，实际 {len(raw) - 16}")
    require(kind in (STATUS, RESULT), f"未知回包 type={kind}")
    if kind == STATUS:
        require(n == 4, "STATUS 长度错误")
        code, detail = struct.unpack_from("!HH", raw, 16)
        require(code < len(NAMES), f"未知状态码 {code}")
        return fid, NAMES[code], detail
    return fid, "RESULT", raw[16:]


def check_result(body, expected, log):
    require(len(body) >= 24, "RESULT 固定部分过短")
    crc, area, x0, y0, x1, y1, k, n, us = FIXED.unpack_from(body)
    log.update(
        board_us=us,
        actual_crc=f"{crc:08x}",
        actual_area=area,
        actual_box=(x0, y0, x1, y1),
        actual_k=k,
    )
    require(len(body) == 24 + 12 * n, f"RESULT 长度 {len(body)}，N={n}")
    require(k == n, f"K={k} 与 N={n} 不同")
    require(us <= 1000000, f"板端处理时间 {us} us 超限")
    for label, got, want in zip(
        ("CRC32", "面积", "整体框", "K"),
        (crc, area, (x0, y0, x1, y1), k),
        (*expected[:3], len(expected[3])),
    ):
        require(got == want, f"{label} 实收 {got}，预期 {want}")
    for i, want in enumerate(expected[3]):
        got = RECORD.unpack_from(body, 24 + 12 * i)
        require(got == want, f"第 {i + 1} 条记录实收 {got}，预期 {want}")


def wait_until(deadline):
    remain = deadline - now()
    if remain > 0.002:
        time.sleep(remain - 0.001)
    while now() < deadline:
        pass


def row_order(action, seed):
    order = list(range(H))
    rng = random.Random(seed)
    if action in ("shuffle", "mixed"):
        for i in range(0, H, 8):
            order[i : i + 8] = rng.sample(order[i : i + 8], 8)
    if action in ("duplicate", "mixed"):
        for i in sorted(rng.sample(range(H), 24), reverse=True):
            order.insert(i, order[i])
    if action in ("missing", "missing_dup"):
        order.remove(117)
        if action == "missing_dup":
            order.insert(117, 116)
    return order


# 每项只改变一个条件，避免 BAD 和 UNSUPPORTED 的优先级互相遮蔽。
BAD_START = {
    "magic": {"magic": 0x1234},
    "flags": {"flags": 1},
    "START count": {"count": 239},
    "声明长度": {"length": 15},
    "START短载荷": {"short": True},
    "ROI反向X": {"roi": (50, 1, 49, 20)},
    "ROI反向Y": {"roi": (0, 50, 2, 49)},
    "ROI越界X": {"roi": (0, 0, 320, 239)},
    "ROI越界Y": {"roi": (0, 0, 319, 240)},
}
UNSUP_START = {
    "version": {"version": 2},
    "type": {"kind": 99},
    "mode": {"mode": 2},
    "polarity": {"polarity": 1},
}


def make_start(fid, cfg, changes):
    opts = changes.copy()
    cfg = replace(cfg, **{key: opts.pop(key) for key in ("roi", "mode", "polarity") if key in opts})
    data = cfg.pack()[: 15 if opts.pop("short", False) else 16]
    return cfg, packet(opts.pop("kind", START), fid, data, **opts)


def invalid_body(fid):
    return {
        "DATA count": packet(DATA, fid, bytes(W), index=8, count=240),
        "DATA index": packet(DATA, fid, bytes(W), index=240),
        "DATA长度": packet(DATA, fid, bytes(W - 1)),
        "END count": packet(END, fid, count=0),
        "END长度": packet(END, fid, b"X"),
    }


class Tester:
    def __init__(self, args, sock, out):
        self.args = args
        self.sock = sock
        self.target = (socket.gethostbyname(args.ip), 5000)
        self.out = out
        self.fid = args.seed & 0xFFFFFFFF
        self.rows = []
        self.unexpected = []
        self.deadline = None
        self.window_start = None
        self.previous_start = 0
        self.perf = {}
        self.silent = 0

    def send(self, raw):
        t = now()
        self.sock.sendto(raw, self.target)
        return t

    def recv(self, limit):
        while now() < limit:
            self.sock.settimeout(max(0.000001, limit - now()))
            try:
                raw, peer = self.sock.recvfrom(65535)
            except socket.timeout:
                break
            t = now()
            if peer == self.target:
                self.silent = 0
                return (*decode(raw), t)
        return None

    def expect(self, fid, name, since, limit, detail=0):
        while True:
            reply = self.recv(since + limit)
            if reply is None:
                if name == "READY":
                    self.silent += 1
                raise Failure(f"PC 等待 {name} 超时，未收到板端对应回包")
            got_id, kind, data, t = reply
            if got_id != fid:
                self.extra(got_id, kind)
                continue
            self.log["received"] = kind
            self.log["responses"].append((got_id, kind, data if kind != "RESULT" else None))
            dt = t - since
            if name == "READY":
                self.log["ready_ms"] = round(dt * 1000, 3)
            else:
                self.log["reply_ms"] = round(dt * 1000, 3)
            require(kind == name, f"预期 {name}，收到 {kind}")
            require(dt <= limit, f"{kind} 延迟 {dt * 1000:.2f} ms 超限")
            if name != "RESULT":
                require(data == detail, f"{name} detail={data}，预期 {detail}")
            return data, t

    def extra(self, fid, kind):
        msg = f"收到额外 {kind}，frame_id={fid}"
        self.unexpected.append(msg)
        print("[异常]", msg, flush=True)

    def quiet(self, seconds):
        # 持续监视被拒帧，后续用例中迟到的回包也会记入异常。
        limit = now() + seconds
        while True:
            reply = self.recv(limit)
            if not reply:
                return
            self.extra(reply[0], reply[1])

    def data(self, fid, im, order):
        last = 0
        for y in order:
            raw = packet(DATA, fid, im[y * W : (y + 1) * W], index=y)
            wait_until(last + self.args.gap_us / 1e6)
            self.send(raw)
            last = now()
            self.sent_rows.append(y)
        return last

    def exercise(self, fid, im, cfg, action, expected, start_packet):
        started = self.send(start_packet)
        self.previous_start = started
        if action == "perf" and self.window_start is None:
            self.window_start = started
            self.deadline = started + self.args.duration
        self.log["sent_at"] = started
        if action in BAD_START or action in UNSUP_START:
            self.expect(fid, "BAD" if action in BAD_START else "UNSUPPORTED", started, 0.25)
            return
        _, ready = self.expect(fid, "READY", started, 0.100)
        if action.startswith(("DATA", "END")):
            bad = invalid_body(fid)[action]
            self.log["invalid_hex"] = bad.hex()
            t = self.send(bad)
            self.expect(fid, "BAD", t, 0.25)
            return
        if action == "busy":
            other = (fid + 0x80000000) & 0xFFFFFFFF
            t = self.send(packet(START, other, cfg.pack()))
            self.expect(other, "BUSY", t, 0.100)
        if action == "stale":
            old = (fid - 1) & 0xFFFFFFFF
            self.send(packet(DATA, old, bytes(W), index=0))
            self.send(packet(END, old))
            wait_until(now() + self.args.gap_us / 1e6)
        if action == "gap":
            last = self.data(fid, im, [0])
            _, t = self.expect(fid, "TIMEOUT", last, 0.30)
            require(t - last >= 0.095, "DATA 间隔超时过早")
            return
        if action != "no_data":
            self.data(fid, im, row_order(action, fid))
        if action in ("no_end", "no_data"):
            _, t = self.expect(fid, "TIMEOUT", ready, 1.30)
            require(t - ready >= 0.98, "整帧超时过早")
            return
        end = self.send(packet(END, fid))
        if action in ("missing", "missing_dup"):
            self.expect(fid, "INCOMPLETE", end, 0.100, 1)
            return
        body, t = self.expect(fid, "RESULT", end, 1.0)
        self.log["received_at"] = t
        self.log["total_ms"] = round(1000 * (t - started), 3)
        check_result(body, expected, self.log)
        require(t - started <= 1.0, "START 至 RESULT 超过 1 s")

    def run(self, suite, title, im, cfg, action="normal"):
        perf = action == "perf"
        fid = self.fid
        changes = BAD_START.get(action) or UNSUP_START.get(action, {})
        cfg, raw = make_start(fid, cfg, changes)
        expected = None if changes else reference(im, cfg)
        self.sent_rows = []
        log = self.log = {
            "suite": suite,
            "case": title,
            "id": fid,
            "mode": cfg.mode,
            "roi": cfg.roi,
            "T": cfg.threshold,
            "Amin": cfg.amin,
            "polarity": cfg.polarity,
            "reserved": cfg.reserved,
            "responses": [],
            "action": action,
            "start_hex": raw.hex(),
            "passed": False,
        }
        if expected:
            log.update(crc=f"{expected[0]:08x}", area=expected[1], bbox=expected[2], K=len(expected[3]))
        # 不补发错过的帧。每次 START 间隔至少 1/fps 秒。
        if perf:
            target = self.previous_start + 1 / self.args.fps
            if self.deadline and max(now(), target) >= self.deadline:
                return False
            wait_until(target)
            if self.deadline and now() >= self.deadline:
                return False
        self.fid = (fid + 1) & 0xFFFFFFFF
        before = len(self.unexpected)
        try:
            self.exercise(fid, im, cfg, action, expected, raw)
            if perf:
                log["in_window"] = log["received_at"] < self.deadline
            elif log["received"] != "RESULT":
                self.quiet(0.1)
                require(len(self.unexpected) == before, "拒收或超时后仍收到回包")
            log["passed"] = True
        except Failure as e:
            log["error"] = str(e)
        log["data_rows"] = len(self.sent_rows)
        if not perf or not log["passed"] or title % max(1, int(self.args.fps)) == 0:
            path = self.out / f"{fid:010d}.png"
            png(path, im)
            log["image"] = path.name
            if suite == "visual":
                previews(path, im, cfg, expected)
            if not perf or not log["passed"]:
                path.with_suffix(".json").write_text(
                    json.dumps(
                        {"expected": expected, "order": self.sent_rows},
                        ensure_ascii=False,
                        indent=2,
                    ),
                    encoding="utf8",
                )
        self.rows.append(log)
        if not perf or not log["passed"]:
            info = log.get("error") or log["received"]
            if log["passed"] and log["received"] == "RESULT":
                info += (
                    f" A={expected[1]} K={len(expected[3])} CRC={expected[0]:08x} {log['total_ms']:.1f} ms"
                )
            elif "reply_ms" in log:
                info += f" {log['reply_ms']:.1f} ms"
            print(
                f"[{'PASS' if log['passed'] else 'FAIL'}] {suite} #{fid} {title}  {info}",
                flush=True,
            )
        if not perf and self.silent >= 3:
            raise Failure("连续 3 次未收到 READY。请检查网卡地址、5001 端口防火墙、位流和 App。")
        if not perf:
            time.sleep(self.args.hold if suite == "visual" else 0.04)
        return True

    def functional(self, mode):
        suite = "multi" if mode else "basic"
        for title, im, cfg in patterns(self.args.seed):
            self.run(suite, title, im, replace(cfg, mode=mode))

    def errors(self):
        def test(name, act, mode=0):
            self.run("errors", name, *moving(self.fid % 1000, mode), act)

        for key in BAD_START:
            test("BAD " + key, key)
        for key in UNSUP_START:
            test("UNSUPPORTED " + key, key)
        for key in invalid_body(0):
            test("BAD " + key, key)
        test("接收中再次 START 返回 BUSY，原帧完整", "busy")
        test("忽略上一帧的 DATA 和 END", "stale")
        for mode in (0, 1):
            for act, title in [
                ("shuffle", "8 行窗口乱序"),
                ("duplicate", "24 个重复包"),
                ("mixed", "乱序叠加重复"),
            ]:
                test(f"mode={mode} {title}", act, mode)
        for act, title in [
            ("missing", "缺第 117 行"),
            ("missing_dup", "缺行且用重复行补足 240 包"),
            ("gap", "DATA 间隔超时"),
            ("no_data", "READY 后不发数据"),
            ("no_end", "收齐但不发 END"),
        ]:
            test(title, act)
            test(title + "后恢复", "normal", 1)

    def performance(self):
        mode = self.args.perf_mode
        print(
            f"持续 {self.args.duration:g} 秒，模式 {mode}，最多 {self.args.fps:g} 帧/秒，DATA 间隔 ≥{self.args.gap_us} μs",
            flush=True,
        )
        first = len(self.rows)
        last_print = 0
        while True:
            i = len(self.rows) - first
            if not self.run("perf", i, *moving(i, mode), "perf"):
                break
            elapsed = now() - self.window_start
            if elapsed - last_print >= 5:
                last_print = elapsed
                part = self.rows[first:]
                good = sum(r.get("in_window", False) for r in part)
                print(
                    f"  {elapsed:.1f}s  发起 {len(part)}  窗口内正确 {good}",
                    flush=True,
                )
        self.quiet(max(0, self.deadline - now()))
        part = self.rows[first:]
        good = [r for r in part if r.get("in_window")]
        count = len({r["id"] for r in good})
        seconds = self.args.duration
        bins = [0] * math.ceil(seconds)
        for row in good:
            bins[int(row["received_at"] - self.window_start)] += 1
        self.perf = {
            "mode": mode,
            "seconds": seconds,
            "started": len(part),
            "correct": count,
            "failed": sum(not r["passed"] for r in part),
            "late": sum(r.get("in_window") is False for r in part),
            "fps": round(count / seconds, 3),
            "per_second": bins,
            "distinct_crc": len({r["crc"] for r in good}),
        }
        if good:
            for field in ("ready_ms", "reply_ms", "total_ms", "board_us"):
                values = sorted(r[field] for r in good)
                self.perf[field] = {
                    "mean": round(statistics.mean(values), 3),
                    "p95": values[math.ceil(len(values) * 0.95) - 1],
                    "max": values[-1],
                }
        if seconds == 60 and mode == 0:
            self.perf["points"] = 5 if count >= 300 else 2 if count >= 60 else 0
        print(
            f"发起 {len(part)} 帧，窗口内正确 {count} 帧，{self.perf['fps']} FPS，"
            f"不同 CRC {self.perf['distinct_crc']}，窗口外 {self.perf['late']} 帧"
        )
        if "points" in self.perf:
            print(f"基本模式 60 秒性能得分 {self.perf['points']}/5")

    def save(self, abort):
        if self.rows:
            with (self.out / "frames.csv").open("w", encoding="utf-8-sig", newline="") as f:
                writer = csv.DictWriter(f, fieldnames=list(dict.fromkeys(k for r in self.rows for k in r)))
                writer.writeheader()
                writer.writerows(self.rows)
        failed = sum(not r["passed"] for r in self.rows)
        passed = not (abort or failed or self.unexpected or self.perf.get("points", 5) < 5)
        summary = {
            "options": vars(self.args),
            "passed": passed,
            "tests": len(self.rows),
            "failures": failed,
            "unexpected": self.unexpected,
            "performance": self.perf,
            "aborted": abort,
        }
        (self.out / "summary.json").write_text(
            json.dumps(summary, ensure_ascii=False, indent=2), encoding="utf8"
        )
        print(
            f"{'PASS' if passed else 'FAIL'} 共 {len(self.rows)} 次，失败 {failed}，额外回包 {len(self.unexpected)}。报告目录 {self.out}"
        )
        return passed


def main():
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("--ip", default="192.168.1.10", help="开发板 IP，默认 192.168.1.10")
    parser.add_argument("--bind", default="0.0.0.0", help="电脑本地 IPv4 地址，默认自动选路")
    parser.add_argument(
        "--suite",
        choices=["all", "basic", "multi", "errors", "perf", "visual"],
        default="all",
    )
    parser.add_argument("--duration", type=float, default=60, help="性能窗口秒数，正式测试用 60")
    parser.add_argument("--perf-mode", type=int, choices=[0, 1], default=0, help="连续测试模式，默认 0")
    parser.add_argument("--fps", type=float, default=10, help="每秒发起上限，默认 10")
    parser.add_argument("--gap-us", type=int, default=150, help="相邻 DATA 最小间隔，默认 150 微秒")
    parser.add_argument(
        "--seed",
        type=int,
        default=time.time_ns() & 0xFFFFFFFF,
        help="起始帧号及乱序种子",
    )
    parser.add_argument("--hold", type=float, default=2, help="visual 每帧展示秒数")
    parser.add_argument("--out", default="verification", help="报告根目录")
    args = parser.parse_args()
    if not (
        1 <= args.fps <= 10
        and 1 <= args.duration <= 86400
        and 100 <= args.gap_us <= 3500
        and 0 <= args.hold <= 3600
    ):
        parser.error("fps 1~10，duration 1~86400，gap-us 100~3500，hold 0~3600")
    out = Path(args.out) / (time.strftime("%Y%m%d-%H%M%S") + f"-{time.time_ns() % 1000000:06d}")
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.bind((args.bind, 5001))
            t = Tester(args, sock, out)
            out.mkdir(parents=True)
            print(
                f"目标 {t.target[0]}:5000，本机 {args.bind}:5001，seed={args.seed}，报告目录 {out}",
                flush=True,
            )
            abort = ""
            try:
                for mode, name in enumerate(("basic", "multi")):
                    if args.suite in ("all", name):
                        t.functional(mode)
                if args.suite in ("all", "errors"):
                    t.errors()
                if args.suite == "visual":
                    print("请观察 HDMI 并按键切换原图和二值图，对照 PNG 和同名 JSON 检查框线、LED 和换帧。")
                    for i in range(10):
                        for mode in (0, 1):
                            t.run("visual", f"画面 {i} 模式 {mode}", *moving(i * 11, mode))
                if args.suite in ("all", "perf"):
                    t.performance()
                t.quiet(0.15)
            except (OSError, Failure, KeyboardInterrupt) as e:
                abort = str(e) or "用户中断"
                print("中止", abort, file=sys.stderr)
            return 0 if t.save(abort) else 1
    except OSError as e:
        print(f"无法启动验证，检查本机 IP、UDP 5001 端口和目录权限。{e}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
