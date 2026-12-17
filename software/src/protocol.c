#include "protocol.h"
#include <stdlib.h>

static uint16_t rd16(const uint8_t *p)
{
    return (uint16_t)(((uint16_t)p[0] << 8) | p[1]);
}

static uint32_t rd32(const uint8_t *p)
{
    return ((uint32_t)rd16(p) << 16) | rd16(p + 2);
}

static void wr16(uint8_t *p, uint16_t v)
{
    p[0] = (uint8_t)(v >> 8);
    p[1] = (uint8_t)v;
}

static void wr32(uint8_t *p, uint32_t v)
{
    wr16(p, (uint16_t)(v >> 16));
    wr16(p + 2, (uint16_t)v);
}

int proto_header_read(proto_header_t *h, const uint8_t *p, size_t n)
{
    if (n < PROTO_HEADER) {
        return -1;
    }
    h->magic = rd16(p);
    h->version = p[2];
    h->type = p[3];
    h->frame_id = rd32(p + 4);
    h->index = rd16(p + 8);
    h->count = rd16(p + 10);
    h->payload_len = rd16(p + 12);
    h->flags = rd16(p + 14);
    return 0;
}

void proto_header_write(uint8_t *p, uint8_t type, uint32_t id, uint16_t index, uint16_t count,
                        uint16_t len)
{
    wr16(p, PROTO_MAGIC);
    p[2] = PROTO_VERSION;
    p[3] = type;
    wr32(p + 4, id);
    wr16(p + 8, index);
    wr16(p + 10, count);
    wr16(p + 12, len);
    wr16(p + 14, 0);
}

int proto_start_read(pl_config_t *cfg, uint32_t id, const uint8_t *p)
{
    cfg->xmin = rd16(p);
    cfg->ymin = rd16(p + 2);
    cfg->xmax = rd16(p + 4);
    cfg->ymax = rd16(p + 6);
    cfg->threshold = p[8];
    cfg->mode = p[9];
    /* p[11] 为保留字节。基础模式只保存 Amin，不参与检测。 */
    cfg->amin = rd32(p + 12);
    cfg->frame_id = id;

    /* polarity 仅支持 0，无需传入 PL。 */
    if (cfg->mode > 1 || p[10] != 0) {
        return ST_UNSUPPORTED;
    }
    if (cfg->xmin > cfg->xmax || cfg->ymin > cfg->ymax || cfg->xmax >= PL_WIDTH ||
        cfg->ymax >= PL_HEIGHT) {
        return ST_BAD;
    }
    return ST_READY;
}

size_t proto_status(uint8_t *p, uint32_t id, uint16_t code, uint16_t detail)
{
    proto_header_write(p, PK_STATUS, id, 0, PROTO_REPLY_COUNT, 4);
    wr16(p + 16, code);
    wr16(p + 18, detail);
    return 20;
}

static int compare_records(const void *left, const void *right)
{
    const pl_component_t *a = left, *b = right;
    if (a->area != b->area) {
        return a->area > b->area ? -1 : 1;
    }
    if (a->ymin != b->ymin) {
        return (int)a->ymin - b->ymin;
    }
    return (int)a->xmin - b->xmin;
}

void proto_sort_records(pl_result_t *r)
{
    if (r->count > 1 && r->count <= PL_MAX_COMPONENTS) {
        qsort(r->components, r->count, sizeof(r->components[0]), compare_records);
    }
}

size_t proto_result(uint8_t *p, uint32_t id, uint32_t crc, const pl_result_t *r,
                    uint32_t elapsed_us)
{
    if (r->count > PL_MAX_COMPONENTS) {
        return 0;
    }
    uint16_t len = (uint16_t)(PROTO_RESULT_LEN + PROTO_RECORD_LEN * r->count);
    proto_header_write(p, PK_RESULT, id, 0, PROTO_REPLY_COUNT, len);
    wr32(p + 16, crc);
    wr32(p + 20, r->area);
    wr16(p + 24, r->xmin);
    wr16(p + 26, r->ymin);
    wr16(p + 28, r->xmax);
    wr16(p + 30, r->ymax);
    wr16(p + 32, r->count);
    wr16(p + 34, r->count);
    wr32(p + 36, elapsed_us);
    uint8_t *out = p + PROTO_HEADER + PROTO_RESULT_LEN;
    for (unsigned i = 0; i < r->count; i++, out += PROTO_RECORD_LEN) {
        const pl_component_t *c = &r->components[i];
        wr32(out, c->area);
        wr16(out + 4, c->xmin);
        wr16(out + 6, c->ymin);
        wr16(out + 8, c->xmax);
        wr16(out + 10, c->ymax);
    }
    return PROTO_HEADER + len;
}

uint32_t proto_crc32(const uint8_t *p, size_t n)
{
    /* 仅主循环调用，首次使用时生成 CRC 查找表。 */
    static uint32_t table[256];
    static int initialized;
    if (!initialized) {
        for (unsigned i = 0; i < 256; i++) {
            uint32_t c = i;
            for (unsigned b = 0; b < 8; b++) {
                c = (c >> 1) ^ ((c & 1U) ? 0xEDB88320U : 0U);
            }
            table[i] = c;
        }
        initialized = 1;
    }

    uint32_t c = 0xFFFFFFFFU;
    while (n--) {
        c = table[(c ^ *p++) & 0xFFU] ^ (c >> 8);
    }
    return c ^ 0xFFFFFFFFU;
}
