#include "gem_diagnostics.h"

#include "xemacps.h"
#include "xil_exception.h"
#include "xil_misc_psreset_api.h"
#include "xil_printf.h"
#include "xparameters.h"
#include "xscugic_hw.h"

#define GEM0_BASE XPAR_XEMACPS_0_BASEADDR

/* SLCR 位域参照 UG585，PS_CLK 取自 XSA 中的 HWH。 */
#define PS_CLK_HZ 33333333U
#define GEM_CLK_ACTIVE 1U
#define GEM_CLK_SOURCE_SHIFT 4U
#define GEM_CLK_SOURCE_MASK 7U
#define GEM_CLK_DIV0_SHIFT 8U
#define GEM_CLK_DIV1_SHIFT 20U
#define GEM_CLK_DIV_MASK 0x3fU
#define PLL_FDIV_SHIFT 12U
#define PLL_FDIV_MASK 0x7fU
#define PLL_BYPASS_FORCE (1U << 4)
#define PLL_BYPASS_QUAL (1U << 3)
#define SLCR_BOOT_MODE_ADDR (XPAR_SLCR_BASEADDR + 0x25cU)
#define BOOT_MODE_PLL_BYPASS (1U << 4)

static volatile u32 irq_count;
static volatile u32 isr_seen;

static inline u32 observe_irq_read(UINTPTR base, u32 offset)
{
    u32 value = XEmacPs_ReadReg(base, offset);
    if (base == GEM0_BASE && offset == XEMACPS_ISR_OFFSET) {
        isr_seen |= value;
    }
    return value;
}

/* 复用 BSP 中断处理函数，记录原有的 ISR 读值。
 * 不额外读寄存器，也不改变中断确认和回调顺序。 */
static void gem_driver_irq(void *instance);
#undef XEmacPs_ReadReg
#define XEmacPs_ReadReg(base, offset) observe_irq_read((base), (offset))
#define XEmacPs_IntrHandler gem_driver_irq
#include "../../defect_platform/ps7_cortexa9_0/standalone_ps7_cortexa9_0/bsp/libsrc/emacps/src/xemacps_intr.c"
#undef XEmacPs_IntrHandler
#undef XEmacPs_ReadReg
#define XEmacPs_ReadReg(base, offset) XEmacPs_In32((base) + (u32)(offset))

void XEmacPs_IntrHandler(void *instance)
{
    irq_count++;
    gem_driver_irq(instance);
}

void gem_diag_print_clock(const char *stage)
{
    static const char *const source_names[] = {"IO_PLL", "IO_PLL", "ARM_PLL", "DDR_PLL",
                                               "EMIO",   "EMIO",   "EMIO",    "EMIO"};
    static const UINTPTR pll_registers[] = {XSLCR_IO_PLL_CTRL_ADDR, XSLCR_IO_PLL_CTRL_ADDR,
                                            XSLCR_ARM_PLL_CTRL_ADDR, XSLCR_DDR_PLL_CTRL_ADDR};
    u32 clock = Xil_In32(XSLCR_GEM0_CLK_CTRL_ADDR);
    u32 rx_clock = Xil_In32(XSLCR_GEM0_RCLK_CTRL_ADDR);
    u32 source = (clock >> GEM_CLK_SOURCE_SHIFT) & GEM_CLK_SOURCE_MASK;
    u32 div0 = (clock >> GEM_CLK_DIV0_SHIFT) & GEM_CLK_DIV_MASK;
    u32 div1 = (clock >> GEM_CLK_DIV1_SHIFT) & GEM_CLK_DIV_MASK;
    u32 enabled = clock & GEM_CLK_ACTIVE;

    xil_printf("GEM0 CLK %s: CTRL=%08x RX_CTRL=%08x SRC=%u(%s) DIV0=%u DIV1=%u EN=%u\r\n", stage,
               clock, rx_clock, source, source_names[source], div0, div1, enabled);
    if (source < sizeof(pll_registers) / sizeof(pll_registers[0]) && enabled && div0 && div1) {
        u32 pll = Xil_In32(pll_registers[source]);
        u32 boot_mode = Xil_In32(SLCR_BOOT_MODE_ADDR);
        u32 fbdiv = (pll >> PLL_FDIV_SHIFT) & PLL_FDIV_MASK;
        u32 bypass = (pll & PLL_BYPASS_FORCE) != 0 ||
                     ((pll & PLL_BYPASS_QUAL) && (boot_mode & BOOT_MODE_PLL_BYPASS));
        u32 multiplier = bypass ? 1U : fbdiv;
        u32 divider = 1000U * div0 * div1;
        u32 tx_khz = (PS_CLK_HZ * multiplier + divider / 2U) / divider;

        xil_printf("GEM0 CLK PLL_CTRL=%08x FBDIV=%u BYPASS=%u TX_REF_EST_KHZ=%u\r\n", pll, fbdiv,
                   bypass, tx_khz);
    }
}

