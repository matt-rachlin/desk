#include "watcher.h"
#include <sys/inotify.h>
#include <unistd.h>
#include <cstring>
#include <filesystem>

namespace fs = std::filesystem;

static bool is_image_ext(const std::string& path) {
    auto ext = fs::path(path).extension().string();
    return ext == ".png" || ext == ".jpg" || ext == ".jpeg";
}

bool ImageWatcher::init(const std::string& dir) {
    watch_dir = dir;
    inotify_fd = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
    if (inotify_fd < 0) return false;
    watch_fd = inotify_add_watch(inotify_fd, dir.c_str(), IN_CREATE | IN_DELETE | IN_MOVED_TO | IN_MOVED_FROM);
    return watch_fd >= 0;
}

void ImageWatcher::destroy() {
    if (watch_fd >= 0) inotify_rm_watch(inotify_fd, watch_fd);
    if (inotify_fd >= 0) close(inotify_fd);
    inotify_fd = -1;
    watch_fd = -1;
}

void ImageWatcher::process_events(
    std::function<void(const std::string&)> on_created,
    std::function<void(const std::string&)> on_removed)
{
    char buf[4096] __attribute__((aligned(__alignof__(inotify_event))));
    for (;;) {
        auto len = read(inotify_fd, buf, sizeof(buf));
        if (len <= 0) break;
        for (char* ptr = buf; ptr < buf + len;) {
            auto* ev = reinterpret_cast<inotify_event*>(ptr);
            if (ev->len > 0) {
                std::string path = watch_dir + "/" + ev->name;
                if (is_image_ext(path)) {
                    if (ev->mask & (IN_CREATE | IN_MOVED_TO))
                        on_created(path);
                    else if (ev->mask & (IN_DELETE | IN_MOVED_FROM))
                        on_removed(path);
                }
            }
            ptr += sizeof(inotify_event) + ev->len;
        }
    }
}
