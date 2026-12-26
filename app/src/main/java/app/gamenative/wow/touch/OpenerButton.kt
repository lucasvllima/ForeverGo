package app.gamenative.wow.touch

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.os.SystemClock
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import app.gamenative.R

/**
 * Opens the keyboard or the Quick Menu, shown while [Opener.BUTTON] is its choice. Up on every screen, login and loading too, where
 * the addon and its controls are missing. A tap opens; holding it and dragging moves it, and the place is kept.
 */
@SuppressLint("ViewConstructor")
class OpenerButton(context: Context, private val menu: Boolean, open: (View) -> Unit) : View(context) {
    private val density = resources.displayMetrics.density
    private val size = (SIZE_DP * density).toInt()
    private val prefs = context.getSharedPreferences("wow_settings", Context.MODE_PRIVATE)
    private val key = if (menu) "touch_menuButton" else "touch_keyboardButton"
    private val disc = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x80000000.toInt() }
    private val glyph = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xE6FFFFFF.toInt(); style = Paint.Style.STROKE; strokeCap = Paint.Cap.ROUND; strokeWidth = 1.6f * density }
    private var moving = false
    private var unlisten: (() -> Unit)? = null

    init {
        contentDescription = context.getString(if (menu) R.string.quick_menu_title else R.string.keyboard)
        setOnClickListener {
            tick(HapticFeedbackConstants.KEYBOARD_TAP)
            open(this)
        }
        setOnLongClickListener {
            moving = true
            true
        }
        sync()
    }

    private fun sync() {
        val (keyboard, quickMenu) = Openers.load(context)
        visibility = if ((if (menu) quickMenu else keyboard) == Opener.BUTTON) VISIBLE else GONE
        // Android buzzes for the long press by itself.
        isHapticFeedbackEnabled = TouchSettings.bool(context, TouchOption.HAPTICS)
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        sync()
        unlisten = TouchSession.listen(::sync)
    }

    override fun onDetachedFromWindow() {
        unlisten?.invoke()
        unlisten = null
        super.onDetachedFromWindow()
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) = setMeasuredDimension(size, size)

    /** Lays itself out in a layer of [w] by [h] px: where the player put it, or right under the minimap. */
    fun place(w: Int, h: Int, safe: SafeArea) {
        val x = prefs.getFloat("${key}X", -1f)
        val saved = x >= 0f
        val left = if (saved) x * w - size / 2f else w - (if (menu) 1 else 2) * (SIZE_DP + GAP_DP) * density
        val top = if (saved) prefs.getFloat("${key}Y", 0f) * h - size / 2f else TOP_DP * density
        val (l, t) = inside(left, top, w, h, if (saved) safe.copy(side = 0f) else safe)
        layout(l, t, l + size, t + size)
    }

    private fun inside(left: Float, top: Float, w: Int, h: Int, safe: SafeArea): Pair<Int, Int> {
        val (l, t) = left.coerceIn(0f, (w - size).coerceAtLeast(0).toFloat()) to top.coerceIn(0f, (h - size).coerceAtLeast(0).toFloat())
        val rect = TouchLayoutStore.safePlace(floatArrayOf(l, t, l + size, t + size), w.toFloat(), h.toFloat(), safe)
        return rect[0].toInt() to rect[1].toInt()
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        val layer = parent as? View
        if (moving && layer != null) when (event.actionMasked) {
            MotionEvent.ACTION_MOVE -> {
                val (l, t) = inside(left + event.x - size / 2f, top + event.y - size / 2f, layer.width, layer.height, SafeArea())
                offsetLeftAndRight(l - left)
                offsetTopAndBottom(t - top)
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                moving = false
                prefs.edit().putFloat("${key}X", (left + size / 2f) / layer.width).putFloat("${key}Y", (top + size / 2f) / layer.height).apply()
                layer.requestLayout()
            }
        }
        return super.onTouchEvent(event)
    }

    override fun onDraw(canvas: Canvas) {
        val r = size / 2f
        canvas.drawCircle(r, r, r, disc)
        if (menu) return listOf(-0.28f, 0f, 0.28f).forEach { canvas.drawLine(r * 0.6f, r * (1 + it), r * 1.4f, r * (1 + it), glyph) }

        canvas.drawRoundRect(r * 0.45f, r * 0.62f, r * 1.55f, r * 1.38f, r * 0.14f, r * 0.14f, glyph)
        listOf(0.72f, 1f, 1.28f).forEach { canvas.drawPoint(r * it, r * 0.88f, glyph) }
        canvas.drawLine(r * 0.8f, r * 1.14f, r * 1.2f, r * 1.14f, glyph)
    }

    companion object {
        private const val SIZE_DP = 34f
        private const val GAP_DP = 8f
        // The addon's minimap ends 98 dp from the top (Hud.lua MINIMAP_DP).
        private const val TOP_DP = 104f

        /** Opens the Quick Menu. Other fingers are let go first: one may hold the stick or the camera. */
        fun openMenu(button: View) {
            val now = SystemClock.uptimeMillis()
            val cancel = MotionEvent.obtain(now, now, MotionEvent.ACTION_CANCEL, 0f, 0f, 0)
            (button.parent as? View)?.dispatchTouchEvent(cancel)
            cancel.recycle()
            TouchSession.onQuickMenu?.invoke()
        }
    }
}
