#include "v4l2_decoder.h"
#include <algorithm>
#include <cerrno>
#include <dirent.h>
#include <fcntl.h>
#include <iterator>
#include <linux/videodev2.h>
#include <string>
#include <sys/ioctl.h>
#include <unistd.h>
#include <utility>
extern "C" {
#include <libavcodec/avcodec.h>
#include <libavutil/opt.h>
}

namespace {
constexpr uint32_t av1_fourcc = v4l2_fourcc('A', 'V', '0', '1');
constexpr uint32_t p010_fourcc = v4l2_fourcc('P', '0', '1', '0');

struct CodecFormat {
    uint32_t fourcc;
    const char *codec;
    const char *label;
    const char *decoder_name;
};

constexpr CodecFormat codecs[] = {
    {V4L2_PIX_FMT_H264, "h264", "H.264", "h264_v4l2m2m"},
    {V4L2_PIX_FMT_HEVC, "hevc", "HEVC", "hevc_v4l2m2m"},
    {av1_fourcc, "av1", "AV1", "av1_v4l2m2m"},
    {V4L2_PIX_FMT_VP8, "vp8", "VP8", "vp8_v4l2m2m"},
    {V4L2_PIX_FMT_VP9, "vp9", "VP9", "vp9_v4l2m2m"},
    {V4L2_PIX_FMT_MPEG2, "mpeg2video", "MPEG-2", "mpeg2_v4l2m2m"},
    {V4L2_PIX_FMT_MPEG4, "mpeg4", "MPEG-4", "mpeg4_v4l2m2m"},
};

int query(int fd, unsigned long request, void *value) {
    int result;
    do { result = ioctl(fd, request, value); } while (result < 0 && errno == EINTR);
    return result;
}

std::vector<V4L2FrameSize> frame_sizes(int fd, uint32_t fourcc) {
    std::vector<V4L2FrameSize> sizes;
    v4l2_frmsizeenum size{};
    size.pixel_format = fourcc;
    for (; query(fd, VIDIOC_ENUM_FRAMESIZES, &size) == 0; ++size.index) {
        if (size.type == V4L2_FRMSIZE_TYPE_DISCRETE) {
            const auto &s = size.discrete;
            sizes.push_back({s.width, s.width, s.height, s.height});
        } else if (size.type == V4L2_FRMSIZE_TYPE_CONTINUOUS || size.type == V4L2_FRMSIZE_TYPE_STEPWISE) {
            const auto &s = size.stepwise;
            sizes.push_back({s.min_width, s.max_width, s.min_height, s.max_height});
        }
    }
    return sizes;
}

std::vector<int> profiles(int fd, uint32_t fourcc) {
    struct Profile {
        uint32_t control;
        uint32_t menu_index;
        int av_profile;
    };
    const Profile h264[] = {
        {V4L2_CID_MPEG_VIDEO_H264_PROFILE, V4L2_MPEG_VIDEO_H264_PROFILE_BASELINE, AV_PROFILE_H264_BASELINE},
        {V4L2_CID_MPEG_VIDEO_H264_PROFILE, V4L2_MPEG_VIDEO_H264_PROFILE_CONSTRAINED_BASELINE, AV_PROFILE_H264_CONSTRAINED_BASELINE},
        {V4L2_CID_MPEG_VIDEO_H264_PROFILE, V4L2_MPEG_VIDEO_H264_PROFILE_MAIN, AV_PROFILE_H264_MAIN},
        {V4L2_CID_MPEG_VIDEO_H264_PROFILE, V4L2_MPEG_VIDEO_H264_PROFILE_HIGH, AV_PROFILE_H264_HIGH}
    };
    const Profile hevc[] = {
        {V4L2_CID_MPEG_VIDEO_HEVC_PROFILE, V4L2_MPEG_VIDEO_HEVC_PROFILE_MAIN, AV_PROFILE_HEVC_MAIN},
        {V4L2_CID_MPEG_VIDEO_HEVC_PROFILE, V4L2_MPEG_VIDEO_HEVC_PROFILE_MAIN_10, AV_PROFILE_HEVC_MAIN_10}
    };
    const Profile vp9[] = {{V4L2_CID_MPEG_VIDEO_VP9_PROFILE, V4L2_MPEG_VIDEO_VP9_PROFILE_0, AV_PROFILE_VP9_0}};
    std::vector<int> result;
    const auto read_profiles = [fd, &result](const auto &candidates) {
        for (const auto &profile : candidates) {
            v4l2_querymenu menu{};
            menu.id = profile.control;
            menu.index = profile.menu_index;
            if (query(fd, VIDIOC_QUERYMENU, &menu) == 0) result.push_back(profile.av_profile);
        }
    };
    if (fourcc == V4L2_PIX_FMT_H264) read_profiles(h264);
    if (fourcc == V4L2_PIX_FMT_HEVC) read_profiles(hevc);
    if (fourcc == V4L2_PIX_FMT_VP9) read_profiles(vp9);
    return result;
}

void scan_capture_formats(int fd, v4l2_buf_type output, uint32_t fourcc, V4L2DecodeFormat &format) {
    const bool multiplanar = output == V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE;
    v4l2_format coded_format{};
    coded_format.type = output;
    if (multiplanar) {
        coded_format.fmt.pix_mp.pixelformat = fourcc;
        coded_format.fmt.pix_mp.width = 1920;
        coded_format.fmt.pix_mp.height = 1080;
    } else {
        coded_format.fmt.pix.pixelformat = fourcc;
        coded_format.fmt.pix.width = 1920;
        coded_format.fmt.pix.height = 1080;
    }
    if (query(fd, VIDIOC_S_FMT, &coded_format) < 0) return;
    const uint32_t accepted_codec = multiplanar ? coded_format.fmt.pix_mp.pixelformat
                                                : coded_format.fmt.pix.pixelformat;
    if (accepted_codec != fourcc) return;

    const auto *options = format.decoder->priv_class;
    const bool can_request_linear_capture = options &&
        av_opt_find(&options, v4l2_linear_capture_option, nullptr, 0, AV_OPT_SEARCH_FAKE_OBJ);
    const bool is_av1 = fourcc == av1_fourcc;
    if (is_av1 && !can_request_linear_capture) return;

    const bool can_request_p010 = can_request_linear_capture && (is_av1 || fourcc == V4L2_PIX_FMT_HEVC);
    v4l2_fmtdesc capture{};
    capture.type = multiplanar ? V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE : V4L2_BUF_TYPE_VIDEO_CAPTURE;
    for (; query(fd, VIDIOC_ENUM_FMT, &capture) == 0; ++capture.index) {
        const uint32_t pixel_format = capture.pixelformat;
        const bool legacy_8bit = pixel_format == V4L2_PIX_FMT_NV12M ||
            pixel_format == V4L2_PIX_FMT_YUV420 || pixel_format == V4L2_PIX_FMT_YUV420M;
        format.linear_8bit |= pixel_format == V4L2_PIX_FMT_NV12 || (!is_av1 && legacy_8bit);
        format.linear_10bit |= can_request_p010 && pixel_format == p010_fourcc;
    }
}

void scan_device(int fd, std::vector<V4L2DecodeFormat> &formats) {
    v4l2_capability caps{};
    if (query(fd, VIDIOC_QUERYCAP, &caps) < 0) return;
    const uint32_t flags = caps.capabilities & V4L2_CAP_DEVICE_CAPS ? caps.device_caps : caps.capabilities;
    if (!(flags & V4L2_CAP_STREAMING) || !(flags & (V4L2_CAP_VIDEO_M2M | V4L2_CAP_VIDEO_M2M_MPLANE))) return;
    v4l2_fmtdesc coded_format{};
    const auto output = flags & V4L2_CAP_VIDEO_M2M_MPLANE ? V4L2_BUF_TYPE_VIDEO_OUTPUT_MPLANE : V4L2_BUF_TYPE_VIDEO_OUTPUT;
    coded_format.type = output;
    for (; query(fd, VIDIOC_ENUM_FMT, &coded_format) == 0; ++coded_format.index) {
        const auto *codec = std::find_if(std::begin(codecs), std::end(codecs), [&coded_format](const CodecFormat &entry) {
            return entry.fourcc == coded_format.pixelformat;
        });
        if (codec == std::end(codecs)) continue;
        const AVCodec *decoder = avcodec_find_decoder_by_name(codec->decoder_name);
        if (!decoder) continue;

        V4L2DecodeFormat supported{codec->codec, codec->label, decoder, {}, {}};
        scan_capture_formats(fd, output, codec->fourcc, supported);
        if (!supported.linear_8bit && !supported.linear_10bit) continue;
        supported.sizes = frame_sizes(fd, codec->fourcc);
        supported.profiles = profiles(fd, codec->fourcc);
        formats.push_back(std::move(supported));
    }
}
}

