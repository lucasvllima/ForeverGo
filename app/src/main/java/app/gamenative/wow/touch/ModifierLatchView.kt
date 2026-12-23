package app.gamenative.wow.touch

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import com.winlator.xserver.XKeycode
import kotlin.math.hypot

/** Latch tap rule: off -> one-shot, a second tap inside the double-tap window -> lock, any tap while on -> off. */
object LatchMachine {
    fun next(mode: LatchMode, sinceLastTapMs: Long) = when {
        mode == LatchMode.OFF -> LatchMode.ONE_SHOT
        mode == LatchMode.ONE_SHOT && sinceLastTapMs <= TouchSpec.LATCH_DOUBLE_TAP_MS -> LatchMode.LOCK
        else -> LatchMode.OFF
    }
}

/**
 * Shift / Ctrl / Alt stacked vertically with the wheel; on the grid one view for each of them. One-shot = glowing ring, lock = gold
 * fill. WowTouchLayer redraws every latch view when a latch changes.
 */
class ModifierLatchView(context: Context, private val sink: TouchSink, private val mods: List<XKeycode> = TouchSpec.LATCH_MODS) : View(context), GridControl {
    private val density = resources.displayMetrics.density
    // From the measured size (TouchLayoutStore.sizePx at the layout's scale), so a resize in the addon's Edit Mode applies to
    // this view at once: three circles as wide as the view, the height left over split into the two gaps.
    private val radius get() = width / 2f
    private val gap get() = ((height - mods.size * 2 * radius) / (mods.size - 1)).coerceAtLeast(0f)
    private val labels = mapOf(XKeycode.KEY_SHIFT_L to "Sft", XKeycode.KEY_CTRL_L to "Ctl", XKeycode.KEY_ALT_L to "Alt")
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = TouchSpec.DARK_FILL }
    private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = TouchSpec.RIM_DP * density; color = TouchSpec.GOLD_RIM }
    private val glow = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 4f * density; color = TouchSpec.GOLD_TEXT; alpha = 0x80 }
    private val gold = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = TouchSpec.GOLD_RIM }
    private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER; typeface = Typeface.DEFAULT_BOLD }
    private val lastTap = LongArray(mods.size)
    private val face = RectF()
    private var pressed = -1
    override var look: GridLook? = null
        set(value) { field = value; alpha = value?.alpha ?: 1f; invalidate() }

    /** The button goes away: without it nothing could turn its latch off again. */
    fun letGo() {
        pressed = -1
        mods.forEach { sink.latch(it, LatchMode.OFF) }
    }

    private fun cy(i: Int) = radius + i * (2 * radius + gap)

    override fun onDraw(canvas: Canvas) {
        val cx = width / 2f
        val r = radius - ring.strokeWidth
        val square = look?.square == true
        text.textSize = (if (look == null) radius else minOf(width, height) / 2f) * 0.62f
        mods.forEachIndexed { i, mod ->
            val (y, mode) = (if (look == null) cy(i) else height / 2f) to sink.latchOf(mod)
            look?.face(width, height, face) ?: face.set(cx - r, y - r, cx + r, y + r)
            if (look != null) face.inset(ring.strokeWidth, ring.strokeWidth)
            fill.alpha = if (i == pressed) 0xE0 else 0x99
            canvas.drawFace(face, square, fill)
            if (mode == LatchMode.LOCK) canvas.drawFace(face, square, gold)
            if (mode == LatchMode.ONE_SHOT) canvas.drawFace(face, square, glow)
            canvas.drawFace(face, square, ring)
            text.color = if (mode == LatchMode.LOCK) 0xFF101014.toInt() else TouchSpec.GOLD_TEXT
            canvas.drawText(labels[mod] ?: "", cx, y - (text.descent() + text.ascent()) / 2, text)
        }
    }

    private fun hit(x: Float, y: Float): Int {
        if (look != null) return if (x >= 0 && x <= width && y >= 0 && y <= height) 0 else -1

        return mods.indices.firstOrNull { hypot(x - width / 2f, y - cy(it)) <= radius } ?: -1
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        val index = hit(event.x, event.y)
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                if (index < 0) return false
                pressed = index
                performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY)
            }
            MotionEvent.ACTION_MOVE -> if (pressed >= 0 && pressed != index) pressed = -1
            MotionEvent.ACTION_UP -> {
                val i = pressed
                pressed = -1
                if (i >= 0 && i == index) {
                    val now = event.eventTime
                    sink.latch(mods[i], LatchMachine.next(sink.latchOf(mods[i]), now - lastTap[i]))
                    lastTap[i] = now
                }
            }
            MotionEvent.ACTION_CANCEL -> pressed = -1
        }
        invalidate()

        return true
    }
}
