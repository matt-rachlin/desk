# Multi-Filetype Viewer Design

## Goal

Extend kgd from an image-only viewer to a multi-filetype viewer. Add markdown document display and image zoom. Change input bindings so mouse wheel acts on content (zoom/scroll) and arrow keys navigate history.

## Architecture

Extend the existing filesystem-based communication. Same shared directory, same `<unix_ms>-<slug>.<ext>` naming convention. File extension determines content type. No new IPC or directory structure changes.

## Data Model

`ImageEntry` becomes `ViewerEntry` with a `ContentType` enum:

```rust
enum ContentType {
    Image,    // .png, .jpg, .jpeg
    Markdown, // .md
}

struct ViewerEntry {
    path: PathBuf,
    label: String,
    timestamp_ms: u64,
    display_time: String,
    content_type: ContentType,
}
```

## Daemon Changes

- Add `markdown` render type: accepts a `file` path, copies the `.md` file to the shared directory with the standard naming convention.
- CLI: add `--markdown-file <path>` option to `kgctl send`.
- No inline markdown text support.

## Viewer Changes

### Input Handling

| Input | Old | New |
|-------|-----|-----|
| Arrow Up/Down | (none) | Change history selection |
| j/k | Change history selection | Change history selection (kept) |
| Mouse wheel | (none) | Image: zoom in/out. Markdown: scroll content |
| `0` | (none) | Reset image zoom to fit-to-screen |
| g/G | Jump newest/oldest | Kept |
| q | Quit | Kept |

### Image Zoom

- `zoom_level: f32` on app state, default 1.0, range 0.25–4.0.
- Mouse wheel up = zoom in, down = zoom out.
- `center_image_area` scales image dimensions by zoom factor.
- Zoomed images stay centered (no pan).
- Zoom resets on entry change. `0` key resets to 1.0.

### Markdown Rendering

- Parse with `pulldown-cmark`.
- Render to styled ratatui `Paragraph` widget.
- Styling: bold/colored headers (h1 brightest, h6 dimmest), code blocks with background color, inline code highlighted, bold/italic, indented lists with markers, links as `text (url)`, blockquotes with vertical bar prefix.
- Scrollable via mouse wheel. Scroll offset resets on entry change.
- Read-only, not editable.

### Main Display Area

Context-sensitive based on selected entry's `ContentType`:
- **Image:** Kitty graphics protocol via ratatui-image + zoom.
- **Markdown:** Styled scrollable Paragraph widget.

### Watcher Changes

Accept `.md` files in addition to `.png`/`.jpg`/`.jpeg`.

### Sidebar

Unified chronological timeline. Small type indicator per entry (e.g., icon or prefix) to distinguish images from documents.
