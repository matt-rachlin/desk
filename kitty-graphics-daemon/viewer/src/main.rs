mod app;
mod config;
mod types;
mod ui;
mod watcher;

use std::io;
use std::path::PathBuf;
use std::sync::mpsc;
use std::time::Duration;

use anyhow::Result;
use clap::Parser;
use crossterm::{
    event::{self, DisableMouseCapture, EnableMouseCapture, Event, KeyCode, KeyEventKind, MouseButton, MouseEventKind},
    execute,
    terminal::{disable_raw_mode, enable_raw_mode, EnterAlternateScreen, LeaveAlternateScreen},
};
use ratatui::backend::CrosstermBackend;
use ratatui::layout::Rect;
use ratatui::Terminal;
use ratatui_image::picker::Picker;
use ratatui_image::protocol::StatefulProtocol;

use app::App;
use watcher::ImageWatcher;

#[derive(Parser)]
#[command(name = "kgview", about = "kgd — image viewer")]
struct Cli {
    /// Image directory to watch
    #[arg(long)]
    dir: Option<PathBuf>,
}

fn main() -> Result<()> {
    let cli = Cli::parse();
    let image_dir = cli.dir.unwrap_or_else(config::image_dir);

    let picker = Picker::from_query_stdio()?;

    enable_raw_mode()?;
    let mut stdout = io::stdout();
    execute!(stdout, EnterAlternateScreen, EnableMouseCapture)?;
    let backend = CrosstermBackend::new(stdout);
    let mut terminal = Terminal::new(backend)?;

    let result = run(&mut terminal, image_dir, picker);

    disable_raw_mode()?;
    execute!(terminal.backend_mut(), DisableMouseCapture, LeaveAlternateScreen)?;
    terminal.show_cursor()?;

    result
}

/// Compute the visible portion of the image and where to render it.
///
/// The image is positioned at its centered location plus `pan` offset (in cells).
/// At zoom 1.0 the image fits the viewport. At higher zoom the image overflows
/// and only the visible intersection with the viewport is cropped and returned.
///
/// Returns `(protocol_state, render_rect_relative_to_viewport)`.
fn compute_view(
    orig: &image::DynamicImage,
    zoom: f32,
    pan: (f64, f64),
    vp_w: u16,
    vp_h: u16,
    font_size: (u16, u16),
    picker: &Picker,
) -> Option<(StatefulProtocol, Rect)> {
    if vp_w == 0 || vp_h == 0 || font_size.0 == 0 || font_size.1 == 0 {
        return None;
    }

    let (img_w, img_h) = (orig.width() as f64, orig.height() as f64);
    let (fw, fh) = (font_size.0 as f64, font_size.1 as f64);

    // Base scale: fit image to viewport without upscaling
    let vp_px_w = vp_w as f64 * fw;
    let vp_px_h = vp_h as f64 * fh;
    let base_scale = (vp_px_w / img_w).min(vp_px_h / img_h).min(1.0);
    let scale = base_scale * zoom as f64;

    // Display size of full image in terminal cells
    let disp_w = img_w * scale / fw;
    let disp_h = img_h * scale / fh;

    // Image top-left in viewport cells (centered + pan offset)
    let img_x = (vp_w as f64 - disp_w) / 2.0 + pan.0;
    let img_y = (vp_h as f64 - disp_h) / 2.0 + pan.1;

    // Visible intersection with viewport [0, vp_w) x [0, vp_h)
    let vis_x1 = img_x.max(0.0);
    let vis_y1 = img_y.max(0.0);
    let vis_x2 = (img_x + disp_w).min(vp_w as f64);
    let vis_y2 = (img_y + disp_h).min(vp_h as f64);
    let vis_w = vis_x2 - vis_x1;
    let vis_h = vis_y2 - vis_y1;

    if vis_w < 0.5 || vis_h < 0.5 {
        return None; // entirely off-screen
    }

    // Map visible viewport region back to source image pixels
    let src_x = ((vis_x1 - img_x) / disp_w * img_w).max(0.0);
    let src_y = ((vis_y1 - img_y) / disp_h * img_h).max(0.0);
    let src_w = (vis_w / disp_w * img_w).ceil().max(1.0);
    let src_h = (vis_h / disp_h * img_h).ceil().max(1.0);

    let sx = (src_x as u32).min(orig.width().saturating_sub(1));
    let sy = (src_y as u32).min(orig.height().saturating_sub(1));
    let sw = (src_w as u32).min(orig.width() - sx).max(1);
    let sh = (src_h as u32).min(orig.height() - sy).max(1);

    let cropped = orig.crop_imm(sx, sy, sw, sh);

    // Resize cropped region to fill the visible cell area
    let target_px_w = (vis_w * fw).round().max(1.0) as u32;
    let target_px_h = (vis_h * fh).round().max(1.0) as u32;

    let output = if target_px_w != cropped.width() || target_px_h != cropped.height() {
        cropped.resize_exact(target_px_w, target_px_h, image::imageops::FilterType::Triangle)
    } else {
        cropped
    };

    let state = picker.new_resize_protocol(output);
    let rect = Rect::new(
        vis_x1.round() as u16,
        vis_y1.round() as u16,
        vis_w.ceil() as u16,
        vis_h.ceil() as u16,
    );

    Some((state, rect))
}

