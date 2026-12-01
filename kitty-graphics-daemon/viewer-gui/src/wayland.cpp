#include "wayland.h"
#include "xdg-shell-client-protocol.h"
#include "xdg-decoration-client-protocol.h"
#include <linux/input-event-codes.h>
#include <cstring>
#include <cstdio>
#include <unistd.h>
#include <sys/mman.h>

// --- XDG WM Base listener ---

static void wm_base_ping(void* /*data*/, xdg_wm_base* wm_base, uint32_t serial) {
    xdg_wm_base_pong(wm_base, serial);
}

static const xdg_wm_base_listener wm_base_listener = {
    .ping = wm_base_ping,
};

// --- XDG Surface listener ---

static void xdg_surface_configure(void* data, xdg_surface* xdg_surface, uint32_t serial) {
    auto* state = static_cast<WaylandState*>(data);
    xdg_surface_ack_configure(xdg_surface, serial);
    state->configured = true;
    state->needs_redraw = true;
}

static const xdg_surface_listener xdg_surf_listener = {
    .configure = xdg_surface_configure,
};

// --- XDG Toplevel listener ---

static void toplevel_configure(void* data, xdg_toplevel* /*toplevel*/,
                               int32_t w, int32_t h, wl_array* /*states*/) {
    auto* state = static_cast<WaylandState*>(data);
    if (w > 0 && h > 0 && (w != state->width || h != state->height)) {
        state->width = w;
        state->height = h;
        state->needs_redraw = true;
        if (state->on_resize)
            state->on_resize(w, h);
    }
}

static void toplevel_close(void* data, xdg_toplevel* /*toplevel*/) {
    auto* state = static_cast<WaylandState*>(data);
    state->should_close = true;
}

static void toplevel_configure_bounds(void* /*data*/, xdg_toplevel* /*toplevel*/,
                                      int32_t /*w*/, int32_t /*h*/) {
}

static void toplevel_wm_capabilities(void* /*data*/, xdg_toplevel* /*toplevel*/,
                                     wl_array* /*caps*/) {
}

static const xdg_toplevel_listener toplevel_listener = {
    .configure = toplevel_configure,
    .close = toplevel_close,
    .configure_bounds = toplevel_configure_bounds,
    .wm_capabilities = toplevel_wm_capabilities,
};

// --- Pointer listener ---

static void pointer_enter(void* data, wl_pointer* /*pointer*/, uint32_t /*serial*/,
                          wl_surface* /*surface*/, wl_fixed_t sx, wl_fixed_t sy) {
    auto* state = static_cast<WaylandState*>(data);
    state->pointer_in_surface = true;
    state->pointer_x = wl_fixed_to_double(sx);
    state->pointer_y = wl_fixed_to_double(sy);
}

static void pointer_leave(void* data, wl_pointer* /*pointer*/, uint32_t /*serial*/,
                          wl_surface* /*surface*/) {
    auto* state = static_cast<WaylandState*>(data);
    state->pointer_in_surface = false;
}

static void pointer_motion(void* data, wl_pointer* /*pointer*/, uint32_t /*time*/,
                           wl_fixed_t sx, wl_fixed_t sy) {
    auto* state = static_cast<WaylandState*>(data);
    state->pointer_x = wl_fixed_to_double(sx);
    state->pointer_y = wl_fixed_to_double(sy);
    if (state->on_pointer_motion)
        state->on_pointer_motion(state->pointer_x, state->pointer_y);
}

static void pointer_button(void* data, wl_pointer* /*pointer*/, uint32_t /*serial*/,
                           uint32_t /*time*/, uint32_t button, uint32_t pressed) {
    auto* state = static_cast<WaylandState*>(data);
    if (state->on_pointer_button)
        state->on_pointer_button(button, pressed == WL_POINTER_BUTTON_STATE_PRESSED);
}

static void pointer_axis(void* data, wl_pointer* /*pointer*/, uint32_t /*time*/,
                         uint32_t axis, wl_fixed_t value) {
    auto* state = static_cast<WaylandState*>(data);
    if (axis == WL_POINTER_AXIS_VERTICAL_SCROLL && state->on_pointer_axis) {
        double v = wl_fixed_to_double(value);
        state->on_pointer_axis(0.0, v);
    }
}

static void pointer_frame(void* /*data*/, wl_pointer* /*pointer*/) {}
static void pointer_axis_source(void* /*data*/, wl_pointer* /*pointer*/, uint32_t /*source*/) {}
static void pointer_axis_stop(void* /*data*/, wl_pointer* /*pointer*/, uint32_t /*time*/, uint32_t /*axis*/) {}
static void pointer_axis_discrete(void* /*data*/, wl_pointer* /*pointer*/, uint32_t /*axis*/, int32_t /*discrete*/) {}
static void pointer_axis_value120(void* /*data*/, wl_pointer* /*pointer*/, uint32_t /*axis*/, int32_t /*value120*/) {}
static void pointer_axis_relative_direction(void* /*data*/, wl_pointer* /*pointer*/, uint32_t /*axis*/, uint32_t /*direction*/) {}

