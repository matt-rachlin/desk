#include "text.h"
#include <cassert>
#include <cstdio>

void test_atlas_creation() {
    GlyphAtlas atlas;
    bool ok = atlas.init("", 16); // empty path = try fallbacks
    assert(ok);
    assert(atlas.atlas_width > 0);
    assert(atlas.atlas_height > 0);
    assert(atlas.atlas_data.size() == (size_t)(atlas.atlas_width * atlas.atlas_height * 4));
    assert(atlas.line_height > 0);
    std::printf("PASS: atlas %dx%d, line_height=%d\n", atlas.atlas_width, atlas.atlas_height, atlas.line_height);
}

void test_glyph_lookup() {
    GlyphAtlas atlas;
    atlas.init("", 16);
    auto* g = atlas.get_glyph('A');
    assert(g != nullptr);
    assert(g->advance_x > 0);
    assert(g->width > 0);
    assert(g->height > 0);
    std::printf("PASS: glyph 'A' w=%d h=%d advance=%d\n", g->width, g->height, g->advance_x);
}

void test_glyph_missing() {
    GlyphAtlas atlas;
    atlas.init("", 16);
    auto* g = atlas.get_glyph(0x1F600); // emoji - not in atlas
    assert(g == nullptr);
    std::printf("PASS: missing glyph returns nullptr\n");
}

void test_text_width() {
    GlyphAtlas atlas;
    atlas.init("", 16);
    int w = atlas.text_width("Hello");
    assert(w > 0);
    int w2 = atlas.text_width("Hi");
    assert(w > w2); // "Hello" wider than "Hi"
    std::printf("PASS: text_width Hello=%d Hi=%d\n", w, w2);
}

void test_space_glyph() {
    GlyphAtlas atlas;
    atlas.init("", 16);
    auto* g = atlas.get_glyph(' ');
    assert(g != nullptr);
    assert(g->advance_x > 0);
    // Space has no visible pixels but has advance
    std::printf("PASS: space advance=%d\n", g->advance_x);
}

int main() {
    test_atlas_creation();
    test_glyph_lookup();
    test_glyph_missing();
    test_text_width();
    test_space_glyph();
    std::printf("All text tests passed.\n");
    return 0;
}
