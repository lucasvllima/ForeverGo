package app.gamenative.wow.touch

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.InputDevice
import android.view.MotionEvent
import android.view.View
import app.gamenative.BuildConfig
import app.gamenative.wow.debug.DevLog
import app.gamenative.wow.debug.InputRouting
import com.winlator.renderer.ViewTransformation
import com.winlator.widget.TouchpadView
import com.winlator.xserver.Pointer
import com.winlator.xserver.XKeycode
import com.winlator.xserver.XServer
import kotlin.math.abs

class XServerTouchSink(private val xServer: XServer, private val touchpadView: TouchpadView, private val onShowKeyboard: () -> Unit, private val onHideKeyboard: () -> Unit) : TouchSink {
    private val handler = Handler(Looper.getMainLooper())
    private val held = mutableSetOf<XKeycode>()
    private var pendingRelease: Runnable? = null
    private var pendingPress: Runnable? = null
    private val controlHeld = mutableSetOf<XKeycode>()
    private var controlRelease: Runnable? = null
    private val buttons = mutableSetOf<MouseButton>()
    private val latches = mutableMapOf<XKeycode, LatchMode>()
    private var latchRelease: Runnable? = null
    private var restX = 0f
    private var restY = 0f
    private val pad = com.winlator.inputcontrols.GamepadState()

    override fun tap(chord: Chord) {
        if (!enabled) return
        flushPending()
        val (mods, key) = chord
        InputRouting.log("tap ${(mods + key).joinToString("+") { it.name.removePrefix("KEY_") }}")
        val pressed = mods.filter { held.add(it) }
        pressed.forEach { xServer.injectKeyPress(it) }
        // Chord keys are tracked in `held` while down so releaseAll can always find them.
        val press = Runnable { if (held.add(key)) xServer.injectKeyPress(key) }
        val release = Runnable {
            pendingRelease = null
            if (held.remove(key)) xServer.injectKeyRelease(key)
            pressed.asReversed().forEach { if (held.remove(it)) xServer.injectKeyRelease(it) }
        }
        pendingRelease = release
        if (TouchSpec.MOD_LEAD_MS > 0 && pressed.isNotEmpty()) {
            pendingPress = press
            handler.postDelayed(press, TouchSpec.MOD_LEAD_MS)
            handler.postDelayed(release, TouchSpec.MOD_LEAD_MS + TouchSpec.TAP_HOLD_MS)
        } else {
            press.run()
            handler.postDelayed(release, TouchSpec.TAP_HOLD_MS)
        }
    }

    private fun flushPending() {
        val release = pendingRelease ?: return
        handler.removeCallbacks(release)
        pendingPress?.let { handler.removeCallbacks(it) }
        pendingPress = null
        release.run()
    }

    override fun keyDown(key: XKeycode) {
        if (!enabled) return
        if (!held.add(key)) return
        xServer.injectKeyPress(key)
    }

    override fun keyUp(key: XKeycode) {
        if (!held.remove(key)) return
        xServer.injectKeyRelease(key)
    }

    override fun clickAt(from: View, x: Float, y: Float) = click("click", from, x, y) { down, time, action, tx, ty -> MotionEvent.obtain(down, time, action, tx, ty, 0) }

    // TouchpadView maps a stylus event with its secondary button down to a right click at that point.
    override fun rightClickAt(from: View, x: Float, y: Float) = click("right click", from, x, y) { down, time, action, tx, ty ->
        val coords = MotionEvent.PointerCoords().apply { this.x = tx; this.y = ty }
        val props = MotionEvent.PointerProperties().apply { id = 0; toolType = MotionEvent.TOOL_TYPE_STYLUS }
        MotionEvent.obtain(down, time, action, 1, arrayOf(props), arrayOf(coords), 0, MotionEvent.BUTTON_STYLUS_SECONDARY, 1f, 1f, 0, 0, InputDevice.SOURCE_STYLUS, 0)
    }

