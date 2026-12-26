package app.gamenative.wow.touch

import androidx.core.view.WindowInsetsCompat
import androidx.core.view.ViewCompat
import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.HapticFeedbackConstants
import android.view.InputDevice
import android.view.MotionEvent
import android.view.View
import timber.log.Timber

/** One finger is the mouse (D9). Sits at the bottom of the touch layer and takes every finger no control claimed. */
@SuppressLint("ViewConstructor")
class CursorGestureView(context: Context, private val sink: TouchSink) : View(context) {
    private val reducer = GestureReducer(context.resources.displayMetrics.density).apply { steer = { TouchSession.autoRunning } }
    private val handler = Handler(Looper.getMainLooper())
    private val wake = Runnable { apply(reducer.tick(SystemClock.uptimeMillis())) }
    private val movieTap = MovieTap()
    private val fingerLog = FingerLog()
    private var unlisten: (() -> Unit)? = null

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        unlisten = TouchSession.listen { syncBeacon(); apply(reducer.tick(SystemClock.uptimeMillis())) }
    }

    override fun onDetachedFromWindow() {
        unlisten?.invoke()
        unlisten = null
        apply(reducer.cancel())
        super.onDetachedFromWindow()
    }

    override fun onWindowFocusChanged(hasWindowFocus: Boolean) {
        super.onWindowFocusChanged(hasWindowFocus)
        if (!hasWindowFocus) apply(reducer.cancel())
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        // Desktop captures a real mouse; in Touch an uncaptured mouse still clicks like a finger.
        if (TouchSession.mode == SessionMode.DESKTOP && (0 until event.pointerCount).any { isMousePointer(event.source, event.getToolType(it)) }) return true
        syncBeacon()
        val action = event.actionMasked
        if (action == MotionEvent.ACTION_DOWN && movieTap.down(TouchSession.ui?.movie == true)) return true
        if (movieTap.active) {
            if (action == MotionEvent.ACTION_CANCEL) movieTap.cancel()
            if (action == MotionEvent.ACTION_UP && movieTap.up()) TouchSession.skipMovie()
            return true
        }
        val (t, i) = event.eventTime to event.actionIndex
        val id = event.getPointerId(i)
        if (action == MotionEvent.ACTION_DOWN || action == MotionEvent.ACTION_POINTER_DOWN) fingerLog.down(event.pointerCount)
        when (action) {
            MotionEvent.ACTION_DOWN -> {
                // Controller mode: the pad owns the camera, so every drag is a mouse drag on the UI.
                reducer.camera = TouchSession.mode != SessionMode.PAD
                reducer.twoFingerTurn = reducer.camera && TouchSettings.bool(context, TouchOption.TWO_FINGER_TURN)
                reducer.taps = Openers.load(context).taps
                apply(reducer.down(id, event.getX(i), event.getY(i), t))
            }
            MotionEvent.ACTION_POINTER_DOWN -> apply(reducer.down(id, event.getX(i), event.getY(i), t))
            MotionEvent.ACTION_MOVE -> for (p in 0 until event.pointerCount) apply(reducer.move(event.getPointerId(p), event.getX(p), event.getY(p), t))
            MotionEvent.ACTION_POINTER_UP, MotionEvent.ACTION_UP -> apply(reducer.up(id, event.getX(i), event.getY(i), t))
            MotionEvent.ACTION_CANCEL -> apply(reducer.cancel())
        }
        if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
            fingerLog.end(action == MotionEvent.ACTION_CANCEL)?.let { Timber.d(it) }
        }
        return true
    }

    private fun syncBeacon() {
        reducer.viewWidth = width.toFloat()
        reducer.beacon = TouchSession.beacon?.let { GestureReducer.Beacon(it.uiHover, it.window, maxOf(TouchSession.beaconAt, BeaconReader.sampleAt), if (it.window) it.dockRight else 0f) }
    }

    private fun apply(outs: List<Out>) {
        outs.forEach { out ->
            fingerLog.out(out)
            when (out) {
                is Out.MoveTo -> sink.pointerTo(this, out.x, out.y)
                is Out.MoveBy -> sink.pointerBy(out.dx, out.dy)
                is Out.Button -> sink.button(out.button, out.down)
                is Out.Wheel -> sink.wheel(out.steps)
                Out.Keyboard -> toggleKeyboard(sink)
                Out.QuickMenu -> TouchSession.onQuickMenu?.invoke()
                Out.Haptic -> tick(HapticFeedbackConstants.LONG_PRESS)
                Out.AfterClick -> sink.afterClick()
            }
        }
        handler.removeCallbacks(wake)
        reducer.wakeAt?.let { handler.postDelayed(wake, (it - SystemClock.uptimeMillis()).coerceAtLeast(0L)) }
    }
}

/** The same tap that opened the keyboard closes it. */
internal fun View.toggleKeyboard(sink: TouchSink) {
    val shown = ViewCompat.getRootWindowInsets(this)?.isVisible(WindowInsetsCompat.Type.ime()) == true
    if (shown) sink.hideKeyboard() else sink.showKeyboard()
}

/** A real mouse is pointer capture's job, never a finger. Pure, unit tested. */
fun isMousePointer(source: Int, toolType: Int) =
    (source and InputDevice.SOURCE_MOUSE) == InputDevice.SOURCE_MOUSE || toolType == MotionEvent.TOOL_TYPE_MOUSE

/**
 * One log line per gesture that some phones take for a system gesture: three or more fingers, or two that the system then
 * cancels, since it may step in before the third lands. Pure, unit tested.
 */
internal class FingerLog {
    private var most = 0
    private var result = ""

    fun down(count: Int) {
        if (count == 1) {
            most = 0
            result = "did nothing"
        }
        most = maxOf(most, count)
    }

    fun out(out: Out) {
        if (out == Out.Keyboard) result = "toggled the keyboard"
        if (out == Out.QuickMenu) result = "opened the Quick Menu"
    }

    /** The line to write, or null. */
    fun end(cancelled: Boolean): String? {
        if (most < if (cancelled) 2 else 3) return null
        return "$most-finger gesture: ${if (cancelled) "cancelled by the system" else result}"
    }
}

/**
 * While a cinematic plays (beacon v2), a gesture that starts then is one tap on Escape, sent when its last finger lifts, and
 * never reaches the mouse. A gesture already under way when the movie starts stays a mouse gesture. Pure, unit tested.
 */
internal class MovieTap {
    var active = false
        private set

    /** First finger down: true when this gesture is the skip tap. */
    fun down(movie: Boolean) = movie.also { active = it }

    /** Last finger up: true when Escape must be sent. */
    fun up() = active.also { active = false }

    fun cancel() {
        active = false
    }
}
