#pragma once

#include <functional>
#include <string>

struct ImageWatcher {
    int inotify_fd = -1;
    int watch_fd = -1;
    std::string watch_dir;

    bool init(const std::string& dir);
    void destroy();
    int get_fd() const { return inotify_fd; }

    void process_events(
        std::function<void(const std::string& path)> on_created,
        std::function<void(const std::string& path)> on_removed);
};