/// Adjust pan offset so the image point under the cursor stays fixed after zoom.
fn zoom_at_cursor(
    pan: &mut (f64, f64),
    old_zoom: f32,
    new_zoom: f32,
    cursor_vp: (f64, f64),
    img_w: f64,
    img_h: f64,
    vp_w: f64,
    vp_h: f64,
    fw: f64,
    fh: f64,
    base_scale: f64,
) {
    let old_scale = base_scale * old_zoom as f64;
    let new_scale = base_scale * new_zoom as f64;

    let old_disp_w = img_w * old_scale / fw;
    let old_disp_h = img_h * old_scale / fh;
    let new_disp_w = img_w * new_scale / fw;
    let new_disp_h = img_h * new_scale / fh;

    // Image top-left before zoom
    let old_img_x = (vp_w - old_disp_w) / 2.0 + pan.0;
    let old_img_y = (vp_h - old_disp_h) / 2.0 + pan.1;

    // Cursor's fractional position within the displayed image
    let fx = (cursor_vp.0 - old_img_x) / old_disp_w;
    let fy = (cursor_vp.1 - old_img_y) / old_disp_h;

    // New pan so cursor fraction maps to same screen position
    pan.0 = cursor_vp.0 - fx * new_disp_w - (vp_w - new_disp_w) / 2.0;
    pan.1 = cursor_vp.1 - fy * new_disp_h - (vp_h - new_disp_h) / 2.0;
}