void gem_diag_report(const struct netif *netif, u32 input_frames, u32 ttc_ticks)
{
    static const u32 rx_frame_counters[] = {XEMACPS_RX64CNT_OFFSET,  XEMACPS_RX65CNT_OFFSET,
                                            XEMACPS_RX128CNT_OFFSET, XEMACPS_RX256CNT_OFFSET,
                                            XEMACPS_RX512CNT_OFFSET, XEMACPS_RX1024CNT_OFFSET,
                                            XEMACPS_RX1519CNT_OFFSET};
    static u32 previous_ticks;
    const u32 irq_id = XPS_GEM0_INT_ID;
    const u32 irq_bit = 1U << (irq_id % 32U);
    const UINTPTR gic = XPAR_XSCUGIC_0_BASEADDR;
    u32 rx_frames = 0;

    /* 统计寄存器读后清零。按帧长分组求和，留给接收恢复逻辑独占 XEMACPS_RXCNT。 */
    for (unsigned int i = 0; i < sizeof(rx_frame_counters) / sizeof(rx_frame_counters[0]); ++i) {
        rx_frames += XEmacPs_ReadReg(GEM0_BASE, rx_frame_counters[i]);
    }

    u32 tx_frames = XEmacPs_ReadReg(GEM0_BASE, XEMACPS_TXCNT_OFFSET);
    u32 fcs = XEmacPs_ReadReg(GEM0_BASE, XEMACPS_RXFCSCNT_OFFSET);
    u32 symbol = XEmacPs_ReadReg(GEM0_BASE, XEMACPS_RXSYMBCNT_OFFSET);
    u32 alignment = XEmacPs_ReadReg(GEM0_BASE, XEMACPS_RXALIGNCNT_OFFSET);
    u32 resource = XEmacPs_ReadReg(GEM0_BASE, XEMACPS_RXRESERRCNT_OFFSET);
    u32 control = XEmacPs_ReadReg(GEM0_BASE, XEMACPS_NWCTRL_OFFSET);
    u32 config = XEmacPs_ReadReg(GEM0_BASE, XEMACPS_NWCFG_OFFSET);
    u32 dma = XEmacPs_ReadReg(GEM0_BASE, XEMACPS_DMACR_OFFSET);
    u32 rx_status = XEmacPs_ReadReg(GEM0_BASE, XEMACPS_RXSR_OFFSET);
    u32 tx_status = XEmacPs_ReadReg(GEM0_BASE, XEMACPS_TXSR_OFFSET);
    u32 rx_queue = XEmacPs_ReadReg(GEM0_BASE, XEMACPS_RXQBASE_OFFSET);
    u32 tx_queue = XEmacPs_ReadReg(GEM0_BASE, XEMACPS_TXQBASE_OFFSET);
    u32 imr = XEmacPs_ReadReg(GEM0_BASE, XEMACPS_IMR_OFFSET);
    u32 gic_enabled =
        XScuGic_ReadReg(gic, XSCUGIC_EN_DIS_OFFSET_CALC(XSCUGIC_ENABLE_SET_OFFSET, irq_id)) &
        irq_bit;
    u32 gic_pending =
        XScuGic_ReadReg(gic, XSCUGIC_EN_DIS_OFFSET_CALC(XSCUGIC_PENDING_SET_OFFSET, irq_id)) &
        irq_bit;
    u32 speed = 10;
    if (config & XEMACPS_NWCFG_1000_MASK) {
        speed = 1000;
    } else if (config & XEMACPS_NWCFG_100_MASK) {
        speed = 100;
    }

    xil_printf("GEM0 interval: RX_OK=%u TX_OK=%u FCS=%u SYMBOL=%u ALIGN=%u RX_RESOURCE=%u\r\n",
               rx_frames, tx_frames, fcs, symbol, alignment, resource);
    xil_printf("GEM0 MAC: NWCTRL=%08x NWCFG=%08x SPEED=%u FULL=%u DMACR=%08x\r\n", control, config,
               speed, !!(config & XEMACPS_NWCFG_FDEN_MASK), dma);
    xil_printf("GEM0 DMA: RXSR=%08x TXSR=%08x RXQBASE=%08x TXQBASE=%08x\r\n", rx_status, tx_status,
               rx_queue, tx_queue);
    xil_printf(
        "GEM0 IRQ: ISR_SEEN=%08x IMR=%08x IRQ_TOTAL=%u GIC_EN=%u GIC_PENDING=%u CPU_IRQ_EN=%u\r\n",
        isr_seen, imr, irq_count, !!gic_enabled, !!gic_pending, !(mfcpsr() & XIL_EXCEPTION_IRQ));
    xil_printf("GEM0 netif: UP=%u LINK_UP=%u INPUT_TOTAL=%u TTC_TOTAL=%u TTC_DELTA=%u\r\n",
               !!netif_is_up(netif), !!netif_is_link_up(netif), input_frames, ttc_ticks,
               ttc_ticks - previous_ticks);
    previous_ticks = ttc_ticks;
    gem_diag_print_clock("runtime");
}
