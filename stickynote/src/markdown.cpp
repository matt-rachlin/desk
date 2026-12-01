#include "markdown.h"
#include <cmark.h>
#include <cstring>

static bool g_rendering = false;

bool markdown_is_rendering() {
    return g_rendering;
}

void markdown_init(GtkTextBuffer *buffer) {
    // Headers
    gtk_text_buffer_create_tag(buffer, "h1",
        "weight", PANGO_WEIGHT_BOLD,
        "scale", 1.6,
        nullptr);
    gtk_text_buffer_create_tag(buffer, "h2",
        "weight", PANGO_WEIGHT_BOLD,
        "scale", 1.3,
        nullptr);
    gtk_text_buffer_create_tag(buffer, "h3",
        "weight", PANGO_WEIGHT_BOLD,
        "scale", 1.1,
        nullptr);
    gtk_text_buffer_create_tag(buffer, "h4",
        "weight", PANGO_WEIGHT_BOLD,
        nullptr);
    gtk_text_buffer_create_tag(buffer, "h5",
        "weight", PANGO_WEIGHT_BOLD,
        nullptr);
    gtk_text_buffer_create_tag(buffer, "h6",
        "weight", PANGO_WEIGHT_BOLD,
        nullptr);

    // Inline
    gtk_text_buffer_create_tag(buffer, "bold",
        "weight", PANGO_WEIGHT_BOLD,
        nullptr);
    gtk_text_buffer_create_tag(buffer, "italic",
        "style", PANGO_STYLE_ITALIC,
        nullptr);
    gtk_text_buffer_create_tag(buffer, "strikethrough",
        "strikethrough", TRUE,
        nullptr);
    gtk_text_buffer_create_tag(buffer, "code_inline",
        "family", "monospace",
        "background", "rgba(0,0,0,0.08)",
        nullptr);
    gtk_text_buffer_create_tag(buffer, "link",
        "foreground", "#1a5fb4",
        "underline", PANGO_UNDERLINE_SINGLE,
        nullptr);

    // Block
    gtk_text_buffer_create_tag(buffer, "code_block",
        "family", "monospace",
        "background", "rgba(0,0,0,0.06)",
        "paragraph-background", "rgba(0,0,0,0.06)",
        nullptr);
    gtk_text_buffer_create_tag(buffer, "blockquote",
        "left-margin", 40,
        "foreground", "#555555",
        "style", PANGO_STYLE_ITALIC,
        nullptr);
    gtk_text_buffer_create_tag(buffer, "list_item",
        "left-margin", 24,
        nullptr);
    gtk_text_buffer_create_tag(buffer, "hrule",
        "justification", GTK_JUSTIFY_CENTER,
        "foreground", "#888888",
        nullptr);

    // Hidden tag for concealing markdown syntax markers
    gtk_text_buffer_create_tag(buffer, "hidden",
        "invisible", TRUE,
        nullptr);
}

// Apply a tag to a byte-offset range, but skip any characters on skip_line
static void apply_tag_range(GtkTextBuffer *buffer, const char *tag_name,
                            int start_offset, int end_offset, int skip_line) {
    GtkTextIter start, end;
    gtk_text_buffer_get_iter_at_offset(buffer, &start, start_offset);
    gtk_text_buffer_get_iter_at_offset(buffer, &end, end_offset);

    if (skip_line < 0) {
        gtk_text_buffer_apply_tag_by_name(buffer, tag_name, &start, &end);
        return;
    }

    int start_line = gtk_text_iter_get_line(&start);
    int end_line = gtk_text_iter_get_line(&end);

    if (skip_line < start_line || skip_line > end_line) {
        gtk_text_buffer_apply_tag_by_name(buffer, tag_name, &start, &end);
    } else {
        if (start_line < skip_line) {
            GtkTextIter skip_start;
            gtk_text_buffer_get_iter_at_line(buffer, &skip_start, skip_line);
            gtk_text_buffer_apply_tag_by_name(buffer, tag_name, &start, &skip_start);
        }
        if (end_line > skip_line) {
            GtkTextIter skip_end;
            gtk_text_buffer_get_iter_at_line(buffer, &skip_end, skip_line);
            if (!gtk_text_iter_ends_line(&skip_end))
                gtk_text_iter_forward_to_line_end(&skip_end);
            gtk_text_iter_forward_char(&skip_end);
            gtk_text_buffer_apply_tag_by_name(buffer, tag_name, &skip_end, &end);
        }
    }
}