static const wl_pointer_listener pointer_listener = {
    .enter = pointer_enter,
    .leave = pointer_leave,
    .motion = pointer_motion,
    .button = pointer_button,
    .axis = pointer_axis,
    .frame = pointer_frame,
    .axis_source = pointer_axis_source,
    .axis_stop = pointer_axis_stop,
    .axis_discrete = pointer_axis_discrete,
    .axis_value120 = pointer_axis_value120,
    .axis_relative_direction = pointer_axis_relative_direction,
};

// --- Keyboard listener ---

static void keyboard_keymap(void* data, wl_keyboard* /*keyboard*/, uint32_t format,
                            int32_t fd, uint32_t size) {
    auto* state = static_cast<WaylandState*>(data);

    if (format != WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1) {
        close(fd);
        return;
    }

    char* map_str = static_cast<char*>(mmap(nullptr, size, PROT_READ, MAP_PRIVATE, fd, 0));
    if (map_str == MAP_FAILED) {
        close(fd);
        return;
    }

    if (state->xkb_kmap) {
        xkb_keymap_unref(state->xkb_kmap);
        state->xkb_kmap = nullptr;
    }
    if (state->xkb_st) {
        xkb_state_unref(state->xkb_st);
        state->xkb_st = nullptr;
    }

    state->xkb_kmap = xkb_keymap_new_from_string(
        state->xkb_ctx, map_str, XKB_KEYMAP_FORMAT_TEXT_V1, XKB_KEYMAP_COMPILE_NO_FLAGS);
    munmap(map_str, size);
    close(fd);

    if (state->xkb_kmap)
        state->xkb_st = xkb_state_new(state->xkb_kmap);
}

static void keyboard_enter(void* /*data*/, wl_keyboard* /*keyboard*/, uint32_t /*serial*/,
                           wl_surface* /*surface*/, wl_array* /*keys*/) {}

static void keyboard_leave(void* /*data*/, wl_keyboard* /*keyboard*/, uint32_t /*serial*/,
                           wl_surface* /*surface*/) {}

static void keyboard_key(void* data, wl_keyboard* /*keyboard*/, uint32_t /*serial*/,
                         uint32_t /*time*/, uint32_t key, uint32_t pressed) {
    auto* state = static_cast<WaylandState*>(data);
    uint32_t xkb_keycode = key + 8; // evdev to xkb offset
    if (state->on_key)
        state->on_key(xkb_keycode, pressed == WL_KEYBOARD_KEY_STATE_PRESSED);
}

static void keyboard_modifiers(void* data, wl_keyboard* /*keyboard*/, uint32_t /*serial*/,
                               uint32_t mods_depressed, uint32_t mods_latched,
                               uint32_t mods_locked, uint32_t group) {
    auto* state = static_cast<WaylandState*>(data);
    if (state->xkb_st)
        xkb_state_update_mask(state->xkb_st, mods_depressed, mods_latched, mods_locked, 0, 0, group);
}

static void keyboard_repeat_info(void* /*data*/, wl_keyboard* /*keyboard*/,
                                 int32_t /*rate*/, int32_t /*delay*/) {}

static const wl_keyboard_listener keyboard_listener = {
    .keymap = keyboard_keymap,
    .enter = keyboard_enter,
    .leave = keyboard_leave,
    .key = keyboard_key,
    .modifiers = keyboard_modifiers,
    .repeat_info = keyboard_repeat_info,
};

// --- Seat listener ---

static void seat_capabilities(void* data, wl_seat* seat, uint32_t caps) {
    auto* state = static_cast<WaylandState*>(data);

    if ((caps & WL_SEAT_CAPABILITY_POINTER) && !state->pointer) {
        state->pointer = wl_seat_get_pointer(seat);
        wl_pointer_add_listener(state->pointer, &pointer_listener, state);
    }
    if ((caps & WL_SEAT_CAPABILITY_KEYBOARD) && !state->keyboard) {
        state->keyboard = wl_seat_get_keyboard(seat);
        wl_keyboard_add_listener(state->keyboard, &keyboard_listener, state);
    }
}

static void seat_name(void* /*data*/, wl_seat* /*seat*/, const char* /*name*/) {}

static const wl_seat_listener seat_listener = {
    .capabilities = seat_capabilities,
    .name = seat_name,
};

// --- Registry listener ---

