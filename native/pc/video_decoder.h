#pragma once

#include "video_plane.h"
#include "playback_buffer.h"

#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
extern "C" {
#include <libavutil/rational.h>
}
#include <array>
#include <atomic>
#include <condition_variable>
#include <deque>
#include <mutex>
#include <memory>
#include <string>
#include <thread>

struct AVFormatContext;
struct AVCodecContext;
struct AVFrame;
struct AVPacket;
struct SwsContext;
class VaapiFrame;
#ifdef _WIN32
class D3D11Gpu;
struct D3D11Frame;
class D3D12Gpu;
struct D3D12Frame;
#endif

struct VideoPlanes {
    int width = 0;
    int height = 0;
    int storage_width = 0;
    int storage_height = 0;
    int display_width = 0;
    int display_height = 0;
    int rotation = 0;
    int plane_count = 3;
    int sample_bytes = 2;
    bool interleaved = false;
    float sample_scale = 65535;
    float code_max = 1023;
    int64_t timestamp = 0;
    uint64_t generation = 0;
    float kr = 0.2126f;
    float kb = 0.0722f;
    float full_range = 0;
    float transfer = 0;
    float source_peak = 1000.f / 203.f;
    std::array<VideoPlane, 3> planes;
    std::shared_ptr<AVFrame> hardware_frame;
    std::shared_ptr<VaapiFrame> exported_frame;
#ifdef __linux__
    std::shared_ptr<AVFrame> v4l2_copy_frame;
#endif
#ifdef _WIN32
    std::shared_ptr<D3D11Frame> d3d11_frame;
    std::shared_ptr<D3D12Frame> d3d12_frame;
#endif
};

