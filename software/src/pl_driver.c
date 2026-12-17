#include "pl_driver.h"
#include "xil_io.h"
#include "xil_printf.h"
#include "xiltimer.h"

enum {
    REG_ID = 0x0000,
    REG_VERSION = 0x0004,
    REG_CONTROL = 0x0008,
    REG_STATUS = 0x000C,
    REG_ROI_MIN = 0x0010,
    REG_ROI_MAX = 0x0014,
    REG_THRESHOLD = 0x0018,
    REG_MODE = 0x001C,
    REG_AMIN = 0x0020,
    REG_FRAME_ID = 0x0024,
    REG_PIXEL_DATA = 0x0100,
    REG_PIXEL_COUNT = 0x0104,
    REG_INPUT_STATUS = 0x0108,
    REG_RESULT_STATUS = 0x0200,
    REG_RESULT_AREA = 0x0204,
    REG_RESULT_MIN = 0x0208,
    REG_RESULT_MAX = 0x020C,
    REG_RESULT_K_N = 0x0210,
    REG_RESULT_ID = 0x0214,
    REG_RESULT_ACK = 0x0218,
    REG_CCL_INDEX = 0x021C,
    REG_CCL_AREA = 0x0220,
    REG_CCL_MIN = 0x0224,
    REG_CCL_MAX = 0x0228
};

enum { CMD_START = 1, CMD_FINISH = 2, CMD_ABORT = 4, CMD_CLEAR_ERROR = 8 };

enum { ST_READY = 1U, ST_BUSY = 2U, ST_ERROR = 16U, ST_ONLINE = 32U };

enum { IN_ACCEPT = 1U, IN_WORD_READY = 2U, IN_FINISH = 4U, IN_ABORT = 8U };

static inline uint32_t reg_read(uint32_t offset)
{
    return Xil_In32((UINTPTR)PL_BASE_ADDR + offset);
}

static inline void reg_write(uint32_t offset, uint32_t value)
{
    Xil_Out32((UINTPTR)PL_BASE_ADDR + offset, value);
}

static XTime now(void)
{
    XTime t;
    XTime_GetTime(&t);
    return t;
}

static int expired(XTime start, XTime budget)
{
    return (now() - start) >= budget;
}

/* 各阶段共用超时期限，仅首次等待 READY 时允许硬件尚未退出复位。 */
static int wait_mask(uint32_t reg, uint32_t mask, XTime start, XTime budget, int timeout_error,
                     int require_online)
{
    for (;;) {
        uint32_t status = reg_read(REG_STATUS);
        if ((status & ST_ERROR) || (require_online && !(status & ST_ONLINE))) {
            return PL_ERR_HW;
        }
        if (expired(start, budget)) {
            return timeout_error;
        }
        if ((reg_read(reg) & mask) == mask) {
            return PL_OK;
        }
    }
}

static int has_ccl;

int pl_has_ccl(void)
{
    return has_ccl;
}

int pl_init(void)
{
    uint32_t id = reg_read(REG_ID);
    uint32_t version = reg_read(REG_VERSION);
    xil_printf("ID=0x%08x VERSION=0x%08x\r\n", (unsigned)id, (unsigned)version);
    if (id != 0x44454654U) {
        return PL_ERR_ID;
    }
    has_ccl = version == 0x00010001U;
    if (!has_ccl && version != 0x00010000U) {
        return PL_ERR_VERSION;
    }
    return PL_OK;
}

void pl_dump_status(void)
{
    xil_printf("STATUS=0x%08x INPUT_STATUS=0x%08x\r\n", (unsigned)reg_read(REG_STATUS),
               (unsigned)reg_read(REG_INPUT_STATUS));
    xil_printf("PIXEL_COUNT=%u RESULT_STATUS=0x%08x\r\n", (unsigned)reg_read(REG_PIXEL_COUNT),
               (unsigned)reg_read(REG_RESULT_STATUS));
}

