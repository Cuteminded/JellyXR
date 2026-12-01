#include "video_decoder.h"
#ifdef _WIN32
#include "d3d11_gpu.h"
#include "d3d12_gpu.h"
#endif
#ifdef __linux__
#include "vaapi_frame.h"
#include "v4l2_dmabuf.h"
#endif
#include <godot_cpp/variant/variant.hpp>
extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/hwcontext.h>
#include <libavutil/intreadwrite.h>
#include <libavutil/time.h>
#include <libavutil/pixfmt.h>
#include <libswscale/swscale.h>
}
#include <algorithm>
#include <cstring>

bool VideoDecoder::publish(AVFrame *frame, uint64_t frame_generation) {
    VideoPlanes &output = staging;
    {
        std::lock_guard<std::mutex> lock(mutex);
        if (generation != frame_generation) { ++dropped_frames; return true; }
    }
    int64_t timestamp = frame->best_effort_timestamp;
    output.timestamp = timestamp == AV_NOPTS_VALUE ? 0 :
        (av_rescale_q(timestamp, input->streams[stream_index]->time_base, AV_TIME_BASE_Q) - origin_us) / 1000;
    decoded_timestamp = output.timestamp;
    {
        std::lock_guard<std::mutex> lock(mutex);
        if (output.timestamp < discard_before ||
                (output.timestamp < clock - 100 && av_gettime_relative() - last_publish_us < 100000)) {
            ++dropped_frames;
            return true;
        }
        discard_before = -1;
    }
    int64_t started = av_gettime_relative();
    hardware_active = frame->hw_frames_ctx != nullptr;
#ifdef __linux__
    output.v4l2_copy_frame.reset();
    if (v4l2_active) {
        hardware_active = true;
        if (v4l2_copy_enabled && (codec->codec_id == AV_CODEC_ID_H264 || codec->codec_id == AV_CODEC_ID_HEVC) &&
                frame->opaque_ref && frame->opaque_ref->size == sizeof(JellyXRV4L2DmaBuf) &&
                AV_RN64(frame->opaque_ref->data) == JELLYXR_V4L2_DMABUF_SIGNATURE) {
            auto source = std::shared_ptr<AVFrame>(av_frame_clone(frame),
                [](AVFrame *source) { av_frame_free(&source); });
            if (source && prepare_planes(frame, output, frame->width, frame->height, false))
                output.v4l2_copy_frame = std::move(source);
        }
    }
#endif
    bool converted;
    output.hardware_frame.reset();
    output.exported_frame.reset();
#ifdef __linux__
    if (output.v4l2_copy_frame) {
        converted = true;
    } else
#endif
#ifdef _WIN32
    output.d3d11_frame.reset();
    output.d3d12_frame.reset();
    if (d3d12 && d3d12->available() && frame->format == AV_PIX_FMT_D3D12 && frame->hw_frames_ctx) {
        auto *context = reinterpret_cast<AVHWFramesContext *>(frame->hw_frames_ctx->data);
        AVFrame description = *frame;
        description.format = context->sw_format;
        converted = (context->sw_format == AV_PIX_FMT_NV12 || context->sw_format == AV_PIX_FMT_P010LE) &&
            prepare_planes(&description, output, context->width, context->height, false);
        if (converted) {
            output.d3d12_frame = d3d12->prepare(frame);
            converted = bool(output.d3d12_frame);
        }
        if (!converted) {
            converted = download_planes(frame, output);
            download_us += av_gettime_relative() - started;
        }
    } else
    if (d3d11 && d3d11->available() && frame->format == AV_PIX_FMT_D3D11 && frame->hw_frames_ctx) {
        auto *context = reinterpret_cast<AVHWFramesContext *>(frame->hw_frames_ctx->data);
        AVFrame description = *frame;
        description.format = context->sw_format;
        converted = (context->sw_format == AV_PIX_FMT_NV12 || context->sw_format == AV_PIX_FMT_P010LE) &&
            prepare_planes(&description, output, context->width, context->height, false);
        if (converted) {
            output.d3d11_frame = d3d11->prepare(frame);
            converted = bool(output.d3d11_frame);
        }
        if (!converted) {
            converted = download_planes(frame, output);
            download_us += av_gettime_relative() - started;
        }
    } else
#endif
    if (vaapi_frames && frame->format == AV_PIX_FMT_VAAPI && frame->hw_frames_ctx) {
        auto *context = reinterpret_cast<AVHWFramesContext *>(frame->hw_frames_ctx->data);
        AVFrame description = *frame;
        description.format = context->sw_format;
        converted = (context->sw_format == AV_PIX_FMT_NV12 || context->sw_format == AV_PIX_FMT_P010LE) &&
            prepare_planes(&description, output, context->width, context->height, false);
        if (converted) {
            output.hardware_frame = std::shared_ptr<AVFrame>(av_frame_clone(frame), [](AVFrame *value) { av_frame_free(&value); });
            converted = bool(output.hardware_frame);
#ifdef __linux__
            if (converted) {
                auto exported = std::make_shared<VaapiFrame>();
                int64_t export_started = av_gettime_relative();
                int result = exported->export_from(frame);
                vaapi_export_us += av_gettime_relative() - export_started;
                ++vaapi_export_frames;
                if (result >= 0) output.exported_frame = std::move(exported);
            }
#endif
        }
        if (!converted) converted = download_planes(frame, output);
    } else if (frame->hw_frames_ctx) {
        converted = download_planes(frame, output);
        download_us += av_gettime_relative() - started;
    } else {
        pinned_download = false;
        converted = convert(frame, output);
        conversion_us += av_gettime_relative() - started;
    }
    ++converted_frames;
    if (!converted) { decode_error = AVERROR_INVALIDDATA; return false; }
    output.generation = frame_generation;
    std::unique_lock<std::mutex> lock(mutex);
    wake.wait(lock, [this, &output, frame_generation] {
        return stopping || generation != frame_generation ||
            (!frame_ready && (awaiting_first_frame || output.timestamp <= clock + 30));
    });
    if (stopping) return false;
    if (generation != frame_generation) { ++dropped_frames; return true; }
    std::swap(pending, output);
    frame_ready = true;
    last_publish_us = av_gettime_relative();
    lock.unlock();
    if (frame_callback) frame_callback(frame_owner);
    return true;
}

