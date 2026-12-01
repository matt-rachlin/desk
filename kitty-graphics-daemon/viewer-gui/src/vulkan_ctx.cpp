#include "vulkan_ctx.h"
#include <vulkan/vulkan_wayland.h>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <vector>

#define VK_CHECK(x) do { \
    VkResult _r = (x); \
    if (_r != VK_SUCCESS) { \
        std::fprintf(stderr, "Vulkan error %d at %s:%d\n", _r, __FILE__, __LINE__); \
        return false; \
    } \
} while (0)

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

static std::vector<char> read_file(const std::string& path) {
    std::ifstream f(path, std::ios::ate | std::ios::binary);
    if (!f.is_open()) return {};
    auto size = static_cast<size_t>(f.tellg());
    std::vector<char> buf(size);
    f.seekg(0);
    f.read(buf.data(), static_cast<std::streamsize>(size));
    return buf;
}

static VkShaderModule load_shader_module(VkDevice device, const std::string& path) {
    auto code = read_file(path);
    if (code.empty()) {
        std::fprintf(stderr, "Failed to read shader: %s\n", path.c_str());
        return VK_NULL_HANDLE;
    }
    VkShaderModuleCreateInfo ci{};
    ci.sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO;
    ci.codeSize = code.size();
    ci.pCode = reinterpret_cast<const uint32_t*>(code.data());
    VkShaderModule mod = VK_NULL_HANDLE;
    if (vkCreateShaderModule(device, &ci, nullptr, &mod) != VK_SUCCESS) {
        std::fprintf(stderr, "Failed to create shader module: %s\n", path.c_str());
        return VK_NULL_HANDLE;
    }
    return mod;
}

static void make_ortho(float* m, float l, float r, float b, float t) {
    std::memset(m, 0, 16 * sizeof(float));
    m[0]  =  2.0f / (r - l);
    m[5]  =  2.0f / (t - b);
    m[10] = -1.0f;
    m[12] = -(r + l) / (r - l);
    m[13] = -(t + b) / (t - b);
    m[15] =  1.0f;
}

// Multiply 4x4 matrices: out = a * b (column-major)
static void mat4_mul(float* out, const float* a, const float* b) {
    float tmp[16];
    for (int c = 0; c < 4; c++) {
        for (int r = 0; r < 4; r++) {
            tmp[c * 4 + r] = 0.0f;
            for (int k = 0; k < 4; k++)
                tmp[c * 4 + r] += a[k * 4 + r] * b[c * 4 + k];
        }
    }
    std::memcpy(out, tmp, sizeof(tmp));
}

// ---------------------------------------------------------------------------
// Swapchain creation (used by init and recreate)
// ---------------------------------------------------------------------------

static bool create_swapchain_resources(VulkanContext& ctx, int width, int height,
                                       VkSwapchainKHR old_swapchain) {
    // Query surface capabilities
    VkSurfaceCapabilitiesKHR caps;
    VK_CHECK(vkGetPhysicalDeviceSurfaceCapabilitiesKHR(ctx.physical_device, ctx.surface, &caps));

    // Choose format
    uint32_t fmt_count = 0;
    vkGetPhysicalDeviceSurfaceFormatsKHR(ctx.physical_device, ctx.surface, &fmt_count, nullptr);
    std::vector<VkSurfaceFormatKHR> formats(fmt_count);
    vkGetPhysicalDeviceSurfaceFormatsKHR(ctx.physical_device, ctx.surface, &fmt_count, formats.data());

    VkSurfaceFormatKHR chosen_fmt = formats[0];
    for (auto& f : formats) {
        if (f.format == VK_FORMAT_B8G8R8A8_SRGB &&
            f.colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) {
            chosen_fmt = f;
            break;
        }
    }
    ctx.swapchain_format = chosen_fmt.format;

    // Extent
    VkExtent2D extent;
    if (caps.currentExtent.width != UINT32_MAX) {
        extent = caps.currentExtent;
    } else {
        extent.width = static_cast<uint32_t>(width);
        extent.height = static_cast<uint32_t>(height);
        if (extent.width < caps.minImageExtent.width) extent.width = caps.minImageExtent.width;
        if (extent.width > caps.maxImageExtent.width) extent.width = caps.maxImageExtent.width;
        if (extent.height < caps.minImageExtent.height) extent.height = caps.minImageExtent.height;
        if (extent.height > caps.maxImageExtent.height) extent.height = caps.maxImageExtent.height;
    }
    ctx.swapchain_extent = extent;

    // Image count
    uint32_t img_count = caps.minImageCount + 1;
    if (caps.maxImageCount > 0 && img_count > caps.maxImageCount)
        img_count = caps.maxImageCount;

    VkSwapchainCreateInfoKHR sc_ci{};
    sc_ci.sType = VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR;
    sc_ci.surface = ctx.surface;
    sc_ci.minImageCount = img_count;
    sc_ci.imageFormat = chosen_fmt.format;
    sc_ci.imageColorSpace = chosen_fmt.colorSpace;
    sc_ci.imageExtent = extent;
    sc_ci.imageArrayLayers = 1;
    sc_ci.imageUsage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
    sc_ci.imageSharingMode = VK_SHARING_MODE_EXCLUSIVE;
    sc_ci.preTransform = caps.currentTransform;
    sc_ci.compositeAlpha = VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
    sc_ci.presentMode = VK_PRESENT_MODE_FIFO_KHR;
    sc_ci.clipped = VK_TRUE;
    sc_ci.oldSwapchain = old_swapchain;

    VK_CHECK(vkCreateSwapchainKHR(ctx.device, &sc_ci, nullptr, &ctx.swapchain));

    // Get images
    uint32_t sc_img_count = 0;
    vkGetSwapchainImagesKHR(ctx.device, ctx.swapchain, &sc_img_count, nullptr);
    ctx.swapchain_images.resize(sc_img_count);
    vkGetSwapchainImagesKHR(ctx.device, ctx.swapchain, &sc_img_count, ctx.swapchain_images.data());

    // Create image views
    ctx.swapchain_views.resize(sc_img_count);
    for (uint32_t i = 0; i < sc_img_count; i++) {
        VkImageViewCreateInfo iv_ci{};
        iv_ci.sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
        iv_ci.image = ctx.swapchain_images[i];
        iv_ci.viewType = VK_IMAGE_VIEW_TYPE_2D;
        iv_ci.format = ctx.swapchain_format;
        iv_ci.subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
        iv_ci.subresourceRange.levelCount = 1;
        iv_ci.subresourceRange.layerCount = 1;
        VK_CHECK(vkCreateImageView(ctx.device, &iv_ci, nullptr, &ctx.swapchain_views[i]));
    }

    // Create framebuffers
    ctx.framebuffers.resize(sc_img_count);
    for (uint32_t i = 0; i < sc_img_count; i++) {
        VkFramebufferCreateInfo fb_ci{};
        fb_ci.sType = VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO;
        fb_ci.renderPass = ctx.render_pass;
        fb_ci.attachmentCount = 1;
        fb_ci.pAttachments = &ctx.swapchain_views[i];
        fb_ci.width = extent.width;
        fb_ci.height = extent.height;
        fb_ci.layers = 1;
        VK_CHECK(vkCreateFramebuffer(ctx.device, &fb_ci, nullptr, &ctx.framebuffers[i]));
    }

    return true;
}

