#pragma once
#include <vulkan/vulkan.h>
#include <list>
#include <vulkan/vulkan_android.h>
struct VkTable {

    PFN_vkCreateInstance CreateInstance;

    PFN_vkDestroyInstance DestroyInstance;
    PFN_vkEnumeratePhysicalDevices EnumeratePhysicalDevices;
    PFN_vkGetPhysicalDeviceProperties GetPhysicalDeviceProperties;
    PFN_vkGetPhysicalDeviceMemoryProperties GetPhysicalDeviceMemoryProperties;
    PFN_vkGetPhysicalDeviceFormatProperties GetPhysicalDeviceFormatProperties;
    PFN_vkGetPhysicalDeviceSurfaceCapabilitiesKHR GetPhysicalDeviceSurfaceCapabilitiesKHR;
    PFN_vkGetPhysicalDeviceSurfaceFormatsKHR GetPhysicalDeviceSurfaceFormatsKHR;
    PFN_vkGetPhysicalDeviceSurfacePresentModesKHR GetPhysicalDeviceSurfacePresentModesKHR;
    PFN_vkGetPhysicalDeviceQueueFamilyProperties GetPhysicalDeviceQueueFamilyProperties;
    PFN_vkGetPhysicalDeviceSurfaceSupportKHR GetPhysicalDeviceSurfaceSupportKHR;
    PFN_vkCreateDevice CreateDevice;
    PFN_vkDestroySurfaceKHR DestroySurfaceKHR;
    PFN_vkCreateAndroidSurfaceKHR CreateAndroidSurfaceKHR;

    PFN_vkGetDeviceProcAddr GetDeviceProcAddr;
    PFN_vkDestroyDevice DestroyDevice;
    PFN_vkGetDeviceQueue GetDeviceQueue;
    PFN_vkDeviceWaitIdle DeviceWaitIdle;
    PFN_vkCreateSwapchainKHR CreateSwapchainKHR;
    PFN_vkDestroySwapchainKHR DestroySwapchainKHR;
    PFN_vkGetSwapchainImagesKHR GetSwapchainImagesKHR;
    PFN_vkAcquireNextImageKHR AcquireNextImageKHR;
    PFN_vkQueuePresentKHR QueuePresentKHR;
    PFN_vkQueueSubmit QueueSubmit;
    PFN_vkCreateRenderPass CreateRenderPass;
    PFN_vkDestroyRenderPass DestroyRenderPass;
    PFN_vkCreateFramebuffer CreateFramebuffer;
    PFN_vkDestroyFramebuffer DestroyFramebuffer;
    PFN_vkCreateImageView CreateImageView;
    PFN_vkDestroyImageView DestroyImageView;
    PFN_vkCreateImage CreateImage;
    PFN_vkDestroyImage DestroyImage;
    PFN_vkCreateBuffer CreateBuffer;
    PFN_vkDestroyBuffer DestroyBuffer;
    PFN_vkAllocateMemory AllocateMemory;
    PFN_vkFreeMemory FreeMemory;
    PFN_vkMapMemory MapMemory;
    PFN_vkFlushMappedMemoryRanges FlushMappedMemoryRanges;
    PFN_vkBindBufferMemory BindBufferMemory;
    PFN_vkBindImageMemory BindImageMemory;
    PFN_vkGetBufferMemoryRequirements GetBufferMemoryRequirements;
    PFN_vkGetImageMemoryRequirements GetImageMemoryRequirements;
    PFN_vkCreateDescriptorSetLayout CreateDescriptorSetLayout;
    PFN_vkDestroyDescriptorSetLayout DestroyDescriptorSetLayout;
    PFN_vkCreateDescriptorPool CreateDescriptorPool;
    PFN_vkDestroyDescriptorPool DestroyDescriptorPool;
    PFN_vkAllocateDescriptorSets AllocateDescriptorSets;
    PFN_vkFreeDescriptorSets FreeDescriptorSets;
    PFN_vkUpdateDescriptorSets UpdateDescriptorSets;
    PFN_vkCreatePipelineLayout CreatePipelineLayout;
    PFN_vkDestroyPipelineLayout DestroyPipelineLayout;
    PFN_vkCreateShaderModule CreateShaderModule;
    PFN_vkDestroyShaderModule DestroyShaderModule;
    PFN_vkCreateGraphicsPipelines CreateGraphicsPipelines;
    PFN_vkDestroyPipeline DestroyPipeline;
    PFN_vkCreateCommandPool CreateCommandPool;
    PFN_vkDestroyCommandPool DestroyCommandPool;
    PFN_vkAllocateCommandBuffers AllocateCommandBuffers;
    PFN_vkFreeCommandBuffers FreeCommandBuffers;
    PFN_vkBeginCommandBuffer BeginCommandBuffer;
    PFN_vkEndCommandBuffer EndCommandBuffer;
    PFN_vkResetCommandBuffer ResetCommandBuffer;
    PFN_vkCmdBeginRenderPass CmdBeginRenderPass;
    PFN_vkCmdEndRenderPass CmdEndRenderPass;
    PFN_vkCmdBindPipeline CmdBindPipeline;
    PFN_vkCmdBindDescriptorSets CmdBindDescriptorSets;
    PFN_vkCmdDraw CmdDraw;
    PFN_vkCmdPushConstants CmdPushConstants;
    PFN_vkCmdSetViewport CmdSetViewport;
    PFN_vkCmdSetScissor CmdSetScissor;
    PFN_vkCmdPipelineBarrier CmdPipelineBarrier;
    PFN_vkCmdCopyImage CmdCopyImage;
    PFN_vkCmdBlitImage CmdBlitImage;
    PFN_vkCmdCopyBufferToImage CmdCopyBufferToImage;
    PFN_vkCreateSampler CreateSampler;
    PFN_vkDestroySampler DestroySampler;
    PFN_vkCreateSemaphore CreateSemaphore;
    PFN_vkDestroySemaphore DestroySemaphore;
    PFN_vkCreateFence CreateFence;
    PFN_vkDestroyFence DestroyFence;
    PFN_vkWaitForFences WaitForFences;
    PFN_vkResetFences ResetFences;
    PFN_vkGetFenceStatus GetFenceStatus;
    PFN_vkCreateQueryPool CreateQueryPool;
    PFN_vkDestroyQueryPool DestroyQueryPool;
    PFN_vkCmdResetQueryPool CmdResetQueryPool;
    PFN_vkCmdWriteTimestamp CmdWriteTimestamp;
    PFN_vkGetQueryPoolResults GetQueryPoolResults;

