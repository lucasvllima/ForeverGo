// Host test for the size frames are generated at (framegen_size.h). Run: tools/test_framegen.sh
#undef NDEBUG
#include "framegen_size.h"
#include <algorithm>
#include <cassert>
#include <cstdio>

// What ViewTransformation.java hands the renderer for a scene that keeps its shape.
static FramegenScene fit(float w, float h, float screenW, float screenH, bool fill = false) {
    const float a = fill ? std::max(screenW / w, screenH / h) : std::min(screenW / w, screenH / h);
    const float sx = w * a / screenW, sy = h * a / screenH;
    return {w, h, (w - w * sx) / 2, (h - h * sy) / 2, sx, sy};
}

static float pixel(float at, float size, float offset, float scale, float target) { return (offset + at * scale) / size * target; }

// Every pixel of the scene has to land on exactly one pixel of the view, and at the same place on the screen as before.
static void check(const FramegenScene& s, uint32_t screenW, uint32_t screenH) {
    const FramegenView v = framegenView(s, screenW, screenH, true);
    assert(v.reduced && v.width <= screenW && v.height <= screenH);
    for (float at : {0.0f, 1.0f, 100.0f}) {
        const float x = pixel(at, s.width, v.scene.offsetX, v.scene.scaleX, (float)v.width);
        const float y = pixel(at, s.height, v.scene.offsetY, v.scene.scaleY, (float)v.height);
        assert(std::fabs(x - std::round(x)) < 0.01f && std::fabs(y - std::round(y)) < 0.01f);
        assert(std::fabs(x - pixel(0, s.width, v.scene.offsetX, v.scene.scaleX, (float)v.width) - at) < 0.01f);
        const float beforeX = pixel(at, s.width, s.offsetX, s.scaleX, (float)screenW);
        const float beforeY = pixel(at, s.height, s.offsetY, s.scaleY, (float)screenH);
        // Half a game pixel is what rounding the bars may move it.
        assert(std::fabs(x * screenW / v.width - beforeX) <= 1.0f * screenW / v.width);
        assert(std::fabs(y * screenH / v.height - beforeY) <= 1.0f * screenH / v.height);
    }
}

int main() {
    // A foldable's inner screen, started there: the scene fills it.
    FramegenView v = framegenView(fit(1012, 912, 2184, 1968), 2184, 1968, true);
    assert(v.reduced && v.width == 1012 && v.height == 912);
    check(fit(1012, 912, 2184, 1968), 2184, 1968);
    // Its outer screen.
    v = framegenView(fit(1466, 628, 2520, 1080), 2520, 1080, true);
    assert(v.reduced && v.width == 1466 && v.height == 628);
    // Unfolded with the game open: bars above and below, in the game's pixels too.
    v = framegenView(fit(1466, 628, 2184, 1968), 2184, 1968, true);
    assert(v.reduced && v.width == 1466 && v.height > 1300 && v.height < 1340 && (v.height - 628) % 2 == 0);
    check(fit(1466, 628, 2184, 1968), 2184, 1968);
    // Bars at the sides, cut edges, and a stretched picture.
    check(fit(1280, 720, 2340, 1080), 2340, 1080);
    check(fit(1280, 720, 2340, 1080, true), 2340, 1080);
    check({1280, 720, 0, 0, 1, 1}, 2340, 1080);
    v = framegenView(fit(1280, 720, 2340, 1080, true), 2340, 1080, true);
    assert(v.width == 1280 && v.height < 720);

    // The screen's size stays: not allowed, native, close to it, larger than it, too small, or nothing known yet.
    for (const FramegenView& full : {framegenView(fit(1012, 912, 2184, 1968), 2184, 1968, false),
                                     framegenView(fit(2184, 1968, 2184, 1968), 2184, 1968, true),
                                     framegenView(fit(2080, 1874, 2184, 1968), 2184, 1968, true),
                                     framegenView(fit(3840, 2160, 2184, 1968), 2184, 1968, true),
                                     framegenView(fit(60, 40, 2184, 1968), 2184, 1968, true),
                                     framegenView({}, 2184, 1968, true)})
        assert(!full.reduced && full.width == 2184 && full.height == 1968);
    const FramegenScene kept = fit(1012, 912, 2184, 1968);
    v = framegenView(kept, 2184, 1968, false);
    assert(v.scene.scaleX == kept.scaleX && v.scene.offsetY == kept.offsetY);

    puts("framegen size ok");
}
