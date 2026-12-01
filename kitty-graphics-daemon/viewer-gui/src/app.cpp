#include "app.h"

#include <algorithm>
#include <filesystem>

namespace fs = std::filesystem;

void AppState::add_entry(const std::string& path) {
    auto entry = ImageEntry::from_path(path);
    if (!entry)
        return;

    entries.push_back(std::move(*entry));
    std::sort(entries.begin(), entries.end());
    selected_index = static_cast<int>(entries.size()) - 1;
    selection_changed = true;
}

void AppState::remove_entry(const std::string& path) {
    auto it = std::find_if(entries.begin(), entries.end(),
                           [&](const ImageEntry& e) { return e.path == path; });
    if (it == entries.end())
        return;

    int removed = static_cast<int>(std::distance(entries.begin(), it));
    entries.erase(it);

    if (entries.empty()) {
        selected_index = -1;
    } else if (removed < selected_index) {
        selected_index--;
    } else if (removed == selected_index) {
        if (selected_index >= static_cast<int>(entries.size()))
            selected_index = static_cast<int>(entries.size()) - 1;
    }
    selection_changed = true;
}

void AppState::select_next() {
    if (entries.empty())
        return;
    if (selected_index < static_cast<int>(entries.size()) - 1) {
        selected_index++;
        selection_changed = true;
        reset_view();
    }
}

void AppState::select_previous() {
    if (entries.empty())
        return;
    if (selected_index > 0) {
        selected_index--;
        selection_changed = true;
        reset_view();
    }
}

void AppState::select_newest() {
    if (entries.empty())
        return;
    int target = static_cast<int>(entries.size()) - 1;
    if (selected_index != target) {
        selected_index = target;
        selection_changed = true;
        reset_view();
    }
}

void AppState::select_oldest() {
    if (entries.empty())
        return;
    if (selected_index != 0) {
        selected_index = 0;
        selection_changed = true;
        reset_view();
    }
}

void AppState::select_index(int idx) {
    if (entries.empty())
        return;
    int clamped = std::clamp(idx, 0, static_cast<int>(entries.size()) - 1);
    if (selected_index != clamped) {
        selected_index = clamped;
        selection_changed = true;
        reset_view();
    }
}

void AppState::zoom_in() {
    zoom_level = std::min(zoom_level * 1.2f, 10.0f);
    view_changed = true;
}

void AppState::zoom_out() {
    zoom_level = std::max(zoom_level / 1.2f, 0.25f);
    view_changed = true;
}

void AppState::reset_view() {
    zoom_level = 1.0f;
    pan_x = 0.0;
    pan_y = 0.0;
    view_changed = true;
}

void AppState::zoom_at_cursor(float new_zoom, double cx, double cy,
                              int vp_w, int vp_h, int img_w, int img_h) {
    // Base scale: fit image to viewport without upscaling
    double base_scale =
        std::min({static_cast<double>(vp_w) / img_w,
                  static_cast<double>(vp_h) / img_h, 1.0});

    double old_scale = base_scale * zoom_level;
    double new_scale = base_scale * new_zoom;

    double old_disp_w = img_w * old_scale;
    double old_disp_h = img_h * old_scale;
    double new_disp_w = img_w * new_scale;
    double new_disp_h = img_h * new_scale;

    // Image top-left before zoom
    double old_img_x = (vp_w - old_disp_w) / 2.0 + pan_x;
    double old_img_y = (vp_h - old_disp_h) / 2.0 + pan_y;

    // Cursor's fractional position within displayed image
    double fx = (cx - old_img_x) / old_disp_w;
    double fy = (cy - old_img_y) / old_disp_h;

    // New pan so same image point stays under cursor
    pan_x = cx - fx * new_disp_w - (vp_w - new_disp_w) / 2.0;
    pan_y = cy - fy * new_disp_h - (vp_h - new_disp_h) / 2.0;

    zoom_level = new_zoom;
    view_changed = true;
}

void AppState::set_status(const std::string& msg, int duration_ms) {
    status_msg = msg;
    status_expires = std::chrono::steady_clock::now() +
                     std::chrono::milliseconds(duration_ms);
}

bool AppState::has_status() const {
    return !status_msg.empty() &&
           std::chrono::steady_clock::now() < status_expires;
}

void AppState::clear_expired_status() {
    if (!status_msg.empty() &&
        std::chrono::steady_clock::now() >= status_expires) {
        status_msg.clear();
    }
}

void AppState::load_directory(const std::string& dir) {
    entries.clear();
    selected_index = -1;

    if (!fs::is_directory(dir))
        return;

    for (const auto& de : fs::directory_iterator(dir)) {
        if (!de.is_regular_file())
            continue;
        auto entry = ImageEntry::from_path(de.path());
        if (entry)
            entries.push_back(std::move(*entry));
    }

    std::sort(entries.begin(), entries.end());

    if (!entries.empty()) {
        selected_index = static_cast<int>(entries.size()) - 1;
        selection_changed = true;
    }
}

const ImageEntry* AppState::selected_entry() const {
    if (selected_index >= 0 &&
        selected_index < static_cast<int>(entries.size()))
        return &entries[selected_index];
    return nullptr;
}