static void walk_and_tag(GtkTextBuffer *buffer, cmark_node *root, int skip_line) {
    cmark_iter *iter = cmark_iter_new(root);
    cmark_event_type ev;

    while ((ev = cmark_iter_next(iter)) != CMARK_EVENT_DONE) {
        cmark_node *node = cmark_iter_get_node(iter);
        cmark_node_type type = cmark_node_get_type(node);

        if (ev != CMARK_EVENT_ENTER) continue;

        int start_line = cmark_node_get_start_line(node) - 1;
        int end_line = cmark_node_get_end_line(node) - 1;
        int start_col = cmark_node_get_start_column(node) - 1;
        int end_col = cmark_node_get_end_column(node);

        GtkTextIter tag_start, tag_end;
        const char *tag_name = nullptr;

        switch (type) {
        case CMARK_NODE_HEADING: {
            int level = cmark_node_get_heading_level(node);
            switch (level) {
                case 1: tag_name = "h1"; break;
                case 2: tag_name = "h2"; break;
                case 3: tag_name = "h3"; break;
                case 4: tag_name = "h4"; break;
                case 5: tag_name = "h5"; break;
                default: tag_name = "h6"; break;
            }
            gtk_text_buffer_get_iter_at_line(buffer, &tag_start, start_line);
            gtk_text_buffer_get_iter_at_line(buffer, &tag_end, end_line);
            if (!gtk_text_iter_ends_line(&tag_end))
                gtk_text_iter_forward_to_line_end(&tag_end);
            if (start_line != skip_line)
                gtk_text_buffer_apply_tag_by_name(buffer, tag_name, &tag_start, &tag_end);
            break;
        }
        case CMARK_NODE_EMPH:
            tag_name = "italic";
            goto apply_inline;
        case CMARK_NODE_STRONG:
            tag_name = "bold";
            goto apply_inline;
        case CMARK_NODE_CODE:
            tag_name = "code_inline";
            goto apply_inline;
        case CMARK_NODE_LINK:
            tag_name = "link";
            goto apply_inline;
        apply_inline: {
            gtk_text_buffer_get_iter_at_line_offset(buffer, &tag_start, start_line, start_col);
            gtk_text_buffer_get_iter_at_line_offset(buffer, &tag_end, end_line, end_col);
            if (start_line != skip_line)
                apply_tag_range(buffer, tag_name,
                    gtk_text_iter_get_offset(&tag_start),
                    gtk_text_iter_get_offset(&tag_end), skip_line);
            break;
        }
        case CMARK_NODE_CODE_BLOCK: {
            gtk_text_buffer_get_iter_at_line(buffer, &tag_start, start_line);
            gtk_text_buffer_get_iter_at_line(buffer, &tag_end, end_line);
            if (!gtk_text_iter_ends_line(&tag_end))
                gtk_text_iter_forward_to_line_end(&tag_end);
            apply_tag_range(buffer, "code_block",
                gtk_text_iter_get_offset(&tag_start),
                gtk_text_iter_get_offset(&tag_end), skip_line);
            break;
        }
        case CMARK_NODE_BLOCK_QUOTE: {
            gtk_text_buffer_get_iter_at_line(buffer, &tag_start, start_line);
            gtk_text_buffer_get_iter_at_line(buffer, &tag_end, end_line);
            if (!gtk_text_iter_ends_line(&tag_end))
                gtk_text_iter_forward_to_line_end(&tag_end);
            apply_tag_range(buffer, "blockquote",
                gtk_text_iter_get_offset(&tag_start),
                gtk_text_iter_get_offset(&tag_end), skip_line);
            break;
        }
        case CMARK_NODE_ITEM: {
            gtk_text_buffer_get_iter_at_line(buffer, &tag_start, start_line);
            gtk_text_buffer_get_iter_at_line(buffer, &tag_end, end_line);
            if (!gtk_text_iter_ends_line(&tag_end))
                gtk_text_iter_forward_to_line_end(&tag_end);
            apply_tag_range(buffer, "list_item",
                gtk_text_iter_get_offset(&tag_start),
                gtk_text_iter_get_offset(&tag_end), skip_line);
            break;
        }
        case CMARK_NODE_THEMATIC_BREAK: {
            gtk_text_buffer_get_iter_at_line(buffer, &tag_start, start_line);
            tag_end = tag_start;
            if (!gtk_text_iter_ends_line(&tag_end))
                gtk_text_iter_forward_to_line_end(&tag_end);
            if (start_line != skip_line)
                gtk_text_buffer_apply_tag_by_name(buffer, "hrule", &tag_start, &tag_end);
            break;
        }
        default:
            break;
        }
    }

    cmark_iter_free(iter);
}

