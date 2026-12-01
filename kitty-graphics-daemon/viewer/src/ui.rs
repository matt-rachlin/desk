use ratatui::{
    layout::{Constraint, Layout, Rect},
    style::{Color, Modifier, Style},
    text::{Line, Span},
    widgets::{Block, Borders, List, ListItem, Padding, Paragraph},
    Frame,
};
use ratatui_image::{protocol::StatefulProtocol, StatefulImage};

use crate::app::App;
use crate::types::ImageEntry;

pub const SIDEBAR_WIDTH: u16 = 24;

pub fn draw(
    frame: &mut Frame,
    app: &mut App,
    image_state: &mut Option<StatefulProtocol>,
    render_rect: Option<Rect>,
) {
    let [main_area, sidebar_area] = Layout::horizontal([
        Constraint::Min(20),
        Constraint::Length(SIDEBAR_WIDTH),
    ])
    .areas(frame.area());

    draw_image(frame, main_area, &app, image_state, render_rect);
    draw_sidebar(frame, sidebar_area, app);
}

fn draw_image(
    frame: &mut Frame,
    area: Rect,
    app: &App,
    image_state: &mut Option<StatefulProtocol>,
    render_rect: Option<Rect>,
) {
    let block = Block::default()
        .borders(Borders::ALL)
        .title(" Image ")
        .padding(Padding::uniform(1));
    let inner = block.inner(area);
    frame.render_widget(block, area);

    if let (Some(state), Some(rel_rect)) = (image_state.as_mut(), render_rect) {
        let abs_rect = Rect::new(
            inner.x + rel_rect.x,
            inner.y + rel_rect.y,
            rel_rect.width.min(inner.width.saturating_sub(rel_rect.x)),
            rel_rect.height.min(inner.height.saturating_sub(rel_rect.y)),
        );
        if abs_rect.width > 0 && abs_rect.height > 0 {
            let image = StatefulImage::default();
            frame.render_stateful_widget(image, abs_rect, state);
        }
    } else if image_state.is_none() {
        let msg =
            Paragraph::new("No image selected").style(Style::default().fg(Color::DarkGray));
        frame.render_widget(msg, inner);
    }

    if let Some((msg, _)) = &app.status_msg {
        let msg_width = msg.len() as u16 + 2;
        if inner.width >= msg_width && inner.height > 0 {
            let x = inner.x + inner.width - msg_width;
            let y = inner.y + inner.height - 1;
            let status_area = Rect::new(x, y, msg_width, 1);
            let para = Paragraph::new(format!(" {} ", msg))
                .style(Style::default().fg(Color::Green));
            frame.render_widget(para, status_area);
        }
    }
}

fn draw_sidebar(frame: &mut Frame, area: ratatui::layout::Rect, app: &mut App) {
    let block = Block::default()
        .borders(Borders::ALL)
        .title(" History ");

    let selected = app.list_state.selected();
    let hovered = app.hovered_sidebar;

    let items: Vec<ListItem> = app
        .entries
        .iter()
        .enumerate()
        .map(|(i, entry)| {
            let mut item = sidebar_item(entry);
            if Some(i) == hovered && Some(i) != selected {
                item = item.style(Style::default().bg(Color::Rgb(50, 50, 50)));
            }
            item
        })
        .collect();

    let list = List::new(items)
        .block(block)
        .highlight_style(
            Style::default()
                .bg(Color::DarkGray)
                .add_modifier(Modifier::BOLD),
        )
        .highlight_symbol("▸ ");

    frame.render_stateful_widget(list, area, &mut app.list_state);
}

fn sidebar_item(entry: &ImageEntry) -> ListItem<'static> {
    let max_label = SIDEBAR_WIDTH as usize - 8;
    let label = if entry.label.len() > max_label {
        format!("{}…", &entry.label[..max_label - 1])
    } else {
        entry.label.clone()
    };
    let line = Line::from(vec![
        Span::raw(format!(
            "{:<width$}",
            label,
            width = SIDEBAR_WIDTH as usize - 8
        )),
        Span::styled(
            entry.display_time.clone(),
            Style::default().fg(Color::DarkGray),
        ),
    ]);
    ListItem::new(line)
}
