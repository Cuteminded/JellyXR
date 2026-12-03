/* SPDX-License-Identifier: LGPL-2.1-or-later */
#include <string.h>

#include "av1_parse.h"

static int jellyxr_obu_size(const uint8_t *data, int size, int *type)
{
    int start, temporal_id, spatial_id;
    int64_t payload;
    return parse_obu_header(data, size, &payload, &start, type, &temporal_id, &spatial_id);
}

static int jellyxr_av1_has_sequence_header(const uint8_t *data, int size)
{
    while (size > 0) {
        int type;
        const int length = jellyxr_obu_size(data, size, &type);
        if (length <= 0)
            break;
        if (type == AV1_OBU_SEQUENCE_HEADER)
            return 1;
        if (type == AV1_OBU_FRAME || type == AV1_OBU_FRAME_HEADER)
            break;
        data += length;
        size -= length;
    }
    return 0;
}

static int jellyxr_av1_prepend_config(AVCodecContext *avctx, AVPacket *pkt)
{
    const uint8_t *config = avctx->extradata;
    int size = avctx->extradata_size;
    int type, offset, ret;

    if (!config || size <= 4 || !(pkt->flags & AV_PKT_FLAG_KEY) || !pkt->size ||
        jellyxr_av1_has_sequence_header(pkt->data, pkt->size))
        return 0;

    if (config[0] == 0x81) {
        config += 4;
        size -= 4;
    }
    offset = jellyxr_obu_size(config, size, &type);
    if (offset > 0 && type == AV1_OBU_TEMPORAL_DELIMITER) {
        config += offset;
        size -= offset;
    }
    if (!jellyxr_av1_has_sequence_header(config, size))
        return 0;

    offset = jellyxr_obu_size(pkt->data, pkt->size, &type);
    if (offset <= 0 || type != AV1_OBU_TEMPORAL_DELIMITER)
        offset = 0;

    ret = av_packet_make_writable(pkt);
    if (ret < 0)
        return ret;
    ret = av_grow_packet(pkt, size);
    if (ret < 0)
        return ret;
    memmove(pkt->data + offset + size, pkt->data + offset, pkt->size - size - offset);
    memcpy(pkt->data + offset, config, size);
    return 0;
}
