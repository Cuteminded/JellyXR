/* SPDX-License-Identifier: LGPL-2.1-or-later */
#include <poll.h>

#include "libavutil/pixdesc.h"
#include "libavutil/time.h"

static int jellyxr_wait_for_source(V4L2m2mContext *s)
{
    struct pollfd ready = { .fd = s->fd, .events = POLLPRI };
    struct v4l2_event event = { 0 };
    int ret;

    if (!s->jellyxr_capture_progress)
        s->jellyxr_capture_progress = av_gettime_relative();
    ret = poll(&ready, 1, 100);
    if (ret < 0 && errno != EINTR)
        return AVERROR(errno);
    if (ret > 0 && (ready.revents & POLLPRI) &&
        ioctl(s->fd, VIDIOC_DQEVENT, &event) == 0) {
        if (event.type == V4L2_EVENT_SOURCE_CHANGE) {
            s->jellyxr_source_ready = 1;
            return 0;
        }
        if (event.type == V4L2_EVENT_EOS)
            return AVERROR_INVALIDDATA;
    }
    return av_gettime_relative() - s->jellyxr_capture_progress > 3000000 ?
        AVERROR(ETIMEDOUT) : AVERROR(EAGAIN);
}

static int jellyxr_set_capture(V4L2m2mContext *s)
{
    V4L2Context *capture = &s->capture;
    struct v4l2_format *format = &capture->format;
    const int multiplanar = V4L2_TYPE_IS_MULTIPLANAR(format->type);
    struct v4l2_control minimum = { .id = V4L2_CID_MIN_BUFFERS_FOR_CAPTURE };
    struct v4l2_selection visible = {
        .type = V4L2_BUF_TYPE_VIDEO_CAPTURE, .target = V4L2_SEL_TGT_COMPOSE,
    };
    const char *name = av_get_pix_fmt_name(capture->av_pix_fmt);

    if (ioctl(s->fd, VIDIOC_G_SELECTION, &visible) == 0 &&
        !visible.r.left && !visible.r.top && visible.r.width && visible.r.height) {
        capture->width = visible.r.width;
        capture->height = visible.r.height;
    }

    if (multiplanar) {
        format->fmt.pix_mp.pixelformat = s->jellyxr_capture_fourcc;
        format->fmt.pix_mp.width = capture->width;
        format->fmt.pix_mp.height = capture->height;
    } else {
        format->fmt.pix.pixelformat = s->jellyxr_capture_fourcc;
        format->fmt.pix.width = capture->width;
        format->fmt.pix.height = capture->height;
    }
    if (ioctl(s->fd, VIDIOC_S_FMT, format) < 0 ||
        (multiplanar ? format->fmt.pix_mp.pixelformat : format->fmt.pix.pixelformat) != s->jellyxr_capture_fourcc) {
        av_log(s->avctx, AV_LOG_WARNING, "JellyXR V4L2: driver refused linear %s capture\n", name);
        return AVERROR(ENOSYS);
    }

    if (!capture->buffers && ioctl(s->fd, VIDIOC_G_CTRL, &minimum) == 0 &&
        minimum.value > 0 && minimum.value < 60)
        capture->num_buffers = FFMAX(8, minimum.value + 4);
    return 0;
}

static int jellyxr_dequeue_capture(V4L2m2mContext *s, AVFrame *frame)
{
    int ret;
    do {
        ret = ff_v4l2_context_dequeue_frame(&s->capture, frame, 100);
        if (ret >= 0)
            s->jellyxr_capture_progress = av_gettime_relative();
        if (ret == AVERROR(EAGAIN) && (s->draining || s->buf_pkt.size) &&
            av_gettime_relative() - s->jellyxr_capture_progress > 3000000)
            return AVERROR(ETIMEDOUT);
    } while (s->draining && ret == AVERROR(EAGAIN));
    return ret;
}