bool V4L2DecodeFormat::supports_size(int width, int height) const {
    if (width <= 0 || height <= 0) return false;
    const auto w = uint32_t(width), h = uint32_t(height);
    for (const auto &size : sizes) {
        // Container metadata can omit the padding a decoder adds to align coded frames.
        if (w >= size.min_width && w <= size.max_width && h >= size.min_height && h <= size.max_height)
            return true;
    }
    return false;
}

std::vector<V4L2DecodeFormat> scan_v4l2_decoders() {
    std::vector<V4L2DecodeFormat> formats;
    DIR *devices = opendir("/dev");
    if (!devices) return formats;
    while (auto *entry = readdir(devices)) {
        const std::string_view name(entry->d_name);
        if (name.size() <= 5 || name.substr(0, 5) != "video" || name.find_first_not_of("0123456789", 5) != name.npos)
            continue;
        const std::string path = "/dev/" + std::string(name);
        const int fd = open(path.c_str(), O_RDWR | O_NONBLOCK | O_CLOEXEC);
        if (fd < 0) continue;
        scan_device(fd, formats);
        close(fd);
    }
    closedir(devices);
    return formats;
}

bool V4L2DecodeFormat::supports_profile(int profile, int bit_depth) const {
    const std::string_view name(codec);
    const bool ten_bit = bit_depth == 10;
    const bool supports_capture = ten_bit ? linear_10bit : bit_depth <= 8 && linear_8bit;
    if (!supports_capture) return false;

    if (name == "av1") {
        if (profile != AV_PROFILE_AV1_MAIN) return false;
        if (!ten_bit) return bit_depth == 8;
    }
    if (ten_bit && name == "hevc" && profile != AV_PROFILE_HEVC_MAIN_10) return false;

    if (!profiles.empty()) return std::find(profiles.begin(), profiles.end(), profile) != profiles.end();
    if (name == "h264") return profile == AV_PROFILE_H264_BASELINE ||
        profile == AV_PROFILE_H264_CONSTRAINED_BASELINE || profile == AV_PROFILE_H264_MAIN ||
        profile == AV_PROFILE_H264_HIGH;
    if (name == "hevc") return profile == (ten_bit ? AV_PROFILE_HEVC_MAIN_10 : AV_PROFILE_HEVC_MAIN);
    if (name == "vp9") return profile == AV_PROFILE_VP9_0;
    return true;
}

int v4l2_profile(std::string_view codec, std::string_view profile) {
    if (codec == "h264") {
        if (profile == "baseline") return AV_PROFILE_H264_BASELINE;
        if (profile == "constrained baseline") return AV_PROFILE_H264_CONSTRAINED_BASELINE;
        if (profile == "main") return AV_PROFILE_H264_MAIN;
        if (profile == "high") return AV_PROFILE_H264_HIGH;
    }
    if (codec == "hevc" && profile == "main") return AV_PROFILE_HEVC_MAIN;
    if (codec == "hevc" && profile == "main 10") return AV_PROFILE_HEVC_MAIN_10;
    if (codec == "av1" && profile == "main") return AV_PROFILE_AV1_MAIN;
    if (codec == "vp9" && profile == "profile 0") return AV_PROFILE_VP9_0;
    return AV_PROFILE_UNKNOWN;
}