int pl_process_frame(const uint8_t *image, size_t length, const pl_config_t *cfg,
                     pl_result_t *result, uint32_t timeout_ms)
{
    int rc;
    int started = 0, committed = 0;
    XTime start, budget, transfer_start;
    uint32_t lo, hi;
    if (!image || !cfg || !result || length != PL_PIXELS || !timeout_ms || cfg->xmin > cfg->xmax ||
        cfg->ymin > cfg->ymax || cfg->xmax >= PL_WIDTH || cfg->ymax >= PL_HEIGHT) {
        return PL_ERR_ARGUMENT;
    }

    if (cfg->mode > 1 || (cfg->mode && !has_ccl)) {
        return PL_ERR_ARGUMENT;
    }

    start = now();
    budget = ((XTime)XSLEEPTIMER_FREQ * timeout_ms) / 1000U;
    /* 等待硬件就绪，避免覆盖当前帧或未读结果。 */
    rc = wait_mask(REG_STATUS, ST_READY, start, budget, PL_ERR_READY, 0);
    if (rc != PL_OK) {
        return rc;
    }

    reg_write(REG_ROI_MIN, ((uint32_t)cfg->ymin << 16) | cfg->xmin);
    reg_write(REG_ROI_MAX, ((uint32_t)cfg->ymax << 16) | cfg->xmax);
    reg_write(REG_THRESHOLD, cfg->threshold);
    reg_write(REG_MODE, cfg->mode);
    if (cfg->mode) {
        reg_write(REG_AMIN, cfg->amin);
    }
    reg_write(REG_FRAME_ID, cfg->frame_id);
    rc = wait_mask(REG_STATUS, ST_READY, start, budget, PL_ERR_READY, 1);
    if (rc != PL_OK) {
        return rc;
    }

    transfer_start = now();
    reg_write(REG_CONTROL, CMD_START);
    started = 1;
    rc = wait_mask(REG_INPUT_STATUS, IN_ACCEPT, start, budget, PL_ERR_INPUT, 1);
    if (rc != PL_OK) {
        goto fail;
    }

    /* 每次写入 4 个像素，硬件负责反压，每 1024 字节检查一次状态。 */
    for (size_t i = 0; i < length; i += 4U) {
        uint32_t word = (uint32_t)image[i] | ((uint32_t)image[i + 1] << 8) |
                        ((uint32_t)image[i + 2] << 16) | ((uint32_t)image[i + 3] << 24);
        if ((i & 1023U) == 0U) {
            rc = wait_mask(REG_INPUT_STATUS, IN_ACCEPT, start, budget, PL_ERR_INPUT, 1);
            if (rc != PL_OK) {
                goto fail;
            }
        }
        reg_write(REG_PIXEL_DATA, word);
    }
    rc = wait_mask(REG_INPUT_STATUS, IN_FINISH, start, budget, PL_ERR_FINISH, 1);
    if (rc != PL_OK) {
        goto fail;
    }
    reg_write(REG_CONTROL, CMD_FINISH);
    committed = 1;

    rc = wait_mask(REG_RESULT_STATUS, 1U, start, budget, PL_ERR_RESULT, 1);
    if (rc != PL_OK) {
        goto fail;
    }
    if (reg_read(REG_PIXEL_COUNT) != PL_PIXELS) {
        rc = PL_ERR_COUNT;
        goto fail;
    }

    result->frame_id = reg_read(REG_RESULT_ID);
    result->area = reg_read(REG_RESULT_AREA);
    lo = reg_read(REG_RESULT_MIN);
    hi = reg_read(REG_RESULT_MAX);
    result->xmin = (uint16_t)lo;
    result->ymin = (uint16_t)(lo >> 16);
    result->xmax = (uint16_t)hi;
    result->ymax = (uint16_t)(hi >> 16);
    uint32_t kn = reg_read(REG_RESULT_K_N);
    uint16_t n = (uint16_t)kn;
    if (kn == UINT32_MAX && cfg->mode) {
        reg_write(REG_RESULT_ACK, 1U);
        return PL_ERR_CAPACITY;
    }
    if ((kn >> 16) != n || n > PL_MAX_COMPONENTS || (!cfg->mode && n)) {
        return PL_ERR_COUNT;
    }
    result->count = n;
    for (unsigned i = 0; i < n; i++) {
        pl_component_t *c = &result->components[i];
        reg_write(REG_CCL_INDEX, i);
        c->area = reg_read(REG_CCL_AREA);
        lo = reg_read(REG_CCL_MIN);
        hi = reg_read(REG_CCL_MAX);
        c->xmin = (uint16_t)lo;
        c->ymin = (uint16_t)(lo >> 16);
        c->xmax = (uint16_t)hi;
        c->ymax = (uint16_t)(hi >> 16);
    }
    result->elapsed_us =
        (uint32_t)(((now() - transfer_start) * 1000000ULL) / (XTime)XSLEEPTIMER_FREQ);
    if (result->frame_id != cfg->frame_id) {
        rc = PL_ERR_FRAME_ID;
        goto fail;
    }
    reg_write(REG_RESULT_ACK, 1U);
    return PL_OK;

fail:
    /* 仅在 FINISH 前且硬件允许时中止，保留错误标志和结果供排查。 */
    if (started && !committed && (reg_read(REG_STATUS) & ST_ONLINE) &&
        (reg_read(REG_INPUT_STATUS) & IN_ABORT)) {
        reg_write(REG_CONTROL, CMD_ABORT);
    }
    return rc;
}
