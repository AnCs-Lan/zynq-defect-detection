# 工程重建与板级配置

## 1. Vivado 硬件工程

工具版本为 Vivado 2025.2 和 Vitis Unified IDE 2025.2。器件为 `xa7z020clg400-1I`，顶层为 `soc_top`。以下命令均从仓库根目录运行，先加载相应的 AMD 工具环境。建议在空构建目录下操作。

```sh
vivado -mode batch -source hardware/scripts/build.tcl
```

如需打开 GUI 检查设计，可单独运行 `hardware/scripts/create_project.tcl`，随后打开 `build/vivado/basic_func.xpr`。两条路径都会创建工程，选用其中一条即可。已有工程时可设置 `DEFECT_HW_BUILD` 指向另一空目录。

脚本先加入 RTL、约束及 Clocking Wizard，再载入 `hardware/bd/ps_system.tcl`。BD 中 `axi_frame_if` 是 Module Reference，必须先加入这个 Verilog 文件及其 SystemVerilog 子模块。脚本生成并加入 PS 包装层，设置顶层，再由构建脚本完成综合、实现和位流生成。

| 默认路径 | 内容 |
| --- | --- |
| build/vivado/basic_func.xpr | 新建 Vivado 工程 |
| build/vivado/basic_func.runs/impl_1/soc_top.bit | 配置 PL 的位流 |
| build/vivado/soc_top.xsa | 传给 Vitis 的硬件平台，包含位流 |
| build/vivado/timing.rpt、utilization.rpt | 时序与资源报告 |

**工程核查。** 在 Sources 窗口确认顶层为 soc_top。打开 ps_system 时应看到 processing_system7_0 的 M_AXI_GP0 经过 AXI Interconnect 连接 axi_frame_if_0。地址编辑器中应显示基址 0x43C00000，范围 64 KiB。系统时钟使用 FCLK_CLK0，频率为 50 MHz。

| 目录 | 检查项 |
| --- | --- |
| hardware/rtl | 29 个自定义 HDL 源文件，包含 ccl 子目录 |
| hardware/bd | ps_system.tcl 内含 PS7 DDR、MIO、GEM0 和 AXI 连接配置 |
| hardware/ip | clk_wiz_0.xci，两个输出对应像素时钟和五倍串行时钟 |
| hardware/constraints | basic.xdc 含按键、LED、HDMI 管脚和跨时钟域约束 |

**版本对应。** 平台导入的 XSA、下载的位流和 PS 初始化配置应出自同一次硬件构建。可比较导出 XSA 与平台 hw 目录下副本的 SHA-256。实板版本的参考哈希见 [board-SHA256SUMS](evidence/board-SHA256SUMS)。不同批次重新构建时，时间戳及布局布线可能变化，不要求跨批次哈希相同。

## 2. Vitis 平台与软件仓库

1. 在同一工作区创建 `defect_platform` 和 `defect_app` 两个并列组件。把仓库根目录下的 `sw_repo` 添加到当前工作区的 Embedded Software Repositories。保持 `sw_repo/ThirdParty/sw_services/lwip220_v1_3/` 目录层次，不需要另打 PHY 补丁。
2. 使用上一步导出的 XSA 新建平台，选择 `ps7_cortexa9_0` 和 `standalone`，域名为 `standalone_ps7_cortexa9_0`。保留 Zynq FSBL。标准输入输出使用 `ps7_uart_0`。
3. 在域的 BSP 中启用 `lwip220`，选择本仓库的 v1.3 库，API 为 `RAW_API`。启用 `xiltimer`，把 `XILTIMER_en_interval_timer` 设为 true，`XILTIMER_tick_timer` 设为 `ps7_ttc_0`，sleep timer 保持 Default。构建平台。
4. 检查域目录下 `bsp/bsp.yaml` 的 lwip220 路径指向本仓库。`bsp/libsrc/lwip220` 中的 `xemacpsif_physpeed.c` 应同时包含 `get_phy_speed_JL2121` 和 GEM0 时钟分频处理。该文件 SHA-256 如下。

```text
be2a1552c682c67e7acdfb58ca2b8a0b51fc82d7d11856f6d1adf42c17a5595d
```

5. 基于该平台和域创建 Empty Application，命名为 `defect_app`。将 `software/src/` 与 `software/config/` 两个目录中的文件合并复制到 `defect_app/src/`，替换模板的同名构建文件。保留 IDE 自动生成的应用元数据。构建后得到 `defect_app/build/defect_app.elf`。

`gem_diagnostics.c` 直接复用相邻平台 BSP 的 `emacps/src/xemacps_intr.c`。如出现找不到此文件的错误，核对平台名、域名和相对目录，并先完成平台构建。更换 XSA 后应更新平台硬件描述，依次重建平台和应用，再核对库路径。

## 3. 可选脚本与上板顺序

```sh
vitis -s software/scripts/create_platform.py
```

脚本默认读取 `build/vivado/soc_top.xsa`，在 `build/vitis` 创建工作区。可用 `DEFECT_XSA` 和 `DEFECT_WS` 覆盖路径。只使用空工作区。初次导入可按第 2 节手工操作。当前复核环境未能启动 Vitis 本地服务，未完成该脚本的端到端验证。

通过 JTAG 使用同一 XSA 对应的 PS 初始化配置与位流，在 Cortex-A9 核 0 下载并运行 ELF。串口观察 `UDP server listening on 5000`，将 PC 网口设置为 `192.168.1.2/24`，不设默认网关，允许 UDP 5001 入站。按[验证记录](verification.md)运行脚本。若以太网协商异常，先查 PHY 适配、GEM0 时钟和链路状态。

板级约束见 [basic.xdc](../hardware/constraints/basic.xdc)。KEY1 使用 J16，LED1 使用 K16，HDMI 时钟正端为 M19，三路数据正端依次为 L19、G19、F19。换板时应同时检查 PS DDR、MIO、PHY 和这些管脚。
