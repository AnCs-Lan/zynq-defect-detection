# PS 与 PL 寄存器接口

AXI4-Lite 基址为 `0x43C00000`，范围 64 KiB，数据宽度 32 位，按字节偏移寻址。下表偏移均为十六进制。PS 使用 `Xil_In32` 和 `Xil_Out32` 访问。网络报文的大端编码只用于 UDP 收发，寄存器使用下表的数值位域。

## 1. 寄存器表

| 偏移 | 名称 | 访问 | 内容 |
| --- | --- | --- | --- |
| 0000 | ID | R | 0x44454654，对应 DEFT |
| 0004 | VERSION | R | 本版为 0x00010001，支持四连通 |
| 0008 | CONTROL | W | 1 启动，2 结束写帧，4 中止写帧，8 清错。单次只写一条命令 |
| 000C | STATUS | R | bit 0…6 依次为允许启动、忙、输入活动、结果可读、错误、在线、ROI 合法 |
| 0010、0014 | ROI_MIN、ROI_MAX | R/W | 低 16 位为 x，高 16 位为 y |
| 0018 | THRESHOLD | R/W | 0…255 |
| 001C | MODE | R/W | 0 基础，1 多缺陷 |
| 0020 | AMIN | R/W | u32，仅 mode = 1 时使用 |
| 0024 | FRAME_ID | R/W | START 时锁存，随结果回读 |
| 0100 | PIXEL_DATA | W | 32 位整字，低字节先写入，四个连续像素 |
| 0104 | PIXEL_COUNT | R | 已写入 RAM 的像素数，满帧为 76,800 |
| 0108 | INPUT_STATUS | R | bit 0…3 依次为可写入、可接收下一字、可结束、可中止 |
| 0200 | RESULT_STATUS | R | bit 0 为结果可读 |
| 0204 | RESULT_AREA | R | 原始缺陷面积 A |
| 0208、020C | RESULT_MIN、RESULT_MAX | R | 整体框两角，坐标布局同 ROI |
| 0210 | RESULT_K_N | R | 高低各 16 位均为保留域数。0xFFFFFFFF 表示容量不足 |
| 0214 | RESULT_ID | R | 本次结果对应的帧号 |
| 0218 | RESULT_ACK | W | 写 1 释放本帧结果 |
| 021C | CCL_INDEX | R/W | 记录索引，从 0 开始 |
| 0220 | CCL_AREA | R | 当前记录面积 |
| 0224、0228 | CCL_MIN、CCL_MAX | R | 当前记录的两个角，布局同 ROI |

## 2. 软件访问顺序

1. 检查 ID 与 VERSION，等待 STATUS[0]。写入参数和帧号，确认 ROI 合法，再向 CONTROL 写 1。UDP 的 polarity 在 PS 校验，reserved 被忽略，均无对应 PL 寄存器。
2. 等待 INPUT_STATUS[0]，连续写入 19,200 个数据字。像素 0x11、0x22、0x33、0x44 组成数值 `0x44332211`。拆分期间硬件通过 AXI 反压暂停下一次写入。
3. 等待 INPUT_STATUS[2]，向 CONTROL 写 2。待 RESULT_STATUS[0] 置位后，检查像素数、结果帧号、K 和 N。依次写 CCL_INDEX 并读取三项记录。索引改变后硬件阻塞一拍读响应，以匹配 RAM 延迟。
4. 读取完成向 RESULT_ACK 写 1。尚未提交的写帧可在 INPUT_STATUS[3] 有效时中止。非法寄存器写入可能触发 SLVERR 并锁存错误位。清错命令不会清除软件锁存的 PL 故障。

对应实现见 [frame_reg_bank.sv](../hardware/rtl/axi/frame_reg_bank.sv) 与 [pl_driver.c](../software/src/pl_driver.c)。
