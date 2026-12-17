#include "frame_receiver.h"
#include <string.h>

void fr_reset(frame_receiver_t *f)
{
    f->state = FR_IDLE;
}

int fr_expired(const frame_receiver_t *f, uint64_t now)
{
    if (f->state != FR_RECEIVING) {
        return 0;
    }
    if (now - f->start_us >= 1000000ULL) {
        return 1;
    }
    /* 仅在缺行时检查包间超时，收齐后仍按整帧 1 秒期限等待 END。 */
    return f->have_data && f->rows < PROTO_ROWS && now - f->last_data_us > 100000ULL;
}

int fr_ingest(frame_receiver_t *f, uint32_t peer, const proto_header_t *h, const uint8_t *packet,
              size_t len, uint64_t now, int pl_fault)
{
    if (h->magic != PROTO_MAGIC || h->flags != 0 || len != PROTO_HEADER + (size_t)h->payload_len) {
        return ST_BAD;
    }
    if (h->version != PROTO_VERSION) {
        return ST_UNSUPPORTED;
    }
    if (h->type != PK_START && h->type != PK_DATA && h->type != PK_END) {
        return ST_UNSUPPORTED;
    }

    const uint8_t *p = packet + PROTO_HEADER;
    if (h->type == PK_START) {
        if (h->payload_len != PROTO_START_LEN || h->count != PROTO_ROWS) {
            return ST_BAD;
        }
        pl_config_t cfg = {0};
        int code = proto_start_read(&cfg, h->frame_id, p);
        if (code != ST_READY) {
            return code;
        }
        if (f->state != FR_IDLE || pl_fault) {
            return ST_BUSY;
        }

        f->cfg = cfg;
        f->peer = peer;
        f->rows = 0;
        f->duplicates = 0;
        f->have_data = 0;
        memset(f->bitmap, 0, sizeof(f->bitmap));
        f->start_us = now;
        f->last_data_us = now;
        f->state = FR_RECEIVING;
        return ST_READY;
    }

    /* 忽略旧帧和其他发送端的数据包。 */
    if (f->state != FR_RECEIVING || h->frame_id != f->cfg.frame_id || peer != f->peer) {
        return FR_NO_REPLY;
    }
    if (fr_expired(f, now)) {
        fr_reset(f);
        return ST_TIMEOUT;
    }

    if (h->type == PK_DATA) {
        if (f->have_data && now - f->last_data_us > 100000ULL) {
            fr_reset(f);
            return ST_TIMEOUT;
        }
        if (h->payload_len != PROTO_DATA_LEN || h->index >= PROTO_ROWS || h->count != h->index) {
            fr_reset(f);
            return ST_BAD;
        }

        f->last_data_us = now;
        f->have_data = 1;
        unsigned b = h->index >> 3, mask = 1U << (h->index & 7U);
        if (f->bitmap[b] & mask) {
            if (f->duplicates != UINT16_MAX) {
                f->duplicates++;
            }
            return FR_NO_REPLY;
        }

        memcpy(f->image + (size_t)h->index * PROTO_DATA_LEN, p, PROTO_DATA_LEN);
        f->bitmap[b] |= (uint8_t)mask;
        f->rows++;
        return FR_NO_REPLY;
    }

    if (h->payload_len != 0 || h->count != PROTO_ROWS) {
        fr_reset(f);
        return ST_BAD;
    }
    if (f->rows != PROTO_ROWS) {
        fr_reset(f);
        return ST_INCOMPLETE;
    }

    f->end_us = now;
    f->state = FR_READY;
    return FR_NO_REPLY;
}
