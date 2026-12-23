package app.gamenative.wow.touch

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.SweepGradient
import android.os.Build
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import kotlin.math.PI
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

// The auto-run pulse is a 1.6 s breath: ~15 Hz is smooth enough and keeps the overlay off every vsync for the whole run.
private const val PULSE_FRAME_MS = 66L

/** [autorun]: far forward push + release starts auto-run. [holdClick]: a still finger held in the zone right-clicks there. */
class MoveStickView(
    context: Context,
    private val sink: TouchSink,
    private val autorun: Boolean = true,
    private val holdClick: Boolean = true,
    private val deadzone: Float = TouchSpec.STICK_DEADZONE,
    private val locked: () -> Boolean = { false },
) : View(context), GridControl {
    private val density = resources.displayMetrics.density
    // The layout scale lives on the tag, so a zone resized in the addon's Edit Mode resizes the stick without a new view.
    private val scale get() = if (look != null) radius / (TouchSpec.STICK_R_DP * density) else (tag as? Placed)?.scale ?: 1f
    // On the grid the ring fills most of its place and rests in the middle of it.
    private val radius: Float get() = if (look != null) minOf(width, height) * TouchSpec.STICK_GRID_R_FRAC else TouchSpec.STICK_R_DP * density * scale
    private val restX get() = width * (if (look != null) 0.5f else TouchSpec.STICK_REST_X_FRAC)
    private val restY get() = height * (if (look != null) 0.5f else TouchSpec.STICK_REST_Y_FRAC)
    override var look: GridLook? = null
        set(value) { field = value; alpha = value?.alpha ?: 1f; invalidate() }
    private val face = RectF()
    private val tapTravel = TouchSpec.TAP_MAX_TRAVEL_DP * density
    private val knobR get() = radius * TouchSpec.STICK_KNOB_FRAC
    private val travel get() = radius - knobR
    private val badgeR get() = TouchSpec.AUTORUN_BADGE_R_DP * density * scale
    private val badgeDist = TouchSpec.AUTORUN_BADGE_DIST
    private val gold = intArrayOf(TouchSpec.STICK_GOLD_HI, TouchSpec.STICK_GOLD_MID, TouchSpec.STICK_GOLD_LO, TouchSpec.STICK_GOLD_MID, TouchSpec.STICK_GOLD_HI)
    private val goldStops = floatArrayOf(0f, 0.25f, 0.5f, 0.75f, 1f)

    private fun paint(style: Paint.Style, width: Float = 0f) = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.style = style; strokeWidth = width; strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND }

    // Minimal: a faint disc with a thin gold ring, and a flat knob with a thin rim.
    private val baseFill = paint(Paint.Style.FILL).apply { color = 0x40000000 }
    private val ring = paint(Paint.Style.STROKE, 1.5f * density).apply { color = TouchSpec.STICK_GOLD_MID }
    private val knobFill = paint(Paint.Style.FILL).apply { color = 0x99101014.toInt() }
    private val knobRim = paint(Paint.Style.STROKE, 1.5f * density).apply { color = TouchSpec.STICK_GOLD_HI }

    private val badgeGlow = paint(Paint.Style.FILL).apply { color = TouchSpec.STICK_GOLD_HI; maskFilter = BlurMaskFilter(7f * density, BlurMaskFilter.Blur.NORMAL) }
    private val badgeFill = paint(Paint.Style.FILL).apply { color = 0xFF101014.toInt() }
    private val badgeRim = paint(Paint.Style.STROKE, 2f * density).apply { shader = SweepGradient(0f, 0f, gold, goldStops) }
    private val badgeIcon = paint(Paint.Style.STROKE, 2.5f * density).apply { color = TouchSpec.STICK_GOLD_HI }
    private val badgePath = Path().apply {
        val s = TouchSpec.AUTORUN_BADGE_R_DP * density * 0.42f
        moveTo(-s, -s * 0.1f); lineTo(0f, -s * 1.1f); lineTo(s, -s * 0.1f)
        moveTo(-s, s * 0.9f); lineTo(0f, -s * 0.1f); lineTo(s, s * 0.9f)
    }

    private var pointerId = -1
    private var downX = 0f
    private var downY = 0f
    private var downTime = 0L
    private var originX = 0f
    private var originY = 0f
    private var maxTravel = 0f
    private var pressedAny = false
    private var stick = Stick(0f, 0f, 0f)
    private var fingerX = 0f
    private var fingerY = 0f
    private var held = false
    private var autoRunning = false
        set(value) { field = value; TouchSession.autoRunning = value }
    private var showLock = false
    private var armed = false
    private var tilted = false

    // Animation state, stepped per frame in onDraw.
    private var engaged = 0f
    private var lockVis = 0f
    private var armedAmt = 0f
    private var lastFrame = 0L

    private val hold = Runnable {
        if (pointerId < 0 || maxTravel >= tapTravel || pressedAny) return@Runnable
        held = true
        tick(HapticFeedbackConstants.LONG_PRESS)
        sink.rightClickAt(this, downX, downY)
    }
    private val pulseTick = Runnable { invalidate() }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                if (autoRunning) { autoRunning = false; sink.tap(TouchSpec.AUTORUN_CHORD) }
                pointerId = event.getPointerId(0)
                downX = event.x; downY = event.y; fingerX = downX; fingerY = downY
                downTime = event.eventTime
                maxTravel = 0f; pressedAny = false; held = false; stick = Stick(0f, 0f, 0f); showLock = false; armed = false; tilted = false
                StickMath.origin(locked(), downX, downY, restX, restY).let { (x, y) -> originX = x; originY = y }
                engaged = 1f
                if (holdClick) postDelayed(hold, TouchSpec.HOLD_RIGHT_CLICK_MS.toLong())
                // Locked, the finger is already off the fixed centre: it drives from the first frame.
                if (originX != downX || originY != downY) steer()
                invalidate()
            }
            MotionEvent.ACTION_MOVE -> {
                val index = event.findPointerIndex(pointerId)
                if (index < 0) return true
                fingerX = event.getX(index); fingerY = event.getY(index)
                maxTravel = maxOf(maxTravel, hypot(fingerX - downX, fingerY - downY))
                steer()
                invalidate()
            }
            MotionEvent.ACTION_UP -> {
                // Let go already (the stick moved or the window lost focus): the lift is no tap.
                if (pointerId < 0) return true
                val isTap = !held && event.eventTime - downTime < TouchSpec.TAP_MAX_MS && maxTravel < tapTravel && !pressedAny
                val lock = autorun && isArmed()
                finish()
                if (isTap) sink.clickAt(this, downX, downY)
                else if (lock) {
                    autoRunning = true
                    sink.tap(TouchSpec.AUTORUN_CHORD)
                    tick(if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.LONG_PRESS)
                    invalidate()
                }
            }
            MotionEvent.ACTION_CANCEL -> finish()
        }
        return true
    }

    private fun steer() {
        stick = StickMath.vector(fingerX - originX, fingerY - originY, radius)
        val nowTilted = StickMath.fullTilt(stick.rawMag, tilted)
        if (nowTilted && !tilted) tick(HapticFeedbackConstants.CLOCK_TICK)
        tilted = nowTilted
        showLock = autorun && StickMath.showsLock(stick, TouchSpec.STICK_SHOW_LOCK_RAW, TouchSpec.AUTORUN_CONE_DEG)
        val nowArmed = showLock && isArmed()
        if (nowArmed && !armed) tick(HapticFeedbackConstants.CLOCK_TICK)
        armed = nowArmed
        sendStick()
    }

    private fun isArmed() = StickMath.isArmed(stick, fingerX - originX, fingerY - originY, radius, badgeDist, badgeR, TouchSpec.AUTORUN_RAW_MAG, TouchSpec.AUTORUN_CONE_DEG)

    /** Analog left stick of the virtual pad, rescaled past the dead zone so movement starts from zero speed. */
    private fun sendStick() {
        val (x, y) = stick
        if (hypot(x, y) >= TouchSpec.STICK_TAP_SLOP) pressedAny = true
        val (sx, sy) = StickMath.rescale(x, y, deadzone)
        sink.leftStick(sx, sy)
    }

    private fun finish() {
        removeCallbacks(hold)
        sink.leftStick(0f, 0f)
        pointerId = -1
        stick = Stick(0f, 0f, 0f)
        showLock = false; armed = false
        invalidate()
    }

    private fun approach(value: Float, target: Float, step: Float) = if (value < target) min(target, value + step) else max(target, value - step)

    override fun onDraw(canvas: Canvas) {
        val now = System.nanoTime()
        val dt = if (lastFrame == 0L) 16f else min((now - lastFrame) / 1e6f, 50f)
        val active = pointerId >= 0
        if (!active) engaged = 0f   // snaps home on release, no spring-back animation
        val fade = dt / TouchSpec.STICK_FADE_MS
        val lockTarget = if (showLock) 1f else 0f
        val armedTarget = if (armed) 1f else 0f
        lockVis = approach(lockVis, lockTarget, fade)
        armedAmt = approach(armedAmt, armedTarget, fade)
        val animating = (!active && engaged > 0f) || lockVis != lockTarget || armedAmt != armedTarget
        lastFrame = if (animating) now else 0L

        val cx = restX + (originX - restX) * engaged
        val cy = restY + (originY - restY) * engaged
        val alpha = TouchSpec.STICK_REST_ALPHA + (1f - TouchSpec.STICK_REST_ALPHA) * engaged
        val (offX, offY) = if (active) stick.x * travel to -stick.y * travel else 0f to 0f
        val badgeOff = StickMath.badgeOffsetY(radius, badgeDist)

        drawBase(canvas, cx, cy, alpha)
        drawKnob(canvas, cx + offX, cy + offY, alpha)
        if (lockVis > 0f) drawBadge(canvas, cx, cy + badgeOff, 1f + 0.3f * armedAmt, lockVis, armedAmt)
        // While auto-running the badge sits in the knob, not above the stick.
        if (autoRunning) {
            val pulse = 0.5f + 0.5f * sin(now / 1e9 * 2 * PI / 1.6).toFloat()
            drawBadge(canvas, cx + offX, cy + offY, knobR / badgeR * (1f + 0.06f * pulse), 0.75f + 0.25f * pulse, 0.35f * pulse)
        }
        removeCallbacks(pulseTick)
        if (animating) postInvalidateOnAnimation() else if (autoRunning) postDelayed(pulseTick, PULSE_FRAME_MS)
    }

    private fun drawRing(canvas: Canvas, r: Float, paint: Paint) {
        face.set(-r, -r, r, r)
        canvas.drawFace(face, look?.square == true, paint)
    }

    // The lock badge can sit above the view; a faded view with overlapping rendering would be cut off at its bounds.
    override fun hasOverlappingRendering() = false

    private fun drawBase(canvas: Canvas, x: Float, y: Float, alpha: Float) {
        canvas.save()
        canvas.translate(x, y)
        baseFill.alpha = (alpha * 0x40).toInt()
        drawRing(canvas, radius, baseFill)
        ring.alpha = (alpha * 200).toInt()
        drawRing(canvas, radius, ring)
        canvas.restore()
    }

    private fun drawKnob(canvas: Canvas, x: Float, y: Float, alpha: Float) {
        canvas.save()
        canvas.translate(x, y)
        knobFill.alpha = (alpha * 0x99).toInt()
        drawRing(canvas, knobR, knobFill)
        knobRim.alpha = (alpha * 255).toInt()
        drawRing(canvas, knobR, knobRim)
        canvas.restore()
    }

    private fun drawBadge(canvas: Canvas, x: Float, y: Float, zoom: Float, alpha: Float, glow: Float) {
        val (size, badgeR) = zoom * scale to TouchSpec.AUTORUN_BADGE_R_DP * density
        canvas.save()
        canvas.translate(x, y)
        canvas.scale(size, size)
        if (glow > 0f) { badgeGlow.alpha = (glow * alpha * 230).toInt(); canvas.drawCircle(0f, 0f, badgeR * 1.15f, badgeGlow) }
        badgeFill.alpha = (alpha * 215).toInt()
        canvas.drawCircle(0f, 0f, badgeR, badgeFill)
        badgeRim.alpha = (alpha * 255).toInt()
        canvas.drawCircle(0f, 0f, badgeR - density, badgeRim)
        badgeIcon.alpha = (alpha * 255).toInt()
        canvas.drawPath(badgePath, badgeIcon)
        canvas.restore()
    }

    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        super.onLayout(changed, l, t, r, b)
        systemGestureExclusionRects = listOf(Rect(0, 0, r - l, b - t))
    }

    override fun onDetachedFromWindow() {
        finish()
        super.onDetachedFromWindow()
    }

    override fun onWindowFocusChanged(hasWindowFocus: Boolean) {
        super.onWindowFocusChanged(hasWindowFocus)
        if (!hasWindowFocus) finish()
    }
}