    private fun click(name: String, from: View, x: Float, y: Float, obtain: (Long, Long, Int, Float, Float) -> MotionEvent) {
        if (!enabled) return
        InputRouting.log("$name at ${x.toInt()},${y.toInt()}")
        val a = IntArray(2)
        val b = IntArray(2)
        from.getLocationOnScreen(a)
        touchpadView.getLocationOnScreen(b)
        val tx = x + a[0] - b[0]
        val ty = y + a[1] - b[1]
        val down = SystemClock.uptimeMillis()
        listOf(obtain(down, down, MotionEvent.ACTION_DOWN, tx, ty), obtain(down, down + CLICK_MS, MotionEvent.ACTION_UP, tx, ty)).forEach {
            touchpadView.onTouchEvent(it)
            it.recycle()
        }
    }

    override fun showKeyboard() = onShowKeyboard()

    override fun hideKeyboard() = onHideKeyboard()

    override fun leftStick(x: Float, y: Float) {
        if (!stickReachesPad(TouchSession.mode, enabled, x, y)) {
            if (!stickDropLogged) android.util.Log.i(TouchSession.TAG, "stick dropped: mode ${TouchSession.mode}, enabled $enabled")
            stickDropLogged = true
            return
        }
        if (x == 0f && y == 0f) stickDropLogged = false
        // Quantize to 1/128 steps (~257 positions per axis, finer than stick pixel radius) so sub-pixel thumb tremor
        // doesn't flood evshim -> winedevice -> wineserver with 120-240 Hz HID reports while holding a steady direction.
        val qx = quantizeStick(x)
        val qy = quantizeStick(y)
        val returningToZero = qx == 0f && qy == 0f
        val firstPush = lastStickX == 0f && lastStickY == 0f && !returningToZero
        val atEdge = abs(qx) >= 1f || abs(qy) >= 1f
        if (!returningToZero && !firstPush && !atEdge &&
            abs(qx - lastStickX) < STICK_HYSTERESIS && abs(qy - lastStickY) < STICK_HYSTERESIS) {
            return
        }
        // GamepadState follows Android's axes, where down is positive.
        if (!pad.updateThumbstick(false, qx, -qy)) return
        lastStickX = qx
        lastStickY = qy
        xServer.winHandler?.sendTouchStickState(pad)
    }

    private fun quantizeStick(v: Float): Float = when {
        v == 0f -> 0f
        v >= 1f -> 1f
        v <= -1f -> -1f
        else -> kotlin.math.round(v * STICK_STEPS) / STICK_STEPS
    }

    private var lastStickX = 0f
    private var lastStickY = 0f
    private var stickDropLogged = false

    override fun replugPad(reason: String) = xServer.winHandler?.replugTouchPad(reason) == true

    override var enabled = true
        set(value) { field = value; if (!value) releaseAll() }

    // Own slot: a control chord is never flushed by tap(), and tap() is never flushed by it.
    override fun control(control: Control) {
        InputRouting.log("control $control")
        if (BuildConfig.DEV) DevLog.session("control $control")
        controlRelease?.let { handler.removeCallbacks(it); it.run() }
        val pressed = listOf(XKeycode.KEY_CTRL_L, XKeycode.KEY_SHIFT_L).filter { controlHeld.add(it) && held.add(it) }
        val key = control.key
        // Modifiers first: a key pressed before Ctrl+Shift reaches the game as a plain key and the binding never fires.
        pressed.forEach { xServer.injectKeyPress(it) }
        if (controlHeld.add(key)) xServer.injectKeyPress(key)
        val release = Runnable {
            controlRelease = null
            if (controlHeld.remove(key)) xServer.injectKeyRelease(key)
            pressed.asReversed().forEach { if (controlHeld.remove(it) && held.remove(it)) xServer.injectKeyRelease(it) }
        }
        controlRelease = release
        handler.postDelayed(release, TouchSpec.TAP_HOLD_MS)
    }

