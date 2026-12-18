#pragma once

#include "render_worker.h"
#include "render_gl.h"
#include "render_vulkan.h"
#include "playback_watchdog.h"
#include "playback_clock.h"
#include "decoder_probe.h"
#include <godot_cpp/classes/image_texture.hpp>
#include <godot_cpp/classes/node.hpp>
#include <vector>

class JellyXRMpv : public godot::Node {
    GDCLASS(JellyXRMpv, godot::Node)

public:
    ~JellyXRMpv();
    godot::String open_video(godot::String url, godot::String authorization, int64_t start_ms, int64_t bitrate = 0);
    void set_paused(bool paused);
    void set_volume(double level);
    void seek_to(int64_t milliseconds);
    int64_t position_ms() const;
    int64_t duration_ms() const;
    bool is_seekable() const;
    bool is_buffering() const;
    godot::String rendering_backend() const;
    godot::Dictionary playback_diagnostics() const;
    void scan_decoders();
    int decode_support(godot::String codec, godot::String profile, int depth, int width, int height);
    int active_decode_support() const;
    godot::String decoder_summary();
    // Vulkan exposes YUV planes; texture_changed carries the luma texture.
    godot::Dictionary video_shader_parameters() const;
    void stop_video();
    void _process(double delta) override;

protected:
    static void _bind_methods();

private:
    godot::String open_stream(godot::String url, godot::String authorization, int64_t start_ms, int64_t bitrate, bool allow_gpu_rendering);
    void poll_vulkan_open();
    godot::String finish_open(bool use_opengl);
    godot::String initialize(bool use_opengl);
    godot::String load_file();
    bool update_size();
    bool upload_frame();
    void fallback_to_software();
    void update_property(const mpv_event &event);
    void shutdown();
    bool uses_video_clock() const;
    void update_video_buffering();
    void apply_audio_pause();
    bool video_buffering = false;
    uint64_t video_buffer_count = 0;
    uint64_t video_clock_origin = 0;
    bool video_clock_started = false;
    bool log_video_stats = false;
    uint64_t last_diagnostics_time = 0;
    mpv_handle *player = nullptr;
    RenderWorker renderer;
    godot::Ref<RenderGl> gl_renderer;
    godot::Ref<RenderVulkan> opening_renderer;
    std::vector<godot::Ref<RenderVulkan>> cancelled_opens;
    godot::Ref<RenderVulkan> vulkan_renderer;
    VideoFrame frame;
    godot::Ref<godot::Texture2D> texture;
    int64_t position = 0;
    int64_t duration = 0;
    bool active = false;
    bool prepared = false;
    DecoderProbe decoder_probe;
    bool paused = false;
    double volume = 1.0;
    bool buffering = false;
    bool seeking = false;
    bool mpv_seekable = false;
    godot::String current_url;
    godot::String current_authorization;
    int64_t current_bitrate = 0;
    int64_t buffer_budget = 0;
    PlaybackBuffer mpv_buffer = PlaybackBuffer::for_stream(PlaybackBuffer::default_budget, 0);
    PlaybackWatchdog watchdog;
    PlaybackClock audio_clock;
};