// Manual pass for ~~strikethrough~~ (cmark doesn't support GFM extensions)
static void apply_strikethrough(GtkTextBuffer *buffer, const char *text, int skip_line) {
    const char *p = text;
    while ((p = strstr(p, "~~")) != nullptr) {
        const char *start = p;
        p += 2;
        const char *end = strstr(p, "~~");
        if (!end) break;
        end += 2;

        GtkTextIter start_iter, end_iter;
        gtk_text_buffer_get_iter_at_offset(buffer, &start_iter, g_utf8_pointer_to_offset(text, start));
        gtk_text_buffer_get_iter_at_offset(buffer, &end_iter, g_utf8_pointer_to_offset(text, end));

        int start_line_num = gtk_text_iter_get_line(&start_iter);

        if (start_line_num != skip_line) {
            apply_tag_range(buffer, "strikethrough",
                gtk_text_iter_get_offset(&start_iter),
                gtk_text_iter_get_offset(&end_iter), skip_line);
        }

        p = end;
    }
}

// Hide markdown syntax markers on all lines except skip_line.
// Runs after formatting tags are applied so the text still looks correct.
static void hide_markdown_syntax(GtkTextBuffer *buffer, const char *text, int skip_line) {
    int line = 0;
    const char *line_start = text;
    bool in_code_block = false;

    while (*line_start) {
        const char *line_end = strchr(line_start, '\n');
        if (!line_end) line_end = line_start + strlen(line_start);
        int line_len = (int)(line_end - line_start);

        // Check for code fence toggle (``` at start of line)
        if (line_len >= 3 && line_start[0] == '`' && line_start[1] == '`' && line_start[2] == '`') {
            if (line != skip_line) {
                int off = (int)g_utf8_pointer_to_offset(text, line_start);
                int end_off = off + (int)g_utf8_pointer_to_offset(line_start, line_end);
                GtkTextIter s, e;
                gtk_text_buffer_get_iter_at_offset(buffer, &s, off);
                gtk_text_buffer_get_iter_at_offset(buffer, &e, end_off);
                gtk_text_buffer_apply_tag_by_name(buffer, "hidden", &s, &e);
            }
            in_code_block = !in_code_block;
            goto next_line;
        }

        // Don't process lines inside code blocks or on the cursor line
        if (!in_code_block && line != skip_line && line_len > 0) {
            int line_start_offset = (int)g_utf8_pointer_to_offset(text, line_start);

            // 1. Heading prefix: # ## ### etc at start of line
            if (line_start[0] == '#') {
                int hashes = 0;
                while (hashes < line_len && line_start[hashes] == '#') hashes++;
                if (hashes <= 6 && hashes < line_len && line_start[hashes] == ' ') {
                    GtkTextIter s, e;
                    gtk_text_buffer_get_iter_at_offset(buffer, &s, line_start_offset);
                    gtk_text_buffer_get_iter_at_offset(buffer, &e, line_start_offset + hashes + 1);
                    gtk_text_buffer_apply_tag_by_name(buffer, "hidden", &s, &e);
                }
            }

            // 2. Blockquote prefix: > at start of line
            else if (line_start[0] == '>' && line_len > 1 && line_start[1] == ' ') {
                GtkTextIter s, e;
                gtk_text_buffer_get_iter_at_offset(buffer, &s, line_start_offset);
                gtk_text_buffer_get_iter_at_offset(buffer, &e, line_start_offset + 2);
                gtk_text_buffer_apply_tag_by_name(buffer, "hidden", &s, &e);
            }

            // 3. List item prefix: - at start
            else if (line_start[0] == '-' && line_len > 1 && line_start[1] == ' ') {
                GtkTextIter s, e;
                gtk_text_buffer_get_iter_at_offset(buffer, &s, line_start_offset);
                gtk_text_buffer_get_iter_at_offset(buffer, &e, line_start_offset + 2);
                gtk_text_buffer_apply_tag_by_name(buffer, "hidden", &s, &e);
            }

            // 4. Scan for inline markers: **, *, ~~, `, [](url)
            {
                const char *p = line_start;
                while (p < line_end) {
                    // Bold: **...**
                    if (p + 1 < line_end && p[0] == '*' && p[1] == '*') {
                        const char *close = strstr(p + 2, "**");
                        if (close && close < line_end) {
                            int open_off = line_start_offset + (int)g_utf8_pointer_to_offset(line_start, p);
                            GtkTextIter s, e;
                            gtk_text_buffer_get_iter_at_offset(buffer, &s, open_off);
                            gtk_text_buffer_get_iter_at_offset(buffer, &e, open_off + 2);
                            gtk_text_buffer_apply_tag_by_name(buffer, "hidden", &s, &e);
                            int close_off = line_start_offset + (int)g_utf8_pointer_to_offset(line_start, close);
                            gtk_text_buffer_get_iter_at_offset(buffer, &s, close_off);
                            gtk_text_buffer_get_iter_at_offset(buffer, &e, close_off + 2);
                            gtk_text_buffer_apply_tag_by_name(buffer, "hidden", &s, &e);
                            p = close + 2;
                            continue;
                        }
                    }

                    // Strikethrough: ~~...~~
                    if (p + 1 < line_end && p[0] == '~' && p[1] == '~') {
                        const char *close = strstr(p + 2, "~~");
                        if (close && close < line_end) {
                            int open_off = line_start_offset + (int)g_utf8_pointer_to_offset(line_start, p);
                            GtkTextIter s, e;
                            gtk_text_buffer_get_iter_at_offset(buffer, &s, open_off);
                            gtk_text_buffer_get_iter_at_offset(buffer, &e, open_off + 2);
                            gtk_text_buffer_apply_tag_by_name(buffer, "hidden", &s, &e);
                            int close_off = line_start_offset + (int)g_utf8_pointer_to_offset(line_start, close);
                            gtk_text_buffer_get_iter_at_offset(buffer, &s, close_off);
                            gtk_text_buffer_get_iter_at_offset(buffer, &e, close_off + 2);
                            gtk_text_buffer_apply_tag_by_name(buffer, "hidden", &s, &e);
                            p = close + 2;
                            continue;
                        }
                    }

                    // Italic: *...* (single, not part of **)
                    if (p[0] == '*' && (p == line_start || p[-1] != '*') &&
                        p + 1 < line_end && p[1] != '*') {
                        const char *close = p + 1;
                        while (close < line_end) {
                            close = (const char *)memchr(close, '*', line_end - close);
                            if (!close) break;
                            if (close + 1 >= line_end || close[1] != '*') {
                                if (close > p + 1) {
                                    int open_off = line_start_offset + (int)g_utf8_pointer_to_offset(line_start, p);
                                    GtkTextIter s, e;
                                    gtk_text_buffer_get_iter_at_offset(buffer, &s, open_off);
                                    gtk_text_buffer_get_iter_at_offset(buffer, &e, open_off + 1);
                                    gtk_text_buffer_apply_tag_by_name(buffer, "hidden", &s, &e);
                                    int close_off = line_start_offset + (int)g_utf8_pointer_to_offset(line_start, close);
                                    gtk_text_buffer_get_iter_at_offset(buffer, &s, close_off);
                                    gtk_text_buffer_get_iter_at_offset(buffer, &e, close_off + 1);
                                    gtk_text_buffer_apply_tag_by_name(buffer, "hidden", &s, &e);
                                    p = close + 1;
                                    goto next_char;
                                }
                                break;
                            }
                            close++;
                        }
                    }

                    // Inline code: `...`
                    if (p[0] == '`' && p + 1 < line_end) {
                        if (p == line_start && p + 2 < line_end && p[1] == '`' && p[2] == '`') {
                            p++;
                            continue;
                        }
                        const char *close = (const char *)memchr(p + 1, '`', line_end - p - 1);
                        if (close) {
                            int open_off = line_start_offset + (int)g_utf8_pointer_to_offset(line_start, p);
                            GtkTextIter s, e;
                            gtk_text_buffer_get_iter_at_offset(buffer, &s, open_off);
                            gtk_text_buffer_get_iter_at_offset(buffer, &e, open_off + 1);
                            gtk_text_buffer_apply_tag_by_name(buffer, "hidden", &s, &e);
                            int close_off = line_start_offset + (int)g_utf8_pointer_to_offset(line_start, close);
                            gtk_text_buffer_get_iter_at_offset(buffer, &s, close_off);
                            gtk_text_buffer_get_iter_at_offset(buffer, &e, close_off + 1);
                            gtk_text_buffer_apply_tag_by_name(buffer, "hidden", &s, &e);
                            p = close + 1;
                            continue;
                        }
                    }

                    // Link: [text](url) — hide [ and ](url)
                    if (p[0] == '[') {
                        const char *close_bracket = (const char *)memchr(p + 1, ']', line_end - p - 1);
                        if (close_bracket && close_bracket + 1 < line_end && close_bracket[1] == '(') {
                            const char *close_paren = (const char *)memchr(close_bracket + 2, ')', line_end - close_bracket - 2);
                            if (close_paren) {
                                int open_off = line_start_offset + (int)g_utf8_pointer_to_offset(line_start, p);
                                GtkTextIter s, e;
                                gtk_text_buffer_get_iter_at_offset(buffer, &s, open_off);
                                gtk_text_buffer_get_iter_at_offset(buffer, &e, open_off + 1);
                                gtk_text_buffer_apply_tag_by_name(buffer, "hidden", &s, &e);
                                int suffix_off = line_start_offset + (int)g_utf8_pointer_to_offset(line_start, close_bracket);
                                int end_off = line_start_offset + (int)g_utf8_pointer_to_offset(line_start, close_paren) + 1;
                                gtk_text_buffer_get_iter_at_offset(buffer, &s, suffix_off);
                                gtk_text_buffer_get_iter_at_offset(buffer, &e, end_off);
                                gtk_text_buffer_apply_tag_by_name(buffer, "hidden", &s, &e);
                                p = close_paren + 1;
                                continue;
                            }
                        }
                    }

                    next_char:
                    p++;
                }
            }
        }

        next_line:
        if (*line_end == '\n') {
            line_start = line_end + 1;
            line++;
        } else {
            break;
        }
    }
}

void markdown_render_all(GtkTextBuffer *buffer, int skip_line) {
    if (g_rendering) return;
    g_rendering = true;

    GtkTextIter buf_start, buf_end;
    gtk_text_buffer_get_start_iter(buffer, &buf_start);
    gtk_text_buffer_get_end_iter(buffer, &buf_end);
    gtk_text_buffer_remove_all_tags(buffer, &buf_start, &buf_end);

    char *text = gtk_text_buffer_get_text(buffer, &buf_start, &buf_end, FALSE);
    if (!text || !*text) {
        g_free(text);
        g_rendering = false;
        return;
    }

    cmark_node *doc = cmark_parse_document(text, strlen(text), CMARK_OPT_DEFAULT);
    if (doc) {
        walk_and_tag(buffer, doc, skip_line);
        cmark_node_free(doc);
    }

    apply_strikethrough(buffer, text, skip_line);
    hide_markdown_syntax(buffer, text, skip_line);

    g_free(text);
    g_rendering = false;
}
