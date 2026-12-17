#ifndef CONTEST_PROTOCOL_H
#define CONTEST_PROTOCOL_H

#include <stdint.h>
#include <stddef.h>
#include "pl_driver.h"

/* 规则未指定编码，以下暂定值须与上位机保持一致。 */
#define PROTO_MAGIC 0x4858U
#define PROTO_VERSION 1U
#define PROTO_HEADER 16U
#define PROTO_START_LEN 16U
#define PROTO_DATA_LEN 320U
#define PROTO_ROWS 240U
#define PROTO_RESULT_LEN 24U
#define PROTO_RECORD_LEN 12U
#define PROTO_MAX_RESULT (PROTO_HEADER + PROTO_RESULT_LEN + PROTO_RECORD_LEN * PL_MAX_COMPONENTS)
#define PROTO_MAX_PACKET (PROTO_HEADER + PROTO_DATA_LEN)
#define PROTO_REPLY_PORT 5001U
#define PROTO_REPLY_COUNT 0U /* 回复包的计数字段暂定为 0。 */

enum { PK_START = 1, PK_DATA = 2, PK_END = 3, PK_STATUS = 4, PK_RESULT = 5 };

enum {
    ST_READY = 0,
    ST_BUSY = 1,
    ST_BAD = 2,
    ST_INCOMPLETE = 3,
    ST_TIMEOUT = 4,
    ST_UNSUPPORTED = 5
};

typedef struct {
    uint16_t magic, index, count, payload_len, flags;
    uint8_t version, type;
    uint32_t frame_id;
} proto_header_t;

int proto_header_read(proto_header_t *h, const uint8_t *p, size_t n);
void proto_header_write(uint8_t *p, uint8_t type, uint32_t id, uint16_t index, uint16_t count,
                        uint16_t len);

/* START 载荷按网络字节序依次为 4 个 u16 坐标（xmin、ymin、xmax、ymax），
 * 4 个 u8 字段（阈值、模式、极性、保留位）和 1 个 u32 字段 Amin。 */
int proto_start_read(pl_config_t *cfg, uint32_t id, const uint8_t *p);
size_t proto_status(uint8_t *p, uint32_t id, uint16_t code, uint16_t detail);
void proto_sort_records(pl_result_t *r);
size_t proto_result(uint8_t *p, uint32_t id, uint32_t crc, const pl_result_t *r,
                    uint32_t elapsed_us);
uint32_t proto_crc32(const uint8_t *p, size_t n);

#endif