    PFN_vkGetAndroidHardwareBufferPropertiesANDROID GetAndroidHardwareBufferPropertiesANDROID;
    PFN_vkGetRefreshCycleDurationGOOGLE GetRefreshCycleDurationGOOGLE;
    PFN_vkGetPastPresentationTimingGOOGLE GetPastPresentationTimingGOOGLE;
};

#include <android/log.h>
#include <string>
#define WLOG_TAG "Winlator_Renderer"
#define RLOG(...) if(verboseLog) __android_log_print(ANDROID_LOG_DEBUG,WLOG_TAG,__VA_ARGS__)
#define RLOG_E(...) __android_log_print(ANDROID_LOG_ERROR,WLOG_TAG,__VA_ARGS__)
#define SCANOUT_LOG(...) __android_log_print(ANDROID_LOG_DEBUG,"Winlator_Scanout",__VA_ARGS__)

#include <vulkan/vulkan_android.h>
#include <android/hardware_buffer.h>
#include <android/native_window.h>
#include <vector>
#include <unordered_map>
#include <thread>
#include <atomic>
#include <mutex>
#include <shared_mutex>
#include <condition_variable>

static constexpr uint32_t MAX_FRAMES_IN_FLIGHT = 2;

#include "../framegen/framegen_build.h"
#include "../framegen/framegen_engine.h"
#include "../framegen/framegen_report.h"
#include "../framegen/framegen_retire.h"
#include "../framegen/framegen_size.h"
#include "../framegen/framegen_spacing.h"

static constexpr uint32_t MAX_GENERATED_FRAMES = 3;