godot::Dictionary VideoDecoder::diagnostics() const {
    godot::Dictionary values;
    values["codec"] = godot::String(codec_name.c_str());
    values["source_bit_depth"] = source_bit_depth;
    values["hardware_device"] = hardware_active ? godot::String(hardware_device.c_str()) : godot::String("none");
#ifdef _WIN32
    if (hardware_active && windows_device_type == 12) values["hardware_device"] = "d3d12va";
    if (hardware_active && windows_device_type == 11) values["hardware_device"] = "d3d11va";
#endif
    values["hardware_decoding"] = hardware_active.load();
    values["pinned_download"] = pinned_download.load();
    values["transfer"] = active_transfer.load() == 1 ? "pq" : active_transfer.load() == 2 ? "hlg" : "sdr";
    values["decoded_frames"] = int64_t(decoded_frames.load());
    values["dropped_frames"] = int64_t(dropped_frames.load());
    values["corrupt_packets"] = int64_t(corrupt_packets.load());
    values["decode_error"] = decode_error.load();
    values["decoded_timestamp_ms"] = decoded_timestamp.load();
    values["read_ahead_ms"] = buffered_ms.load();
    values["read_ahead_target_ms"] = buffer.ahead_ms;
    values["back_buffer_target_ms"] = buffer.back_ms;
    values["read_ahead_limit_bytes"] = int64_t(buffer.ahead_bytes);
    values["back_buffer_limit_bytes"] = int64_t(buffer.back_bytes);
    values["buffered_seeks"] = buffered_seeks.load();
    values["read_ahead_mb"] = double(buffered_bytes.load()) / 1048576.0;
    values["read_mb"] = double(read_bytes.load()) / 1048576.0;
    values["read_seconds"] = double(read_us.load()) / 1000000.0;
    values["decode_ms"] = decoded_frames ? double(decode_us.load()) / decoded_frames.load() / 1000.0 : 0;
    uint64_t count = converted_frames.load();
    values["download_ms"] = count ? double(download_us.load()) / count / 1000.0 : 0;
    values["conversion_ms"] = count ? double(conversion_us.load()) / count / 1000.0 : 0;
    uint64_t exports = vaapi_export_frames.load();
    values["vaapi_export_ms"] = exports ? double(vaapi_export_us.load()) / exports / 1000.0 : 0;
    return values;
}
