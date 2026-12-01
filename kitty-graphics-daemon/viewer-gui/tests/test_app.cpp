#include "app.h"
#include <cassert>
#include <cmath>
#include <cstdio>

void test_zoom_range() {
    AppState app;
    for (int i = 0; i < 100; i++) app.zoom_in();
    assert(app.zoom_level <= 10.0f);
    assert(app.zoom_level >= 9.9f);
    for (int i = 0; i < 200; i++) app.zoom_out();
    assert(app.zoom_level >= 0.25f);
    assert(app.zoom_level <= 0.26f);
    std::printf("PASS: zoom_range [%.2f]\n", app.zoom_level);
}

void test_reset_view() {
    AppState app;
    app.zoom_in();
    app.pan_x = 100;
    app.pan_y = 50;
    app.reset_view();
    assert(app.zoom_level == 1.0f);
    assert(app.pan_x == 0.0);
    assert(app.pan_y == 0.0);
    std::printf("PASS: reset_view\n");
}

void test_zoom_at_cursor_center() {
    AppState app;
    app.zoom_level = 1.0f;
    app.pan_x = 0;
    app.pan_y = 0;
    // Zoom in at exact center of viewport — pan should stay near 0
    app.zoom_at_cursor(1.2f, 450, 300, 900, 600, 1000, 800);
    assert(std::abs(app.pan_x) < 1.0);
    assert(std::abs(app.pan_y) < 1.0);
    std::printf("PASS: zoom_at_cursor_center (pan=%.2f,%.2f)\n", app.pan_x, app.pan_y);
}

void test_select_navigation() {
    AppState app;
    // Manually add entries (not from filesystem)
    app.entries.push_back(ImageEntry{"/a/1-x.png", "x", 1, "00:00"});
    app.entries.push_back(ImageEntry{"/a/2-y.png", "y", 2, "00:00"});
    app.entries.push_back(ImageEntry{"/a/3-z.png", "z", 3, "00:00"});
    app.selected_index = 2;

    app.select_previous();
    assert(app.selected_index == 1);
    app.select_previous();
    assert(app.selected_index == 0);
    app.select_previous(); // should clamp at 0
    assert(app.selected_index == 0);

    app.select_next();
    assert(app.selected_index == 1);
    app.select_next();
    assert(app.selected_index == 2);
    app.select_next(); // should clamp at end
    assert(app.selected_index == 2);

    app.select_oldest();
    assert(app.selected_index == 0);
    app.select_newest();
    assert(app.selected_index == 2);
    std::printf("PASS: select_navigation\n");
}

void test_add_remove_entry() {
    AppState app;
    app.add_entry("/tmp/1000-first.png");
    assert(app.entries.size() == 1);
    assert(app.selected_index == 0);

    app.add_entry("/tmp/2000-second.png");
    assert(app.entries.size() == 2);
    assert(app.selected_index == 1); // auto-selects newest

    app.remove_entry("/tmp/1000-first.png");
    assert(app.entries.size() == 1);
    assert(app.selected_index == 0);
    assert(app.entries[0].label == "second");
    std::printf("PASS: add_remove_entry\n");
}

void test_status_message() {
    AppState app;
    assert(!app.has_status());
    app.set_status("Copied.", 2000);
    assert(app.has_status());
    assert(app.status_msg == "Copied.");
    std::printf("PASS: status_message\n");
}

void test_select_empty() {
    AppState app;
    // All navigation on empty state should be no-ops
    app.select_next();
    assert(app.selected_index == -1);
    app.select_previous();
    assert(app.selected_index == -1);
    app.select_newest();
    assert(app.selected_index == -1);
    app.select_oldest();
    assert(app.selected_index == -1);
    app.select_index(5);
    assert(app.selected_index == -1);
    std::printf("PASS: select_empty\n");
}

void test_selected_entry() {
    AppState app;
    assert(app.selected_entry() == nullptr);

    app.entries.push_back(ImageEntry{"/a/1-x.png", "x", 1, "00:00"});
    app.selected_index = 0;
    assert(app.selected_entry() != nullptr);
    assert(app.selected_entry()->label == "x");

    app.selected_index = 5; // out of range
    assert(app.selected_entry() == nullptr);
    std::printf("PASS: selected_entry\n");
}

void test_remove_adjusts_selection() {
    AppState app;
    app.entries.push_back(ImageEntry{"/a/1-a.png", "a", 1, "00:00"});
    app.entries.push_back(ImageEntry{"/a/2-b.png", "b", 2, "00:00"});
    app.entries.push_back(ImageEntry{"/a/3-c.png", "c", 3, "00:00"});
    app.selected_index = 2;

    // Remove entry before selection — should decrement
    app.remove_entry("/a/1-a.png");
    assert(app.selected_index == 1);
    assert(app.entries.size() == 2);

    // Remove the selected entry — should clamp
    app.remove_entry("/a/3-c.png");
    assert(app.selected_index == 0);
    assert(app.entries.size() == 1);

    // Remove last entry
    app.remove_entry("/a/2-b.png");
    assert(app.selected_index == -1);
    assert(app.entries.empty());
    std::printf("PASS: remove_adjusts_selection\n");
}

void test_zoom_at_cursor_off_center() {
    AppState app;
    app.zoom_level = 1.0f;
    app.pan_x = 0;
    app.pan_y = 0;
    // Zoom at top-left corner (0,0) of a viewport-sized image
    // base_scale=1.0, old centered at (0,0). Cursor at (0,0) is top-left of image (fx=0,fy=0).
    // After zoom to 2x: new_disp=1800x1200, centered at (-450,-300).
    // pan needed to keep fx=0 at screen (0,0): pan_x = 0 - 0 - (900-1800)/2 = 450
    app.zoom_at_cursor(2.0f, 0, 0, 900, 600, 900, 600);
    assert(std::abs(app.pan_x - 450.0) < 0.1);
    assert(std::abs(app.pan_y - 300.0) < 0.1);
    assert(app.zoom_level == 2.0f);
    std::printf("PASS: zoom_at_cursor_off_center (pan=%.2f,%.2f)\n", app.pan_x, app.pan_y);
}

int main() {
    test_zoom_range();
    test_reset_view();
    test_zoom_at_cursor_center();
    test_select_navigation();
    test_add_remove_entry();
    test_status_message();
    test_select_empty();
    test_selected_entry();
    test_remove_adjusts_selection();
    test_zoom_at_cursor_off_center();
    std::printf("All app tests passed.\n");
    return 0;
}
