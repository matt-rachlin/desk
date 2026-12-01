#pragma once

#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>
#include <cstdint>
#include <functional>
#include <string>

struct xdg_wm_base;
struct xdg_surface;
struct xdg_toplevel;
struct zxdg_decoration_manager_v1;
struct zxdg_toplevel_decoration_v1;

struct WaylandState {
    // Core globals
    wl_display* display = nullptr;
    wl_registry* registry = nullptr;
    wl_compositor* compositor = nullptr;
    wl_seat* seat = nullptr;
    wl_surface* surface = nullptr;
    wl_pointer* pointer = nullptr;
    wl_keyboard* keyboard = nullptr;

    // XDG shell
    xdg_wm_base* wm_base = nullptr;
    struct xdg_surface* xdg_surf = nullptr;
    xdg_toplevel* toplevel = nullptr;

    // Decoration
    zxdg_decoration_manager_v1* deco_manager = nullptr;
    zxdg_toplevel_decoration_v1* toplevel_deco = nullptr;

    // Keyboard
    xkb_context* xkb_ctx = nullptr;
    struct xkb_keymap* xkb_kmap = nullptr;
    struct xkb_state* xkb_st = nullptr;

    // Window state
    int width = 900;
    int height = 600;
    bool configured = false;
    bool should_close = false;
    bool needs_redraw = true;

    // Pointer state
    double pointer_x = 0;
    double pointer_y = 0;
    bool pointer_in_surface = false;

    // Callbacks
    std::function<void(int w, int h)> on_resize;
    std::function<void(uint32_t key, bool pressed)> on_key;
    std::function<void(double x, double y)> on_pointer_motion;
    std::function<void(uint32_t button, bool pressed)> on_pointer_button;
    std::function<void(double dx, double dy)> on_pointer_axis;

    bool init();
    void destroy();
    int get_fd() const;
    void dispatch();
    void flush();
    void roundtrip();
};