class VideoDecoder {
public:
    ~VideoDecoder();
    enum class State { Idle, Opening, Ready, Closed };
    State state() const { return open_state.load(); }
    void open_async(const std::string &url, const std::string &authorization, int64_t buffer_budget, int64_t bitrate);
    void begin_playback(int64_t start_ms);
    void request_stop();
    void stop();
    void set_clock(int64_t milliseconds);
    void seek(int64_t milliseconds);
    bool take_frame(VideoPlanes &frame);
    int error() const { return decode_error; }
    bool has_audio() const { return audio; }
    bool uses_hardware_decoding() const { return hardware_active.load(); }
    bool hardware_open_rejected() const { return v4l2_open_rejected; }
    int width() const { return source_width; }
    int height() const { return source_height; }
    int64_t duration_ms() const { return duration; }
    bool is_seekable() const { return seekable; }
    bool ended() const { return end_of_stream; }
    int64_t read_ahead_target_ms() const { return buffer.ahead_ms; }
    bool read_ahead_ready() const {
        return reader_ended || buffered_ms >= 1000 || buffered_bytes >= buffer.ahead_bytes || buffered_packets >= buffer.packet_limit;
    }
    godot::Dictionary diagnostics() const;
    void set_frame_callback(void (*callback)(void *), void *owner) { frame_callback = callback; frame_owner = owner; }
    bool has_frame();
    void enable_vaapi_frames(bool enabled) { vaapi_frames = enabled; }
    void set_vaapi_device(const std::string &device) { vaapi_device = device; }
#ifdef __linux__
    void enable_v4l2_copy(bool enabled) { v4l2_copy_enabled = enabled; }
#endif
    bool download_frame(VideoPlanes &frame);
#ifdef _WIN32
    void set_d3d11_bridge(std::shared_ptr<D3D11Gpu> bridge) { d3d11 = std::move(bridge); }
    void set_d3d12_bridge(std::shared_ptr<D3D12Gpu> bridge) { d3d12 = std::move(bridge); }
#endif
    uint64_t current_generation() const { return generation; }

private:
    PlaybackBuffer buffer = PlaybackBuffer::for_stream(PlaybackBuffer::default_budget, 0);
    static int interrupt(void *owner);
    void configure_hardware(const struct AVCodec *decoder);
#ifdef __linux__
    bool try_v4l2();
    int open_v4l2(const struct AVCodec *decoder);
    bool v4l2_active = false;
    std::atomic<bool> v4l2_copy_enabled{false};
#endif
#ifdef _WIN32
    bool configure_windows_hardware(const struct AVCodec *decoder);
#endif
    int open(const std::string &url, const std::string &authorization, int64_t buffer_budget, int64_t bitrate);
    int read_geometry();
    bool wait_for_playback();
    void decode_loop();
    void read_loop();
    bool read_packet(AVPacket *packet, uint64_t &packet_generation, bool &flush, int &error);
    void clear_packets();
    void trim_packet_history();
    bool seek_buffered(int64_t milliseconds);
    void update_buffer_size();
    bool publish(AVFrame *frame, uint64_t frame_generation);
    bool convert(AVFrame *frame, VideoPlanes &output);
    bool prepare_planes(AVFrame *frame, VideoPlanes &output, int storage_width, int storage_height, bool allocate = true);
    bool download_planes(AVFrame *frame, VideoPlanes &output, bool prepare = true);
    void close();
    AVFormatContext *input = nullptr;
    AVCodecContext *codec = nullptr;
    SwsContext *scaler = nullptr;
    int stream_index = -1;
    int hardware_format = -1;
    bool hardware_attempted = false;
    int source_width = 0;
    int source_bit_depth = 0;
    int source_height = 0;
    int rotation = 0;
    bool audio = false;
    std::string codec_name;
    bool v4l2_open_rejected = false;
    std::string hardware_device;
    std::string vaapi_device;
#ifdef _WIN32
    std::shared_ptr<D3D11Gpu> d3d11;
    std::shared_ptr<D3D12Gpu> d3d12;
    std::atomic<int> windows_device_type{0};
#endif
    std::atomic<uint64_t> corrupt_packets{0};
    std::atomic<bool> hardware_active{false};
    std::atomic<bool> pinned_download{false};
    std::atomic<bool> vaapi_frames{false};
    std::atomic<int> active_transfer{0};
    std::atomic<uint64_t> decoded_frames{0}, dropped_frames{0}, converted_frames{0};
    std::atomic<uint64_t> download_us{0}, conversion_us{0};
    std::atomic<uint64_t> vaapi_export_us{0}, vaapi_export_frames{0};
    std::atomic<uint64_t> read_us{0}, decode_us{0}, read_bytes{0};
    std::atomic<uint64_t> buffered_seeks{0};
    std::atomic<int64_t> buffered_ms{0};
    std::atomic<uint64_t> buffered_bytes{0};
    std::atomic<size_t> buffered_packets{0};
    std::atomic<bool> reader_ended{false}, seek_interrupt{false};
    AVRational stream_time_base{0, 1};
    int64_t origin_us = 0;
    int64_t duration = 0;
    bool seekable = false;
    std::atomic<bool> end_of_stream{false};
    std::thread worker;
    std::thread reader;
    std::atomic<State> open_state{State::Idle};
    bool playback_requested = false;
    std::atomic<bool> stopping{false};
    std::atomic<int> decode_error{0};
    std::atomic<int64_t> io_deadline{0};
    std::mutex mutex;
    std::condition_variable wake;
    struct QueuedPacket {
        AVPacket *packet = nullptr;
        bool flush = false;
        int error = 0;
    };
    std::deque<QueuedPacket> packets;
    size_t next_packet = 0;
    uint64_t history_bytes = 0;
    bool buffered_seek_pending = false;
    uint64_t demux_generation = 0;
    VideoPlanes pending;
    VideoPlanes staging;
    bool frame_ready = false;
    bool awaiting_first_frame = true;
    int64_t clock = 0;
    int64_t seek_target = -1;
    int64_t discard_before = -1;
    int64_t last_publish_us = 0;
    std::atomic<int64_t> decoded_timestamp{0};
    std::atomic<uint64_t> generation{0};
    void (*frame_callback)(void *) = nullptr;
    void *frame_owner = nullptr;
};
