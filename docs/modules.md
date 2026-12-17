# 核心模块清单

2026 年集成电路科学与工程学院电子设计竞赛 · A 题「网络图像缺陷检测终端」

器件为 Zynq-7000，工程型号 `xa7z020clg400-1I`，顶层 `soc_top`。处理器侧使用片内 ARM Cortex-A9 硬核，未实例化软核。像素检测和显示由 PL 侧 RTL 实现。

## 自定义 RTL

以下路径相对 `hardware/rtl/`。同一模块的重复实例只列一次。

| 位置 | 主要模块 | 职责 |
| --- | --- | --- |
| 顶层 | soc_top、system_top | 连接 BD、处理核心、模式选择和板级 I/O |
| axi/ | axi_frame_if、axi_lite_slave、frame_reg_bank、frame_ingress | AXI4-Lite 握手、配置锁存、32 位字拆分及结果回读 |
| frame/ | frame_process_ctrl、frame_reader、frame_buffer_ctrl、frame_buffer_mem、frame_ram | 写帧与扫描、双缓冲、跨时钟域换帧 |
| detector/ | defect_core、pixel_coord_gen、roi_detector、threshold_detector、area_counter、bbox_detector | 生成坐标，判断 ROI 和阈值，统计原始面积与整体框 |
| ccl/ | ccl_top、ccl_walk、ccl_overlay | 四邻域遍历、面积筛选、域记录与边框掩码 |
| video/ | video_top、video_timing、image_addr_gen、rect_judge | 显示时序、取数、框线及原图与二值图切换 |
| video/ | hdmi_top、tmds_encoder、hdmi_serializer | TMDS 编码、串行化与差分输出 |
| common/ | cdc_sync、key_debounce | 单比特同步与按键去抖 |

## 处理器软件与现成组件

| 类别 | 模块或来源 | 职责 |
| --- | --- | --- |
| PS 裸机 C | main、contest_service、frame_receiver | 初始化、UDP 回调、逐行去重、接收超时与回复 |
| PS 裸机 C | protocol、pl_driver、gem_diagnostics | 编解码、CRC32、结果排序、寄存器访问和网口诊断 |
| AMD IP | Processing System 7、AXI Interconnect、Processor System Reset、Constant、Clocking Wizard | PS 与 DDR、总线转换、复位与时钟 |
| AMD 原语 | OSERDESE2、ODDR、OBUFDS | 数据串行化与差分时钟、数据输出 |
| BSP 与库 | standalone、xiltimer、emacps、定制 lwip220 | 中断、计时、GEM0 及 JL2121 PHY 适配 |
| PC 工具 | tests/host/verify_fpga.py | 生成图像、计算独立参考值、校验应答与计时 |

系统入口为 `hardware/rtl/soc_top.sv` 与 `software/src/main.c`。完整层次及信号方向见 [RTL 总览图](images/rtl-overview.svg)。