struct VkCompositeTarget {
    VkImage        image = VK_NULL_HANDLE;
    VkImageView    view = VK_NULL_HANDLE;
    VkDeviceMemory memory = VK_NULL_HANDLE;
    VkFramebuffer  framebuffer = VK_NULL_HANDLE;
    uint32_t       width = 0, height = 0;
};

static constexpr uint32_t VK_MAX_COMPOSITE_TARGETS = 8;

struct WindowPushConstants {
    float ndcX0, ndcY0, ndcX1, ndcY1;
    int   useTexAlpha;
    int   effectId;
    float sharpness;
    float resW;
    float resH;
    int   effectMask;
    float brightness;
    float contrast;
    float gamma;
    float outW;   // on-screen quad width  in pixels (for FSR/EASU upscale ratio)
    float outH;   // on-screen quad height in pixels
};

class VulkanRendererContext {
public:
    int64_t enableXrTarget();
    void disableXrTarget();
    int64_t xrTargetExtentPacked();
    VulkanRendererContext(ANativeWindow* window, int cWidth, int cHeight, void* adrenotoolsHandle = nullptr, bool framegenArmed = false);
    ~VulkanRendererContext();

    // Dev builds only. A context uses display timing if this isn't SPACING_NONE when it is made; the other two can change
    // while it runs.
    enum { SPACING_NONE, SPACING_OFF, SPACING_EVEN };
    static std::atomic<int> spacingMode;

    // Everything about frame generation in one change. Only writes it down: the render thread takes it over between two
    // frames and has the engine built on a thread of its own, with plain frames until that is done.
    void setFrameGeneration(const FramegenSettings& settings);
    bool isFrameGenerationSupported();
    std::string takeFrameGenerationReport() { return framegenReport.take(); }
    void setSourceFrameCount(uint64_t count);
    void setFrameGenerationRefreshRate(float hz);
    uint64_t getGeneratedFrameCount() const;
    uint64_t getPresentedFrameCount() const;
    uint64_t getRealFrameCount() const;
    uint64_t getSourceFrameCount() const;

    void onSurfaceResized(int width, int height);
    void setTransform(float ox, float oy, float sx, float sy);
    void updatePointerPosition(short x, short y);
    void updateWindowContent(int64_t id, void* pixels, short w, short h, short stride, int x, int y);
    void updateWindowContentAHB(int64_t id, AHardwareBuffer* ahb, short w, short h, int x, int y);
    void updateCursorImage(void* pixels, short w, short h, short hotX, short hotY);
    void setCursorVisible(bool visible);
    void setRenderList(const int64_t* ids, const int* xs, const int* ys, int count);
    void removeWindow(int64_t id);
    void clearBackbuffer() {}
    void beginBatch() {}
    void endBatch() {}
    void initScanout();
    void destroyScanout();
    void applyScanoutBuffer();
    void initScanoutFromWindows(ANativeWindow* gameWin, ANativeWindow* cursorWin);
    void scanoutSetDst(int x, int y, int w, int h);
    void scanoutSetBuffer(AHardwareBuffer* ahb, int x, int y, int w, int h, int fenceFd = -1);
    void scanoutSetCursorImage(void* pixels, short w, short h, short stride);
    void scanoutSetCursorPos(short x, short y, short hotX, short hotY);
    std::atomic<bool> scanoutActive{false};
    std::atomic<bool> gameFrameDelivered{false};
    std::atomic<bool> surfaceDetached{false};

    void detachSurface();
    bool reattachSurface(ANativeWindow* newWindow);

    bool verboseLog = true;
    void setVerboseLog(bool v) { verboseLog = v; }
    void dumpRendererInfo();

    std::string adrenoDriverPath;
    std::string adrenoDriverName;
    std::string adrenoNativeLibDir;
    void* vulkanHandle = nullptr;
    std::atomic<bool> scanoutBlackFrameDone{false};
    PFN_vkGetInstanceProcAddr gipa = nullptr;
    VkTable vk_ = {};
    void loadCustomDriver();
    void loadInstanceDispatch();
    void loadDeviceDispatch();

