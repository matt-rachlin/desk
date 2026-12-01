#include "text.h"

#include <ft2build.h>
#include FT_FREETYPE_H

#include <algorithm>
#include <cstring>

static const char* fallback_font_paths[] = {
    "/usr/share/fonts/liberation-mono-fonts/LiberationMono-Regular.ttf",
    "/usr/share/fonts/jetbrains-mono-fonts/JetBrainsMono-Regular.otf",
    "/usr/share/fonts/adwaita-mono-fonts/AdwaitaMono-Regular.ttf",
    "/usr/share/fonts/google-noto/NotoSansMono-Regular.ttf",
    "/usr/share/fonts/dejavu-sans-mono/DejaVuSansMono.ttf",
    nullptr
};

bool GlyphAtlas::init(const std::string& font_path, int pixel_size) {
    FT_Library ft;
    if (FT_Init_FreeType(&ft))
        return false;

    FT_Face face = nullptr;

    // Try explicit path first
    if (!font_path.empty()) {
        if (FT_New_Face(ft, font_path.c_str(), 0, &face) != 0)
            face = nullptr;
    }

    // Try fallbacks
    if (!face) {
        for (int i = 0; fallback_font_paths[i]; ++i) {
            if (FT_New_Face(ft, fallback_font_paths[i], 0, &face) == 0)
                break;
            face = nullptr;
        }
    }

    if (!face) {
        FT_Done_FreeType(ft);
        return false;
    }

    FT_Set_Pixel_Sizes(face, 0, pixel_size);

    // Characters to rasterize: printable ASCII (32-126) + ellipsis + triangle
    std::vector<char32_t> codepoints;
    for (char32_t c = 32; c <= 126; ++c)
        codepoints.push_back(c);
    codepoints.push_back(U'\u2026'); // ellipsis
    codepoints.push_back(U'\u25B8'); // triangle pointer

    // First pass: render all glyphs to temporary bitmaps, measure total size
    struct TempGlyph {
        char32_t codepoint;
        std::vector<uint8_t> bitmap;
        int width, height;
        int bearing_x, bearing_y;
        int advance_x;
    };
    std::vector<TempGlyph> temp_glyphs;

    for (char32_t c : codepoints) {
        if (FT_Load_Char(face, c, FT_LOAD_RENDER))
            continue;

        auto& g = face->glyph;
        TempGlyph tg;
        tg.codepoint = c;
        tg.width = static_cast<int>(g->bitmap.width);
        tg.height = static_cast<int>(g->bitmap.rows);
        tg.bearing_x = g->bitmap_left;
        tg.bearing_y = g->bitmap_top;
        tg.advance_x = static_cast<int>(g->advance.x >> 6);

        // Copy bitmap data
        tg.bitmap.resize(tg.width * tg.height);
        if (tg.width > 0 && tg.height > 0) {
            for (int row = 0; row < tg.height; ++row) {
                std::memcpy(
                    tg.bitmap.data() + row * tg.width,
                    g->bitmap.buffer + row * g->bitmap.pitch,
                    tg.width);
            }
        }

        temp_glyphs.push_back(std::move(tg));
    }

    // Line height from face metrics
    line_height = static_cast<int>(face->size->metrics.height >> 6);

    // Pack into atlas using row-by-row strip packing
    atlas_width = 512;
    int padding = 1;
    int cur_x = 0;
    int cur_y = 0;
    int row_height = 0;

    // Compute positions
    struct GlyphPos {
        int x, y;
    };
    std::vector<GlyphPos> positions(temp_glyphs.size());

    for (size_t i = 0; i < temp_glyphs.size(); ++i) {
        auto& tg = temp_glyphs[i];
        int w = tg.width + padding;
        int h = tg.height + padding;

        if (cur_x + w > atlas_width) {
            cur_x = 0;
            cur_y += row_height;
            row_height = 0;
        }

        positions[i] = {cur_x, cur_y};
        cur_x += w;
        row_height = std::max(row_height, h);
    }

    atlas_height = cur_y + row_height;
    // Round up to power of 2 is not required, but ensure non-zero
    if (atlas_height == 0)
        atlas_height = 1;

    // Allocate RGBA atlas
    atlas_data.resize(atlas_width * atlas_height * 4, 0);

    // Blit glyphs and record UV info
    for (size_t i = 0; i < temp_glyphs.size(); ++i) {
        auto& tg = temp_glyphs[i];
        auto& pos = positions[i];

        // Blit grayscale to RGBA (R=G=B=255, A=bitmap value)
        for (int row = 0; row < tg.height; ++row) {
            for (int col = 0; col < tg.width; ++col) {
                uint8_t alpha = tg.bitmap[row * tg.width + col];
                int px = pos.x + col;
                int py = pos.y + row;
                int idx = (py * atlas_width + px) * 4;
                atlas_data[idx + 0] = 255;
                atlas_data[idx + 1] = 255;
                atlas_data[idx + 2] = 255;
                atlas_data[idx + 3] = alpha;
            }
        }

        // Store glyph info with normalized UV coordinates
        GlyphInfo gi;
        gi.u0 = static_cast<float>(pos.x) / atlas_width;
        gi.v0 = static_cast<float>(pos.y) / atlas_height;
        gi.u1 = static_cast<float>(pos.x + tg.width) / atlas_width;
        gi.v1 = static_cast<float>(pos.y + tg.height) / atlas_height;
        gi.width = tg.width;
        gi.height = tg.height;
        gi.bearing_x = tg.bearing_x;
        gi.bearing_y = tg.bearing_y;
        gi.advance_x = tg.advance_x;

        glyphs[tg.codepoint] = gi;
    }

    FT_Done_Face(face);
    FT_Done_FreeType(ft);
    return true;
}

const GlyphInfo* GlyphAtlas::get_glyph(char32_t c) const {
    auto it = glyphs.find(c);
    if (it == glyphs.end())
        return nullptr;
    return &it->second;
}

int GlyphAtlas::text_width(const std::string& text) const {
    int w = 0;
    for (unsigned char ch : text) {
        auto* g = get_glyph(static_cast<char32_t>(ch));
        if (g)
            w += g->advance_x;
    }
    return w;
}
