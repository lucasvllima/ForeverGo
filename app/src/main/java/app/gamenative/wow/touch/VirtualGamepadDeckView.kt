package app.gamenative.wow.touch

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Build
import android.os.SystemClock
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import com.winlator.inputcontrols.GamepadState
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/** Xbox / XInput button indices matching WinHandler.sendVirtualGamepadState & ExternalController. */
internal enum class PadButton(val index: Int, val label: String) {
    A(0, "A"),
    B(1, "B"),
    X(2, "X"),
    Y(3, "Y"),
    L1(4, "LB"),
    R1(5, "RB"),
    VIEW(6, ""),
    MENU(7, ""),
    L3(8, "L3"),
    R3(9, "R3"),
    L2(10, "LT"),
    R2(11, "RT"),
}

/**
 * Pure virtual gamepad state machine (buttons, dual analog sticks, 8-way D-pad, and smart tap-to-latch L2/R2 triggers).
 * Unit-tested without Android.
 */
internal class VirtualPadModel {
    private val buttonCounts = IntArray(12)
    var triggerLatchEnabled = true
        set(value) {
            field = value
            if (!value) {
                l2Latched = false
                r2Latched = false
            }
        }
    var l2Latched = false
        private set
    var r2Latched = false
        private set
    private var l2PressAt = -1L
    private var r2PressAt = -1L
    private var l2UsedWithOther = false
    private var r2UsedWithOther = false

    val dpad = BooleanArray(4) // 0=Up, 1=Right, 2=Down, 3=Left
    var lx = 0f
        private set
    var ly = 0f
        private set
    var rx = 0f
        private set
    var ry = 0f
        private set

    fun isPressed(button: PadButton): Boolean = when (button) {
        PadButton.L2 -> buttonCounts[button.index] > 0 || l2Latched
        PadButton.R2 -> buttonCounts[button.index] > 0 || r2Latched
        else -> buttonCounts[button.index] > 0
    }

    fun isHeld(button: PadButton): Boolean = buttonCounts[button.index] > 0

    fun onButtonDown(button: PadButton, nowMs: Long) {
        if (button != PadButton.L2 && buttonCounts[PadButton.L2.index] > 0) l2UsedWithOther = true
        if (button != PadButton.R2 && buttonCounts[PadButton.R2.index] > 0) r2UsedWithOther = true

        val prev = buttonCounts[button.index]
        buttonCounts[button.index] = prev + 1
        if (prev == 0) {
            if (button == PadButton.L2) {
                l2PressAt = nowMs
                l2UsedWithOther = false
            } else if (button == PadButton.R2) {
                r2PressAt = nowMs
                r2UsedWithOther = false
            }
        }
    }

    fun onButtonUp(button: PadButton, nowMs: Long) {
        val next = (buttonCounts[button.index] - 1).coerceAtLeast(0)
        buttonCounts[button.index] = next
        if (next == 0) {
            if (button == PadButton.L2 && l2PressAt >= 0L) {
                if (triggerLatchEnabled && !l2UsedWithOther && nowMs - l2PressAt <= TRIGGER_TAP_LATCH_MS) {
                    l2Latched = !l2Latched
                }
                l2PressAt = -1L
                l2UsedWithOther = false
            } else if (button == PadButton.R2 && r2PressAt >= 0L) {
                if (triggerLatchEnabled && !r2UsedWithOther && nowMs - r2PressAt <= TRIGGER_TAP_LATCH_MS) {
                    r2Latched = !r2Latched
                }
                r2PressAt = -1L
                r2UsedWithOther = false
            }
        }
    }

    fun setLeftStick(x: Float, y: Float) {
        if (x != 0f || y != 0f) markTriggersUsed()
        lx = x.coerceIn(-1f, 1f)
        ly = y.coerceIn(-1f, 1f)
    }

    fun setRightStick(x: Float, y: Float) {
        if (x != 0f || y != 0f) markTriggersUsed()
        rx = x.coerceIn(-1f, 1f)
        ry = y.coerceIn(-1f, 1f)
    }

    /** Updates 8-way D-pad from a normalized displacement `(nx, ny)` relative to the D-pad center (down positive). */
    fun setDpadVector(nx: Float, ny: Float) {
        val mag = hypot(nx, ny)
        if (mag < DPAD_DEADZONE) {
            clearDpad()
            return
        }
        markTriggersUsed()
        val deg = Math.toDegrees(atan2(ny.toDouble(), nx.toDouble()))
        // Cardinal windows ±62° allow smooth diagonal overlap between adjacent arms.
        dpad[1] = abs(deg) <= 62.0                                  // Right (0°)
        dpad[2] = deg in 28.0..152.0                                // Down (+90°)
        dpad[3] = abs(deg) >= 118.0                                 // Left (±180°)
        dpad[0] = deg in -152.0..-28.0                              // Up (-90°)
    }

    fun clearDpad() {
        for (i in 0 until 4) dpad[i] = false
    }

    fun reset() {
        buttonCounts.fill(0)
        l2Latched = false
        r2Latched = false
        l2PressAt = -1L
        r2PressAt = -1L
        l2UsedWithOther = false
        r2UsedWithOther = false
        clearDpad()
        lx = 0f
        ly = 0f
        rx = 0f
        ry = 0f
    }

    fun writeTo(out: GamepadState) {
        out.thumbLX = lx
        out.thumbLY = ly
        out.thumbRX = rx
        out.thumbRY = ry
        val l2 = isPressed(PadButton.L2)
        val r2 = isPressed(PadButton.R2)
        out.triggerL = if (l2) 1f else 0f
        out.triggerR = if (r2) 1f else 0f
        for (i in 0 until 4) out.dpad[i] = dpad[i]
        out.buttons = 0
        for (button in PadButton.entries) {
            out.setPressed(button.index, isPressed(button))
        }
    }

    private fun markTriggersUsed() {
        if (buttonCounts[PadButton.L2.index] > 0) l2UsedWithOther = true
        if (buttonCounts[PadButton.R2.index] > 0) r2UsedWithOther = true
    }

    companion object {
        const val TRIGGER_TAP_LATCH_MS = 280L
        const val DPAD_DEADZONE = 0.18f
    }
}

/**
 * OLED-black minimalist Virtual Xbox Controller for WoW's native Controller UI (`SessionMode.PAD`).
 * Supports two visual modes:
 * - Split Deck (`overlay = false`): opaque OLED black handheld lower deck (portrait phones, unfolded Fold, Flex tabletop).
 * - Overlay (`overlay = true`): transparent background with translucent edge controls (wide landscape phones), passing
 *   touches outside controls through to the game cursor view behind it.
 */
