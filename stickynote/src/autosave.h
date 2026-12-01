#pragma once
#include <gtk/gtk.h>

struct AutoSave {
    GtkTextBuffer *buffer;
    char *filepath;
    guint timer_id;
    GFileMonitor *monitor;
    bool self_writing;
};

AutoSave *autosave_new(GtkTextBuffer *buffer, const char *filepath);
void autosave_free(AutoSave *as);
void autosave_load(AutoSave *as);
void autosave_on_changed(GtkTextBuffer *buffer, gpointer user_data);
