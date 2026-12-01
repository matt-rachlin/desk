#include "autosave.h"
#include <cerrno>
#include <cstdio>

static gboolean do_save(gpointer user_data) {
    auto *as = static_cast<AutoSave *>(user_data);
    as->timer_id = 0;

    GtkTextIter start, end;
    gtk_text_buffer_get_start_iter(as->buffer, &start);
    gtk_text_buffer_get_end_iter(as->buffer, &end);

    char *text = gtk_text_buffer_get_text(as->buffer, &start, &end, FALSE);
    as->self_writing = true;
    FILE *f = fopen(as->filepath, "w");
    if (f) {
        fputs(text, f);
        fclose(f);
    } else {
        g_warning("stickynote: failed to save to %s: %s", as->filepath, g_strerror(errno));
    }
    as->self_writing = false;
    g_free(text);
    return G_SOURCE_REMOVE;
}

static void on_file_changed(GFileMonitor *, GFile *, GFile *,
                            GFileMonitorEvent event, gpointer user_data) {
    auto *as = static_cast<AutoSave *>(user_data);
    if (as->self_writing) return;
    if (event != G_FILE_MONITOR_EVENT_CHANGED && event != G_FILE_MONITOR_EVENT_CREATED)
        return;

    char *contents = nullptr;
    if (g_file_get_contents(as->filepath, &contents, nullptr, nullptr)) {
        // Only update if content differs from buffer
        GtkTextIter start, end;
        gtk_text_buffer_get_start_iter(as->buffer, &start);
        gtk_text_buffer_get_end_iter(as->buffer, &end);
        char *current = gtk_text_buffer_get_text(as->buffer, &start, &end, FALSE);

        if (g_strcmp0(current, contents) != 0) {
            gtk_text_buffer_set_text(as->buffer, contents, -1);
        }

        g_free(current);
        g_free(contents);
    }
}

AutoSave *autosave_new(GtkTextBuffer *buffer, const char *filepath) {
    auto *as = g_new0(AutoSave, 1);
    as->buffer = buffer;
    as->filepath = g_strdup(filepath);
    as->timer_id = 0;
    as->self_writing = false;

    GFile *file = g_file_new_for_path(filepath);
    as->monitor = g_file_monitor_file(file, G_FILE_MONITOR_NONE, nullptr, nullptr);
    if (as->monitor) {
        g_signal_connect(as->monitor, "changed", G_CALLBACK(on_file_changed), as);
    }
    g_object_unref(file);

    return as;
}

void autosave_free(AutoSave *as) {
    if (as->timer_id)
        g_source_remove(as->timer_id);
    if (as->monitor) {
        g_file_monitor_cancel(as->monitor);
        g_object_unref(as->monitor);
    }
    g_free(as->filepath);
    g_free(as);
}

void autosave_load(AutoSave *as) {
    char *contents = nullptr;
    if (g_file_get_contents(as->filepath, &contents, nullptr, nullptr)) {
        gtk_text_buffer_set_text(as->buffer, contents, -1);
        g_free(contents);
    }
}

void autosave_on_changed(GtkTextBuffer *, gpointer user_data) {
    auto *as = static_cast<AutoSave *>(user_data);
    if (as->timer_id)
        g_source_remove(as->timer_id);
    as->timer_id = g_timeout_add(1000, do_save, as);
}
