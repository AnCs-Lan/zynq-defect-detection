# 网络图像缺陷检测终端 · A 题

2026 年集成电路科学与工程学院电子设计竞赛。终端接收 320 × 240 灰度图，在 Zynq PL 中完成 ROI 阈值判定、缺陷面积统计、外接矩形计算和四连通检测。PS 负责 UDP、帧重组、AXI 访问与结果回传。HDMI 同步显示图像和检测框。

**审阅入口**　[完整设计报告 PDF](docs/design-report.pdf) · [一页核心模块清单](docs/modules.pdf) · [UDP 通信协议](docs/protocol.md)

## 工程导航

| 目录 | 内容 |
| --- | --- |
| [hardware/rtl](hardware/rtl) | 顶层 soc_top，按 AXI、帧管理、基础检测、CCL、视频和公共逻辑分类 |
| [hardware/scripts](hardware/scripts) | Vivado 工程创建与构建脚本，配套 bd、ip 和 constraints |
| [software/src](software/src) | Cortex-A9 裸机应用，入口 main.c |
| [software/config](software/config) | Vitis 应用 CMake 配置及链接脚本 |
| [software/scripts](software/scripts) | 可选 Vitis 平台与应用创建脚本 |
| [sw_repo](sw_repo) | Vitis 本地软件仓库，含 JL2121 PHY 及 GEM0 时钟适配 |
| [tests/host](tests/host) | 唯一的项目测试脚本 verify_fpga.py |
| [docs/evidence](docs/evidence) | 仿真输出、资源与时序报告、实板汇总和逐帧数据 |

## 技术文档

- [核心模块清单](docs/modules.md)与[架构、资源预算及来源](docs/architecture.md)
- [UDP 协议、状态码和十六进制样例](docs/protocol.md)
- [PS 与 PL 寄存器接口](docs/registers.md)
- [Vivado / Vitis 2025.2 工程重建](docs/build.md)
- [验证方法、实板数据和 HDMI 人工检查](docs/verification.md)

![RTL 模块层次与关键连线](docs/images/rtl-overview.svg)

## 联调

板端使用 `192.168.1.10:5000`，回包发送到 PC 的 UDP 5001 端口。下载对应位流和 ELF 后，可在地址为 `192.168.1.2/24` 的电脑上执行下列命令。

```sh
python3 tests/host/verify_fpga.py --bind 192.168.1.2
```

基础模式和多缺陷模式各自完成了 60 秒、600 帧的实板测试。详细口径和测试范围见验证记录。
