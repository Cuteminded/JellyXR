#pragma once

#include <algorithm>
#include <cstddef>
#include <cstdint>

struct PlaybackBuffer {
    static constexpr int64_t mib = 1024 * 1024;
    static constexpr int64_t default_budget = 352 * mib;

    int64_t ahead_ms;
    int64_t back_ms;
    uint64_t ahead_bytes;
    uint64_t back_bytes;
    size_t packet_limit;

    static int64_t memory_budget(int64_t available_ram) {
        if (available_ram < 0) return default_budget;
        return std::clamp(available_ram / 8, 64 * mib, 1024 * mib);
    }

    static int64_t audio_budget(int64_t budget) {
        return std::clamp(budget / 8, 16 * mib, 128 * mib);
    }

    static PlaybackBuffer for_stream(int64_t budget, int64_t bitrate) {
        const bool expanded = budget >= 384 * mib;
        const int64_t back_seconds = expanded ? 30 : 15;
        int64_t back_bytes = budget * 3 / 11;
        if (expanded && bitrate > 0) {
            const int64_t estimated_back_bytes = std::min<int64_t>(bitrate, 1'000'000'000) * back_seconds * 5 / 32;
            back_bytes = std::clamp(estimated_back_bytes, back_bytes, budget / 2);
        }
        return {expanded ? 60000 : 30000, back_seconds * 1000,
            uint64_t(budget - back_bytes), uint64_t(back_bytes), expanded ? size_t{8192} : size_t{4096}};
    }
};