// ---------------------------------------------------------------------------
// VulkanContext::init
// ---------------------------------------------------------------------------

bool VulkanContext::init(wl_display* wl_dpy, wl_surface* wl_surf, int width, int height,
                         const std::string& shader_dir) {
    // 1. Instance
    {
        VkApplicationInfo app_info{};
        app_info.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
        app_info.pApplicationName = "kgview-gui";
        app_info.applicationVersion = VK_MAKE_VERSION(0, 1, 0);
        app_info.pEngineName = "none";
        app_info.apiVersion = VK_API_VERSION_1_0;

        const char* exts[] = {
            VK_KHR_SURFACE_EXTENSION_NAME,
            VK_KHR_WAYLAND_SURFACE_EXTENSION_NAME,
        };

        VkInstanceCreateInfo ci{};
        ci.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
        ci.pApplicationInfo = &app_info;
        ci.enabledExtensionCount = 2;
        ci.ppEnabledExtensionNames = exts;

        VK_CHECK(vkCreateInstance(&ci, nullptr, &instance));
    }

    // 2. Surface
    {
        VkWaylandSurfaceCreateInfoKHR ci{};
        ci.sType = VK_STRUCTURE_TYPE_WAYLAND_SURFACE_CREATE_INFO_KHR;
        ci.display = wl_dpy;
        ci.surface = wl_surf;
        VK_CHECK(vkCreateWaylandSurfaceKHR(instance, &ci, nullptr, &surface));
    }

    // 3. Pick physical device
    {
        uint32_t count = 0;
        vkEnumeratePhysicalDevices(instance, &count, nullptr);
        if (count == 0) {
            std::fprintf(stderr, "No Vulkan devices found\n");
            return false;
        }
        std::vector<VkPhysicalDevice> devices(count);
        vkEnumeratePhysicalDevices(instance, &count, devices.data());

        // Prefer discrete GPU
        physical_device = devices[0];
        for (auto& dev : devices) {
            VkPhysicalDeviceProperties props;
            vkGetPhysicalDeviceProperties(dev, &props);
            if (props.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU) {
                physical_device = dev;
                break;
            }
        }

        VkPhysicalDeviceProperties chosen_props;
        vkGetPhysicalDeviceProperties(physical_device, &chosen_props);
        std::printf("Vulkan device: %s\n", chosen_props.deviceName);
    }

    // 4. Find graphics queue family with present support
    {
        uint32_t qf_count = 0;
        vkGetPhysicalDeviceQueueFamilyProperties(physical_device, &qf_count, nullptr);
        std::vector<VkQueueFamilyProperties> qf_props(qf_count);
        vkGetPhysicalDeviceQueueFamilyProperties(physical_device, &qf_count, qf_props.data());

        bool found = false;
        for (uint32_t i = 0; i < qf_count; i++) {
            VkBool32 present_support = VK_FALSE;
            vkGetPhysicalDeviceSurfaceSupportKHR(physical_device, i, surface, &present_support);
            if ((qf_props[i].queueFlags & VK_QUEUE_GRAPHICS_BIT) && present_support) {
                graphics_family = i;
                found = true;
                break;
            }
        }
        if (!found) {
            std::fprintf(stderr, "No graphics+present queue family found\n");
            return false;
        }
    }

    // 5. Create logical device
    {
        float priority = 1.0f;
        VkDeviceQueueCreateInfo q_ci{};
        q_ci.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO;
        q_ci.queueFamilyIndex = graphics_family;
        q_ci.queueCount = 1;
        q_ci.pQueuePriorities = &priority;

        const char* dev_exts[] = { VK_KHR_SWAPCHAIN_EXTENSION_NAME };

        VkDeviceCreateInfo ci{};
        ci.sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO;
        ci.queueCreateInfoCount = 1;
        ci.pQueueCreateInfos = &q_ci;
        ci.enabledExtensionCount = 1;
        ci.ppEnabledExtensionNames = dev_exts;

        VK_CHECK(vkCreateDevice(physical_device, &ci, nullptr, &device));
    }

    // 6. Get queue
    vkGetDeviceQueue(device, graphics_family, 0, &graphics_queue);

    // 7. Memory properties
    vkGetPhysicalDeviceMemoryProperties(physical_device, &mem_props);

    // 8. Render pass
    {
        VkAttachmentDescription color_att{};
        color_att.format = VK_FORMAT_B8G8R8A8_SRGB; // will be updated after swapchain
        color_att.samples = VK_SAMPLE_COUNT_1_BIT;
        color_att.loadOp = VK_ATTACHMENT_LOAD_OP_CLEAR;
        color_att.storeOp = VK_ATTACHMENT_STORE_OP_STORE;
        color_att.stencilLoadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE;
        color_att.stencilStoreOp = VK_ATTACHMENT_STORE_OP_DONT_CARE;
        color_att.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
        color_att.finalLayout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;

        VkAttachmentReference color_ref{};
        color_ref.attachment = 0;
        color_ref.layout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;

        VkSubpassDescription subpass{};
        subpass.pipelineBindPoint = VK_PIPELINE_BIND_POINT_GRAPHICS;
        subpass.colorAttachmentCount = 1;
        subpass.pColorAttachments = &color_ref;

        VkSubpassDependency dep{};
        dep.srcSubpass = VK_SUBPASS_EXTERNAL;
        dep.dstSubpass = 0;
        dep.srcStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
        dep.srcAccessMask = 0;
        dep.dstStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
        dep.dstAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;

        VkRenderPassCreateInfo rp_ci{};
        rp_ci.sType = VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO;
        rp_ci.attachmentCount = 1;
        rp_ci.pAttachments = &color_att;
        rp_ci.subpassCount = 1;
        rp_ci.pSubpasses = &subpass;
        rp_ci.dependencyCount = 1;
        rp_ci.pDependencies = &dep;

        VK_CHECK(vkCreateRenderPass(device, &rp_ci, nullptr, &render_pass));
    }

    // 9. Create swapchain (need render_pass first for framebuffers)
    if (!create_swapchain_resources(*this, width, height, VK_NULL_HANDLE))
        return false;

    // Now that we know the actual swapchain format, recreate render pass if format differs
    // (the render pass was created with B8G8R8A8_SRGB assumption; fix if needed)
    if (swapchain_format != VK_FORMAT_B8G8R8A8_SRGB) {
        // Destroy old framebuffers, render pass, and recreate
        for (auto fb : framebuffers) vkDestroyFramebuffer(device, fb, nullptr);
        framebuffers.clear();
        vkDestroyRenderPass(device, render_pass, nullptr);

        VkAttachmentDescription color_att{};
        color_att.format = swapchain_format;
        color_att.samples = VK_SAMPLE_COUNT_1_BIT;
        color_att.loadOp = VK_ATTACHMENT_LOAD_OP_CLEAR;
        color_att.storeOp = VK_ATTACHMENT_STORE_OP_STORE;
        color_att.stencilLoadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE;
        color_att.stencilStoreOp = VK_ATTACHMENT_STORE_OP_DONT_CARE;
        color_att.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
        color_att.finalLayout = VK_IMAGE_LAYOUT_PRESENT_SRC_KHR;

        VkAttachmentReference color_ref{};
        color_ref.attachment = 0;
        color_ref.layout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;

        VkSubpassDescription subpass{};
        subpass.pipelineBindPoint = VK_PIPELINE_BIND_POINT_GRAPHICS;
        subpass.colorAttachmentCount = 1;
        subpass.pColorAttachments = &color_ref;

        VkSubpassDependency dep{};
        dep.srcSubpass = VK_SUBPASS_EXTERNAL;
        dep.dstSubpass = 0;
        dep.srcStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
        dep.srcAccessMask = 0;
        dep.dstStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
        dep.dstAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;

        VkRenderPassCreateInfo rp_ci{};
        rp_ci.sType = VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO;
        rp_ci.attachmentCount = 1;
        rp_ci.pAttachments = &color_att;
        rp_ci.subpassCount = 1;
        rp_ci.pSubpasses = &subpass;
        rp_ci.dependencyCount = 1;
        rp_ci.pDependencies = &dep;

        VK_CHECK(vkCreateRenderPass(device, &rp_ci, nullptr, &render_pass));

        // Recreate framebuffers with correct render pass
        framebuffers.resize(swapchain_images.size());
        for (size_t i = 0; i < swapchain_images.size(); i++) {
            VkFramebufferCreateInfo fb_ci{};
            fb_ci.sType = VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO;
            fb_ci.renderPass = render_pass;
            fb_ci.attachmentCount = 1;
            fb_ci.pAttachments = &swapchain_views[i];
            fb_ci.width = swapchain_extent.width;
            fb_ci.height = swapchain_extent.height;
            fb_ci.layers = 1;
            VK_CHECK(vkCreateFramebuffer(device, &fb_ci, nullptr, &framebuffers[i]));
        }
    }

    // 10. Load shaders
    VkShaderModule vert_mod = load_shader_module(device, shader_dir + "/quad.vert.spv");
    VkShaderModule frag_mod = load_shader_module(device, shader_dir + "/quad.frag.spv");
    if (vert_mod == VK_NULL_HANDLE || frag_mod == VK_NULL_HANDLE) {
        if (vert_mod) vkDestroyShaderModule(device, vert_mod, nullptr);
        if (frag_mod) vkDestroyShaderModule(device, frag_mod, nullptr);
        std::fprintf(stderr, "Failed to load shaders from %s\n", shader_dir.c_str());
        return false;
    }

    // 11. Descriptor set layout: 1 combined image sampler at binding 0
    {
        VkDescriptorSetLayoutBinding binding{};
        binding.binding = 0;
        binding.descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
        binding.descriptorCount = 1;
        binding.stageFlags = VK_SHADER_STAGE_FRAGMENT_BIT;

        VkDescriptorSetLayoutCreateInfo ci{};
        ci.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO;
        ci.bindingCount = 1;
        ci.pBindings = &binding;
        VK_CHECK(vkCreateDescriptorSetLayout(device, &ci, nullptr, &desc_set_layout));
    }

    // 12. Pipeline layout
    {
        VkPushConstantRange pc_range{};
        pc_range.stageFlags = VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT;
        pc_range.offset = 0;
        pc_range.size = sizeof(PushConstants);

        VkPipelineLayoutCreateInfo ci{};
        ci.sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO;
        ci.setLayoutCount = 1;
        ci.pSetLayouts = &desc_set_layout;
        ci.pushConstantRangeCount = 1;
        ci.pPushConstantRanges = &pc_range;
        VK_CHECK(vkCreatePipelineLayout(device, &ci, nullptr, &pipeline_layout));
    }

    // 13. Graphics pipeline
    {
        VkPipelineShaderStageCreateInfo stages[2]{};
        stages[0].sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
        stages[0].stage = VK_SHADER_STAGE_VERTEX_BIT;
        stages[0].module = vert_mod;
        stages[0].pName = "main";
        stages[1].sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
        stages[1].stage = VK_SHADER_STAGE_FRAGMENT_BIT;
        stages[1].module = frag_mod;
        stages[1].pName = "main";

        // No vertex input (generated in shader)
        VkPipelineVertexInputStateCreateInfo vert_input{};
        vert_input.sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO;

        VkPipelineInputAssemblyStateCreateInfo input_asm{};
        input_asm.sType = VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO;
        input_asm.topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;

        VkPipelineViewportStateCreateInfo vp_state{};
        vp_state.sType = VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO;
        vp_state.viewportCount = 1;
        vp_state.scissorCount = 1;

        VkPipelineRasterizationStateCreateInfo raster{};
        raster.sType = VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO;
        raster.polygonMode = VK_POLYGON_MODE_FILL;
        raster.cullMode = VK_CULL_MODE_NONE;
        raster.frontFace = VK_FRONT_FACE_CLOCKWISE;
        raster.lineWidth = 1.0f;

        VkPipelineMultisampleStateCreateInfo msaa{};
        msaa.sType = VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO;
        msaa.rasterizationSamples = VK_SAMPLE_COUNT_1_BIT;

        VkPipelineColorBlendAttachmentState blend_att{};
        blend_att.blendEnable = VK_TRUE;
        blend_att.srcColorBlendFactor = VK_BLEND_FACTOR_SRC_ALPHA;
        blend_att.dstColorBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA;
        blend_att.colorBlendOp = VK_BLEND_OP_ADD;
        blend_att.srcAlphaBlendFactor = VK_BLEND_FACTOR_ONE;
        blend_att.dstAlphaBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA;
        blend_att.alphaBlendOp = VK_BLEND_OP_ADD;
        blend_att.colorWriteMask = VK_COLOR_COMPONENT_R_BIT | VK_COLOR_COMPONENT_G_BIT |
                                   VK_COLOR_COMPONENT_B_BIT | VK_COLOR_COMPONENT_A_BIT;

        VkPipelineColorBlendStateCreateInfo blend{};
        blend.sType = VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO;
        blend.attachmentCount = 1;
        blend.pAttachments = &blend_att;

        VkDynamicState dyn_states[] = { VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR };
        VkPipelineDynamicStateCreateInfo dyn{};
        dyn.sType = VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO;
        dyn.dynamicStateCount = 2;
        dyn.pDynamicStates = dyn_states;

        VkGraphicsPipelineCreateInfo pipe_ci{};
        pipe_ci.sType = VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO;
        pipe_ci.stageCount = 2;
        pipe_ci.pStages = stages;
        pipe_ci.pVertexInputState = &vert_input;
        pipe_ci.pInputAssemblyState = &input_asm;
        pipe_ci.pViewportState = &vp_state;
        pipe_ci.pRasterizationState = &raster;
        pipe_ci.pMultisampleState = &msaa;
        pipe_ci.pColorBlendState = &blend;
        pipe_ci.pDynamicState = &dyn;
        pipe_ci.layout = pipeline_layout;
        pipe_ci.renderPass = render_pass;
        pipe_ci.subpass = 0;

        VK_CHECK(vkCreateGraphicsPipelines(device, VK_NULL_HANDLE, 1, &pipe_ci, nullptr, &pipeline));
    }

    // Cleanup shader modules (no longer needed after pipeline creation)
    vkDestroyShaderModule(device, vert_mod, nullptr);
    vkDestroyShaderModule(device, frag_mod, nullptr);

    // 14. Descriptor pool
    {
        VkDescriptorPoolSize pool_size{};
        pool_size.type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
        pool_size.descriptorCount = 64;

        VkDescriptorPoolCreateInfo ci{};
        ci.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO;
        ci.flags = VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT;
        ci.maxSets = 64;
        ci.poolSizeCount = 1;
        ci.pPoolSizes = &pool_size;
        VK_CHECK(vkCreateDescriptorPool(device, &ci, nullptr, &desc_pool));
    }

    // 15. Command pool + buffer
    {
        VkCommandPoolCreateInfo ci{};
        ci.sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO;
        ci.flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
        ci.queueFamilyIndex = graphics_family;
        VK_CHECK(vkCreateCommandPool(device, &ci, nullptr, &cmd_pool));

        VkCommandBufferAllocateInfo ai{};
        ai.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
        ai.commandPool = cmd_pool;
        ai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
        ai.commandBufferCount = 1;
        VK_CHECK(vkAllocateCommandBuffers(device, &ai, &cmd_buf));
    }

    // 16. Sync objects
    {
        VkSemaphoreCreateInfo sem_ci{};
        sem_ci.sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO;
        VK_CHECK(vkCreateSemaphore(device, &sem_ci, nullptr, &sem_image_available));
        VK_CHECK(vkCreateSemaphore(device, &sem_ci, nullptr, &sem_render_done));

        VkFenceCreateInfo fence_ci{};
        fence_ci.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO;
        fence_ci.flags = VK_FENCE_CREATE_SIGNALED_BIT;
        VK_CHECK(vkCreateFence(device, &fence_ci, nullptr, &fence_in_flight));
    }

    return true;
}

