# GUI Viewer Design — Wayland + Vulkan C++ Application

**Date:** 2026-03-01
**Status:** Approved

## Goal

Build a standalone C++ GUI application (`kgview-gui`) as an alternative to the Rust TUI viewer. Full feature parity with better UX: native image quality, smooth zoom/pan, no terminal protocol limitations.

## Stack

| Component | Technology |
|-----------|-----------|
| Windowing | libwayland-client + xdg-shell |
| Rendering | Vulkan |
| Text | FreeType → glyph atlas texture |
| Image decode | stb_image (header-only, PNG/JPEG) |
| File watching | inotify |
| Keyboard | libxkbcommon |
| Clipboard | wl_data_device_manager (native Wayland) |
| Build | CMake + Ninja |

## Architecture

Single C++ process. Wayland surface with Vulkan rendering. Two-pane layout matching the TUI:

- **Left pane:** Image viewport — full quality, zoom/pan via Vulkan transform
- **Right pane:** Sidebar — scrollable image list with labels + timestamps
- **Divider:** Vertical line between panes

### Rendering Pipeline

Single Vulkan render pass drawing textured quads:

1. Clear to dark background (~RGB(30, 30, 30))
2. Sidebar background quad
3. Selected item highlight quad (dark gray)
4. Hovered item highlight quad (slightly lighter)
5. Sidebar text quads (glyph atlas sampling)
6. Divider line
7. Image viewport quad (image texture, zoom/pan transform matrix)
8. Status text overlay (transient, e.g., "Copied.")

**Shaders:** One vertex + one fragment shader. Vertex transforms quads by orthographic MVP. Fragment samples texture with tint color uniform (for text coloring, highlight backgrounds, image).

**Image handling:**
- Decode PNG/JPEG to RGBA8 on CPU via stb_image
- Upload via Vulkan staging buffer → device-local image
- Linear sampler for smooth zoom
- Replace texture on selection change

**Text rendering:**
- FreeType rasterizes glyphs at startup → packed into 512×512 atlas texture
- Text drawn as textured quads with UV lookup into atlas
- System monospace font (or bundled fallback)

## Layout

```
┌──────────────────────────────┬────────────────────────┐
│                              │ History                │
│                              │                        │
│         Image Viewport       │ ▸ auth flow     14:32  │
│    (zoom/pan, full quality)  │   diagram       14:28  │
│                              │   schema        14:15  │
│                              │   ...                  │
│                              │                        │
│              [status msg]    │                        │
└──────────────────────────────┴────────────────────────┘
```

- Sidebar width: ~200px (scales with DPI)
- Image viewport: remaining width
- Minimum window: 400×300

## Interactions

### Keyboard

| Key | Action |
|-----|--------|
| q | Quit |
| j / ↓ | Select next image |
| k / ↑ | Select previous image |
| g | Jump to newest |
| G | Jump to oldest |
| 0 | Reset zoom (1.0) and pan (0, 0) |

### Mouse

| Action | Behavior |
|--------|----------|
| Left-click (sidebar) | Select image at row |
| Left-click + drag (viewport) | Pan image |
| Right-click (viewport) | Copy image to Wayland clipboard |
| Scroll wheel (viewport) | Zoom at cursor position |
| Mouse move (sidebar) | Hover highlight |

### Zoom/Pan Math

Same algorithm as TUI viewer:
- Base scale: `min(viewport_w / img_w, viewport_h / img_h, 1.0)` (fit without upscale)
- Effective scale: `base_scale * zoom_level`
- Zoom range: 0.25× to 10.0×, step factor 1.2×
- Zoom-at-cursor: adjust pan offset so image point under cursor stays fixed
- Pan in pixel coordinates (simpler than TUI's cell-based math)

## Wayland Integration

- `xdg_toplevel` with title "kgd", app_id "kgview-gui"
- Server-side decorations via `zxdg_decoration_manager_v1`
- `VkSurfaceKHR` via `vkCreateWaylandSurfaceKHR`
- Swapchain: `VK_PRESENT_MODE_FIFO` (vsync)
- Resize: recreate swapchain on `xdg_surface::configure`
- Input: `wl_pointer` (motion/button/axis), `wl_keyboard` (xkbcommon keymap)
- Clipboard: `wl_data_source` with `image/png` MIME type on right-click

## Data Flow

**Image directory watching:**
- `inotify` on `/run/user/$UID/kgd/images/`
- Watch `IN_CREATE` and `IN_DELETE`
- Filter to `.png`, `.jpg`, `.jpeg`
- Parse filenames: `<unix_ms>-<label_slug>.png`
- Maintain sorted `std::vector<ImageEntry>`

**On new image:**
- Parse entry, insert in sorted position
- Auto-select newest, reset zoom/pan
- Decode and upload to Vulkan

**On removed image:**
- Remove from list, adjust selection

**Event loop:**
- `poll()` on Wayland fd + inotify fd
- Process Wayland events (input, resize, close)
- Process inotify events (create, delete)
- Re-render when state changes (no busy loop — event-driven)

## Project Structure

```
viewer-gui/
├── CMakeLists.txt
├── src/
│   ├── main.cpp              # Entry point, event loop
│   ├── app.h / app.cpp       # App state, image list, selection
│   ├── wayland.h / .cpp      # Wayland client, input handling
│   ├── vulkan.h / .cpp       # Vulkan init, pipeline, rendering
│   ├── text.h / .cpp         # FreeType glyph atlas, text layout
│   ├── image.h / .cpp        # PNG/JPEG decode, texture upload
│   ├── watcher.h / .cpp      # inotify directory watcher
│   └── types.h               # ImageEntry, ViewState structs
├── shaders/
│   ├── quad.vert
│   └── quad.frag
└── resources/
    └── (system font path configured at build time)
```

## Dependencies (Fedora packages)

- `vulkan-headers`, `vulkan-loader-devel`
- `wayland-devel`, `wayland-protocols-devel`
- `libxkbcommon-devel`
- `freetype-devel`
- stb_image: vendored header-only

## Build & Integration

```bash
# Build
cmake -B build -G Ninja
cmake --build build

# Justfile additions
just gui          # build + run
just gui-build    # build only
just gui-install  # install to ~/.local/bin as kgview-gui
```

## Non-Goals

- No config file (hardcoded defaults, CLI --dir override only)
- No daemon push protocol (inotify is sufficient)
- No multiple windows or tabs
- No video or animated image support
