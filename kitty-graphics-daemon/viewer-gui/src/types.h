#pragma once

#include <cstdint>
#include <ctime>
#include <filesystem>
#include <optional>
#include <string>

namespace fs = std::filesystem;

struct ImageEntry {
    fs::path path;
    std::string label;
    uint64_t timestamp_ms;
    std::string display_time;

    static std::optional<ImageEntry> from_path(const fs::path& p) {
        auto ext = p.extension().string();
        if (ext != ".png" && ext != ".jpg" && ext != ".jpeg")
            return std::nullopt;

        auto stem = p.stem().string();
        auto dash = stem.find('-');
        if (dash == std::string::npos)
            return std::nullopt;

        auto ts_str = stem.substr(0, dash);
        uint64_t ts;
        try {
            ts = std::stoull(ts_str);
        } catch (...) {
            return std::nullopt;
        }

        auto label_slug = stem.substr(dash + 1);
        std::string label;
        for (char c : label_slug) {
            label += (c == '-') ? ' ' : c;
        }

        // Format local time as HH:MM
        time_t secs = static_cast<time_t>(ts / 1000);
        struct tm local;
        localtime_r(&secs, &local);
        char buf[6];
        std::snprintf(buf, sizeof(buf), "%02d:%02d", local.tm_hour, local.tm_min);

        return ImageEntry{p, label, ts, std::string(buf)};
    }

    bool operator<(const ImageEntry& o) const {
        return timestamp_ms < o.timestamp_ms;
    }
};