// ---------------------------------------------------------------------------
// VulkanContext::destroy
// ---------------------------------------------------------------------------

void VulkanContext::destroy() {
    if (device) vkDeviceWaitIdle(device);

    if (fence_in_flight) { vkDestroyFence(device, fence_in_flight, nullptr); fence_in_flight = VK_NULL_HANDLE; }
    if (sem_render_done) { vkDestroySemaphore(device, sem_render_done, nullptr); sem_render_done = VK_NULL_HANDLE; }
    if (sem_image_available) { vkDestroySemaphore(device, sem_image_available, nullptr); sem_image_available = VK_NULL_HANDLE; }

    if (cmd_pool) { vkDestroyCommandPool(device, cmd_pool, nullptr); cmd_pool = VK_NULL_HANDLE; }

    if (desc_pool) { vkDestroyDescriptorPool(device, desc_pool, nullptr); desc_pool = VK_NULL_HANDLE; }
    if (pipeline) { vkDestroyPipeline(device, pipeline, nullptr); pipeline = VK_NULL_HANDLE; }
    if (pipeline_layout) { vkDestroyPipelineLayout(device, pipeline_layout, nullptr); pipeline_layout = VK_NULL_HANDLE; }
    if (desc_set_layout) { vkDestroyDescriptorSetLayout(device, desc_set_layout, nullptr); desc_set_layout = VK_NULL_HANDLE; }

    for (auto fb : framebuffers) vkDestroyFramebuffer(device, fb, nullptr);
    framebuffers.clear();

    for (auto iv : swapchain_views) vkDestroyImageView(device, iv, nullptr);
    swapchain_views.clear();
    swapchain_images.clear();

    if (render_pass) { vkDestroyRenderPass(device, render_pass, nullptr); render_pass = VK_NULL_HANDLE; }
    if (swapchain) { vkDestroySwapchainKHR(device, swapchain, nullptr); swapchain = VK_NULL_HANDLE; }
    if (surface) { vkDestroySurfaceKHR(instance, surface, nullptr); surface = VK_NULL_HANDLE; }
    if (device) { vkDestroyDevice(device, nullptr); device = VK_NULL_HANDLE; }
    if (instance) { vkDestroyInstance(instance, nullptr); instance = VK_NULL_HANDLE; }
}