    override fun pointerTo(from: View, x: Float, y: Float) {
        if (!enabled) return
        val a = IntArray(2)
        val b = IntArray(2)
        from.getLocationOnScreen(a)
        touchpadView.getLocationOnScreen(b)
        val (width, height) = touchpadView.width to touchpadView.height
        if (width == 0 || height == 0) return
        val screen = xServer.screenInfo
        // Same maths as TouchpadView.updateXform.
        val view = ViewTransformation().apply { update(width, height, screen.width.toInt(), screen.height.toInt()) }
        val fullscreen = xServer.renderer.isFullscreen
        val px = x + a[0] - b[0] - if (fullscreen) 0 else view.viewOffsetX
        val py = y + a[1] - b[1] - if (fullscreen) 0 else view.viewOffsetY
        xServer.injectPointerMove((px / view.aspect).toInt(), (py / view.aspect).toInt())
        restX = 0f
        restY = 0f
    }

    override fun pointerBy(dxPx: Float, dyPx: Float) {
        if (!enabled) return
        val (width, height) = touchpadView.width to touchpadView.height
        if (width == 0 || height == 0) return
        val screen = xServer.screenInfo
        val aspect = minOf(width.toFloat() / screen.width, height.toFloat() / screen.height)
        // Keep the sub-pixel remainder so slow drags are not lost to truncation.
        val fx = dxPx / aspect + restX
        val fy = dyPx / aspect + restY
        val (ix, iy) = fx.toInt() to fy.toInt()
        restX = fx - ix
        restY = fy - iy
        if (ix != 0 || iy != 0) xServer.injectPointerMoveDelta(ix, iy)
    }

    override fun button(button: MouseButton, down: Boolean) {
        if (down && !enabled) return
        val code = if (button == MouseButton.LEFT) Pointer.Button.BUTTON_LEFT else Pointer.Button.BUTTON_RIGHT
        if (!(if (down) buttons.add(button) else buttons.remove(button))) return
        if (down) xServer.injectPointerButtonPress(code) else xServer.injectPointerButtonRelease(code)
        InputRouting.log("$button ${if (down) "down" else "up"}")
    }

    override fun wheel(steps: Int) {
        if (!enabled || steps == 0) return
        InputRouting.log("wheel $steps")
        val code = if (steps > 0) Pointer.Button.BUTTON_SCROLL_UP else Pointer.Button.BUTTON_SCROLL_DOWN
        repeat(abs(steps)) {
            xServer.injectPointerButtonPress(code)
            xServer.injectPointerButtonRelease(code)
        }
    }

    override fun latch(mod: XKeycode, mode: LatchMode) {
        if (!enabled && mode != LatchMode.OFF) return
        if (latchOf(mod) == mode) return
        if (mode == LatchMode.OFF) { latches.remove(mod); keyUp(mod) } else { latches[mod] = mode; keyDown(mod) }
        onLatchChanged?.invoke()
    }

    override fun latchOf(mod: XKeycode) = latches[mod] ?: LatchMode.OFF

    override var onLatchChanged: (() -> Unit)? = null

    override fun afterClick() {
        if (!enabled || latches.none { it.value == LatchMode.ONE_SHOT }) return
        latchRelease?.let { handler.removeCallbacks(it) }
        val release = Runnable { latchRelease = null; releaseOneShots() }
        latchRelease = release
        handler.postDelayed(release, TouchSpec.LATCH_RELEASE_MS)
    }

    private fun releaseOneShots() {
        val shots = latches.filterValues { it == LatchMode.ONE_SHOT }.keys
        if (shots.isEmpty()) return
        shots.forEach { latches.remove(it); keyUp(it) }
        onLatchChanged?.invoke()
    }

    override fun releaseAll() {
        leftStick(0f, 0f)
        flushPending()
        latchRelease?.let { handler.removeCallbacks(it) }
        latchRelease = null
        controlRelease?.let { handler.removeCallbacks(it); it.run() }
        buttons.toList().forEach { button(it, false) }
        val hadLatch = latches.isNotEmpty()
        latches.clear()
        held.toList().forEach { keyUp(it) }
        restX = 0f
        restY = 0f
        if (hadLatch) onLatchChanged?.invoke()
    }

    private companion object {
        const val CLICK_MS = 40L
        const val STICK_STEPS = 128f
        const val STICK_HYSTERESIS = 1.5f / STICK_STEPS
    }
}