    void setFilterMode(int mode);
    void setSwapRB(bool enabled);
    void setEffect(int effectId, float sharpness, int effectMask, float brightness, float contrast, float gamma);
    void setPresentMode(VkPresentModeKHR mode);
    std::vector<int> getSupportedPresentModes() const;

private:
    struct WinTex {
        VkImage              img            = VK_NULL_HANDLE;
        VkDeviceMemory       mem            = VK_NULL_HANDLE;
        VkImageView          view           = VK_NULL_HANDLE;
        VkDescriptorSet      ds             = VK_NULL_HANDLE;
        VkBuffer             stg            = VK_NULL_HANDLE;
        VkDeviceMemory       stgMem         = VK_NULL_HANDLE;
        void*                mapped         = nullptr;
        VkDeviceSize         cap            = 0;
        int                  w              = 0;
        int                  h              = 0;
        bool                 dirty          = false;
        bool                 isAHB          = false;
        bool                 needsTransition = false;
        AHardwareBuffer*     ahb            = nullptr;
    };

    struct RenderEntry { int64_t id; int x, y; };
    struct DrawEntry {
        VkImage         img            = VK_NULL_HANDLE;
        VkDescriptorSet ds             = VK_NULL_HANDLE;
        VkBuffer        upload         = VK_NULL_HANDLE;
        int             x=0, y=0, w=0, h=0;
        bool            needsTransition = false;
        bool            isAHB          = false;
    };

    ANativeWindow* window;
    int surfaceWidth, surfaceHeight, containerWidth, containerHeight;
    std::atomic<uint64_t> reportedSize{0}; // width << 32 | height from Android, 0 until it reports one for this window
    void* adrenotoolsHandle = nullptr;
    int filterMode = 0;
    bool swapRB = false;
    int activeEffectId = 0;
    float activeSharpness = 1.0f;
    int activeEffectMask = 0;
    float activeBrightness = 0.0f;
    float activeContrast = 0.0f;
    float activeGamma = 1.0f;
    float maxAnisotropy           = 1.0f;
    bool  cubicSupported          = false;
    VkPhysicalDeviceMemoryProperties memProperties{};
    VkPresentModeKHR requestedPresentMode = VK_PRESENT_MODE_FIFO_KHR;
    uint32_t graphicsQueueFamilyIndex = 0;
    std::vector<VkPresentModeKHR> availablePresentModes;

    std::unordered_map<int64_t, WinTex>         texMap;

    std::unordered_map<AHardwareBuffer*, WinTex>              ahbImportCache;
    std::unordered_map<int64_t, std::vector<AHardwareBuffer*>> windowAhbs;

    std::vector<WinTex>    deleteQueue;
    std::vector<RenderEntry> renderList;

    std::vector<DrawEntry>             frameDraws;
    std::vector<VkImageMemoryBarrier>  frameAhbTransitions;
    std::vector<VkImageMemoryBarrier>  framePreUpload;
    std::vector<VkImageMemoryBarrier>  framePostUpload;

    void*  scanoutGameSC      = nullptr;
    void*  scanoutCursorSC    = nullptr;
    void*  scanoutCursorBuf   = nullptr;
    int32_t scanoutCursorBufW = 0;
    int32_t scanoutCursorBufH = 0;

    void*  scanoutTx          = nullptr;
    void*  scanoutGameTx      = nullptr;

    ARect  scanoutLastSrc{}, scanoutLastDst{};
    bool   scanoutGeoDirty    = true;
    bool   scanoutVisShown    = false;
    bool   scanoutApiLoaded   = false;
    void*  fnSCCreateFromWin  = nullptr;
    void*  fnSCRelease        = nullptr;
    void*  fnSTCreate         = nullptr;
    void*  fnSTDelete         = nullptr;
    void*  fnSTApply          = nullptr;
    void*  fnSTSetBuffer      = nullptr;
    void*  fnSTSetZOrder      = nullptr;
    void*  fnSTSetVisibility  = nullptr;
    void*  fnSTSetGeometry    = nullptr;
    void*  fnSTSetBackPressure = nullptr;
    bool   loadScanoutApi();

    int32_t scanoutDstX=0, scanoutDstY=0, scanoutDstW=0, scanoutDstH=0;

    int32_t lastDstX=0, lastDstY=0, lastDstW=0, lastDstH=0;
    bool    gameScVisible      = false;

