#include "VulkanRendererContext.h"
#include "../lsfg/vk_dispatch.h"

#include <cstring>
#include <string>
#include <chrono>
#include <vector>

void VulkanRendererContext::createCompositePass() {
    VkAttachmentDescription att{};
    att.format = swapchainFmt;
    att.samples = VK_SAMPLE_COUNT_1_BIT;
    att.loadOp = VK_ATTACHMENT_LOAD_OP_CLEAR;
    att.storeOp = VK_ATTACHMENT_STORE_OP_STORE;
    att.stencilLoadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE;
    att.stencilStoreOp = VK_ATTACHMENT_STORE_OP_DONT_CARE;
    att.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
    att.finalLayout = VK_IMAGE_LAYOUT_GENERAL;

    VkAttachmentReference ref{0, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL};

    VkSubpassDescription sp{};
    sp.pipelineBindPoint = VK_PIPELINE_BIND_POINT_GRAPHICS;
    sp.colorAttachmentCount = 1;
    sp.pColorAttachments = &ref;

    VkSubpassDependency deps[2]{};
    deps[0].srcSubpass = VK_SUBPASS_EXTERNAL;
    deps[0].dstSubpass = 0;
    deps[0].srcStageMask = VK_PIPELINE_STAGE_TRANSFER_BIT | VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT;
    deps[0].dstStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
    deps[0].srcAccessMask = VK_ACCESS_TRANSFER_READ_BIT | VK_ACCESS_SHADER_READ_BIT;
    deps[0].dstAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;

    deps[1].srcSubpass = 0;
    deps[1].dstSubpass = VK_SUBPASS_EXTERNAL;
    deps[1].srcStageMask = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
    deps[1].dstStageMask = VK_PIPELINE_STAGE_TRANSFER_BIT | VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT;
    deps[1].srcAccessMask = VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT;
    deps[1].dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT | VK_ACCESS_SHADER_READ_BIT;

    VkRenderPassCreateInfo rci{};
    rci.sType = VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO;
    rci.attachmentCount = 1;
    rci.pAttachments = &att;
    rci.subpassCount = 1;
    rci.pSubpasses = &sp;
    rci.dependencyCount = 2;
    rci.pDependencies = deps;

    if (vk_.CreateRenderPass(device, &rci, nullptr, &compositePass) != VK_SUCCESS) {
        RLOG_E("Failed to create composite pass");
    }
}

void VulkanRendererContext::destroyOneComposite(VkCompositeTarget& c) {
    if (c.framebuffer != VK_NULL_HANDLE) { vk_.DestroyFramebuffer(device, c.framebuffer, nullptr); c.framebuffer = VK_NULL_HANDLE; }
    if (c.view != VK_NULL_HANDLE)        { vk_.DestroyImageView(device, c.view, nullptr); c.view = VK_NULL_HANDLE; }
    if (c.image != VK_NULL_HANDLE)       { vk_.DestroyImage(device, c.image, nullptr); c.image = VK_NULL_HANDLE; }
    if (c.memory != VK_NULL_HANDLE)      { vk_.FreeMemory(device, c.memory, nullptr); c.memory = VK_NULL_HANDLE; }
    c.width = c.height = 0;
}

void VulkanRendererContext::destroyCompositeTargets() {
    for (uint32_t i = 0; i < VK_MAX_COMPOSITE_TARGETS; i++) {
        destroyOneComposite(composite[i]);
    }
    compositeCount = 0;
    compositeBuilt = false;
}

