#pragma once
// The size frames are generated at. No Vulkan or Android, so app/src/test/cpp can drive it.
#include <cmath>
#include <cstdint>

// The scene as the renderer draws it: its own width and height, and where and how large it is on the screen. Offsets and
// scales are in parts of the scene, so scale 1 fills the screen and less leaves bars.
struct FramegenScene {
    float width = 0, height = 0;
    float offsetX = 0, offsetY = 0;
    float scaleX = 1, scaleY = 1;
};

struct FramegenView {
    uint32_t width = 0, height = 0;
    // The scene with a pixel of its own on every pixel of the view.
    FramegenScene scene;
    bool reduced = false;
};

// A game drawn smaller than the screen has no more detail at the screen's size, only more pixels to generate. So the view
// is the screen in the game's own pixels, bars included, and is enlarged once at the end. The screen's size stays when
// that saves little.
inline FramegenView framegenView(const FramegenScene& scene, uint32_t screenWidth, uint32_t screenHeight, bool allowed) {
    const FramegenView full{screenWidth, screenHeight, scene, false};
    if (!allowed || !(scene.width >= 1 && scene.height >= 1 && scene.scaleX > 0 && scene.scaleY > 0)) return full;

    // An even difference keeps a centred scene on whole pixels. Between them it would be blurred twice.
    const auto side = [](float size, float scale) { return size + 2 * std::round((size / scale - size) / 2); };
    const float w = side(scene.width, scene.scaleX), h = side(scene.height, scene.scaleY);
    constexpr float kMinSide = 64, kWorthwhile = 0.8f;
    if (!(w >= kMinSide && h >= kMinSide && w <= screenWidth && h <= screenHeight)) return full;
    if (w * h > kWorthwhile * screenWidth * screenHeight) return full;

    const auto offset = [](float at, float size, float side) { return std::round(at / size * side) * size / side; };
    return {(uint32_t)w, (uint32_t)h,
            {scene.width, scene.height, offset(scene.offsetX, scene.width, w), offset(scene.offsetY, scene.height, h),
             scene.width / w, scene.height / h},
            true};
}
