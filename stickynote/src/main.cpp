#include <gtk/gtk.h>
#include "autosave.h"
#include "markdown.h"

static const char *CSS = R"(
    .stickynote-view {
        background-color: #FCC419;
        color: #000000;
        font-family: sans-serif;
        font-size: 14px;
        padding: 16px;
    }
    .stickynote-view text {
        background-color: #FCC419;
        color: #000000;
    }
    .stickynote-view text selection {
        background-color: rgba(0, 0, 0, 0.2);
        color: #000000;
    }
)";

struct AppState {
    GtkTextBuffer *buffer;
    int current_line;
};

static void on_cursor_moved(GObject * /*object*/, GParamSpec *, gpointer user_data) {
    auto *state = static_cast<AppState *>(user_data);
    GtkTextBuffer *buffer = state->buffer;

    GtkTextIter iter;
    GtkTextMark *mark = gtk_text_buffer_get_insert(buffer);
    gtk_text_buffer_get_iter_at_mark(buffer, &iter, mark);
    int new_line = gtk_text_iter_get_line(&iter);

    if (new_line != state->current_line) {
        state->current_line = new_line;
        markdown_render_all(buffer, new_line);
    }
}

static guint render_timer_id = 0;

static gboolean do_render(gpointer user_data) {
    auto *state = static_cast<AppState *>(user_data);
    render_timer_id = 0;
    markdown_render_all(state->buffer, state->current_line);
    return G_SOURCE_REMOVE;
}

static void on_buffer_changed(GtkTextBuffer *buffer, gpointer user_data) {
    if (markdown_is_rendering()) return;
    auto *state = static_cast<AppState *>(user_data);

    GtkTextIter iter;
    GtkTextMark *mark = gtk_text_buffer_get_insert(buffer);
    gtk_text_buffer_get_iter_at_mark(buffer, &iter, mark);
    state->current_line = gtk_text_iter_get_line(&iter);

    if (render_timer_id)
        g_source_remove(render_timer_id);
    render_timer_id = g_timeout_add(150, do_render, state);
}

static void activate(GtkApplication *app, gpointer) {
    // CSS
    GtkCssProvider *provider = gtk_css_provider_new();
    gtk_css_provider_load_from_string(provider, CSS);
    gtk_style_context_add_provider_for_display(
        gdk_display_get_default(),
        GTK_STYLE_PROVIDER(provider),
        GTK_STYLE_PROVIDER_PRIORITY_APPLICATION
    );
    g_object_unref(provider);

    // Window
    GtkWidget *window = gtk_application_window_new(app);
    gtk_window_set_title(GTK_WINDOW(window), "Sticky Note");
    gtk_window_set_default_size(GTK_WINDOW(window), 400, 500);
    gtk_window_set_decorated(GTK_WINDOW(window), FALSE);

    // Text view
    GtkWidget *textview = gtk_text_view_new();
    gtk_widget_add_css_class(textview, "stickynote-view");
    gtk_text_view_set_wrap_mode(GTK_TEXT_VIEW(textview), GTK_WRAP_WORD_CHAR);
    gtk_text_view_set_cursor_visible(GTK_TEXT_VIEW(textview), TRUE);

    // Scrolled window
    GtkWidget *scrolled = gtk_scrolled_window_new();
    gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(scrolled), textview);
    gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(scrolled),
        GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC);

    gtk_window_set_child(GTK_WINDOW(window), scrolled);

    // Auto-save
    GtkTextBuffer *buffer = gtk_text_view_get_buffer(GTK_TEXT_VIEW(textview));
    const char *home = g_get_home_dir();
    char *filepath = g_build_filename(home, "stickynote.md", nullptr);

    AutoSave *autosave = autosave_new(buffer, filepath);
    autosave_load(autosave);
    g_signal_connect(buffer, "changed", G_CALLBACK(autosave_on_changed), autosave);
    g_free(filepath);

    // Ctrl+R to reload
    GtkEventController *key_ctrl = gtk_event_controller_key_new();
    g_signal_connect(key_ctrl, "key-pressed",
        G_CALLBACK(+[](GtkEventControllerKey *, guint keyval, guint, GdkModifierType mods, gpointer data) -> gboolean {
            if (keyval == GDK_KEY_r && (mods & GDK_CONTROL_MASK)) {
                autosave_load(static_cast<AutoSave *>(data));
                return TRUE;
            }
            return FALSE;
        }), autosave);
    gtk_widget_add_controller(window, key_ctrl);

    // Cleanup on destroy
    g_signal_connect(window, "destroy", G_CALLBACK(+[](GtkWidget*, gpointer data) {
        auto *as = static_cast<AutoSave*>(data);
        if (render_timer_id) {
            g_source_remove(render_timer_id);
            render_timer_id = 0;
        }
        autosave_free(as);
    }), autosave);

    markdown_init(buffer);

    static AppState state;
    state.buffer = buffer;
    state.current_line = -1;

    g_signal_connect(buffer, "notify::cursor-position",
        G_CALLBACK(on_cursor_moved), &state);
    g_signal_connect_after(buffer, "changed",
        G_CALLBACK(on_buffer_changed), &state);

    // Initial render
    markdown_render_all(buffer, -1);

    gtk_window_present(GTK_WINDOW(window));
}

int main(int argc, char *argv[]) {
    GtkApplication *app = gtk_application_new("com.stickynote.app", G_APPLICATION_DEFAULT_FLAGS);
    g_signal_connect(app, "activate", G_CALLBACK(activate), nullptr);
    int status = g_application_run(G_APPLICATION(app), argc, argv);
    g_object_unref(app);
    return status;
}
