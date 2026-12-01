#pragma once

#include <vulkan/vulkan.h>
#include <wayland-client.h>
#include <vector>
#include <string>
#include <cstdint>

struct PushConstants {
    float mvp[16];    // 4x4 matrix
    float tint[4];    // RGBA color
    float uv_rect[4]; // x, y, w, h in texture UV space
};

struct VulkanContext {
    VkInstance instance = VK_NULL_HANDLE;
    VkPhysicalDevice physical_device = VK_NULL_HANDLE;
    VkDevice device = VK_NULL_HANDLE;
    VkQueue graphics_queue = VK_NULL_HANDLE;
    uint32_t graphics_family = 0;

    VkSurfaceKHR surface = VK_NULL_HANDLE;
    VkSwapchainKHR swapchain = VK_NULL_HANDLE;
    VkFormat swapchain_format = VK_FORMAT_UNDEFINED;
    VkExtent2D swapchain_extent = {};
    std::vector<VkImage> swapchain_images;
    std::vector<VkImageView> swapchain_views;

    VkRenderPass render_pass = VK_NULL_HANDLE;
    std::vector<VkFramebuffer> framebuffers;

    VkCommandPool cmd_pool = VK_NULL_HANDLE;
    VkCommandBuffer cmd_buf = VK_NULL_HANDLE;

    VkSemaphore sem_image_available = VK_NULL_HANDLE;
    VkSemaphore sem_render_done = VK_NULL_HANDLE;
    VkFence fence_in_flight = VK_NULL_HANDLE;

    VkPipelineLayout pipeline_layout = VK_NULL_HANDLE;
    VkPipeline pipeline = VK_NULL_HANDLE;
    VkDescriptorSetLayout desc_set_layout = VK_NULL_HANDLE;
    VkDescriptorPool desc_pool = VK_NULL_HANDLE;

    VkPhysicalDeviceMemoryProperties mem_props;

    bool init(wl_display* wl_display, wl_surface* wl_surface, int width, int height,
              const std::string& shader_dir);
    void destroy();
    bool recreate_swapchain(int width, int height);
    uint32_t find_memory_type(uint32_t type_filter, VkMemoryPropertyFlags props) const;

    struct Texture {
        VkImage image = VK_NULL_HANDLE;
        VkDeviceMemory memory = VK_NULL_HANDLE;
        VkImageView view = VK_NULL_HANDLE;
        VkSampler sampler = VK_NULL_HANDLE;
        VkDescriptorSet desc_set = VK_NULL_HANDLE;
        uint32_t width = 0, height = 0;
    };

    Texture create_texture(const uint8_t* rgba, uint32_t w, uint32_t h);
    void destroy_texture(Texture& tex);

    // Drawing
    struct DrawQuad {
        float x, y, w, h;          // screen pixels
        float u0, v0, u1, v1;      // UV coords
        float r, g, b, a;          // tint
    };

    bool begin_frame(uint32_t& image_index);
    void begin_render_pass(uint32_t image_index, float clear_r, float clear_g, float clear_b);
    void draw_quad(const DrawQuad& quad, VkDescriptorSet tex_desc);
    void end_render_pass();
    void end_frame(uint32_t image_index);
};
