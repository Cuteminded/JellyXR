/* SPDX-License-Identifier: LGPL-2.1-or-later */
#include <poll.h>

#include "libavutil/pixdesc.h"
#include "libavutil/time.h"

enum {
    JELLYXR_CAPTURE_POLL_MS = 100,
    JELLYXR_CAPTURE_TIMEOUT_US = 3000000,
    JELLYXR_MIN_CAPTURE_BUFFERS = 8,
    JELLYXR_EXTRA_CAPTURE_BUFFERS = 4,
    JELLYXR_MAX_DRIVER_CAPTURE_MINIMUM = 59,
};

static int jellyxr_capture_timed_out(const V4L2m2mContext *decoder)
{
    return av_gettime_relative() - decoder->jellyxr_capture_progress > JELLYXR_CAPTURE_TIMEOUT_US;
}

static int jellyxr_wait_for_source(V4L2m2mContext *decoder)
{
    struct pollfd ready = { .fd = decoder->fd, .events = POLLPRI };
    struct v4l2_event event = { 0 };

    if (!decoder->jellyxr_capture_progress)
        decoder->jellyxr_capture_progress = av_gettime_relative();
    const int events = poll(&ready, 1, JELLYXR_CAPTURE_POLL_MS);
    if (events < 0 && errno != EINTR)
        return AVERROR(errno);
    if (events > 0 && (ready.revents & POLLPRI) &&
        ioctl(decoder->fd, VIDIOC_DQEVENT, &event) == 0) {
        if (event.type == V4L2_EVENT_SOURCE_CHANGE) {
            decoder->jellyxr_source_ready = 1;
            return 0;
        }
        if (event.type == V4L2_EVENT_EOS)
            return AVERROR_INVALIDDATA;
    }
    return jellyxr_capture_timed_out(decoder) ? AVERROR(ETIMEDOUT) : AVERROR(EAGAIN);
}

static void jellyxr_update_visible_size(V4L2m2mContext *decoder)
{
    struct v4l2_selection visible = {
        .type = V4L2_BUF_TYPE_VIDEO_CAPTURE, .target = V4L2_SEL_TGT_COMPOSE,
    };

    if (ioctl(decoder->fd, VIDIOC_G_SELECTION, &visible) == 0 &&
        !visible.r.left && !visible.r.top && visible.r.width && visible.r.height) {
        decoder->capture.width = visible.r.width;
        decoder->capture.height = visible.r.height;
    }
}

static int jellyxr_set_capture(V4L2m2mContext *decoder)
{
    V4L2Context *capture = &decoder->capture;
    struct v4l2_format *format = &capture->format;
    const int multiplanar = V4L2_TYPE_IS_MULTIPLANAR(format->type);
    const uint32_t requested_format = decoder->jellyxr_capture_fourcc;

    jellyxr_update_visible_size(decoder);
    if (multiplanar) {
        format->fmt.pix_mp.pixelformat = requested_format;
        format->fmt.pix_mp.width = capture->width;
        format->fmt.pix_mp.height = capture->height;
    } else {
        format->fmt.pix.pixelformat = requested_format;
        format->fmt.pix.width = capture->width;
        format->fmt.pix.height = capture->height;
    }
    const int result = ioctl(decoder->fd, VIDIOC_S_FMT, format);
    const uint32_t accepted_format = multiplanar ? format->fmt.pix_mp.pixelformat
                                                 : format->fmt.pix.pixelformat;
    if (result < 0 || accepted_format != requested_format) {
        av_log(decoder->avctx, AV_LOG_WARNING, "JellyXR V4L2: driver refused linear %s capture\n",
               av_get_pix_fmt_name(capture->av_pix_fmt));
        return AVERROR(ENOSYS);
    }

    struct v4l2_control minimum = { .id = V4L2_CID_MIN_BUFFERS_FOR_CAPTURE };
    if (!capture->buffers && ioctl(decoder->fd, VIDIOC_G_CTRL, &minimum) == 0 &&
        minimum.value > 0 && minimum.value <= JELLYXR_MAX_DRIVER_CAPTURE_MINIMUM)
        capture->num_buffers = FFMAX(JELLYXR_MIN_CAPTURE_BUFFERS, minimum.value + JELLYXR_EXTRA_CAPTURE_BUFFERS);
    return 0;
}

static int jellyxr_dequeue_capture(V4L2m2mContext *decoder, AVFrame *frame)
{
    int result;
    do {
        result = ff_v4l2_context_dequeue_frame(&decoder->capture, frame, JELLYXR_CAPTURE_POLL_MS);
        if (result >= 0) {
            decoder->jellyxr_capture_progress = av_gettime_relative();
            return result;
        }
        const int waiting_for_output = decoder->draining || decoder->buf_pkt.size;
        if (result == AVERROR(EAGAIN) && waiting_for_output && jellyxr_capture_timed_out(decoder))
            return AVERROR(ETIMEDOUT);
    } while (decoder->draining && result == AVERROR(EAGAIN));
    return result;
}
