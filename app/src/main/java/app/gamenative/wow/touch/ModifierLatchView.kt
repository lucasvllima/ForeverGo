package app.gamenative.wow.touch

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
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

/** Shift / Ctrl / Alt stacked vertically. One-shot = glowing ring, lock = gold fill. */
class ModifierLatchView(context: Context, private val sink: TouchSink) : View(context) {
    private val density = resources.displayMetrics.density
    // From the measured size (TouchLayoutStore.sizePx at the layout's scale), so a resize in the addon's Edit Mode applies to
    // this view at once: three circles as wide as the view, the height left over split into the two gaps.
    private val radius get() = width / 2f
    private val gap get() = ((height - mods.size * 2 * radius) / (mods.size - 1)).coerceAtLeast(0f)
    private val mods = TouchSpec.LATCH_MODS
    private val labels = mapOf(XKeycode.KEY_SHIFT_L to "Sft", XKeycode.KEY_CTRL_L to "Ctl", XKeycode.KEY_ALT_L to "Alt")
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = TouchSpec.DARK_FILL }
    private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = TouchSpec.RIM_DP * density; color = TouchSpec.GOLD_RIM }
    private val glow = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 4f * density; color = TouchSpec.GOLD_TEXT; alpha = 0x80 }
    private val gold = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = TouchSpec.GOLD_RIM }
    private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER; typeface = Typeface.DEFAULT_BOLD }
    private val lastTap = LongArray(mods.size)
    private var pressed = -1

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        sink.onLatchChanged = { invalidate() }
    }

    override fun onDetachedFromWindow() {
        sink.onLatchChanged = null
        super.onDetachedFromWindow()
    }

    private fun cy(i: Int) = radius + i * (2 * radius + gap)

    override fun onDraw(canvas: Canvas) {
        val cx = width / 2f
        val r = radius - ring.strokeWidth
        text.textSize = radius * 0.62f
        mods.forEachIndexed { i, mod ->
            val (y, mode) = cy(i) to sink.latchOf(mod)
            fill.alpha = if (i == pressed) 0xE0 else 0x99
            canvas.drawCircle(cx, y, r, fill)
            if (mode == LatchMode.LOCK) canvas.drawCircle(cx, y, r, gold)
            if (mode == LatchMode.ONE_SHOT) canvas.drawCircle(cx, y, r, glow)
            canvas.drawCircle(cx, y, r, ring)
            text.color = if (mode == LatchMode.LOCK) 0xFF101014.toInt() else TouchSpec.GOLD_TEXT
            canvas.drawText(labels[mod] ?: "", cx, y - (text.descent() + text.ascent()) / 2, text)
        }
    }

    private fun hit(x: Float, y: Float) = mods.indices.firstOrNull { hypot(x - width / 2f, y - cy(it)) <= radius } ?: -1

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
