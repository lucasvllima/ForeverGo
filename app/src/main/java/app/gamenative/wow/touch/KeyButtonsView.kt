package app.gamenative.wow.touch

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.os.SystemClock
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View

/**
 * One key button (Jump / Use / Chat), round or, on the grid, square. Rim only: the addon draws the Blizzard icon under it.
 * Everything fires on down. Jump then holds its key until the finger lifts, to keep swimming or flying up; the others tap theirs.
 */
class KeyButtonsView(context: Context, private val sink: TouchSink, private val button: KeyButton, scale: Float = 1f) : View(context), GridControl {
    private val density = resources.displayMetrics.density * scale
    private val radius = TouchSpec.KEY_BTN_R_DP * density
    private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = TouchSpec.RIM_DP * density; color = TouchSpec.GOLD_RIM }
    private val glow = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = TouchSpec.GOLD_RIM; alpha = 0x59 }
    private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = TouchSpec.GOLD_TEXT; textAlign = Paint.Align.CENTER; textSize = 11f * density; typeface = Typeface.DEFAULT_BOLD
        setShadowLayer(1.5f * density, 0f, 0f, 0xFF000000.toInt())
    }
    private val face = RectF()
    override var look: GridLook? = null
        set(value) { field = value; alpha = value?.alpha ?: 1f; invalidate() }
    private var pressed = false
    private var held = false
    private var downAt = 0L
    private val release = Runnable { letGo() }
    private var unsubscribe: (() -> Unit)? = null

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        unsubscribe = TouchSession.listen { invalidate() }
    }

    override fun onDetachedFromWindow() {
        unsubscribe?.invoke()
        unsubscribe = null
        letGo()
        super.onDetachedFromWindow()
    }

    override fun onWindowFocusChanged(hasWindowFocus: Boolean) {
        super.onWindowFocusChanged(hasWindowFocus)
        if (!hasWindowFocus) letGo()
    }

    private fun letGo() {
        removeCallbacks(release)
        if (!held) return
        held = false
        pressed = false
        sink.keyUp(button.chord.key)
        invalidate()
    }

    override fun onMeasure(widthSpec: Int, heightSpec: Int) {
        val size = (2 * radius).toInt()
        setMeasuredDimension(resolveSize(size, widthSpec), resolveSize(size, heightSpec))
    }

    override fun onDraw(canvas: Canvas) {
        // With the addon running it draws every key (icon, mask and ring); the view only takes the touch. Use sits invisibly over
        // the addon's main button.
        if (button == KeyButton.USE || TouchSession.beacon != null) return
        val (cx, cy) = width / 2f to height / 2f
        val r = radius * (if (pressed) 0.94f else 1f) - ring.strokeWidth
        look?.face(width, height, face) ?: face.set(cx - r, cy - r, cx + r, cy + r)
        val square = look?.square == true
        if (look != null) face.inset(ring.strokeWidth, ring.strokeWidth)
        if (pressed) canvas.drawFace(face, square, glow)
        canvas.drawFace(face, square, ring)
        canvas.drawText(when (button) { KeyButton.JUMP -> "Jump"; KeyButton.CHAT -> "Chat"; else -> "Use" }, cx, cy - (text.descent() + text.ascent()) / 2, text)
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                letGo()
                pressed = true
                tick(HapticFeedbackConstants.KEYBOARD_TAP)
                if (button == KeyButton.JUMP) {
                    held = true
                    downAt = SystemClock.uptimeMillis()
                    sink.keyDown(button.chord.key)
                } else {
                    sink.tap(button.chord)
                }
            }
            MotionEvent.ACTION_UP -> {
                pressed = false
                // The game only sees a key that stays down for a frame, so a quick tap is held a little longer.
                val left = downAt + TouchSpec.TAP_HOLD_MS - SystemClock.uptimeMillis()
                if (held && left > 0) postDelayed(release, left) else letGo()
            }
            MotionEvent.ACTION_CANCEL -> {
                pressed = false
                letGo()
            }
        }
        invalidate()

        return true
    }
}
