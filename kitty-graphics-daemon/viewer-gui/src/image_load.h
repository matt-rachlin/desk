#pragma once

#include <cstdint>
#include <string>
#include <vector>

struct ImageData {
    std::vector<uint8_t> pixels; // RGBA
    int width = 0;
    int height = 0;
};

ImageData load_image(const std::string& path);