    struct ScanoutPending { AHardwareBuffer* ahb=nullptr; int x=0,y=0,w=0,h=0; int fenceFd=-1; };
    std::mutex        scanoutMutex;
    ScanoutPending    scanoutPending{};
    std::atomic<bool> scanoutPendingDirty{false};

    short  pendingCursorX=0, pendingCursorY=0, pendingCursorHotX=0, pendingCursorHotY=0;
    bool   cursorPosDirty=false;
    bool   cursorImageDirty=false;

    std::atomic<int>  pointerX{0}, pointerY{0};
    float sceneOffsetX=0.f, sceneOffsetY=0.f, sceneScaleX=1.f, sceneScaleY=1.f;

    std::atomic<bool> cursorVisible{false};
    short  cursorHotX=0, cursorHotY=0, cursorTexW=0, cursorTexH=0;
    std::vector<uint32_t>  cursorPixels;
    std::atomic<bool> isCursorImageDirty{false};
    std::atomic<bool> cursorMoved{false};

    VkImage         cursorImg   = VK_NULL_HANDLE;
    VkDeviceMemory  cursorMem   = VK_NULL_HANDLE;
    VkImageView     cursorView  = VK_NULL_HANDLE;
    VkDescriptorSet  cursorDS   = VK_NULL_HANDLE;
    VkBuffer         cursorStg  = VK_NULL_HANDLE;
    VkDeviceMemory   cursorStgM = VK_NULL_HANDLE;
    void*            cursorStgP = nullptr;
    VkDeviceSize     cursorStgC = 0;
    VkDeviceSize     cursorUploadSize = 0;

    VkInstance       instance;
    VkSurfaceKHR     surface;
    VkPhysicalDevice physicalDevice;
    VkDevice         device;
    VkQueue          graphicsQueue;
    VkSwapchainKHR   swapchain   = VK_NULL_HANDLE;
    VkFormat         swapchainFmt;
    VkExtent2D       swapchainExt;
    VkExtent2D       swapchainFullExt{0, 0};
    VkExtent2D       lastSurfaceCapsMin{0, 0};
    VkExtent2D       lastSurfaceCapsMax{0, 0};
    FramegenView     swapchainView{};
    bool             swapchainReduced = false;
    bool             reducedSwapchainDisabled = false;
    uint32_t         reducedOutOfDateStreak = 0;

    std::vector<VkImage>       swapchainImages;
    std::vector<VkImageView>   swapchainViews;
    std::vector<VkFramebuffer> swapchainFBs;

    // XR offscreen scene target: when active, renderFrame renders the composited scene into
    // this AHB-backed image (no surface acquire/present) so the immersive session samples it
    // directly. Enabled/disabled from JNI; resources recreated on resize.
    AHardwareBuffer*  xrAhb   = nullptr;
    VkImage           xrImg   = VK_NULL_HANDLE;
    VkDeviceMemory    xrMem   = VK_NULL_HANDLE;
    VkImageView       xrView  = VK_NULL_HANDLE;
    VkFramebuffer     xrFb    = VK_NULL_HANDLE;
    VkRenderPass      xrRp    = VK_NULL_HANDLE;
    VkExtent2D        xrExt   {0,0};
    std::atomic<bool> xrTargetActive{false};
    bool createXrTargetResources(uint32_t w, uint32_t h);
    void destroyXrTargetResources();

    VkRenderPass          renderPass  = VK_NULL_HANDLE;
    VkRenderPass          renderPassNoClear = VK_NULL_HANDLE;
    VkDescriptorSetLayout dsLayout    = VK_NULL_HANDLE;
    VkPipelineLayout      pipeLayout  = VK_NULL_HANDLE;

    VkPipeline            pipeline    = VK_NULL_HANDLE;
    VkPipeline            passthroughPipeline = VK_NULL_HANDLE;

    VkCommandPool                cmdPool = VK_NULL_HANDLE;
    std::vector<VkCommandBuffer> cmdBufs;

    std::vector<VkSemaphore> imgAvailSems;
    std::vector<VkFence>     inFlightFences;
    std::vector<VkFence>     imgInFlight;
    uint32_t                 currentFrame = 0;

