#pragma once
#include <gtk/gtk.h>

void markdown_init(GtkTextBuffer *buffer);
void markdown_render_all(GtkTextBuffer *buffer, int skip_line);
bool markdown_is_rendering();