static void registry_global(void* data, wl_registry* registry, uint32_t name,
                            const char* interface, uint32_t version) {
    auto* state = static_cast<WaylandState*>(data);

    if (std::strcmp(interface, wl_compositor_interface.name) == 0) {
        state->compositor = static_cast<wl_compositor*>(
            wl_registry_bind(registry, name, &wl_compositor_interface, 4));
    } else if (std::strcmp(interface, wl_seat_interface.name) == 0) {
        state->seat = static_cast<wl_seat*>(
            wl_registry_bind(registry, name, &wl_seat_interface, 5));
        wl_seat_add_listener(state->seat, &seat_listener, state);
    } else if (std::strcmp(interface, xdg_wm_base_interface.name) == 0) {
        state->wm_base = static_cast<xdg_wm_base*>(
            wl_registry_bind(registry, name, &xdg_wm_base_interface, 2));
        xdg_wm_base_add_listener(state->wm_base, &wm_base_listener, state);
    } else if (std::strcmp(interface, zxdg_decoration_manager_v1_interface.name) == 0) {
        state->deco_manager = static_cast<zxdg_decoration_manager_v1*>(
            wl_registry_bind(registry, name, &zxdg_decoration_manager_v1_interface, 1));
    }
    (void)version;
}

static void registry_global_remove(void* /*data*/, wl_registry* /*registry*/, uint32_t /*name*/) {}

static const wl_registry_listener registry_listener = {
    .global = registry_global,
    .global_remove = registry_global_remove,
};

// --- WaylandState methods ---

bool WaylandState::init() {
    display = wl_display_connect(nullptr);
    if (!display) {
        std::fprintf(stderr, "Failed to connect to Wayland display\n");
        return false;
    }

    xkb_ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    if (!xkb_ctx) {
        std::fprintf(stderr, "Failed to create xkb context\n");
        destroy();
        return false;
    }

    registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &registry_listener, this);
    wl_display_roundtrip(display);

    if (!compositor) {
        std::fprintf(stderr, "Missing wl_compositor\n");
        destroy();
        return false;
    }
    if (!wm_base) {
        std::fprintf(stderr, "Missing xdg_wm_base\n");
        destroy();
        return false;
    }
    if (!seat) {
        std::fprintf(stderr, "Missing wl_seat\n");
        destroy();
        return false;
    }

    // Create surface
    surface = wl_compositor_create_surface(compositor);
    xdg_surf = xdg_wm_base_get_xdg_surface(wm_base, surface);
    xdg_surface_add_listener(xdg_surf, &xdg_surf_listener, this);

    toplevel = xdg_surface_get_toplevel(xdg_surf);
    xdg_toplevel_add_listener(toplevel, &toplevel_listener, this);
    xdg_toplevel_set_title(toplevel, "kgd");
    xdg_toplevel_set_app_id(toplevel, "kgview-gui");
    xdg_toplevel_set_min_size(toplevel, 400, 300);

    // Request server-side decorations if available
    if (deco_manager) {
        toplevel_deco = zxdg_decoration_manager_v1_get_toplevel_decoration(deco_manager, toplevel);
        zxdg_toplevel_decoration_v1_set_mode(toplevel_deco,
            ZXDG_TOPLEVEL_DECORATION_V1_MODE_SERVER_SIDE);
    }

    wl_surface_commit(surface);
    wl_display_roundtrip(display);

    return true;
}

void WaylandState::destroy() {
    if (toplevel_deco) {
        zxdg_toplevel_decoration_v1_destroy(toplevel_deco);
        toplevel_deco = nullptr;
    }
    if (deco_manager) {
        zxdg_decoration_manager_v1_destroy(deco_manager);
        deco_manager = nullptr;
    }
    if (toplevel) {
        xdg_toplevel_destroy(toplevel);
        toplevel = nullptr;
    }
    if (xdg_surf) {
        xdg_surface_destroy(xdg_surf);
        xdg_surf = nullptr;
    }
    if (surface) {
        wl_surface_destroy(surface);
        surface = nullptr;
    }
    if (pointer) {
        wl_pointer_release(pointer);
        pointer = nullptr;
    }
    if (keyboard) {
        wl_keyboard_release(keyboard);
        keyboard = nullptr;
    }
    if (xkb_st) {
        xkb_state_unref(xkb_st);
        xkb_st = nullptr;
    }
    if (xkb_kmap) {
        xkb_keymap_unref(xkb_kmap);
        xkb_kmap = nullptr;
    }
    if (xkb_ctx) {
        xkb_context_unref(xkb_ctx);
        xkb_ctx = nullptr;
    }
    if (seat) {
        wl_seat_release(seat);
        seat = nullptr;
    }
    if (wm_base) {
        xdg_wm_base_destroy(wm_base);
        wm_base = nullptr;
    }
    if (compositor) {
        wl_compositor_destroy(compositor);
        compositor = nullptr;
    }
    if (registry) {
        wl_registry_destroy(registry);
        registry = nullptr;
    }
    if (display) {
        wl_display_disconnect(display);
        display = nullptr;
    }
}

int WaylandState::get_fd() const {
    return wl_display_get_fd(display);
}

void WaylandState::dispatch() {
    wl_display_dispatch(display);
}

void WaylandState::flush() {
    wl_display_flush(display);
}

void WaylandState::roundtrip() {
    wl_display_roundtrip(display);
}
