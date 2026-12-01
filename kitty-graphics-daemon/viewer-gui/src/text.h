#pragma once

#include <cstdint>
#include <string>
#include <unordered_map>
#include <vector>

struct GlyphInfo {
    float u0, v0, u1, v1; // UV coordinates in atlas
    int width, height;     // glyph bitmap size in pixels
    int bearing_x, bearing_y; // offset from baseline
    int advance_x;         // horizontal advance in pixels
};

struct GlyphAtlas {
    std::vector<uint8_t> atlas_data; // RGBA pixel data
    int atlas_width = 0;
    int atlas_height = 0;
    int line_height = 0;    // line spacing in pixels
    std::unordered_map<char32_t, GlyphInfo> glyphs;

    bool init(const std::string& font_path, int pixel_size);
    const GlyphInfo* get_glyph(char32_t c) const;
    int text_width(const std::string& text) const;
};