// ---------------------------------------------------------------------------
// VulkanContext::recreate_swapchain
// ---------------------------------------------------------------------------

bool VulkanContext::recreate_swapchain(int width, int height) {
    vkDeviceWaitIdle(device);

    // Destroy old framebuffers and image views
    for (auto fb : framebuffers) vkDestroyFramebuffer(device, fb, nullptr);
    framebuffers.clear();
    for (auto iv : swapchain_views) vkDestroyImageView(device, iv, nullptr);
    swapchain_views.clear();
    swapchain_images.clear();

    VkSwapchainKHR old = swapchain;
    swapchain = VK_NULL_HANDLE;

    if (!create_swapchain_resources(*this, width, height, old)) {
        // Try to recover by destroying old and creating fresh
        vkDestroySwapchainKHR(device, old, nullptr);
        return false;
    }

    vkDestroySwapchainKHR(device, old, nullptr);
    return true;
}

// ---------------------------------------------------------------------------
// VulkanContext::find_memory_type
// ---------------------------------------------------------------------------

uint32_t VulkanContext::find_memory_type(uint32_t type_filter, VkMemoryPropertyFlags props) const {
    for (uint32_t i = 0; i < mem_props.memoryTypeCount; i++) {
        if ((type_filter & (1 << i)) && (mem_props.memoryTypes[i].propertyFlags & props) == props)
            return i;
    }
    std::fprintf(stderr, "Failed to find suitable memory type\n");
    return UINT32_MAX;
}