fn run(terminal: &mut Terminal<CrosstermBackend<io::Stdout>>, image_dir: PathBuf, picker: Picker) -> Result<()> {
    let (watch_tx, watch_rx) = mpsc::channel();
    let _watcher = ImageWatcher::new(&image_dir, watch_tx)?;

    let mut app = App::new(image_dir, watch_rx);
    let font_size = picker.font_size();

    let mut loaded_path: Option<PathBuf> = None;
    let mut image_state: Option<StatefulProtocol> = None;
    let mut render_rect: Option<Rect> = None;
    let mut original_image: Option<image::DynamicImage> = None;

    let mut last_zoom: f32 = 1.0;
    let mut last_pan: (f64, f64) = (0.0, 0.0);
    let mut last_term_size: (u16, u16) = (0, 0);
    let mut drag_last: Option<(u16, u16)> = None;

    loop {
        app.poll_watch_events();
        app.clear_expired_status();

        // Load image if selection changed
        let selected_path = app.selected_entry().map(|e| e.path.clone());
        if selected_path != loaded_path {
            app.reset_zoom();
            drag_last = None;

            let decoded = selected_path.as_ref().and_then(|path| {
                image::ImageReader::open(path)
                    .ok()
                    .and_then(|r| r.decode().ok())
            });
            if let Some(ref orig) = decoded {
                let term = terminal.size()?;
                let inner_w = term.width.saturating_sub(ui::SIDEBAR_WIDTH + 4);
                let inner_h = term.height.saturating_sub(4);
                if let Some((state, rect)) = compute_view(orig, app.zoom_level, app.pan_offset, inner_w, inner_h, font_size, &picker) {
                    image_state = Some(state);
                    render_rect = Some(rect);
                } else {
                    image_state = None;
                    render_rect = None;
                }
            } else {
                image_state = None;
                render_rect = None;
            }
            original_image = decoded;
            loaded_path = selected_path;
            last_zoom = app.zoom_level;
            last_pan = app.pan_offset;
        }

        // Recompute when zoom, pan, or terminal size changed
        let term = terminal.size()?;
        let term_size = (term.width, term.height);
        if app.zoom_level != last_zoom
            || app.pan_offset.0 != last_pan.0
            || app.pan_offset.1 != last_pan.1
            || term_size != last_term_size
        {
            if let Some(ref orig) = original_image {
                let inner_w = term.width.saturating_sub(ui::SIDEBAR_WIDTH + 4);
                let inner_h = term.height.saturating_sub(4);
                if let Some((state, rect)) = compute_view(orig, app.zoom_level, app.pan_offset, inner_w, inner_h, font_size, &picker) {
                    image_state = Some(state);
                    render_rect = Some(rect);
                } else {
                    image_state = None;
                    render_rect = None;
                }
            }
            last_zoom = app.zoom_level;
            last_pan = app.pan_offset;
            last_term_size = term_size;
        }

        // Draw
        terminal.draw(|frame| {
            ui::draw(frame, &mut app, &mut image_state, render_rect);
        })?;

        // Handle input — drain all pending events for responsiveness
        if event::poll(Duration::from_millis(100))? {
            loop {
                let ev = event::read()?;
                let sidebar_x = term.width.saturating_sub(ui::SIDEBAR_WIDTH);

                match ev {
                    Event::Key(key) if key.kind == KeyEventKind::Press => match key.code {
                        KeyCode::Char('q') => app.should_quit = true,
                        KeyCode::Char('j') | KeyCode::Down => app.select_next(),
                        KeyCode::Char('k') | KeyCode::Up => app.select_previous(),
                        KeyCode::Char('g') => app.select_newest(),
                        KeyCode::Char('G') => app.select_oldest(),
                        KeyCode::Char('0') => app.reset_zoom(),
                        _ => {}
                    },
                    Event::Mouse(mouse) => {
                        let in_sidebar = mouse.column >= sidebar_x;

                        match mouse.kind {
                            MouseEventKind::Moved => {
                                if in_sidebar {
                                    app.hovered_sidebar = app.sidebar_index_at(mouse.row, 0, term.height);
                                } else {
                                    app.hovered_sidebar = None;
                                }
                            }
                            MouseEventKind::Down(MouseButton::Right) => {
                                if !in_sidebar && app.selected_entry().is_some() {
                                    let _ = app.copy_image_to_clipboard();
                                }
                            }
                            MouseEventKind::Down(MouseButton::Left) => {
                                if in_sidebar {
                                    if let Some(idx) = app.sidebar_index_at(mouse.row, 0, term.height) {
                                        app.list_state.select(Some(idx));
                                    }
                                } else {
                                    drag_last = Some((mouse.column, mouse.row));
                                }
                            }
                            MouseEventKind::Drag(MouseButton::Left) => {
                                if let Some((lx, ly)) = drag_last {
                                    let dx = mouse.column as f64 - lx as f64;
                                    let dy = mouse.row as f64 - ly as f64;
                                    app.pan_offset.0 += dx;
                                    app.pan_offset.1 += dy;
                                    drag_last = Some((mouse.column, mouse.row));
                                }
                            }
                            MouseEventKind::Up(MouseButton::Left) => {
                                drag_last = None;
                            }
                            MouseEventKind::ScrollUp | MouseEventKind::ScrollDown => {
                                if let Some(ref orig) = original_image {
                                    let old_zoom = app.zoom_level;
                                    if matches!(mouse.kind, MouseEventKind::ScrollUp) {
                                        app.zoom_in();
                                    } else {
                                        app.zoom_out();
                                    }

                                    let inner_w = term.width.saturating_sub(ui::SIDEBAR_WIDTH + 4);
                                    let inner_h = term.height.saturating_sub(4);
                                    let (fw, fh) = (font_size.0 as f64, font_size.1 as f64);
                                    let vp_px_w = inner_w as f64 * fw;
                                    let vp_px_h = inner_h as f64 * fh;

                                    if vp_px_w > 0.0 && vp_px_h > 0.0 {
                                        let base_scale = (vp_px_w / orig.width() as f64)
                                            .min(vp_px_h / orig.height() as f64)
                                            .min(1.0);

                                        // Cursor position in viewport cells
                                        // Inner area starts at (2, 2) due to border + padding
                                        let cursor_vp = (
                                            mouse.column as f64 - 2.0,
                                            mouse.row as f64 - 2.0,
                                        );

                                        zoom_at_cursor(
                                            &mut app.pan_offset,
                                            old_zoom,
                                            app.zoom_level,
                                            cursor_vp,
                                            orig.width() as f64,
                                            orig.height() as f64,
                                            inner_w as f64,
                                            inner_h as f64,
                                            fw, fh,
                                            base_scale,
                                        );
                                    }
                                }
                            }
                            _ => {}
                        }
                    }
                    _ => {}
                }

                if !event::poll(Duration::ZERO)? {
                    break;
                }
            }
        }

        if app.should_quit {
            break;
        }
    }

    Ok(())
}
