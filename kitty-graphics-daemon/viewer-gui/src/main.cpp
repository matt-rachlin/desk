#include "wayland.h"
#include "vulkan_ctx.h"
#include "app.h"
#include "text.h"
#include "image_load.h"
#include "watcher.h"

#include <xkbcommon/xkbcommon.h>
#include <linux/input-event-codes.h>
#include <poll.h>
#include <unistd.h>
#include <filesystem>
#include <cstdio>
#include <cstdlib>
#include <algorithm>

static constexpr int SIDEBAR_WIDTH = 200;
static constexpr float BG_R = 0.118f, BG_G = 0.118f, BG_B = 0.118f;
static constexpr float SIDEBAR_BG_R = 0.15f, SIDEBAR_BG_G = 0.15f, SIDEBAR_BG_B = 0.15f;

// Draw a string at (x, y) pixel coordinates using glyph atlas quads.
// y is the top of the line; glyphs are offset by bearing_y within line_height.
static void draw_text(VulkanContext& vk, const GlyphAtlas& atlas, VkDescriptorSet atlas_desc,
                      float x, float y, const std::string& text,
                      float r, float g, float b, float a) {
    float cursor_x = x;
    for (unsigned char c : text) {
        auto* gi = atlas.get_glyph(static_cast<char32_t>(c));
        if (!gi) { cursor_x += atlas.line_height / 2; continue; }
        if (gi->width > 0 && gi->height > 0) {
            float gx = cursor_x + gi->bearing_x;
            float gy = y + (atlas.line_height - gi->bearing_y);
            vk.draw_quad({gx, gy, (float)gi->width, (float)gi->height,
                          gi->u0, gi->v0, gi->u1, gi->v1,
                          r, g, b, a}, atlas_desc);
        }
        cursor_x += gi->advance_x;
    }
}

