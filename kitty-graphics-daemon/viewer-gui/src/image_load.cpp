#define STB_IMAGE_IMPLEMENTATION
#include "stb_image.h"
#include "image_load.h"

ImageData load_image(const std::string& path) {
    ImageData result;
    int channels;
    auto* data = stbi_load(path.c_str(), &result.width, &result.height, &channels, 4);
    if (!data) return {};
    result.pixels.assign(data, data + result.width * result.height * 4);
    stbi_image_free(data);
    return result;
}