    VkCompositeTarget composite[VK_MAX_COMPOSITE_TARGETS]{};
    uint32_t          compositeCount = 0;
    bool              compositeBuilt = false;
    VkRenderPass      compositePass = VK_NULL_HANDLE;

    const bool            framegenArmed = false;
    bool                  framegenArmWarned = false;
    std::mutex            framegenWantedMutex;
    FramegenSettings      framegenWanted;
    bool                  framegenChanged = false;
    // The change needs another engine, or the same one made anew.
    bool                  framegenRestart = false;
    // From here on only the render thread.
    FramegenSettings      framegenNow;
    std::unique_ptr<FramegenEngine> framegen;
    FramegenBuild<FramegenBuilt> framegenBuild;
    FramegenDevice        framegenDevice;
    std::atomic<bool>     framegenFailed{false};
    FramegenReport        framegenReport;
    FramegenWindow        framegenWindow;
    VkQueryPool           framegenQueries = VK_NULL_HANDLE;
    // Generated frames timed in each frame in flight, 0 when that frame wasn't timed.
    uint32_t              framegenTimed[MAX_FRAMES_IN_FLIGHT]{};
    uint32_t              swapchainFailures = 0;
    bool                  framegenSupported = false;
    bool                  framegenCanEnlarge = false;
    FramegenView          framegenAt;
    // For the log: why the screen's size is in use. Empty at the game's size.
    const char*           framegenWhy = "";
    bool                  swapchainTransferDst = false;
    float                 framegenRefreshRate = 60.0f;
    std::atomic<int32_t>  framegenRefreshMhz{60000};
    std::atomic<uint64_t> framegenSourceFrames{0};
    std::atomic<uint64_t> presentedFrames{0};
    uint64_t              framegenRealFrames = 0;
    uint64_t              framegenMadeFrames = 0;
    uint64_t              framegenAcquireMisses = 0;
    uint64_t              framegenPresentFailures = 0;

    // Display timing (VulkanRendererSpacing.cpp).
    static constexpr uint32_t SPACING_IMAGES = 64;
    struct SpacingImage { uint32_t id = 0; bool first = false, original = false; int64_t arrivalNs = 0, shownNs = 0; };
    struct SpacingTimes { VkPresentTimeGOOGLE time; VkPresentTimesInfoGOOGLE info; };
    bool              spacingTiming = false;  // the device has VK_GOOGLE_display_timing and this is a Dev build
    bool              spacingFifo = false;
    fgs::SourcePeriod spacingSource;          // under renderMutex
    fgs::DisplayPhase spacingPhase;
    SpacingImage      spacingSent[SPACING_IMAGES];
    SpacingImage      spacingShown;
    uint32_t          spacingLastId = 0;
    uint64_t          spacingSeen = 0;
    int64_t           spacingRefreshCheckNs = 0;
    static int64_t spacingClock();
    void spacingSwapchain(VkPresentModeKHR mode);
    void spacingCheckRefresh(int64_t now);
    void spacingFeedback();
    fgs::Plan spacingPlan(const fgs::SourcePeriod& source, uint32_t generated);
    void spacingStamp(VkPresentInfoKHR& info, SpacingTimes& times, uint32_t index, uint32_t generated, const fgs::Plan& plan);
    std::string spacingStats() const;

    VkSemaphore              imgAvailGenSems[MAX_FRAMES_IN_FLIGHT][MAX_GENERATED_FRAMES]{};
    // One per swapchain image: reused only once that image is acquired again.
    std::vector<VkSemaphore> swapchainRenderFinished;
    struct RetiredSwapchain { VkSwapchainKHR swapchain; std::vector<VkSemaphore> semaphores; };
    PresentRetirement<RetiredSwapchain, MAX_FRAMES_IN_FLIGHT> retirement;
    void destroyRetired(const std::vector<RetiredSwapchain>& retired);

    VkSampler        sampler    = VK_NULL_HANDLE;
    VkDescriptorPool winTexPool = VK_NULL_HANDLE;