// ---------------------------------------------------------------------------
// VulkanContext::create_texture
// ---------------------------------------------------------------------------

VulkanContext::Texture VulkanContext::create_texture(const uint8_t* rgba, uint32_t w, uint32_t h) {
    Texture tex{};
    tex.width = w;
    tex.height = h;
    VkDeviceSize img_size = static_cast<VkDeviceSize>(w) * h * 4;

    // Staging buffer
    VkBuffer staging_buf = VK_NULL_HANDLE;
    VkDeviceMemory staging_mem = VK_NULL_HANDLE;

    {
        VkBufferCreateInfo buf_ci{};
        buf_ci.sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO;
        buf_ci.size = img_size;
        buf_ci.usage = VK_BUFFER_USAGE_TRANSFER_SRC_BIT;
        buf_ci.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
        if (vkCreateBuffer(device, &buf_ci, nullptr, &staging_buf) != VK_SUCCESS) return tex;

        VkMemoryRequirements mem_req;
        vkGetBufferMemoryRequirements(device, staging_buf, &mem_req);

        VkMemoryAllocateInfo alloc{};
        alloc.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
        alloc.allocationSize = mem_req.size;
        alloc.memoryTypeIndex = find_memory_type(mem_req.memoryTypeBits,
            VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT);
        if (alloc.memoryTypeIndex == UINT32_MAX) {
            vkDestroyBuffer(device, staging_buf, nullptr);
            return tex;
        }

        if (vkAllocateMemory(device, &alloc, nullptr, &staging_mem) != VK_SUCCESS) {
            vkDestroyBuffer(device, staging_buf, nullptr);
            return tex;
        }
        vkBindBufferMemory(device, staging_buf, staging_mem, 0);

        void* mapped = nullptr;
        vkMapMemory(device, staging_mem, 0, img_size, 0, &mapped);
        std::memcpy(mapped, rgba, img_size);
        vkUnmapMemory(device, staging_mem);
    }

    // Create image
    {
        VkImageCreateInfo img_ci{};
        img_ci.sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO;
        img_ci.imageType = VK_IMAGE_TYPE_2D;
        img_ci.format = VK_FORMAT_R8G8B8A8_SRGB;
        img_ci.extent = { w, h, 1 };
        img_ci.mipLevels = 1;
        img_ci.arrayLayers = 1;
        img_ci.samples = VK_SAMPLE_COUNT_1_BIT;
        img_ci.tiling = VK_IMAGE_TILING_OPTIMAL;
        img_ci.usage = VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_SAMPLED_BIT;
        img_ci.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
        if (vkCreateImage(device, &img_ci, nullptr, &tex.image) != VK_SUCCESS) {
            vkDestroyBuffer(device, staging_buf, nullptr);
            vkFreeMemory(device, staging_mem, nullptr);
            return tex;
        }

        VkMemoryRequirements mem_req;
        vkGetImageMemoryRequirements(device, tex.image, &mem_req);

        VkMemoryAllocateInfo alloc{};
        alloc.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
        alloc.allocationSize = mem_req.size;
        alloc.memoryTypeIndex = find_memory_type(mem_req.memoryTypeBits,
            VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
        if (alloc.memoryTypeIndex == UINT32_MAX || vkAllocateMemory(device, &alloc, nullptr, &tex.memory) != VK_SUCCESS) {
            vkDestroyImage(device, tex.image, nullptr);
            tex.image = VK_NULL_HANDLE;
            vkDestroyBuffer(device, staging_buf, nullptr);
            vkFreeMemory(device, staging_mem, nullptr);
            return tex;
        }
        vkBindImageMemory(device, tex.image, tex.memory, 0);
    }

    // Record and submit transfer commands
    {
        VkCommandBufferAllocateInfo ai{};
        ai.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
        ai.commandPool = cmd_pool;
        ai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
        ai.commandBufferCount = 1;

        VkCommandBuffer xfer_cmd;
        vkAllocateCommandBuffers(device, &ai, &xfer_cmd);

        VkCommandBufferBeginInfo begin{};
        begin.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
        begin.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
        vkBeginCommandBuffer(xfer_cmd, &begin);

        // Transition: undefined -> transfer dst
        VkImageMemoryBarrier barrier{};
        barrier.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;
        barrier.oldLayout = VK_IMAGE_LAYOUT_UNDEFINED;
        barrier.newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
        barrier.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        barrier.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        barrier.image = tex.image;
        barrier.subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
        barrier.subresourceRange.levelCount = 1;
        barrier.subresourceRange.layerCount = 1;
        barrier.srcAccessMask = 0;
        barrier.dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
        vkCmdPipelineBarrier(xfer_cmd,
            VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT,
            0, 0, nullptr, 0, nullptr, 1, &barrier);

        // Copy buffer -> image
        VkBufferImageCopy region{};
        region.imageSubresource.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
        region.imageSubresource.layerCount = 1;
        region.imageExtent = { w, h, 1 };
        vkCmdCopyBufferToImage(xfer_cmd, staging_buf, tex.image,
            VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &region);

        // Transition: transfer dst -> shader read only
        barrier.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
        barrier.newLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
        barrier.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
        barrier.dstAccessMask = VK_ACCESS_SHADER_READ_BIT;
        vkCmdPipelineBarrier(xfer_cmd,
            VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
            0, 0, nullptr, 0, nullptr, 1, &barrier);

        vkEndCommandBuffer(xfer_cmd);

        VkSubmitInfo submit{};
        submit.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO;
        submit.commandBufferCount = 1;
        submit.pCommandBuffers = &xfer_cmd;
        VkFenceCreateInfo xfer_fence_ci{};
        xfer_fence_ci.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO;
        VkFence xfer_fence = VK_NULL_HANDLE;
        if (vkCreateFence(device, &xfer_fence_ci, nullptr, &xfer_fence) != VK_SUCCESS) {
            vkFreeCommandBuffers(device, cmd_pool, 1, &xfer_cmd);
            vkDestroyBuffer(device, staging_buf, nullptr);
            vkFreeMemory(device, staging_mem, nullptr);
            vkDestroyImage(device, tex.image, nullptr);
            vkFreeMemory(device, tex.memory, nullptr);
            tex.image = VK_NULL_HANDLE;
            tex.memory = VK_NULL_HANDLE;
            return tex;
        }
        vkQueueSubmit(graphics_queue, 1, &submit, xfer_fence);
        vkWaitForFences(device, 1, &xfer_fence, VK_TRUE, UINT64_MAX);
        vkDestroyFence(device, xfer_fence, nullptr);

        vkFreeCommandBuffers(device, cmd_pool, 1, &xfer_cmd);
    }

    // Destroy staging buffer
    vkDestroyBuffer(device, staging_buf, nullptr);
    vkFreeMemory(device, staging_mem, nullptr);

    // Image view
    {
        VkImageViewCreateInfo iv_ci{};
        iv_ci.sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
        iv_ci.image = tex.image;
        iv_ci.viewType = VK_IMAGE_VIEW_TYPE_2D;
        iv_ci.format = VK_FORMAT_R8G8B8A8_SRGB;
        iv_ci.subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
        iv_ci.subresourceRange.levelCount = 1;
        iv_ci.subresourceRange.layerCount = 1;
        if (vkCreateImageView(device, &iv_ci, nullptr, &tex.view) != VK_SUCCESS) {
            destroy_texture(tex);
            return tex;
        }
    }

    // Sampler
    {
        VkSamplerCreateInfo s_ci{};
        s_ci.sType = VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO;
        s_ci.magFilter = VK_FILTER_LINEAR;
        s_ci.minFilter = VK_FILTER_LINEAR;
        s_ci.addressModeU = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
        s_ci.addressModeV = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
        s_ci.addressModeW = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
        if (vkCreateSampler(device, &s_ci, nullptr, &tex.sampler) != VK_SUCCESS) {
            destroy_texture(tex);
            return tex;
        }
    }

    // Allocate and update descriptor set
    {
        VkDescriptorSetAllocateInfo ds_ai{};
        ds_ai.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO;
        ds_ai.descriptorPool = desc_pool;
        ds_ai.descriptorSetCount = 1;
        ds_ai.pSetLayouts = &desc_set_layout;
        if (vkAllocateDescriptorSets(device, &ds_ai, &tex.desc_set) != VK_SUCCESS) {
            destroy_texture(tex);
            return tex;
        }

        VkDescriptorImageInfo img_info{};
        img_info.sampler = tex.sampler;
        img_info.imageView = tex.view;
        img_info.imageLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;

        VkWriteDescriptorSet write{};
        write.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
        write.dstSet = tex.desc_set;
        write.dstBinding = 0;
        write.descriptorCount = 1;
        write.descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
        write.pImageInfo = &img_info;
        vkUpdateDescriptorSets(device, 1, &write, 0, nullptr);
    }

    return tex;
}

// ---------------------------------------------------------------------------
// VulkanContext::destroy_texture
// ---------------------------------------------------------------------------

void VulkanContext::destroy_texture(Texture& tex) {
    if (tex.desc_set && desc_pool) {
        vkFreeDescriptorSets(device, desc_pool, 1, &tex.desc_set);
        tex.desc_set = VK_NULL_HANDLE;
    }
    if (tex.sampler) { vkDestroySampler(device, tex.sampler, nullptr); tex.sampler = VK_NULL_HANDLE; }
    if (tex.view) { vkDestroyImageView(device, tex.view, nullptr); tex.view = VK_NULL_HANDLE; }
    if (tex.memory) { vkFreeMemory(device, tex.memory, nullptr); tex.memory = VK_NULL_HANDLE; }
    if (tex.image) { vkDestroyImage(device, tex.image, nullptr); tex.image = VK_NULL_HANDLE; }
    tex.width = 0;
    tex.height = 0;
}

// ---------------------------------------------------------------------------
// Drawing: begin_frame, begin_render_pass, draw_quad, end_render_pass, end_frame
// ---------------------------------------------------------------------------

bool VulkanContext::begin_frame(uint32_t& image_index) {
    vkWaitForFences(device, 1, &fence_in_flight, VK_TRUE, UINT64_MAX);

    VkResult result = vkAcquireNextImageKHR(device, swapchain, UINT64_MAX,
                                             sem_image_available, VK_NULL_HANDLE, &image_index);
    if (result == VK_ERROR_OUT_OF_DATE_KHR) {
        recreate_swapchain(swapchain_extent.width, swapchain_extent.height);
        return false;
    }
    if (result != VK_SUCCESS && result != VK_SUBOPTIMAL_KHR) {
        std::fprintf(stderr, "vkAcquireNextImageKHR failed: %d\n", result);
        return false;
    }

    // Reset fence only after successful acquire — avoids deadlock if acquire fails
    vkResetFences(device, 1, &fence_in_flight);

    vkResetCommandBuffer(cmd_buf, 0);
    VkCommandBufferBeginInfo begin{};
    begin.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
    if (vkBeginCommandBuffer(cmd_buf, &begin) != VK_SUCCESS) {
        std::fprintf(stderr, "Failed to begin command buffer\n");
        // Re-signal fence to avoid deadlock on next begin_frame
        vkDestroyFence(device, fence_in_flight, nullptr);
        VkFenceCreateInfo fi{};
        fi.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO;
        fi.flags = VK_FENCE_CREATE_SIGNALED_BIT;
        vkCreateFence(device, &fi, nullptr, &fence_in_flight);
        return false;
    }

    return true;
}

void VulkanContext::begin_render_pass(uint32_t image_index, float clear_r, float clear_g, float clear_b) {
    VkClearValue clear_val{};
    clear_val.color = {{ clear_r, clear_g, clear_b, 1.0f }};

    VkRenderPassBeginInfo rp_begin{};
    rp_begin.sType = VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO;
    rp_begin.renderPass = render_pass;
    rp_begin.framebuffer = framebuffers[image_index];
    rp_begin.renderArea.extent = swapchain_extent;
    rp_begin.clearValueCount = 1;
    rp_begin.pClearValues = &clear_val;
    vkCmdBeginRenderPass(cmd_buf, &rp_begin, VK_SUBPASS_CONTENTS_INLINE);

    VkViewport vp{};
    vp.width = static_cast<float>(swapchain_extent.width);
    vp.height = static_cast<float>(swapchain_extent.height);
    vp.maxDepth = 1.0f;
    vkCmdSetViewport(cmd_buf, 0, 1, &vp);

    VkRect2D scissor{};
    scissor.extent = swapchain_extent;
    vkCmdSetScissor(cmd_buf, 0, 1, &scissor);
}

void VulkanContext::draw_quad(const DrawQuad& quad, VkDescriptorSet tex_desc) {
    // Build MVP: ortho * translate(x,y) * scale(w,h)
    float ortho[16];
    // y-down screen coords: top=0, bottom=height (Vulkan NDC y=-1 is top)
    make_ortho(ortho, 0.0f, static_cast<float>(swapchain_extent.width),
               0.0f, static_cast<float>(swapchain_extent.height));

    // translate * scale combined:
    // [ w  0  0  x ]
    // [ 0  h  0  y ]
    // [ 0  0  1  0 ]
    // [ 0  0  0  1 ]
    float model[16];
    std::memset(model, 0, sizeof(model));
    model[0]  = quad.w;
    model[5]  = quad.h;
    model[10] = 1.0f;
    model[12] = quad.x;
    model[13] = quad.y;
    model[15] = 1.0f;

    PushConstants pc{};
    mat4_mul(pc.mvp, ortho, model);
    pc.tint[0] = quad.r;
    pc.tint[1] = quad.g;
    pc.tint[2] = quad.b;
    pc.tint[3] = quad.a;
    pc.uv_rect[0] = quad.u0;
    pc.uv_rect[1] = quad.v0;
    pc.uv_rect[2] = quad.u1 - quad.u0;
    pc.uv_rect[3] = quad.v1 - quad.v0;

    vkCmdBindPipeline(cmd_buf, VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline);
    vkCmdBindDescriptorSets(cmd_buf, VK_PIPELINE_BIND_POINT_GRAPHICS, pipeline_layout,
                            0, 1, &tex_desc, 0, nullptr);
    vkCmdPushConstants(cmd_buf, pipeline_layout,
                       VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT,
                       0, sizeof(PushConstants), &pc);
    vkCmdDraw(cmd_buf, 6, 1, 0, 0);
}

void VulkanContext::end_render_pass() {
    vkCmdEndRenderPass(cmd_buf);
}

void VulkanContext::end_frame(uint32_t image_index) {
    vkEndCommandBuffer(cmd_buf);

    VkPipelineStageFlags wait_stage = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
    VkSubmitInfo submit{};
    submit.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO;
    submit.waitSemaphoreCount = 1;
    submit.pWaitSemaphores = &sem_image_available;
    submit.pWaitDstStageMask = &wait_stage;
    submit.commandBufferCount = 1;
    submit.pCommandBuffers = &cmd_buf;
    submit.signalSemaphoreCount = 1;
    submit.pSignalSemaphores = &sem_render_done;
    vkQueueSubmit(graphics_queue, 1, &submit, fence_in_flight);

    VkPresentInfoKHR present{};
    present.sType = VK_STRUCTURE_TYPE_PRESENT_INFO_KHR;
    present.waitSemaphoreCount = 1;
    present.pWaitSemaphores = &sem_render_done;
    present.swapchainCount = 1;
    present.pSwapchains = &swapchain;
    present.pImageIndices = &image_index;

    VkResult result = vkQueuePresentKHR(graphics_queue, &present);
    if (result == VK_ERROR_OUT_OF_DATE_KHR) {
        recreate_swapchain(swapchain_extent.width, swapchain_extent.height);
    } else if (result != VK_SUCCESS && result != VK_SUBOPTIMAL_KHR) {
        std::fprintf(stderr, "vkQueuePresentKHR failed: %d\n", result);
    }
}