bool VulkanRendererContext::createOneComposite(VkCompositeTarget& c, uint32_t w, uint32_t h) {
    c.width = w;
    c.height = h;

    VkImageCreateInfo ic{};
    ic.sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO;
    ic.imageType = VK_IMAGE_TYPE_2D;
    ic.format = swapchainFmt;
    ic.extent.width = w;
    ic.extent.height = h;
    ic.extent.depth = 1;
    ic.mipLevels = 1;
    ic.arrayLayers = 1;
    ic.samples = VK_SAMPLE_COUNT_1_BIT;
    ic.tiling = VK_IMAGE_TILING_OPTIMAL;
    ic.usage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_SAMPLED_BIT
             | VK_IMAGE_USAGE_STORAGE_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
    // ZeroFG and WFG blit their picture in; LSFG writes it from a shader.
    if (framegenNow.kind != FRAMEGEN_LSFG) ic.usage |= VK_IMAGE_USAGE_TRANSFER_DST_BIT;
    ic.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
    ic.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
    if (vk_.CreateImage(device, &ic, nullptr, &c.image) != VK_SUCCESS) return false;

    VkMemoryRequirements mr;
    vk_.GetImageMemoryRequirements(device, c.image, &mr);
    VkMemoryAllocateInfo ai{};
    ai.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
    ai.allocationSize = mr.size;
    try {
        ai.memoryTypeIndex = findMemType(mr.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
    } catch (...) {
        vk_.DestroyImage(device, c.image, nullptr);
        c.image = VK_NULL_HANDLE;
        return false;
    }
    if (vk_.AllocateMemory(device, &ai, nullptr, &c.memory) != VK_SUCCESS) {
        vk_.DestroyImage(device, c.image, nullptr);
        c.image = VK_NULL_HANDLE;
        return false;
    }
    vk_.BindImageMemory(device, c.image, c.memory, 0);

    VkImageViewCreateInfo vi{};
    vi.sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
    vi.image = c.image;
    vi.viewType = VK_IMAGE_VIEW_TYPE_2D;
    vi.format = ic.format;
    vi.subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
    vi.subresourceRange.levelCount = 1;
    vi.subresourceRange.layerCount = 1;
    if (vk_.CreateImageView(device, &vi, nullptr, &c.view) != VK_SUCCESS) {
        vk_.FreeMemory(device, c.memory, nullptr);
        vk_.DestroyImage(device, c.image, nullptr);
        c.memory = VK_NULL_HANDLE;
        c.image = VK_NULL_HANDLE;
        return false;
    }

    if (compositePass == VK_NULL_HANDLE) {
        createCompositePass();
    }
    if (compositePass == VK_NULL_HANDLE) {
        destroyOneComposite(c);
        return false;
    }

    VkFramebufferCreateInfo fbci{};
    fbci.sType = VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO;
    fbci.renderPass = compositePass;
    fbci.attachmentCount = 1;
    fbci.pAttachments = &c.view;
    fbci.width = w;
    fbci.height = h;
    fbci.layers = 1;
    if (vk_.CreateFramebuffer(device, &fbci, nullptr, &c.framebuffer) != VK_SUCCESS) {
        vk_.DestroyImageView(device, c.view, nullptr);
        vk_.FreeMemory(device, c.memory, nullptr);
        vk_.DestroyImage(device, c.image, nullptr);
        c.view = VK_NULL_HANDLE;
        c.memory = VK_NULL_HANDLE;
        c.image = VK_NULL_HANDLE;
        return false;
    }

    return true;
}

bool VulkanRendererContext::createCompositeTargets(uint32_t w, uint32_t h, uint32_t count) {
    if (count == 0 || count > VK_MAX_COMPOSITE_TARGETS) return false;
    if (compositeBuilt && compositeCount == count
        && composite[0].width == w && composite[0].height == h) {
        return true;
    }

    destroyCompositeTargets();
    for (uint32_t i = 0; i < count; i++) {
        if (!createOneComposite(composite[i], w, h)) {
            destroyCompositeTargets();
            return false;
        }
    }
    compositeCount = count;
    compositeBuilt = true;
    return true;
}

void VulkanRendererContext::destroyFramegen() {
    if (!framegen) return;
    framegen.reset();
    framegenRealFrames = 0;
    framegenMadeFrames = 0;
}

void VulkanRendererContext::waitForFrames() {
    for (auto& f : inFlightFences) {
        if (f != VK_NULL_HANDLE) vk_.WaitForFences(device, 1, &f, VK_TRUE, UINT64_MAX);
    }
}

FramegenConfig VulkanRendererContext::framegenConfig() const {
    return {framegenNow.multiplier, framegenNow.targetRate, framegenNow.flowScale, framegenRefreshRate};
}

void VulkanRendererContext::takeFramegenSettings() {
    const uint32_t images = framegenExtraImages();
    bool restart;
    {
        std::lock_guard<std::mutex> lk(framegenWantedMutex);
        if (!framegenChanged) return;
        framegenChanged = false;
        restart = framegenRestart;
        framegenRestart = false;
        framegenNow = framegenWanted;
        if (restart) framegenFailed.store(false);
    }
    if (restart) {
        waitForFrames();
        if (framegen && !framegenNow.enabled) framegenReport.line("off engine=\"%s\"", framegen->name());
        destroyFramegen();
        framegenBuild.abandon();
    } else if (framegen) {
        framegen->configure(framegenConfig());
    }
    if (restart || framegenExtraImages() != images) fbResized.store(true);
}

static FramegenBuilt buildEngine(FramegenBuilt built, const FramegenDevice& device, const FramegenSettings& settings,
                                 const FramegenConfig& config, VkExtent2D guest, VkExtent2D size, VkFormat format) {
    const auto start = std::chrono::steady_clock::now();
    if (built.fresh) {
        if (settings.kind == FRAMEGEN_LSFG) built.engine = createFramegenLsfg(device, settings.lsfgCache);
        if (settings.kind == FRAMEGEN_ZEROFG) built.engine = createFramegenZeroFg(device);
        if (settings.kind == FRAMEGEN_WFG) built.engine = createFramegenWfg(device);
    }
    if (!built.engine) {
        built.failure = settings.kind == FRAMEGEN_LSFG ? "LSFG shaders unavailable" : "engine could not be created";
        return built;
    }

    built.engine->configure(config);
    built.engine->setGuestExtent(guest.width, guest.height);
    if (!built.engine->prepare(size.width, size.height, format)) built.failure = "engine could not be set up at this size";
    built.ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
    return built;
}

// Compiling an engine takes up to seconds on a phone, so it never happens on this thread or under a lock. One build at a
// time; one the player no longer wants frees itself when it is done.
void VulkanRendererContext::buildFramegen() {
    const VkExtent2D guest = framegenGuestExtent();
    if (framegenBuild.busy()) return;
    if (auto built = framegenBuild.take()) {
        if (built->failure) {
            failFramegen(built->failure);
            return;
        }
        framegen = std::move(built->engine);
        framegen->configure(framegenConfig());
        framegenWindow = {};
        if (built->fresh) framegenReport.line("on engine=\"%s\" multiplier=%u", framegen->name(), framegenNow.multiplier);
        framegenReport.line("ready engine=\"%s\" size=%ux%u screen=%ux%u mode=%s why=\"%s\" multiplier=%u images=%zu build_ms=%.0f",
                            framegen->name(), framegenAt.width, framegenAt.height, swapchainExt.width,
                            swapchainExt.height, framegenAt.reduced ? "game" : "screen", framegenWhy,
                            framegenNow.multiplier, swapchainImages.size(), built->ms);
    }

    if (framegen) {
        framegen->setGuestExtent(guest.width, guest.height);
        if (!framegen->needsRebuild(framegenAt.width, framegenAt.height, swapchainFmt)) return;
        waitForFrames();
        framegen->forgetTargets();
    }
    if (framegenNow.kind == FRAMEGEN_LSFG && framegenNow.lsfgCache.empty()) return;

    FramegenBuilt built;
    built.fresh = !framegen;
    built.engine = std::move(framegen);
    framegenBuild.start([built = std::move(built), device = framegenDevice, settings = framegenNow, config = framegenConfig(),
                         guest, size = VkExtent2D{framegenAt.width, framegenAt.height}, format = swapchainFmt]() mutable {
        return buildEngine(std::move(built), device, settings, config, guest, size, format);
    });
}

// The game's window on its own screen, which LSFG scales its motion search to.
VkExtent2D VulkanRendererContext::framegenGuestExtent() const {
    VkExtent2D guest{containerWidth > 0 ? (uint32_t)containerWidth : swapchainExt.width,
                     containerHeight > 0 ? (uint32_t)containerHeight : swapchainExt.height};
    for (const auto& de : frameDraws) {
        if (de.w > 0 && de.h > 0 && (uint32_t)de.w >= guest.width / 2) return {(uint32_t)de.w, (uint32_t)de.h};
    }
    return guest;
}

// Only ZeroFG was measured below the screen's size. LSFG's flow scale is a share of its input, which this would change.
// An effect or another filter does its work while it enlarges the game, so those keep the screen's size too.
FramegenView VulkanRendererContext::planFramegenView() {
    FramegenScene scene;
    {
        std::lock_guard<std::mutex> lk(renderMutex);
        scene = {(float)containerWidth, (float)containerHeight, sceneOffsetX, sceneOffsetY, sceneScaleX, sceneScaleY};
    }
    framegenWhy = framegenNow.kind != FRAMEGEN_ZEROFG ? "engine"
        : !framegenCanEnlarge ? "format"
        : filterMode != 0 ? "filter"
        : activeEffectId != 0 || activeEffectMask != 0 ? "effect"
        : activeBrightness != 0.0f || activeContrast != 0.0f || activeGamma != 1.0f ? "colour" : "";
    const FramegenView view = framegenView(scene, swapchainExt.width, swapchainExt.height, !*framegenWhy);
    if (!*framegenWhy && !view.reduced) framegenWhy = "game size";
    return view;
}

// Plain frames from here on. The engine itself goes once no frame in flight uses it, when the swapchain is rebuilt.
void VulkanRendererContext::failFramegen(const char* reason) {
    if (framegenFailed.exchange(true)) return;
    static const char* const kNames[] = {"LSFG", "ZeroFG", "WFG"};
    framegenReport.line("failed engine=\"%s\" reason=\"%s\"", framegen ? framegen->name() : kNames[framegenNow.kind],
                        reason);
    fbResized.store(true);
}

// Three marks a frame: before the engine takes the real frame in, after that, and after its last generated frame.
// One frame in four is enough for an average and leaves the others alone.
bool VulkanRendererContext::startFramegenTimes(VkCommandBuffer cmd) {
    if (framegenRealFrames % 4 != 0 || !vk_.CreateQueryPool || !vk_.CmdWriteTimestamp) return false;
    if (framegenQueries == VK_NULL_HANDLE) {
        uint32_t families = 0;
        vkd.GetPhysicalDeviceQueueFamilyProperties(physicalDevice, &families, nullptr);
        std::vector<VkQueueFamilyProperties> family(families);
        vkd.GetPhysicalDeviceQueueFamilyProperties(physicalDevice, &families, family.data());
        if (graphicsQueueFamilyIndex >= families || family[graphicsQueueFamilyIndex].timestampValidBits < 32) return false;

        VkQueryPoolCreateInfo qi{};
        qi.sType = VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO;
        qi.queryType = VK_QUERY_TYPE_TIMESTAMP;
        qi.queryCount = 3 * MAX_FRAMES_IN_FLIGHT;
        if (vk_.CreateQueryPool(device, &qi, nullptr, &framegenQueries) != VK_SUCCESS) return false;
    }
    vk_.CmdResetQueryPool(cmd, framegenQueries, 3 * currentFrame, 3);
    markFramegenTime(cmd, 0);
    return true;
}

void VulkanRendererContext::markFramegenTime(VkCommandBuffer cmd, uint32_t mark) {
    vk_.CmdWriteTimestamp(cmd, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, framegenQueries, 3 * currentFrame + mark);
}

// Called once the fence of this frame's last use has passed.
void VulkanRendererContext::readFramegenTimes() {
    const uint32_t made = framegenTimed[currentFrame];
    framegenTimed[currentFrame] = 0;
    if (made == 0) return;

    uint64_t t[3]{};
    if (vk_.GetQueryPoolResults(device, framegenQueries, 3 * currentFrame, 3, sizeof(t), t, sizeof(t[0]),
                                VK_QUERY_RESULT_64_BIT) != VK_SUCCESS || t[1] < t[0] || t[2] < t[1]) return;

    VkPhysicalDeviceProperties props{};
    vk_.GetPhysicalDeviceProperties(physicalDevice, &props);
    const double ms = props.limits.timestampPeriod / 1e6;
    framegenWindow.prepareMs += (double)(t[1] - t[0]) * ms;
    framegenWindow.makeMs += (double)(t[2] - t[1]) * ms;
    framegenWindow.sampledFrames += made;
    framegenWindow.samples++;
}

void VulkanRendererContext::logFramegenStats(uint32_t planned) {
    const uint64_t now = std::chrono::duration_cast<std::chrono::nanoseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
    const uint64_t shown = presentedFrames.load(std::memory_order_relaxed);
    FramegenWindow& w = framegenWindow;
    if (w.startNs == 0) { w.startNs = now; w.onScreenStart = shown; }
    const double seconds = (double)(now - w.startNs) / 1e9;
    if (seconds < 5.0) return;

    const double samples = w.samples ? w.samples : 1;
    const double perMade = w.sampledFrames ? (w.prepareMs + w.makeMs) / w.sampledFrames : 0.0;
    const char* hold = framegen->holdReason();
    framegenReport.line("stats engine=\"%s\" size=%ux%u screen=%ux%u mode=%s why=\"%s\" multiplier=%u planned=%u real_fps=%.1f made_fps=%.1f "
                        "screen_fps=%.1f gpu_ms_per_made=%.2f gpu_prepare_ms=%.2f gpu_make_ms=%.2f gpu_samples=%u "
                        "dropped=%llu present_errors=%llu hold=\"%s\"%s",
                        framegen->name(), framegenAt.width, framegenAt.height, swapchainExt.width, swapchainExt.height,
                        framegenAt.reduced ? "game" : "screen", framegenWhy, framegenNow.multiplier, planned,
                        (double)w.real / seconds, (double)w.made / seconds, (double)(shown - w.onScreenStart) / seconds,
                        perMade, w.prepareMs / samples, w.makeMs / samples, w.samples, (unsigned long long)w.dropped,
                        (unsigned long long)w.presentErrors, hold ? hold : "", spacingStats().c_str());
    w = {};
    w.startNs = now;
    w.onScreenStart = shown;
}

uint32_t VulkanRendererContext::framegenExtraImages() const {
    if (!framegenOn()) return 0;
    if (framegenNow.targetRate != 0) return MAX_GENERATED_FRAMES;

    uint32_t generations = framegenNow.multiplier > 1 ? framegenNow.multiplier - 1 : 1;
    return generations > MAX_GENERATED_FRAMES ? MAX_GENERATED_FRAMES : generations;
}

bool VulkanRendererContext::compositeFormatSupported() {
    if (swapchainFmt == VK_FORMAT_UNDEFINED) return false;

    VkFormatProperties props{};
    vk_.GetPhysicalDeviceFormatProperties(physicalDevice, swapchainFmt, &props);
    framegenCanEnlarge = props.optimalTilingFeatures & VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT;

    const VkFormatFeatureFlags required = VK_FORMAT_FEATURE_STORAGE_IMAGE_BIT
                                        | VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT
                                        | VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT
                                        | VK_FORMAT_FEATURE_BLIT_SRC_BIT
                                        | VK_FORMAT_FEATURE_BLIT_DST_BIT;
    return (props.optimalTilingFeatures & required) == required;
}

void VulkanRendererContext::blitCompositeToSwapchain(VkCommandBuffer cmd, const VkCompositeTarget& src, VkImage dst) {
    transition(cmd, dst,
               VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
               0, VK_ACCESS_TRANSFER_WRITE_BIT,
               VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT);

    VkImageBlit blit{};
    blit.srcSubresource.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
    blit.srcSubresource.layerCount = 1;
    blit.srcOffsets[1].x = (int32_t)src.width;
    blit.srcOffsets[1].y = (int32_t)src.height;
    blit.srcOffsets[1].z = 1;
    blit.dstSubresource.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
    blit.dstSubresource.layerCount = 1;
    blit.dstOffsets[1].x = (int32_t)swapchainExt.width;
    blit.dstOffsets[1].y = (int32_t)swapchainExt.height;
    blit.dstOffsets[1].z = 1;
    vk_.CmdBlitImage(cmd, src.image, VK_IMAGE_LAYOUT_GENERAL,
                     dst, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &blit,
                     src.width == swapchainExt.width && src.height == swapchainExt.height ? VK_FILTER_NEAREST : VK_FILTER_LINEAR);

    transition(cmd, dst,
               VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR,
               VK_ACCESS_TRANSFER_WRITE_BIT, 0,
               VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT);
}

void VulkanRendererContext::setFrameGeneration(const FramegenSettings& settings) {
    if (!framegenArmed) {
        if (settings.enabled && !framegenArmWarned) {
            framegenArmWarned = true;
            RLOG("Frame generation requested but renderer was not armed at launch; ignoring");
        }
        return;
    }
    if (settings.kind < FRAMEGEN_LSFG || settings.kind > FRAMEGEN_WFG) return;
    {
        std::lock_guard<std::mutex> lk(framegenWantedMutex);
        framegenRestart |= settings.enabled != framegenWanted.enabled || settings.kind != framegenWanted.kind
            || (settings.kind == FRAMEGEN_LSFG && settings.lsfgCache != framegenWanted.lsfgCache);
        framegenWanted = settings;
        framegenChanged = true;
    }
    configDirty.store(true, std::memory_order_release);
    needsRender.store(true, std::memory_order_release);
    dirtyCV.notify_one();
}

bool VulkanRendererContext::isFrameGenerationSupported() {
    std::lock_guard<std::mutex> lk(framegenWantedMutex);
    return framegenArmed && framegenSupported && (framegenRestart || !framegenFailed.load());
}

void VulkanRendererContext::setSourceFrameCount(uint64_t count) {
    framegenSourceFrames.store(count, std::memory_order_relaxed);
}

void VulkanRendererContext::setFrameGenerationRefreshRate(float hz) {
    const int32_t mhz = hz > 0.0f ? (int32_t)(hz * 1000.0f + 0.5f) : 0;
    framegenRefreshMhz.store(mhz, std::memory_order_relaxed);
}

uint64_t VulkanRendererContext::getGeneratedFrameCount() const {
    return framegenMadeFrames;
}

uint64_t VulkanRendererContext::getPresentedFrameCount() const {
    return presentedFrames.load(std::memory_order_relaxed);
}

uint64_t VulkanRendererContext::getRealFrameCount() const {
    return framegenRealFrames;
}

uint64_t VulkanRendererContext::getSourceFrameCount() const {
    return framegenSourceFrames.load(std::memory_order_relaxed);
}
