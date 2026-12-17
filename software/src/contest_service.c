#include "contest_service.h"
#include "frame_receiver.h"
#include "lwip/pbuf.h"
#include "lwip/ip_addr.h"
#include "xiltimer.h"
#include "xil_printf.h"
#include <stdint.h>
#include <limits.h>

#if defined(XSLEEPTIMER_FREQ)
#define TIMER_HZ ((uint64_t)(XSLEEPTIMER_FREQ))
#elif defined(COUNTS_PER_SECOND)
#define TIMER_HZ ((uint64_t)(COUNTS_PER_SECOND))
#else
#error Verify XTime_GetTime frequency in generated xtimer_config.h
#endif

static frame_receiver_t frame;
static struct udp_pcb *server;
static XTime epoch;
static int pl_fault;

static uint64_t now_us(void)
{
    XTime t;
    XTime_GetTime(&t);
    uint64_t ticks = (uint64_t)(t - epoch);
    return (ticks / TIMER_HZ) * 1000000ULL + ((ticks % TIMER_HZ) * 1000000ULL) / TIMER_HZ;
}

static int reply(uint32_t peer, const uint8_t *bytes, uint16_t len)
{
    ip_addr_t dest;
    ip4_addr_t ip4;
    ip4_addr_set_u32(&ip4, peer);
    ip_addr_copy_from_ip4(dest, ip4);

    struct pbuf *p = pbuf_alloc(PBUF_TRANSPORT, len, PBUF_RAM);

    if (!p) {
        xil_printf("reply pbuf alloc failed\r\n");
        return -1;
    }

    err_t err = pbuf_take(p, bytes, len);
    if (err == ERR_OK) {
        err = udp_sendto(server, p, &dest, PROTO_REPLY_PORT);
    }
    pbuf_free(p);
    if (err != ERR_OK) {
        xil_printf("UDP reply error=%d\r\n", (int)err);
        return -1;
    }
    return 0;
}

static int status(uint32_t peer, uint32_t id, uint16_t code, uint16_t detail)
{
    uint8_t bytes[20];
    size_t n = proto_status(bytes, id, code, detail);
    return reply(peer, bytes, (uint16_t)n);
}

static void check_timeout(uint64_t now)
{
    if (fr_expired(&frame, now)) {
        uint32_t id = frame.cfg.frame_id, peer = frame.peer;
        fr_reset(&frame);
        status(peer, id, ST_TIMEOUT, 0);
        xil_printf("Frame %u timeout\r\n", (unsigned)id);
    }
}

static void rx(void *arg, struct udp_pcb *pcb, struct pbuf *p, const ip_addr_t *addr, u16_t port)
{
    (void)arg;
    (void)pcb;
    (void)port;

    if (!p) {
        return;
    }
    if (!addr || !IP_IS_V4(addr)) {
        pbuf_free(p);
        return;
    }

    uint64_t arrival = now_us();
    uint32_t peer = ip4_addr_get_u32(ip_2_ip4(addr));
    uint8_t packet[PROTO_MAX_PACKET];
    uint16_t n = p->tot_len;
    uint16_t take = n > sizeof(packet) ? (uint16_t)sizeof(packet) : n;
    uint16_t copied = pbuf_copy_partial(p, packet, take, 0);
    pbuf_free(p);

    check_timeout(arrival);
    proto_header_t h;
    if (copied != take || proto_header_read(&h, packet, take) != 0) {
        return; /* 无法确定帧号，直接丢弃。 */
    }

    int code;
    if (n > sizeof(packet)) {
        code = ST_BAD;
    } else {
        code = fr_ingest(&frame, peer, &h, packet, n, arrival, pl_fault);
    }

    /* 兼容仅支持基础模式的 v1.0 位流。 */
    if (code == ST_READY && frame.cfg.mode == 1 && !pl_has_ccl()) {
        fr_reset(&frame);
        code = ST_UNSUPPORTED;
    }

    if (code == ST_BAD || code == ST_UNSUPPORTED) {
        /* 仅当前帧的非 START 包出错时才中止接收。 */
        if (h.type != PK_START && frame.state == FR_RECEIVING && peer == frame.peer &&
            h.frame_id == frame.cfg.frame_id) {
            fr_reset(&frame);
        }
    }

    if (code != FR_NO_REPLY) {
        uint16_t detail = code == ST_INCOMPLETE ? (uint16_t)(PROTO_ROWS - frame.rows) : 0;
        if (status(peer, h.frame_id, (uint16_t)code, detail) != 0 && code == ST_READY) {
            fr_reset(&frame);
        }
        if (code == ST_READY && frame.state == FR_RECEIVING) {
            frame.start_us = now_us();
        }
    }
}

int contest_service_init(struct udp_pcb *pcb)
{
    if (!pcb || !TIMER_HZ) {
        return -1;
    }

    /* 首次读取可能启动全局计时器，以第二次读数为起点。 */
    XTime_GetTime(&epoch);
    XTime_GetTime(&epoch);
    server = pcb;
    fr_reset(&frame);
    pl_fault = pl_init() != PL_OK;
    if (pl_fault) {
        return -2;
    }

    udp_recv(server, rx, NULL);
    xil_printf("Contest service ready, timer Hz=%u\r\n", (unsigned)TIMER_HZ);
    return 0;
}

void contest_service_poll(void)
{
    if (!server) {
        return;
    }
    check_timeout(now_us());
    if (frame.state != FR_READY) {
        return;
    }

    frame.state = FR_PROCESSING;
    uint32_t crc = proto_crc32(frame.image, sizeof(frame.image));
    static pl_result_t r;
    int rc = pl_process_frame(frame.image, sizeof(frame.image), &frame.cfg, &r, 900U);
    if (rc == PL_OK) {
        proto_sort_records(&r);
    }
    uint64_t dt = now_us() - frame.end_us;

    if (rc == PL_ERR_CAPACITY) {
        status(frame.peer, frame.cfg.frame_id, ST_BUSY, 0);
        xil_printf("CCL record capacity exceeded\r\n");
    } else if (rc != PL_OK || r.frame_id != frame.cfg.frame_id) {
        /* 协议未定义硬件错误码，暂回 ST_BUSY 并保留故障状态。 */
        pl_fault = 1;
        status(frame.peer, frame.cfg.frame_id, ST_BUSY, 0);
        xil_printf("PL failure rc=%d; restart required\r\n", rc);
    } else if (dt >= 1000000ULL) {
        status(frame.peer, frame.cfg.frame_id, ST_TIMEOUT, 0);
    } else {
        static uint8_t bytes[PROTO_MAX_RESULT];
        size_t n = proto_result(bytes, frame.cfg.frame_id, crc, &r, (uint32_t)dt);
        reply(frame.peer, bytes, (uint16_t)n);
        xil_printf("Frame %u rows=%u dup=%u area=%u K=%u END->result=%u us\r\n",
                   (unsigned)frame.cfg.frame_id, (unsigned)frame.rows, (unsigned)frame.duplicates,
                   (unsigned)r.area, (unsigned)r.count, (unsigned)dt);
    }
    fr_reset(&frame);
}