    std::atomic<bool> needsRender{false};
    std::atomic<bool> configDirty{false};
    std::thread       renderThread;
    std::atomic<bool> isRunning{false};
    std::atomic<bool> fbResized{false};
    std::mutex        renderMutex;
    std::mutex        dirtyMutex;
    std::condition_variable dirtyCV;
    std::shared_mutex frameMutex;

    void createInstance();
    void createSurface();
    void pickPhysicalDevice();
    void createLogicalDevice();
    void createSwapchain();
    VkExtent2D windowExtent(const VkSurfaceCapabilitiesKHR& caps) const;
    void createRenderPass();
    void createDSLayout();
    void createPipeline(bool blend, VkPipeline& out);
    void createPipelineWithFrag(bool blend, const uint32_t* fragCode, size_t fragSize, VkPipeline& out);
    bool reducedSwapchainAllowed() const;
    bool extentFitsSurfaceCaps(VkExtent2D ext) const;
    FramegenView planSwapchainView(VkExtent2D fullExt);
    void createFramebuffers();
    void createCmdPool();
    void createSampler();
    void createWinTexPool();
    void createCursorPipeline();
    void createCursorDS();
    void createCmdBufs();
    void createSyncObjects();
    void cleanupSwapchain();
    void destroySwapchain();

    bool  createWinTexResources(WinTex& wt, int w, int h);
    bool  importAHBToWinTex(WinTex& wt, AHardwareBuffer* ahb);
    void  cleanupAllAHBCache();
    void  flushDeleteQueue();
    void  destroyWinTex(WinTex& wt);
    void  ensureCursorTex(short w, short h);
    void  cleanupCursorTex();
    void  ensureCursorStaging(VkDeviceSize sz);

    void createCompositePass();
    bool createOneComposite(VkCompositeTarget& c, uint32_t w, uint32_t h);
    bool createCompositeTargets(uint32_t w, uint32_t h, uint32_t count);
    void destroyOneComposite(VkCompositeTarget& c);
    void destroyCompositeTargets();
    bool compositeFormatSupported();
    void takeFramegenSettings();
    void buildFramegen();
    void waitForFrames();
    FramegenConfig framegenConfig() const;
    VkExtent2D framegenGuestExtent() const;
    FramegenView planFramegenView();
    void destroyFramegen();
    void failFramegen(const char* reason);
    bool framegenOn() const { return framegenNow.enabled && !framegenFailed.load(); }
    bool rebuildSwapchain();
    bool startFramegenTimes(VkCommandBuffer cmd);
    void markFramegenTime(VkCommandBuffer cmd, uint32_t mark);
    void readFramegenTimes();
    void logFramegenStats(uint32_t planned);
    uint32_t framegenExtraImages() const;
    void blitCompositeToSwapchain(VkCommandBuffer cmd, const VkCompositeTarget& src, VkImage dst);

    void recordCmdBuf(VkCommandBuffer cb, VkFramebuffer targetFb, VkRenderPass targetRp, VkExtent2D targetExt,
        const std::vector<DrawEntry>& draws,
        std::vector<VkImageMemoryBarrier>& ahbTransitions,
        std::vector<VkImageMemoryBarrier>& preUpload,
        std::vector<VkImageMemoryBarrier>& postUpload,
        VkBuffer cursorUpload, bool hasCursorUpload,
        float ox, float oy, float sx, float sy, float cw, float ch,
        short ptrX, short ptrY, short curHotX, short curHotY,
        short curW, short curH, bool curVis);
    void renderLoop();
    void renderFrame();

    uint32_t        findMemType(uint32_t filter, VkMemoryPropertyFlags props);
    void            createBuffer(VkDeviceSize sz, VkBufferUsageFlags usage,
                                 VkMemoryPropertyFlags props, VkBuffer& buf, VkDeviceMemory& mem);
    VkCommandBuffer beginOneTime();
    void            endOneTime(VkCommandBuffer cmd);
    void            transition(VkCommandBuffer cmd, VkImage img,
                               VkImageLayout oldL, VkImageLayout newL,
                               VkAccessFlags srcA, VkAccessFlags dstA,
                               VkPipelineStageFlags srcS, VkPipelineStageFlags dstS);
    VkShaderModule  makeShader(const uint32_t* code, size_t sz);
};