int main(int argc, char* argv[]) {
    namespace fs = std::filesystem;

    // Parse --dir argument
    std::string image_dir;
    for (int i = 1; i < argc; i++) {
        if (std::string(argv[i]) == "--dir" && i + 1 < argc)
            image_dir = argv[++i];
    }
    if (image_dir.empty())
        image_dir = "/run/user/" + std::to_string(getuid()) + "/kgd/images";
    fs::create_directories(image_dir);

    auto exe_dir = fs::canonical("/proc/self/exe").parent_path();
    auto shader_dir = (exe_dir / "shaders").string();

    // --- Wayland ---
    WaylandState wl;
    if (!wl.init()) return 1;
    while (!wl.configured && !wl.should_close) wl.dispatch();

    // --- Vulkan ---
    VulkanContext vk;
    if (!vk.init(wl.display, wl.surface, wl.width, wl.height, shader_dir)) {
        wl.destroy();
        return 1;
    }

    // --- Text atlas ---
    GlyphAtlas atlas;
    if (!atlas.init("", 16)) {
        std::fprintf(stderr, "Failed to init glyph atlas\n");
        vk.destroy(); wl.destroy();
        return 1;
    }
    auto atlas_tex = vk.create_texture(atlas.atlas_data.data(), atlas.atlas_width, atlas.atlas_height);

    // 1x1 white texture for drawing solid colored rectangles
    uint8_t white_pixel[] = {255, 255, 255, 255};
    auto white_tex = vk.create_texture(white_pixel, 1, 1);

    // --- App state ---
    AppState app;
    app.load_directory(image_dir);

    // --- Directory watcher ---
    ImageWatcher watcher;
    watcher.init(image_dir);

    // Current displayed image texture
    VulkanContext::Texture img_tex{};
    std::string loaded_path;

    // Drag-to-pan state
    bool dragging = false;
    double drag_start_x = 0, drag_start_y = 0;
    double drag_pan_start_x = 0, drag_pan_start_y = 0;

    // --- Wayland callbacks ---
    wl.on_resize = [&](int w, int h) {
        vk.recreate_swapchain(w, h);
        app.view_changed = true;
    };

    wl.on_key = [&](uint32_t keycode, bool pressed) {
        if (!pressed || !wl.xkb_st) return;
        auto sym = xkb_state_key_get_one_sym(wl.xkb_st, keycode);
        switch (sym) {
            case XKB_KEY_j: case XKB_KEY_Down: app.select_next(); break;
            case XKB_KEY_k: case XKB_KEY_Up: app.select_previous(); break;
            case XKB_KEY_g: app.select_newest(); break;
            case XKB_KEY_G: app.select_oldest(); break;
            case XKB_KEY_0: app.reset_view(); break;
        }
    };

    wl.on_pointer_button = [&](uint32_t button, bool pressed) {
        double mx = wl.pointer_x, my = wl.pointer_y;
        int sidebar_x = wl.width - SIDEBAR_WIDTH;

        if (button == BTN_LEFT) {
            if (pressed) {
                if (mx >= sidebar_x) {
                    // Sidebar click: select entry by row
                    int header_h = atlas.line_height + 8;
                    int row = static_cast<int>((my - header_h) / atlas.line_height);
                    if (row >= 0 && row < static_cast<int>(app.entries.size()))
                        app.select_index(row);
                } else {
                    // Start drag-to-pan in viewport
                    dragging = true;
                    drag_start_x = mx;
                    drag_start_y = my;
                    drag_pan_start_x = app.pan_x;
                    drag_pan_start_y = app.pan_y;
                }
            } else {
                dragging = false;
            }
        } else if (button == BTN_RIGHT && pressed && mx < sidebar_x) {
            // Right-click: copy current image to clipboard
            if (auto* entry = app.selected_entry()) {
                std::string cmd = "wl-copy --type image/png < '" + entry->path.string() + "' &";
                std::system(cmd.c_str());
                app.set_status("Copied.");
            }
        }
    };

    wl.on_pointer_motion = [&](double x, double y) {
        if (dragging) {
            app.pan_x = drag_pan_start_x + (x - drag_start_x);
            app.pan_y = drag_pan_start_y + (y - drag_start_y);
            app.view_changed = true;
        }
        int sidebar_x = wl.width - SIDEBAR_WIDTH;
        if (x >= sidebar_x) {
            int header_h = atlas.line_height + 8;
            int row = static_cast<int>((y - header_h) / atlas.line_height);
            app.hovered_index = (row >= 0 && row < (int)app.entries.size()) ? row : -1;
        } else {
            app.hovered_index = -1;
        }
    };

    wl.on_pointer_axis = [&](double, double dy) {
        if (wl.pointer_x >= wl.width - SIDEBAR_WIDTH) return;
        if (!app.selected_entry() || img_tex.width == 0) return;

        // Compute new zoom without calling zoom_in/out (which would set zoom_level
        // before zoom_at_cursor can read the old value)
        float new_zoom;
        if (dy < 0)
            new_zoom = std::min(app.zoom_level * 1.2f, 10.0f);
        else
            new_zoom = std::max(app.zoom_level / 1.2f, 0.25f);

        int vp_w = wl.width - SIDEBAR_WIDTH;
        app.zoom_at_cursor(new_zoom, wl.pointer_x, wl.pointer_y,
                           vp_w, wl.height, img_tex.width, img_tex.height);
    };

    // --- Main event loop ---
    struct pollfd fds[2];
    fds[0].fd = wl.get_fd();
    fds[0].events = POLLIN;
    fds[1].fd = watcher.get_fd();
    fds[1].events = POLLIN;

    while (!app.should_quit && !wl.should_close) {
        wl.flush();
        int ret = poll(fds, 2, 16); // ~60fps ceiling when idle
        (void)ret;

        if (fds[0].revents & POLLIN)
            wl.dispatch();

        if (fds[1].revents & POLLIN) {
            watcher.process_events(
                [&](const std::string& path) { app.add_entry(path); },
                [&](const std::string& path) { app.remove_entry(path); });
        }

        app.clear_expired_status();

        // --- Load image texture on selection change ---
        if (app.selection_changed) {
            if (auto* entry = app.selected_entry()) {
                if (entry->path.string() != loaded_path) {
                    // Wait for previous frame to finish using the old texture
                    vkWaitForFences(vk.device, 1, &vk.fence_in_flight, VK_TRUE, UINT64_MAX);
                    if (img_tex.image) vk.destroy_texture(img_tex);
                    auto data = load_image(entry->path.string());
                    if (data.width > 0) {
                        img_tex = vk.create_texture(
                            data.pixels.data(), data.width, data.height);
                    } else {
                        img_tex = {};
                    }
                    loaded_path = entry->path.string();
                }
            } else {
                vkWaitForFences(vk.device, 1, &vk.fence_in_flight, VK_TRUE, UINT64_MAX);
                if (img_tex.image) vk.destroy_texture(img_tex);
                img_tex = {};
                loaded_path.clear();
            }
            app.selection_changed = false;
        }

        // --- Render frame ---
        uint32_t img_idx;
        if (!vk.begin_frame(img_idx)) continue;
        vk.begin_render_pass(img_idx, BG_R, BG_G, BG_B);

        int vp_w = wl.width - SIDEBAR_WIDTH;
        int sidebar_x = vp_w;

        // === IMAGE VIEWPORT ===
        if (img_tex.image && img_tex.width > 0) {
            double base_scale = std::min({
                (double)vp_w / img_tex.width,
                (double)wl.height / img_tex.height,
                1.0
            });
            double scale = base_scale * app.zoom_level;
            double disp_w = img_tex.width * scale;
            double disp_h = img_tex.height * scale;
            double img_x = (vp_w - disp_w) / 2.0 + app.pan_x;
            double img_y = (wl.height - disp_h) / 2.0 + app.pan_y;

            vk.draw_quad({(float)img_x, (float)img_y, (float)disp_w, (float)disp_h,
                          0, 0, 1, 1, 1, 1, 1, 1}, img_tex.desc_set);
        } else if (app.entries.empty()) {
            std::string msg = "No images";
            int tw = atlas.text_width(msg);
            draw_text(vk, atlas, atlas_tex.desc_set,
                      (vp_w - tw) / 2.0f, wl.height / 2.0f,
                      msg, 0.4f, 0.4f, 0.4f, 1.0f);
        }

        // === SIDEBAR ===
        // Background
        vk.draw_quad({(float)sidebar_x, 0, (float)SIDEBAR_WIDTH, (float)wl.height,
                      0, 0, 1, 1,
                      SIDEBAR_BG_R, SIDEBAR_BG_G, SIDEBAR_BG_B, 1.0f}, white_tex.desc_set);

        // Divider line (1px wide)
        vk.draw_quad({(float)sidebar_x, 0, 1, (float)wl.height,
                      0, 0, 1, 1,
                      0.3f, 0.3f, 0.3f, 1.0f}, white_tex.desc_set);

        // "History" header
        draw_text(vk, atlas, atlas_tex.desc_set,
                  sidebar_x + 8, 4, "History", 0.6f, 0.6f, 0.6f, 1.0f);

        // Entry list
        int header_h = atlas.line_height + 8;
        int max_label_chars = (SIDEBAR_WIDTH - 70) / (atlas.line_height / 2 + 1);
        if (max_label_chars < 4) max_label_chars = 4;

        for (int i = 0; i < (int)app.entries.size(); i++) {
            float row_y = header_h + i * atlas.line_height;
            if (row_y + atlas.line_height > wl.height) break;

            // Selection highlight
            if (i == app.selected_index) {
                vk.draw_quad({(float)sidebar_x + 1, row_y,
                              (float)SIDEBAR_WIDTH - 1, (float)atlas.line_height,
                              0, 0, 1, 1,
                              0.22f, 0.22f, 0.22f, 1.0f}, white_tex.desc_set);
            } else if (i == app.hovered_index) {
                vk.draw_quad({(float)sidebar_x + 1, row_y,
                              (float)SIDEBAR_WIDTH - 1, (float)atlas.line_height,
                              0, 0, 1, 1,
                              0.19f, 0.19f, 0.19f, 1.0f}, white_tex.desc_set);
            }

            auto& entry = app.entries[i];

            // Truncate label if needed
            std::string label = entry.label;
            if ((int)label.size() > max_label_chars)
                label = label.substr(0, max_label_chars - 1) + "~";

            // Selection indicator + label
            std::string prefix = (i == app.selected_index) ? "> " : "  ";
            float brightness = (i == app.selected_index) ? 1.0f : 0.8f;
            draw_text(vk, atlas, atlas_tex.desc_set,
                      sidebar_x + 6, row_y, prefix + label,
                      brightness, brightness, brightness, 1.0f);

            // Time right-aligned
            int time_w = atlas.text_width(entry.display_time);
            draw_text(vk, atlas, atlas_tex.desc_set,
                      sidebar_x + SIDEBAR_WIDTH - time_w - 8, row_y,
                      entry.display_time, 0.5f, 0.5f, 0.5f, 1.0f);
        }

        // === STATUS MESSAGE ===
        if (app.has_status()) {
            int tw = atlas.text_width(app.status_msg);
            float sx = vp_w - tw - 16;
            float sy = wl.height - atlas.line_height - 8;
            draw_text(vk, atlas, atlas_tex.desc_set,
                      sx, sy, app.status_msg, 0.3f, 0.9f, 0.3f, 1.0f);
        }

        vk.end_render_pass();
        vk.end_frame(img_idx);
    }

    // --- Cleanup ---
    vkDeviceWaitIdle(vk.device);
    if (img_tex.image) vk.destroy_texture(img_tex);
    vk.destroy_texture(atlas_tex);
    vk.destroy_texture(white_tex);
    watcher.destroy();
    vk.destroy();
    wl.destroy();
    return 0;
}
