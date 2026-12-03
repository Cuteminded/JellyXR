/* SPDX-License-Identifier: LGPL-2.1-or-later */
#include <string.h>

#include "av1_parse.h"

enum {
    JELLYXR_AV1C_HEADER_SIZE = 4,
    JELLYXR_AV1C_MARKER_AND_VERSION = 0x81,
};

static int jellyxr_av1_obu_size(const uint8_t *data, int size, int *type)
{
    int start, temporal_id, spatial_id;
    int64_t payload;
    return parse_obu_header(data, size, &payload, &start, type, &temporal_id, &spatial_id);
}

static int jellyxr_av1_delimiter_size(const uint8_t *data, int size)
{
    int type;
    const int length = jellyxr_av1_obu_size(data, size, &type);
    return length > 0 && type == AV1_OBU_TEMPORAL_DELIMITER ? length : 0;
}

static int jellyxr_av1_has_sequence_header(const uint8_t *data, int size)
{
    while (size > 0) {
        int type;
        const int length = jellyxr_av1_obu_size(data, size, &type);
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

static int jellyxr_av1_prepend_config(const AVCodecContext *avctx, AVPacket *packet)
{
    const uint8_t *config = avctx->extradata;
    int config_size = avctx->extradata_size;

    if (!config || config_size <= JELLYXR_AV1C_HEADER_SIZE || !packet->size ||
        !(packet->flags & AV_PKT_FLAG_KEY))
        return 0;
    if (jellyxr_av1_has_sequence_header(packet->data, packet->size))
        return 0;

    if (config[0] == JELLYXR_AV1C_MARKER_AND_VERSION) {
        config += JELLYXR_AV1C_HEADER_SIZE;
        config_size -= JELLYXR_AV1C_HEADER_SIZE;
    }
    const int config_delimiter = jellyxr_av1_delimiter_size(config, config_size);
    config += config_delimiter;
    config_size -= config_delimiter;
    if (!jellyxr_av1_has_sequence_header(config, config_size))
        return 0;

    const int insert_at = jellyxr_av1_delimiter_size(packet->data, packet->size);
    const int bytes_to_move = packet->size - insert_at;
    int result = av_packet_make_writable(packet);
    if (result < 0)
        return result;
    result = av_grow_packet(packet, config_size);
    if (result < 0)
        return result;

    uint8_t *destination = packet->data + insert_at;
    memmove(destination + config_size, destination, bytes_to_move);
    memcpy(destination, config, config_size);
    return 0;
}
