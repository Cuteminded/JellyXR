/* Included by FFmpeg's v4l2_buffers.c after its internal declarations. */
#include <stdlib.h>
#include <string.h>
#include <libavutil/common.h>
#include <libavutil/mem.h>
#include "jellyxr_v4l2_dmabuf_data.h"

static void jellyxr_free_capture(void *opaque, uint8_t *data)
{
    JellyXRV4L2DmaBuf *capture = (void *)data;
    AVDRMFrameDescriptor *descriptor = &capture->descriptor;
    (void)opaque;
    for (int i = 0; i < descriptor->nb_objects; i++)
        close(descriptor->objects[i].fd);
    av_free(capture);
}

static int jellyxr_export_plane_fds(V4L2Buffer *buffer, AVDRMFrameDescriptor *descriptor)
{
    for (int plane = 0; plane < buffer->num_planes && plane < AV_DRM_MAX_PLANES; plane++) {
        struct v4l2_exportbuffer request = {
            .type = buffer->buf.type, .index = buffer->buf.index, .plane = plane, .flags = O_CLOEXEC,
        };
        if (ioctl(buf_to_m2mctx(buffer)->fd, VIDIOC_EXPBUF, &request) < 0) {
            av_log(logger(buffer), AV_LOG_WARNING,
                   "JellyXR V4L2 DMA-BUF export failed on plane %d: %s\n", plane, strerror(errno));
            return 0;
        }
        descriptor->objects[plane].fd = request.fd;
        descriptor->objects[plane].size = buffer->plane_info[plane].length;
        descriptor->nb_objects++;
    }
    return 1;
}

static int jellyxr_describe_capture_planes(const AVFrame *frame, V4L2Buffer *buffer,
                                           AVDRMFrameDescriptor *descriptor, int is_p010)
{
    const uint32_t plane_formats[] = {
        is_p010 ? MKTAG('R', '1', '6', ' ') : MKTAG('R', '8', ' ', ' '),
        is_p010 ? MKTAG('G', 'R', '3', '2') : MKTAG('G', 'R', '8', '8'),
    };

    descriptor->nb_layers = FF_ARRAY_ELEMS(plane_formats);
    for (int layer = 0; layer < descriptor->nb_layers; layer++) {
        const int object = descriptor->nb_objects == 2 ? layer : 0;
        const uintptr_t address = (uintptr_t)frame->data[layer];
        const uintptr_t base = (uintptr_t)buffer->plane_info[object].mm_addr;
        if (address < base || address - base >= descriptor->objects[object].size || frame->linesize[layer] <= 0) {
            av_log(logger(buffer), AV_LOG_WARNING, "JellyXR V4L2 DMA-BUF invalid plane layout\n");
            return 0;
        }
        descriptor->layers[layer].format = plane_formats[layer];
        descriptor->layers[layer].nb_planes = 1;
        descriptor->layers[layer].planes[0] = (AVDRMPlaneDescriptor){
            .object_index = object, .offset = address - base, .pitch = frame->linesize[layer],
        };
    }
    return 1;
}

static void jellyxr_export_capture(AVFrame *frame, V4L2Buffer *buffer)
{
    const char *gpu_copy = getenv("JELLYXR_V4L2_GPU_COPY");
    const enum AVCodecID codec = logger(buffer)->codec_id;
    if ((gpu_copy && !strcmp(gpu_copy, "0")) ||
        (codec != AV_CODEC_ID_H264 && codec != AV_CODEC_ID_HEVC && codec != AV_CODEC_ID_AV1) ||
        frame->opaque_ref || buffer->context->jellyxr_capture_export_failed)
        return;

    const struct v4l2_format *format = &buffer->context->format;
    const int multiplanar = V4L2_TYPE_IS_MULTIPLANAR(format->type);
    const uint32_t fourcc = multiplanar ? format->fmt.pix_mp.pixelformat : format->fmt.pix.pixelformat;
    const int is_p010 = fourcc == v4l2_fourcc('P', '0', '1', '0') && frame->format == AV_PIX_FMT_P010LE;
    const int is_nv12 = (fourcc == V4L2_PIX_FMT_NV12 || fourcc == V4L2_PIX_FMT_NV12M) &&
        frame->format == AV_PIX_FMT_NV12;
    const int expected_planes = fourcc == V4L2_PIX_FMT_NV12M ? 2 : 1;
    if ((!is_p010 && !is_nv12) || buffer->num_planes != expected_planes)
        return;

    JellyXRV4L2DmaBuf *capture = av_mallocz(sizeof(*capture));
    if (!capture)
        return;
    capture->signature = JELLYXR_V4L2_DMABUF_SIGNATURE;
    capture->width = multiplanar ? format->fmt.pix_mp.width : format->fmt.pix.width;
    capture->height = multiplanar ? format->fmt.pix_mp.height : format->fmt.pix.height;
    AVDRMFrameDescriptor *descriptor = &capture->descriptor;
    if (jellyxr_export_plane_fds(buffer, descriptor) &&
        jellyxr_describe_capture_planes(frame, buffer, descriptor, is_p010)) {
        frame->opaque_ref = av_buffer_create((uint8_t *)capture, sizeof(*capture), jellyxr_free_capture, NULL, 0);
        if (frame->opaque_ref)
            return;
    }

    buffer->context->jellyxr_capture_export_failed = 1;
    jellyxr_free_capture(NULL, (uint8_t *)capture);
}