@SuppressLint("ViewConstructor")
internal class VirtualGamepadDeckView(
    context: Context,
    private val onState: (GamepadState) -> Unit,
    private val onQuickMenu: () -> Unit,
    private val onToggleKeyboard: () -> Unit,
) : View(context) {
    private val density = resources.displayMetrics.density
    private val model = VirtualPadModel()
    private val outState = GamepadState()
    private var lastHash = 0L
    private var emittedActive = false

    var overlayMode: Boolean = false
        set(value) {
            if (field == value) return
            field = value
            computeGeometry(width, height)
            invalidate()
        }

    var dsMode: Boolean = false
        set(value) {
            if (field == value) return
            field = value
            computeGeometry(width, height)
            invalidate()
        }

    var config: VirtualPadConfig = VirtualPadConfig()
        set(value) {
            val clamped = value.clamped()
            if (field == clamped) return
            field = clamped
            model.triggerLatchEnabled = clamped.triggerLatch
            if (!clamped.showRightStick) model.setRightStick(0f, 0f)
            computeGeometry(width, height)
            emit()
            invalidate()
        }

    var previewMode: Boolean = false

    // Geometry rects & circles recomputed on size / mode change.
    private val dpadCenter = FloatArray(2)
    private var dpadRadius = 0f
    private val leftStickCenter = FloatArray(2)
    private var leftStickRadius = 0f
    private val rightStickCenter = FloatArray(2)
    private var rightStickRadius = 0f

    private val faceCenters = mutableMapOf<PadButton, FloatArray>()
    private var faceRadius = 0f

    private val boxRects = mutableMapOf<PadButton, RectF>()
    private val qmRect = RectF()
    private val kbRect = RectF()
    private val micSlot = RectF()
    private val dsCenterRect = RectF()

    // Multi-touch pointer tracking.
    private sealed class PointerTarget {
        data class Button(val button: PadButton) : PointerTarget()
        data object Dpad : PointerTarget()
        data class Stick(val right: Boolean, val originX: Float, val originY: Float) : PointerTarget()
        data object QuickMenu : PointerTarget()
        data object Keyboard : PointerTarget()
    }

    private val pointers = mutableMapOf<Int, PointerTarget>()
    private var qmPressed = false
    private var kbPressed = false

    // Paints — OLED handheld aesthetic inspired by crisp outlined retro-modern controls + ForeverGo gold active state.
    private val bgPaint = Paint().apply { color = COLOR_OLED_BG }
    private val dsBgPaint = Paint().apply { color = Color.BLACK }
    private val dividerPaint = Paint().apply { color = COLOR_DIVIDER; strokeWidth = 1f * density }
    private val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    private val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val labelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
    }
    private val glyphPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val arrowPath = Path()
    private val armPath = Path()

    init {
        isFocusable = false
        isClickable = false
    }

    /** Bounds (in this view's coordinates) reserved for the VoiceTalkButton in the bottom-right corner. */
    fun micSlotRect(out: RectF): RectF {
        out.set(micSlot)
        return out
    }

    fun releaseAll() {
        val hadState = emittedActive || pointers.isNotEmpty() || qmPressed || kbPressed
        pointers.clear()
        qmPressed = false
        kbPressed = false
        model.reset()
        if (hadState) {
            emittedActive = false
            emit(force = true)
            invalidate()
        }
    }

    override fun onDetachedFromWindow() {
        releaseAll()
        super.onDetachedFromWindow()
    }

    override fun onVisibilityChanged(changedView: View, visibility: Int) {
        super.onVisibilityChanged(changedView, visibility)
        if (visibility != VISIBLE) releaseAll()
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val w = MeasureSpec.getSize(widthMeasureSpec)
        val h = MeasureSpec.getSize(heightMeasureSpec)
        setMeasuredDimension(w, h)
        computeGeometry(w, h)
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        computeGeometry(w, h)
    }

    private fun computeGeometry(w: Int, h: Int) {
        if (w <= 0 || h <= 0) return
        val wf = w.toFloat()
        val hf = h.toFloat()
        val dp = density
        val aspect = wf / hf
        val c = config
        val bs = c.buttonScale
        val ss = c.stickScale
        val xbox = c.stickLayout == VirtualPadStickLayout.XBOX

        boxRects.clear()
        faceCenters.clear()
        dsCenterRect.setEmpty()

        if (dsMode) {
            // Nintendo DS dual-screen layout: opaque OLED controller wings on left & right,
            // open transparent center window framing WoW's live native Controller Crossbar.
            val centerFrac = c.dsCenterWidth.coerceIn(VirtualPadConfig.MIN_DS_CENTER_WIDTH, VirtualPadConfig.MAX_DS_CENTER_WIDTH)
            val wingW = wf * (1f - centerFrac) * 0.5f
            val centerLeft = wingW
            val centerRight = wf - wingW
            dsCenterRect.set(centerLeft, 0f, centerRight, hf)

            val minU = if (previewMode) 0.22f * dp else 0.62f * dp
            val u = min(wingW / 185f, hf / 330f).coerceIn(minU, 1.30f * dp)

            // Left Wing (0 .. centerLeft)
            val lx = wingW * 0.5f
            val topY = hf * 0.085f
            val bw = (62f * u * bs).coerceAtMost(wingW * 0.44f)
            val bh = (28f * u * bs).coerceAtMost(hf * 0.13f)
            setBox(PadButton.L2, wingW * 0.27f, topY, bw, bh)
            setBox(PadButton.L1, wingW * 0.73f, topY, bw, bh)

            // Compact ergonomic vertical travel (~21% shorter thumb reach on unfolded Fold) with generous stick room.
            val upperY = hf * 0.35f
            val lowerY = hf * 0.65f
            val maxWingR = min(wingW * 0.41f, hf * 0.125f)
            dpadRadius = (48f * u * bs).coerceAtMost(maxWingR)
            leftStickRadius = (44f * u * ss).coerceAtMost(maxWingR)
            if (xbox) {
                leftStickCenter[0] = lx; leftStickCenter[1] = upperY
                dpadCenter[0] = lx; dpadCenter[1] = lowerY
            } else {
                dpadCenter[0] = lx; dpadCenter[1] = upperY
                leftStickCenter[0] = lx; leftStickCenter[1] = lowerY
            }

            val botY = hf * 0.92f
            val utilR = (14f * u * bs.coerceAtMost(1.15f)).coerceAtMost(wingW * 0.12f)
            val sysW = (36f * u * bs).coerceAtMost(wingW * 0.26f)
            val sysH = (22f * u * bs).coerceAtMost(hf * 0.10f)
            setCircle(kbRect, wingW * 0.20f, botY, utilR)
            if (c.showStickClicks) {
                setBox(PadButton.L3, wingW * 0.50f, botY, sysW, sysH)
            }
            setBox(PadButton.VIEW, wingW * 0.80f, botY, sysW, sysH)

            // Right Wing (centerRight .. wf)
            val rx = centerRight + wingW * 0.5f
            setBox(PadButton.R1, centerRight + wingW * 0.27f, topY, bw, bh)
            setBox(PadButton.R2, centerRight + wingW * 0.73f, topY, bw, bh)

            val abxySpread = (34f * u * bs).coerceAtMost(maxWingR * 0.68f)
            faceRadius = (18f * u * bs).coerceAtMost(maxWingR * 0.36f)
            setFace(rx, upperY, abxySpread)

            rightStickRadius = if (c.showRightStick) (44f * u * ss).coerceAtMost(maxWingR) else 0f
            rightStickCenter[0] = rx
            rightStickCenter[1] = lowerY

            setBox(PadButton.MENU, centerRight + wingW * 0.20f, botY, sysW, sysH)
            if (c.showStickClicks) {
                setBox(PadButton.R3, centerRight + wingW * 0.50f, botY, sysW, sysH)
            }
            setCircle(qmRect, centerRight + wingW * 0.80f, botY, utilR)
            setCircle(micSlot, centerRight + wingW * 0.84f, hf * 0.50f, (15f * u).coerceAtMost(wingW * 0.11f))
            updateEdgeGestureExclusion(w, h)
            return
        }

        if (overlayMode) {
            // Wide landscape translucent overlay: push controls cleanly to left and right thumb zones, center stays open.
            val u = min(hf / 360f, wf / 760f).coerceIn(if (previewMode) 0.25f * dp else 0.72f * dp, 1.30f * dp)
            val padX = 20f * u
            val topY = 26f * u
            val bw = 54f * u * bs
            val bh = 32f * u * bs

            setBox(PadButton.L2, padX + bw * 0.5f, topY, bw, bh)
            setBox(PadButton.L1, padX + bw * 1.65f, topY, bw, bh)
            setBox(PadButton.R1, wf - padX - bw * 1.65f, topY, bw, bh)
            setBox(PadButton.R2, wf - padX - bw * 0.5f, topY, bw, bh)

            val utilR = 17f * u * bs.coerceAtMost(1.15f)
            setCircle(qmRect, wf * 0.5f - 24f * u, topY, utilR)
            setCircle(kbRect, wf * 0.5f + 24f * u, topY, utilR)

            val upperLeftX = padX + 64f * u
            val upperLeftY = hf * 0.45f
            val lowerLeftX = padX + 168f * u
            val lowerLeftY = hf * 0.72f

            dpadRadius = 54f * u * bs
            leftStickRadius = 46f * u * ss
            if (xbox) {
                leftStickCenter[0] = upperLeftX; leftStickCenter[1] = upperLeftY
                dpadCenter[0] = lowerLeftX; dpadCenter[1] = lowerLeftY
            } else {
                dpadCenter[0] = upperLeftX; dpadCenter[1] = upperLeftY
                leftStickCenter[0] = lowerLeftX; leftStickCenter[1] = lowerLeftY
            }

            val abxyCx = wf - padX - 66f * u
            val abxyCy = hf * 0.45f
            val abxySpread = 40f * u * bs
            faceRadius = 20f * u * bs
            setFace(abxyCx, abxyCy, abxySpread)

            rightStickRadius = if (c.showRightStick) 46f * u * ss else 0f
            rightStickCenter[0] = wf - padX - 168f * u
            rightStickCenter[1] = hf * 0.72f

            val sysW = 40f * u * bs
            val sysH = 26f * u * bs
            val bottomY = hf - 28f * u
            if (c.showStickClicks) {
                setBox(PadButton.L3, padX + 34f * u, bottomY, sysW, sysH)
                setBox(PadButton.R3, wf - padX - 34f * u, bottomY, sysW, sysH)
            }
            setBox(PadButton.VIEW, padX + 86f * u, bottomY, sysW, sysH)
            setBox(PadButton.MENU, wf - padX - 86f * u, bottomY, sysW, sysH)
            setCircle(micSlot, wf - padX - 24f * u, topY + 46f * u, 20f * u)
            return
        }

        if (aspect >= 1.35f) {
            // Wide Split Deck (unfolded Galaxy Z Fold portrait/landscape & tabletop Flex mode).
            val minU = if (previewMode) 0.25f * dp else 0.72f * dp
            val u = min(wf / 620f, hf / 330f).coerceIn(minU, 1.40f * dp)
            val topY = hf * 0.13f
            val bw = 62f * u * bs
            val bh = 33f * u * bs

            setBox(PadButton.L2, wf * 0.11f, topY, bw, bh)
            setBox(PadButton.L1, wf * 0.24f, topY, bw, bh)
            setBox(PadButton.R1, wf * 0.76f, topY, bw, bh)
            setBox(PadButton.R2, wf * 0.89f, topY, bw, bh)

            val qmR = 18f * u * bs.coerceAtMost(1.15f)
            setCircle(qmRect, wf * 0.50f, topY, qmR)

            val upperLeftX = wf * 0.145f
            val upperLeftY = hf * 0.49f
            val lowerLeftX = wf * 0.335f
            val lowerLeftY = hf * 0.62f

            dpadRadius = 58f * u * bs
            leftStickRadius = 48f * u * ss
            if (xbox) {
                leftStickCenter[0] = upperLeftX; leftStickCenter[1] = upperLeftY
                dpadCenter[0] = lowerLeftX; dpadCenter[1] = lowerLeftY
            } else {
                dpadCenter[0] = upperLeftX; dpadCenter[1] = upperLeftY
                leftStickCenter[0] = lowerLeftX; leftStickCenter[1] = lowerLeftY
            }

            val abxyCx = wf * 0.855f
            val abxyCy = hf * 0.49f
            val abxySpread = 42f * u * bs
            faceRadius = 21f * u * bs
            setFace(abxyCx, abxyCy, abxySpread)

            rightStickRadius = if (c.showRightStick) 48f * u * ss else 0f
            rightStickCenter[0] = wf * 0.665f
            rightStickCenter[1] = hf * 0.62f

            val sysW = 42f * u * bs
            val sysH = 26f * u * bs
            setBox(PadButton.VIEW, wf * 0.455f, hf * 0.42f, sysW, sysH)
            setBox(PadButton.MENU, wf * 0.545f, hf * 0.42f, sysW, sysH)

            val botY = hf * 0.87f
            val l3W = 46f * u * bs
            val l3H = 29f * u * bs
            if (c.showStickClicks) {
                setBox(PadButton.L3, wf * 0.21f, botY, l3W, l3H)
                setBox(PadButton.R3, wf * 0.79f, botY, l3W, l3H)
            }

            val cornerR = 18f * u * bs.coerceAtMost(1.15f)
            setCircle(kbRect, wf * 0.08f, botY, cornerR)
            setCircle(micSlot, wf * 0.92f, botY, 21f * u)
        } else {
            // Portrait Handheld Deck (regular phones held vertically — Game Boy / handheld layout).
            val minU = if (previewMode) 0.25f * dp else 0.75f * dp
            val u = min(wf / 360f, hf / 430f).coerceIn(minU, 1.40f * dp)
            val topY = hf * 0.095f
            val bw = 52f * u * bs
            val bh = 31f * u * bs

            setBox(PadButton.L2, wf * 0.135f, topY, bw, bh)
            setBox(PadButton.L1, wf * 0.31f, topY, bw, bh)
            setBox(PadButton.R1, wf * 0.69f, topY, bw, bh)
            setBox(PadButton.R2, wf * 0.865f, topY, bw, bh)

            setCircle(qmRect, wf * 0.50f, topY, 17f * u * bs.coerceAtMost(1.15f))

            val upperLeftX = wf * 0.22f
            val upperLeftY = hf * 0.34f
            val lowerLeftX = wf * 0.23f
            val lowerLeftY = hf * 0.665f

            dpadRadius = 54f * u * bs
            leftStickRadius = 46f * u * ss
            if (xbox) {
                leftStickCenter[0] = upperLeftX; leftStickCenter[1] = upperLeftY
                dpadCenter[0] = lowerLeftX; dpadCenter[1] = lowerLeftY
            } else {
                dpadCenter[0] = upperLeftX; dpadCenter[1] = upperLeftY
                leftStickCenter[0] = lowerLeftX; leftStickCenter[1] = lowerLeftY
            }

            val abxyCx = wf * 0.78f
            val abxyCy = hf * 0.34f
            val abxySpread = 39f * u * bs
            faceRadius = 20f * u * bs
            setFace(abxyCx, abxyCy, abxySpread)

            rightStickRadius = if (c.showRightStick) 46f * u * ss else 0f
            rightStickCenter[0] = wf * 0.77f
            rightStickCenter[1] = hf * 0.665f

            val sysW = 40f * u * bs
            val sysH = 24f * u * bs
            setBox(PadButton.VIEW, wf * 0.50f, hf * 0.595f, sysW, sysH)
            setBox(PadButton.MENU, wf * 0.50f, hf * 0.735f, sysW, sysH)

            val botY = hf * 0.90f
            val l3W = 44f * u * bs
            val l3H = 28f * u * bs
            if (c.showStickClicks) {
                setBox(PadButton.L3, wf * 0.32f, botY, l3W, l3H)
                setBox(PadButton.R3, wf * 0.68f, botY, l3W, l3H)
            }
            setCircle(kbRect, wf * 0.11f, botY, 17f * u * bs.coerceAtMost(1.15f))
            setCircle(micSlot, wf * 0.89f, botY, 20f * u)
        }
    }

    private fun updateEdgeGestureExclusion(w: Int, h: Int) {
        if (previewMode || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || w <= 0 || h <= 0) return
        val stripW = (28f * density).roundToInt().coerceAtMost(w / 6)
        val bandH = (200f * density).roundToInt().coerceAtMost(h) // Android caps gesture exclusion per edge at 200dp.
        systemGestureExclusionRects = listOf(
            Rect(0, 0, stripW, bandH),
            Rect(w - stripW, 0, w, bandH),
        )
    }

    private fun setBox(button: PadButton, cx: Float, cy: Float, w: Float, h: Float) {
        boxRects[button] = RectF(cx - w / 2f, cy - h / 2f, cx + w / 2f, cy + h / 2f)
    }

    private fun setCircle(rect: RectF, cx: Float, cy: Float, r: Float) {
        rect.set(cx - r, cy - r, cx + r, cy + r)
    }

    private fun setFace(cx: Float, cy: Float, spread: Float) {
        faceCenters[PadButton.Y] = floatArrayOf(cx, cy - spread)
        faceCenters[PadButton.X] = floatArrayOf(cx - spread, cy)
        faceCenters[PadButton.B] = floatArrayOf(cx + spread, cy)
        faceCenters[PadButton.A] = floatArrayOf(cx, cy + spread)
    }

    /** True if `(x, y)` in deck-local coordinates lies inside the transparent 3DS bottom-center screen window. */
    fun isInDsCenter(x: Float, y: Float): Boolean = dsMode && dsCenterRect.contains(x, y)

    /** Copies the current DS center screen rectangle (deck-local coordinates) into [out]. */
    fun dsCenterBounds(out: RectF) {
        if (dsMode) out.set(dsCenterRect) else out.setEmpty()
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        val now = SystemClock.uptimeMillis()
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                val idx = event.actionIndex
                val pid = event.getPointerId(idx)
                val x = event.getX(idx)
                val y = event.getY(idx)
                // Touch isolation: inside the 3DS bottom-center screen window, NEVER let wing button hitSlop steal taps!
                if (dsMode && dsCenterRect.contains(x, y)) return false
                val target = hitTest(x, y)
                if (target == null) {
                    if (overlayMode) return false
                    return true
                }
                pointers[pid] = target
                applyDown(target, x, y, now)
                emit()
                invalidate()
                return true
            }

            MotionEvent.ACTION_MOVE -> {
                if (pointers.isEmpty()) return !overlayMode
                var changed = false
                for (i in 0 until event.pointerCount) {
                    val pid = event.getPointerId(i)
                    val target = pointers[pid] ?: continue
                    val x = event.getX(i)
                    val y = event.getY(i)
                    when (target) {
                        is PointerTarget.Dpad -> {
                            updateDpad(x, y)
                            changed = true
                        }
                        is PointerTarget.Stick -> {
                            updateStick(target, x, y)
                            changed = true
                        }
                        is PointerTarget.Button -> {
                            // Support thumb-rolling smoothly across the ABXY diamond.
                            if (target.button in FACE_BUTTONS) {
                                val next = hitFace(x, y)
                                if (next != null && next != target.button) {
                                    model.onButtonUp(target.button, now)
                                    model.onButtonDown(next, now)
                                    pointers[pid] = PointerTarget.Button(next)
                                    hapticTap()
                                    changed = true
                                }
                            }
                        }
                        PointerTarget.QuickMenu, PointerTarget.Keyboard -> Unit
                    }
                }
                if (changed) {
                    emit()
                    invalidate()
                }
                return true
            }

            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> {
                val idx = event.actionIndex
                val pid = event.getPointerId(idx)
                val target = pointers.remove(pid) ?: return !overlayMode
                val x = event.getX(idx)
                val y = event.getY(idx)
                applyUp(target, x, y, now, cancelled = false)
                emit()
                invalidate()
                return true
            }

            MotionEvent.ACTION_CANCEL -> {
                releaseAll()
                return true
            }
        }
        return !overlayMode
    }

    private fun applyDown(target: PointerTarget, x: Float, y: Float, now: Long) {
        when (target) {
            is PointerTarget.Button -> {
                model.onButtonDown(target.button, now)
                hapticTap()
            }
            is PointerTarget.Dpad -> {
                updateDpad(x, y)
                hapticTap()
            }
            is PointerTarget.Stick -> {
                updateStick(target, x, y)
            }
            PointerTarget.QuickMenu -> {
                qmPressed = true
                hapticTap()
            }
            PointerTarget.Keyboard -> {
                kbPressed = true
                hapticTap()
            }
        }
    }

    private fun applyUp(target: PointerTarget, x: Float, y: Float, now: Long, cancelled: Boolean) {
        when (target) {
            is PointerTarget.Button -> {
                val prevL2 = model.l2Latched
                val prevR2 = model.r2Latched
                model.onButtonUp(target.button, now)
                if (model.l2Latched != prevL2 || model.r2Latched != prevR2) hapticLatch()
            }
            is PointerTarget.Dpad -> {
                if (pointers.values.none { it is PointerTarget.Dpad }) model.clearDpad()
            }
            is PointerTarget.Stick -> {
                if (pointers.values.none { it is PointerTarget.Stick && it.right == target.right }) {
                    if (target.right) model.setRightStick(0f, 0f) else model.setLeftStick(0f, 0f)
                }
            }
            PointerTarget.QuickMenu -> {
                qmPressed = false
                if (!cancelled && hitExpandedCircle(qmRect, x, y, 14f * density)) onQuickMenu()
            }
            PointerTarget.Keyboard -> {
                kbPressed = false
                if (!cancelled && hitExpandedCircle(kbRect, x, y, 14f * density)) onToggleKeyboard()
            }
        }
    }

    private fun hitTest(x: Float, y: Float): PointerTarget? {
        val slop = 8f * density
        // 1. Utility circles (QM / KB)
        if (hitExpandedCircle(qmRect, x, y, slop)) return PointerTarget.QuickMenu
        if (hitExpandedCircle(kbRect, x, y, slop)) return PointerTarget.Keyboard

        // 2. Face buttons (ABXY)
        hitFace(x, y)?.let { return PointerTarget.Button(it) }

        // 3. Box buttons (L2, L1, R1, R2, L3, R3, View, Menu)
        for ((button, rect) in boxRects) {
            if (x in (rect.left - slop)..(rect.right + slop) && y in (rect.top - slop)..(rect.bottom + slop)) {
                return PointerTarget.Button(button)
            }
        }

        // 4. D-Pad
        if (hypot(x - dpadCenter[0], y - dpadCenter[1]) <= dpadRadius + slop * 1.4f) {
            return PointerTarget.Dpad
        }

        // 5. Left & Right Analog Sticks (touch anywhere inside the stick ring, or lower wing zone in DS mode)
        if (hypot(x - leftStickCenter[0], y - leftStickCenter[1]) <= leftStickRadius + slop * 1.5f) {
            // Origin slightly follows initial landing so thumb deflection feels natural immediately.
            val ox = (leftStickCenter[0] + x) * 0.5f
            val oy = (leftStickCenter[1] + y) * 0.5f
            return PointerTarget.Stick(right = false, originX = ox, originY = oy)
        }
        if (rightStickRadius > 0f && hypot(x - rightStickCenter[0], y - rightStickCenter[1]) <= rightStickRadius + slop * 1.5f) {
            val ox = (rightStickCenter[0] + x) * 0.5f
            val oy = (rightStickCenter[1] + y) * 0.5f
            return PointerTarget.Stick(right = true, originX = ox, originY = oy)
        }
        // Forgiving lower-wing stick capture in 3DS mode: empty OLED space around each stick engages it naturally.
        if (dsMode && height > 0) {
            val stickBandTop = height * 0.48f
            val stickBandBot = height * 0.84f
            if (y in stickBandTop..stickBandBot) {
                if (x < dsCenterRect.left && config.stickLayout != VirtualPadStickLayout.XBOX) {
                    val ox = (leftStickCenter[0] * 0.65f + x * 0.35f)
                    val oy = (leftStickCenter[1] * 0.65f + y * 0.35f)
                    return PointerTarget.Stick(right = false, originX = ox, originY = oy)
                }
                if (rightStickRadius > 0f && x > dsCenterRect.right) {
                    val ox = (rightStickCenter[0] * 0.65f + x * 0.35f)
                    val oy = (rightStickCenter[1] * 0.65f + y * 0.35f)
                    return PointerTarget.Stick(right = true, originX = ox, originY = oy)
                }
            }
        }
        return null
    }

    private fun hitFace(x: Float, y: Float): PadButton? {
        val hitR = faceRadius + 8f * density
        var best: PadButton? = null
        var bestDist = Float.MAX_VALUE
        for ((btn, c) in faceCenters) {
            val d = hypot(x - c[0], y - c[1])
            if (d <= hitR && d < bestDist) {
                bestDist = d
                best = btn
            }
        }
        return best
    }

    private fun hitExpandedCircle(rect: RectF, x: Float, y: Float, slop: Float): Boolean {
        if (rect.isEmpty) return false
        val r = min(rect.width(), rect.height()) * 0.5f + slop
        return hypot(x - rect.centerX(), y - rect.centerY()) <= r
    }

    private fun updateDpad(x: Float, y: Float) {
        if (dpadRadius <= 0f) return
        model.setDpadVector((x - dpadCenter[0]) / dpadRadius, (y - dpadCenter[1]) / dpadRadius)
    }

    private fun updateStick(stick: PointerTarget.Stick, x: Float, y: Float) {
        val radius = (if (stick.right) rightStickRadius else leftStickRadius).coerceAtLeast(1f)
        val dx = x - stick.originX
        val dy = y - stick.originY
        val dist = hypot(dx, dy)
        val dead = radius * config.stickDeadzone
        val (nx, ny) = if (dist <= dead) {
            0f to 0f
        } else {
            val denom = (radius - dead).coerceAtLeast(1f)
            val scaled = ((dist - dead) / denom).coerceIn(0f, 1f)
            val gain = if (stick.right) config.cameraSensitivity else 1f
            ((dx / dist) * scaled * gain).coerceIn(-1f, 1f) to ((dy / dist) * scaled * gain).coerceIn(-1f, 1f)
        }
        if (stick.right) model.setRightStick(nx, ny) else model.setLeftStick(nx, ny)
    }

    private fun emit(force: Boolean = false) {
        model.writeTo(outState)
        val h = stateHash(outState)
        if (!force && h == lastHash) return
        lastHash = h
        if (h != 0L) emittedActive = true
        onState(outState)
    }

    private fun stateHash(s: GamepadState): Long {
        var h = s.buttons.toLong()
        h = h * 31L + (if (s.dpad[0]) 1 else 0) + (if (s.dpad[1]) 2 else 0) + (if (s.dpad[2]) 4 else 0) + (if (s.dpad[3]) 8 else 0)
        h = h * 31L + (s.thumbLX * 1000f).roundToInt()
        h = h * 31L + (s.thumbLY * 1000f).roundToInt()
        h = h * 31L + (s.thumbRX * 1000f).roundToInt()
        h = h * 31L + (s.thumbRY * 1000f).roundToInt()
        h = h * 31L + (s.triggerL * 100f).roundToInt()
        h = h * 31L + (s.triggerR * 100f).roundToInt()
        return h
    }

    private fun hapticTap() {
        if (!previewMode && TouchSettings.bool(context, TouchOption.HAPTICS)) {
            performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        }
    }

    private fun hapticLatch() {
        if (!previewMode && TouchSettings.bool(context, TouchOption.HAPTICS)) {
            val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.LONG_PRESS
            performHapticFeedback(code)
        }
    }

    override fun onDraw(canvas: Canvas) {
        if (width <= 0 || height <= 0) return
        val dp = density
        val strokeW = (if (previewMode) 1.05f else 1.45f) * dp

        if (dsMode) {
            // Seamless pure-black OLED wings matching WoW's pure-black void behind the bottom-center 3DS screen.
            canvas.drawRect(0f, 0f, dsCenterRect.left, height.toFloat(), dsBgPaint)
            canvas.drawRect(dsCenterRect.right, 0f, width.toFloat(), height.toFloat(), dsBgPaint)
            // Draw the top hinge divider ONLY over the left & right wings — never across the center 3DS tab bar!
            canvas.drawLine(0f, 0.5f * dp, dsCenterRect.left, 0.5f * dp, dividerPaint)
            canvas.drawLine(dsCenterRect.right, 0.5f * dp, width.toFloat(), 0.5f * dp, dividerPaint)
            if (!dsCenterRect.isEmpty) {
                // Subtle warm obsidian-bronze 3DS bezel separating the OLED controller wings from the center screen.
                strokePaint.color = if (previewMode) COLOR_DS_BEZEL else Color.argb(128, 120, 98, 66)
                strokePaint.strokeWidth = 1f * dp
                canvas.drawLine(dsCenterRect.left, 0f, dsCenterRect.left, height.toFloat(), strokePaint)
                canvas.drawLine(dsCenterRect.right, 0f, dsCenterRect.right, height.toFloat(), strokePaint)
                if (previewMode) {
                    labelPaint.color = COLOR_RING_STROKE
                    labelPaint.textSize = min(dsCenterRect.width() * 0.11f, 11f * dp)
                    val ty = dsCenterRect.centerY() - (labelPaint.descent() + labelPaint.ascent()) * 0.5f
                    canvas.drawText("WoW 3DS Screen", dsCenterRect.centerX(), ty, labelPaint)
                }
            }
        } else if (!overlayMode) {
            canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), bgPaint)
            canvas.drawLine(0f, 0.5f * dp, width.toFloat(), 0.5f * dp, dividerPaint)
        }

        val overlayAlpha = (config.overlayOpacity * 255f).roundToInt().coerceIn(40, 255)
        val idleFill = if (overlayMode) Color.argb((overlayAlpha * 0.52f).roundToInt(), 6, 10, 16) else COLOR_DECK_FILL
        val idleStroke = if (overlayMode) Color.argb(overlayAlpha, 220, 228, 240) else COLOR_DECK_STROKE
        val utilStroke = if (overlayMode) Color.argb((overlayAlpha * 0.72f).roundToInt(), 200, 208, 220) else COLOR_UTIL_STROKE
        val activeFill = COLOR_GOLD_FILL
        val activeStroke = COLOR_GOLD

        // 1. D-Pad (beveled 4-arm silhouette with directional triangles matching the handheld reference).
        drawDpad(canvas, idleFill, idleStroke, activeFill, activeStroke, strokeW)

        // 2. ABXY Face Buttons
        for ((btn, c) in faceCenters) {
            val active = model.isPressed(btn)
            fillPaint.color = if (active) activeFill else idleFill
            strokePaint.color = if (active) activeStroke else idleStroke
            strokePaint.strokeWidth = strokeW
            canvas.drawCircle(c[0], c[1], faceRadius, fillPaint)
            canvas.drawCircle(c[0], c[1], faceRadius, strokePaint)

            labelPaint.color = if (active) activeStroke else idleStroke
            labelPaint.textSize = faceRadius * 0.96f
            val textY = c[1] - (labelPaint.descent() + labelPaint.ascent()) * 0.5f
            canvas.drawText(btn.label, c[0], textY, labelPaint)
        }

        // 3. Box Buttons (LT, LB, RB, RT primary; L3, R3, View, Menu quieter utility styling)
        for ((btn, rect) in boxRects) {
            val active = model.isPressed(btn)
            val latched = (btn == PadButton.L2 && model.l2Latched) || (btn == PadButton.R2 && model.r2Latched)
            val isUtil = btn == PadButton.L3 || btn == PadButton.R3 || btn == PadButton.VIEW || btn == PadButton.MENU
            val restStroke = if (isUtil) utilStroke else idleStroke
            when (btn) {
                PadButton.VIEW -> drawViewButton(canvas, rect, active, idleFill, restStroke, activeFill, activeStroke, strokeW)
                PadButton.MENU -> drawMenuButton(canvas, rect, active, idleFill, restStroke, activeFill, activeStroke, strokeW)
                else -> drawLabeledBox(canvas, rect, btn.label, active, latched, idleFill, restStroke, activeFill, activeStroke, strokeW)
            }
        }

        // 4. Analog Sticks (Left Move + Right Camera)
        drawStick(canvas, leftStickCenter[0], leftStickCenter[1], leftStickRadius, model.lx, model.ly, "L", idleFill, idleStroke, activeFill, activeStroke, strokeW)
        if (rightStickRadius > 0f) {
            drawStick(canvas, rightStickCenter[0], rightStickCenter[1], rightStickRadius, model.rx, model.ry, "R", idleFill, idleStroke, activeFill, activeStroke, strokeW)
        }

        // 5. ForeverGo Quick Menu & Keyboard Utility Circles (quieter until pressed)
        drawQuickMenuButton(canvas, qmRect, qmPressed, idleFill, utilStroke, activeFill, activeStroke, strokeW)
        drawKeyboardButton(canvas, kbRect, kbPressed, idleFill, utilStroke, activeFill, activeStroke, strokeW)
    }

    private fun drawDpad(
        canvas: Canvas,
        idleFill: Int,
        idleStroke: Int,
        activeFill: Int,
        activeStroke: Int,
        strokeW: Float,
    ) {
        val cx = dpadCenter[0]
        val cy = dpadCenter[1]
        val r = dpadRadius
        val armHalf = r * 0.30f
        val inner = r * 0.24f
        val tip = r * 0.98f
        val shoulder = r * 0.42f

        // 0=Up (-90°), 1=Right (0°), 2=Down (+90°), 3=Left (180°)
        val angles = floatArrayOf(-90f, 0f, 90f, 180f)
        for (dir in 0 until 4) {
            val active = model.dpad[dir]
            canvas.save()
            canvas.translate(cx, cy)
            canvas.rotate(angles[dir])

            armPath.reset()
            armPath.moveTo(inner, 0f)
            armPath.lineTo(shoulder, -armHalf)
            armPath.lineTo(tip, -armHalf)
            armPath.lineTo(tip, armHalf)
            armPath.lineTo(shoulder, armHalf)
            armPath.close()

            fillPaint.color = if (active) activeFill else idleFill
            strokePaint.color = if (active) activeStroke else idleStroke
            strokePaint.strokeWidth = strokeW
            canvas.drawPath(armPath, fillPaint)
            canvas.drawPath(armPath, strokePaint)

            // Crisp outlined directional arrow triangle inside each arm (matching reference photo).
            val ax = r * 0.68f
            val asz = r * 0.12f
            arrowPath.reset()
            arrowPath.moveTo(ax + asz, 0f)
            arrowPath.lineTo(ax - asz * 0.7f, -asz * 0.85f)
            arrowPath.lineTo(ax - asz * 0.7f, asz * 0.85f)
            arrowPath.close()
            glyphPaint.color = if (active) activeStroke else idleStroke
            glyphPaint.strokeWidth = 1.4f * density
            canvas.drawPath(arrowPath, glyphPaint)

            canvas.restore()
        }
    }

    private fun drawLabeledBox(
        canvas: Canvas,
        rect: RectF,
        label: String,
        active: Boolean,
        latched: Boolean,
        idleFill: Int,
        idleStroke: Int,
        activeFill: Int,
        activeStroke: Int,
        strokeW: Float,
    ) {
        val corner = 6f * density
        // Tap-latched LT/RT gets an unmistakable solid warm-gold badge so players see active modifier state in peripheral vision!
        fillPaint.color = when {
            latched -> COLOR_LATCH_FILL
            active -> activeFill
            else -> idleFill
        }
        strokePaint.color = if (active || latched) activeStroke else idleStroke
        strokePaint.strokeWidth = if (latched) strokeW * 1.25f else strokeW
        canvas.drawRoundRect(rect, corner, corner, fillPaint)
        canvas.drawRoundRect(rect, corner, corner, strokePaint)

        labelPaint.color = when {
            latched -> COLOR_LATCH_TEXT
            active -> activeStroke
            else -> idleStroke
        }
        val display = if (latched) "$label •" else label
        labelPaint.textSize = min(rect.height() * 0.56f, rect.width() * 0.40f)
        val ty = rect.centerY() - (labelPaint.descent() + labelPaint.ascent()) * 0.5f
        canvas.drawText(display, rect.centerX(), ty, labelPaint)
    }

    private fun drawViewButton(
        canvas: Canvas,
        rect: RectF,
        active: Boolean,
        idleFill: Int,
        idleStroke: Int,
        activeFill: Int,
        activeStroke: Int,
        strokeW: Float,
    ) {
        val corner = 5f * density
        fillPaint.color = if (active) activeFill else idleFill
        strokePaint.color = if (active) activeStroke else idleStroke
        strokePaint.strokeWidth = strokeW * 0.9f
        canvas.drawRoundRect(rect, corner, corner, fillPaint)
        canvas.drawRoundRect(rect, corner, corner, strokePaint)

        // Standard Xbox View icon: two overlapping rounded squares.
        val cx = rect.centerX()
        val cy = rect.centerY()
        val s = min(rect.width(), rect.height()) * 0.34f
        val off = s * 0.34f
        val r = 1.5f * density
        glyphPaint.color = if (active) activeStroke else idleStroke
        glyphPaint.strokeWidth = 1.3f * density
        canvas.drawRoundRect(cx - s - off * 0.4f, cy - s - off * 0.4f, cx + s * 0.4f - off * 0.4f, cy + s * 0.4f - off * 0.4f, r, r, glyphPaint)
        canvas.drawRoundRect(cx - s * 0.4f + off * 0.4f, cy - s * 0.4f + off * 0.4f, cx + s + off * 0.4f, cy + s + off * 0.4f, r, r, glyphPaint)
    }

    private fun drawMenuButton(
        canvas: Canvas,
        rect: RectF,
        active: Boolean,
        idleFill: Int,
        idleStroke: Int,
        activeFill: Int,
        activeStroke: Int,
        strokeW: Float,
    ) {
        val corner = 5f * density
        fillPaint.color = if (active) activeFill else idleFill
        strokePaint.color = if (active) activeStroke else idleStroke
        strokePaint.strokeWidth = strokeW * 0.9f
        canvas.drawRoundRect(rect, corner, corner, fillPaint)
        canvas.drawRoundRect(rect, corner, corner, strokePaint)

        // Standard Xbox Menu (≡) icon: three horizontal lines inside the rounded button.
        val cx = rect.centerX()
        val cy = rect.centerY()
        val hw = rect.width() * 0.24f
        val dy = rect.height() * 0.20f
        glyphPaint.color = if (active) activeStroke else idleStroke
        glyphPaint.strokeWidth = 1.4f * density
        canvas.drawLine(cx - hw, cy - dy, cx + hw, cy - dy, glyphPaint)
        canvas.drawLine(cx - hw, cy, cx + hw, cy, glyphPaint)
        canvas.drawLine(cx - hw, cy + dy, cx + hw, cy + dy, glyphPaint)
    }

    private fun drawStick(
        canvas: Canvas,
        cx: Float,
        cy: Float,
        radius: Float,
        nx: Float,
        ny: Float,
        tag: String,
        idleFill: Int,
        idleStroke: Int,
        activeFill: Int,
        activeStroke: Int,
        strokeW: Float,
    ) {
        val active = nx != 0f || ny != 0f
        fillPaint.color = idleFill
        strokePaint.color = if (active) COLOR_GOLD_DIM else COLOR_RING_STROKE
        strokePaint.strokeWidth = strokeW * 0.85f
        canvas.drawCircle(cx, cy, radius, fillPaint)
        canvas.drawCircle(cx, cy, radius, strokePaint)

        // Subtle cardinal tick marks inside the ring.
        val tickOut = radius * 0.90f
        val tickIn = radius * 0.78f
        glyphPaint.color = if (active) COLOR_GOLD_DIM else COLOR_TICK
        glyphPaint.strokeWidth = 1.2f * density
        for (k in 0 until 4) {
            val a = k * Math.PI * 0.5
            val ca = cos(a).toFloat()
            val sa = sin(a).toFloat()
            canvas.drawLine(cx + ca * tickIn, cy + sa * tickIn, cx + ca * tickOut, cy + sa * tickOut, glyphPaint)
        }

        // Thumb knob
        val knobR = radius * 0.42f
        val travel = radius - knobR * 0.85f
        val kx = cx + nx * travel
        val ky = cy + ny * travel
        fillPaint.color = if (active) activeFill else COLOR_KNOB_FILL
        strokePaint.color = if (active) activeStroke else idleStroke
        strokePaint.strokeWidth = strokeW
        canvas.drawCircle(kx, ky, knobR, fillPaint)
        canvas.drawCircle(kx, ky, knobR, strokePaint)

        labelPaint.color = if (active) activeStroke else COLOR_TICK
        labelPaint.textSize = knobR * 0.72f
        val ty = ky - (labelPaint.descent() + labelPaint.ascent()) * 0.5f
        canvas.drawText(tag, kx, ty, labelPaint)
    }

    private fun drawQuickMenuButton(
        canvas: Canvas,
        rect: RectF,
        active: Boolean,
        idleFill: Int,
        idleStroke: Int,
        activeFill: Int,
        activeStroke: Int,
        strokeW: Float,
    ) {
        val cx = rect.centerX()
        val cy = rect.centerY()
        val r = min(rect.width(), rect.height()) * 0.5f
        fillPaint.color = if (active) activeFill else idleFill
        strokePaint.color = if (active) activeStroke else COLOR_BRONZE_RING
        strokePaint.strokeWidth = strokeW * 0.9f
        canvas.drawCircle(cx, cy, r, fillPaint)
        canvas.drawCircle(cx, cy, r, strokePaint)

        // Distinct ForeverGo "FG" monogram so it is never confused with Xbox Menu (≡).
        labelPaint.color = if (active) activeStroke else COLOR_GOLD_DIM
        labelPaint.textSize = r * 0.88f
        val ty = cy - (labelPaint.descent() + labelPaint.ascent()) * 0.5f
        canvas.drawText("FG", cx, ty, labelPaint)
    }

    private fun drawKeyboardButton(
        canvas: Canvas,
        rect: RectF,
        active: Boolean,
        idleFill: Int,
        idleStroke: Int,
        activeFill: Int,
        activeStroke: Int,
        strokeW: Float,
    ) {
        val cx = rect.centerX()
        val cy = rect.centerY()
        val r = min(rect.width(), rect.height()) * 0.5f
        fillPaint.color = if (active) activeFill else idleFill
        strokePaint.color = if (active) activeStroke else idleStroke
        strokePaint.strokeWidth = strokeW * 0.9f
        canvas.drawCircle(cx, cy, r, fillPaint)
        canvas.drawCircle(cx, cy, r, strokePaint)

        glyphPaint.color = if (active) activeStroke else idleStroke
        glyphPaint.strokeWidth = 1.4f * density
        val kw = r * 0.52f
        val kh = r * 0.34f
        canvas.drawRoundRect(cx - kw, cy - kh, cx + kw, cy + kh, 2f * density, 2f * density, glyphPaint)
        canvas.drawLine(cx - kw * 0.45f, cy + kh * 0.42f, cx + kw * 0.45f, cy + kh * 0.42f, glyphPaint)
    }

    companion object {
        private const val STICK_DEADZONE = 0.08f
        private val FACE_BUTTONS = setOf(PadButton.A, PadButton.B, PadButton.X, PadButton.Y)

        private const val COLOR_OLED_BG = 0xFF050608.toInt()
        private const val COLOR_DIVIDER = 0xFF28221A.toInt()
        private const val COLOR_DS_BEZEL = 0xFF564734.toInt()
        private const val COLOR_DECK_FILL = 0xFF0C0D12.toInt()
        private const val COLOR_DECK_STROKE = 0xB8DCE4F0.toInt()
        private const val COLOR_UTIL_STROKE = 0x7EC0CAD8.toInt()
        private const val COLOR_BRONZE_RING = 0x99B49154.toInt()
        private const val COLOR_OVERLAY_FILL = 0x66060A10.toInt()
        private const val COLOR_OVERLAY_STROKE = 0xB8DCE4F0.toInt()
        private const val COLOR_RING_STROKE = 0x66B8C4D8.toInt()
        private const val COLOR_TICK = 0x70B8C4D8.toInt()
        private const val COLOR_KNOB_FILL = 0xFF141822.toInt()
        private const val COLOR_GOLD = 0xFFFFD100.toInt()
        private const val COLOR_GOLD_DIM = 0xAAFFD100.toInt()
        private const val COLOR_GOLD_FILL = 0x42FFD100.toInt()
        private const val COLOR_LATCH_FILL = 0xE6E0B422.toInt()
        private const val COLOR_LATCH_TEXT = 0xFF141008.toInt()
    }
}
