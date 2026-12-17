#ifndef CONTEST_FRAME_RECEIVER_H
#define CONTEST_FRAME_RECEIVER_H

#include "protocol.h"

enum { FR_IDLE, FR_RECEIVING, FR_READY, FR_PROCESSING };

enum { FR_NO_REPLY = -1 };

typedef struct {
    uint8_t image[PL_PIXELS];
    uint8_t bitmap[(PROTO_ROWS + 7U) / 8U];
    uint16_t rows, duplicates;
    uint32_t peer; /* 保持 lwIP 的 IPv4 地址格式。 */
    pl_config_t cfg;
    uint64_t start_us, last_data_us, end_us;
    int state, have_data;
} frame_receiver_t;

void fr_reset(frame_receiver_t *f);

/* 返回状态码或 FR_NO_REPLY，回复时沿用包头帧号。
 * 收到 END 且帧完整后，由主循环启动 PL 处理。 */
int fr_ingest(frame_receiver_t *f, uint32_t peer, const proto_header_t *h, const uint8_t *packet,
              size_t len, uint64_t now_us, int pl_fault);
int fr_expired(const frame_receiver_t *f, uint64_t now_us);

#endif
