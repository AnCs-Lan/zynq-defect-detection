#ifndef PL_DRIVER_H
#define PL_DRIVER_H

#include <stdint.h>
#include <stddef.h>

#define PL_BASE_ADDR 0x43C00000U
#define PL_MAX_COMPONENTS 4096U /* 与 ccl_top.CAPACITY 一致 */
#define PL_WIDTH 320U
#define PL_HEIGHT 240U
#define PL_PIXELS (PL_WIDTH * PL_HEIGHT)

typedef struct {
    uint16_t xmin, ymin, xmax, ymax;
    uint8_t threshold, mode;
    uint32_t amin;
    uint32_t frame_id;
} pl_config_t;

typedef struct {
    uint32_t area;
    uint16_t xmin, ymin, xmax, ymax;
} pl_component_t;

typedef struct {
    uint32_t frame_id, area;
    uint16_t xmin, ymin, xmax, ymax;
    uint16_t count;
    pl_component_t components[PL_MAX_COMPONENTS];
    uint32_t elapsed_us;
} pl_result_t;

enum {
    PL_OK = 0,
    PL_ERR_ARGUMENT = -1,
    PL_ERR_ID = -2,
    PL_ERR_VERSION = -3,
    PL_ERR_READY = -4,
    PL_ERR_INPUT = -5,
    PL_ERR_FINISH = -6,
    PL_ERR_RESULT = -7,
    PL_ERR_HW = -8,
    PL_ERR_FRAME_ID = -9,
    PL_ERR_COUNT = -10,
    PL_ERR_CAPACITY = -11
};

int pl_init(void);
int pl_has_ccl(void);

/* 单调用方阻塞接口，按行输入 76800 字节，timeout_ms 覆盖全过程。
 * 出错后先检查状态，必要时复位并重新初始化再重试。 */
int pl_process_frame(const uint8_t *image, size_t length, const pl_config_t *cfg,
                     pl_result_t *result, uint32_t timeout_ms);
void pl_dump_status(void);

#endif
