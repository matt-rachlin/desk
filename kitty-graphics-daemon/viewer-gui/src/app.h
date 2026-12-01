#pragma once

#include "types.h"
#include <algorithm>
#include <chrono>
#include <string>
#include <vector>

struct AppState {
    std::vector<ImageEntry> entries;
    int selected_index = -1;
    int hovered_index = -1;

    float zoom_level = 1.0f;
    double pan_x = 0.0;
    double pan_y = 0.0;

    bool should_quit = false;
    bool selection_changed = true; // start true to trigger initial load
    bool view_changed = true;

    std::string status_msg;
    std::chrono::steady_clock::time_point status_expires;

    void add_entry(const std::string& path);
    void remove_entry(const std::string& path);
    void select_next();
    void select_previous();
    void select_newest();
    void select_oldest();
    void select_index(int idx);

    void zoom_in();
    void zoom_out();
    void reset_view();
    void zoom_at_cursor(float new_zoom, double cursor_x, double cursor_y,
                        int viewport_w, int viewport_h, int img_w, int img_h);

    void set_status(const std::string& msg, int duration_ms = 2000);
    bool has_status() const;
    void clear_expired_status();

    void load_directory(const std::string& dir);
    const ImageEntry* selected_entry() const;
};
