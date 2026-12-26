package app.gamenative.wow.touch

import kotlin.math.abs
import kotlin.math.hypot

sealed interface Out {
    data class MoveTo(val x: Float, val y: Float) : Out
    data class MoveBy(val dx: Float, val dy: Float) : Out
    data class Button(val button: MouseButton, val down: Boolean) : Out
    data class Wheel(val steps: Int) : Out
    data object Keyboard : Out
    data object QuickMenu : Out
    data object Haptic : Out
    data object AfterClick : Out
}

/**
 * Pure finger-to-mouse decisions (D9-D11, D23). Feed it pointer events and clock ticks; it returns what to do to the
 * cursor. Coordinates are view px, times are uptime ms. Callers run [tick] at [wakeAt] and when the beacon changes.
 * [taps]: what a tap with that many fingers does; missing = nothing.
 */
class GestureReducer(private val density: Float, var twoFingerTurn: Boolean = true, var taps: Map<Int, Out> = Openers().taps, private val gain: Float = TouchSpec.CAMERA_GAIN) {
    /** Latest beacon facts; `at` is the uptime of the sample, compared with a finger's down time. */
    /** [dockRight]: right edge of the open panel or bags as a fraction of the view width (0 = none). */
    data class Beacon(val uiHover: Boolean, val window: Boolean, val at: Long, val dockRight: Float = 0f)

    private enum class Phase { IDLE, PENDING, WAIT, UI, WORLD, TWO, THREE, HELD, IGNORE }

    private enum class Two { UNDECIDED, PINCH, TURN, SCROLL }

    private class Finger(val downX: Float, val downY: Float, val downT: Long) {
        var x = downX
        var y = downY
    }

    var beacon: Beacon? = null

    /** False: one-finger drags never move the camera, they are always UI drags. */
    var camera = true

    private val out = ArrayList<Out>()
    private val fingers = LinkedHashMap<Int, Finger>()
    private val buffered = ArrayList<Out.MoveTo>()
    private var phase = Phase.IDLE
    private var two = Two.UNDECIDED
    private var pid = -1
    private var sid = -1
    private var cand: Int? = null
    /** True while auto-run is on: a camera drag then turns the character too (right-button mouselook), so the run follows it. */
    var steer: () -> Boolean = { false }
    private var dragButton = MouseButton.LEFT

    /** Width of the touch view in px, for [Beacon.dockRight]. */
    var viewWidth = 0f
    private var leftDown = false
    private var rightDown = false
    private var holdAt = 0L
    /** The hold's right click fired for this touch: its release parks the cursor at once, which hides the held tooltip. */
    private var held = false
    private var waitUntil = 0L
    private var slopT = 0L
    private var releaseAt = 0L
    private var releaseButton = MouseButton.LEFT
    private var resumeAt = 0L
    private var parkAt = 0L
    private var startDist = 0f
    private var pinchRef = 0f
    private var startCx = 0f
    private var startCy = 0f
    private var lastCx = 0f
    private var lastCy = 0f
    private var scrollRef = 0f
    private var tapStart = 0L
    private var tapOk = false
    private var multi = false
    /** Still a clean two finger tap (TWO_TAP_*), and when its first finger lifted. */
    private var twoOk = false
    private var liftAt = 0L
    private var most = 0

    private val slop get() = TouchSpec.DRAG_SLOP_DP * density

    /** Next uptime a [tick] has something to do, or null. */
    val wakeAt: Long?
        get() {
            val due = listOf(if (phase == Phase.PENDING) holdAt else 0L, waitUntil, releaseAt, resumeAt, parkAt).filter { it != 0L }
            return due.minOrNull()
        }

    fun down(id: Int, x: Float, y: Float, t: Long) = run(t) {
        flushClick()
        parkAt = 0
        fingers[id] = Finger(x, y, t)
        if (fingers.size == 1) { tapStart = t; tapOk = true; multi = false; most = 0; twoOk = true; liftAt = 0L }
        most = maxOf(most, fingers.size)
        if (t - tapStart > TouchSpec.MULTI_TAP_MAX_MS) tapOk = false
        if (fingers.size == 2 && (liftAt != 0L || t - tapStart > TouchSpec.TWO_TAP_GAP_MS || apart() > TouchSpec.TWO_TAP_APART_DP * density)) twoOk = false
        when (phase) {
            Phase.IDLE -> begin(id, x, y, t)
            Phase.PENDING, Phase.WAIT -> startTwo(id)
            // The first finger slid far enough to start a drag before the third landed: still a tap.
            Phase.WORLD, Phase.UI -> if (fingers.size == 3 && tapOk) startThree() else if (phase == Phase.WORLD && cand == null && fingers.size == 2) cand = id
            Phase.TWO -> if (fingers.size == 3) startThree()
            else -> Unit
        }
    }

    fun move(id: Int, x: Float, y: Float, t: Long) = run(t) {
        val f = fingers[id] ?: return@run
        val (px, py) = f.x to f.y
        f.x = x
        f.y = y
        if (travel(f) > TouchSpec.MULTI_TAP_TRAVEL_DP * density) tapOk = false
        if (travel(f) > TouchSpec.TWO_TAP_TRAVEL_DP * density) twoOk = false
        when (phase) {
            Phase.PENDING -> if (id == pid && travel(f) > slop) startDrag(t)
            Phase.WAIT -> if (id == pid) { if (buffered.size < MAX_BUFFER) buffered.add(Out.MoveTo(x, y)) else buffered[MAX_BUFFER - 1] = Out.MoveTo(x, y); decide(t) }
            Phase.UI -> if (id == pid) out.add(Out.MoveTo(x, y))
            // A held finger that then moves over UI (the book, a button) drags it: the hold's right click is let go first.
            Phase.HELD -> if (id == pid && travel(f) > slop) heldDrag(f)
            Phase.WORLD -> when {
                id == pid -> if (resumeAt == 0L) { reSteer(); out.add(Out.MoveBy((x - px) * gain, (y - py) * gain)) }
                id == cand && travel(f) > slop -> cand = null
            }
            Phase.TWO -> if (id == pid || id == sid) moveTwo()
            else -> Unit
        }
    }

    fun up(id: Int, x: Float, y: Float, t: Long) = run(t) {
        val f = fingers[id] ?: return@run
        f.x = x
        f.y = y
        if (t - f.downT > TouchSpec.MULTI_TAP_MAX_MS || travel(f) > TouchSpec.MULTI_TAP_TRAVEL_DP * density) tapOk = false
        if (t - tapStart > TouchSpec.TWO_TAP_MAX_MS || travel(f) > TouchSpec.TWO_TAP_TRAVEL_DP * density || (liftAt != 0L && t - liftAt > TouchSpec.TWO_TAP_GAP_MS)) twoOk = false
        if (liftAt == 0L) liftAt = t
        when (phase) {
            Phase.PENDING -> if (id == pid) {
                holdAt = 0
                phase = Phase.IGNORE
                // due() promotes a hold first. Every still single-finger release before that is a tap.
                if (travel(f) <= TouchSpec.TAP_MAX_TRAVEL_DP * density) click(MouseButton.LEFT, t)
            }
            Phase.WAIT -> if (id == pid) {
                decide(t, force = true)
                finishDrag()
            }
            Phase.UI -> if (id == pid) finishDrag()
            Phase.WORLD -> when {
                id == pid -> finishDrag()
                id == cand -> { cand = null; if (t - f.downT <= TouchSpec.PREEMPT_TAP_MS && travel(f) <= slop) preempt(f, t) }
            }
            Phase.TWO -> if (id == pid || id == sid) { button(MouseButton.RIGHT, false); phase = Phase.IGNORE }
            Phase.THREE -> phase = Phase.IGNORE
            else -> Unit
        }
        fingers.remove(id)
        if (fingers.isNotEmpty()) return@run
        if (if (most == 2) twoOk else multi && tapOk) multiTap()
        val parkNow = held && (phase == Phase.HELD || beacon?.window != true)
        reset()
        // A stationary hold must leave its slot to disarm pickup, even with the book open.
        parkAt = if (parkNow) 0L else t + TouchSpec.PARK_MS
        if (parkNow) out.add(Out.MoveTo(0f, 0f))
    }

    /** CANCEL, detach, focus loss: nothing stays pressed. */
    fun cancel(): List<Out> {
        out.clear()
        button(MouseButton.LEFT, false)
        button(MouseButton.RIGHT, false)
        if (phase == Phase.HELD) out.add(Out.MoveTo(0f, 0f))
        releaseAt = 0
        reset()
        parkAt = 0
        return drain()
    }

    fun tick(now: Long) = run(now) { }

    private fun run(t: Long, block: () -> Unit): List<Out> {
        out.clear()
        due(t)
        block()
        return drain()
    }

    private fun drain() = if (out.isEmpty()) emptyList() else out.toList()

    private fun due(now: Long) {
        if (phase == Phase.PENDING && holdAt != 0L && now >= holdAt) {
            holdAt = 0
            phase = Phase.HELD
            held = true
            click(MouseButton.RIGHT, now)
            out.add(Out.Haptic)
        }
        if (phase == Phase.WAIT) decide(now)
        if (releaseAt != 0L && now >= releaseAt) flushClick()
        if (resumeAt != 0L && now >= resumeAt) resume()
        if (parkAt != 0L && now >= parkAt) {
            parkAt = 0
            if (beacon?.window != true) out.add(Out.MoveTo(0f, 0f))
        }
    }

    private fun begin(id: Int, x: Float, y: Float, t: Long) {
        pid = id
        phase = Phase.PENDING
        holdAt = t + TouchSpec.HOLD_RIGHT_CLICK_MS
        out.add(Out.MoveTo(x, y))
    }

    private fun reset() {
        fingers.clear()
        buffered.clear()
        phase = Phase.IDLE
        two = Two.UNDECIDED
        cand = null
        holdAt = 0
        waitUntil = 0
        resumeAt = 0
        held = false
        pid = -1
        sid = -1
    }

    private fun button(button: MouseButton, down: Boolean) {
        val held = if (button == MouseButton.LEFT) leftDown else rightDown
        if (held == down) return
        if (button == MouseButton.LEFT) leftDown = down else rightDown = down
        out.add(Out.Button(button, down))
    }

    private fun click(button: MouseButton, now: Long) {
        button(button, true)
        releaseButton = button
        releaseAt = now + TouchSpec.CLICK_MS
    }

    private fun flushClick() {
        if (releaseAt == 0L) return
        releaseAt = 0
        button(releaseButton, false)
        out.add(Out.AfterClick)
    }

    private fun travel(f: Finger) = hypot(f.x - f.downX, f.y - f.downY)

    private fun apart() = fingers.values.toList().let { (a, b) -> hypot(a.x - b.x, a.y - b.y) }

    /** Only over UI (a fresh beacon says so, or camera drags are off): a hold on the world stays a right click. */
    private fun heldDrag(f: Finger) {
        val b = beacon
        if (camera && !(b != null && b.at > f.downT && b.uiHover)) return
        flushClick()
        dragButton = MouseButton.LEFT
        button(MouseButton.LEFT, true)
        phase = Phase.UI
        out.add(Out.MoveTo(f.x, f.y))
    }

    private fun startDrag(t: Long) {
        holdAt = 0
        slopT = t
        waitUntil = t + TouchSpec.HOVER_WAIT_MS
        phase = Phase.WAIT
        buffered.clear()
        fingers[pid]?.let { buffered.add(Out.MoveTo(it.x, it.y)) }
        decide(t)
    }

    /**
     * UI when the first beacon sample after the finger landed says so; no beacon, or none in time: the rest rule. A moving
     * finger waits for that even without a beacon, so the other fingers of a sloppy three or four finger tap still count.
     */
    private fun decide(now: Long, force: Boolean = false) {
        val f = fingers[pid] ?: return
        val b = beacon
        val rested = slopT - f.downT >= TouchSpec.REST_DRAG_MS
        // A finger that lands inside the open panel or bags is a UI drag (spell or item pickup) whatever the hover sample says:
        // that sample can be older than the cursor move to the finger.
        val inPanel = b != null && b.dockRight > 0f && viewWidth > 0f && f.downX < b.dockRight * viewWidth
        val ui = when {
            inPanel || !camera -> true
            b != null && b.at > f.downT -> b.uiHover
            (b == null && rested) || force || now >= waitUntil -> rested
            else -> return
        }
        waitUntil = 0
        dragButton = if (!ui && steer()) MouseButton.RIGHT else MouseButton.LEFT
        button(dragButton, true)
        if (ui) {
            phase = Phase.UI
            out.addAll(buffered)
        } else {
            phase = Phase.WORLD
            out.add(Out.MoveBy((f.x - f.downX) * gain, (f.y - f.downY) * gain))
        }
        buffered.clear()
    }

    /** Auto-run can start (stick released) or stop while the camera finger is already down: the drag follows it at once. */
    private fun reSteer() {
        val want = if (steer()) MouseButton.RIGHT else MouseButton.LEFT
        if (want == dragButton) return
        button(dragButton, false)
        dragButton = want
        button(want, true)
    }

    private fun finishDrag() {
        // During a second-finger tap the camera button is already up. Finish the tap
        // even if the steering finger lifts before resume() (the camera may use RIGHT).
        val tapping = resumeAt != 0L
        resumeAt = 0
        button(if (tapping) MouseButton.LEFT else dragButton, false)
        if (tapping || phase == Phase.UI) out.add(Out.AfterClick)
        phase = Phase.IGNORE
    }

    /** D11: a quick tap of a second finger during a camera drag clicks there, then the drag carries on. */
    private fun preempt(tap: Finger, t: Long) {
        button(dragButton, false)
        out.add(Out.MoveTo(tap.x, tap.y))
        button(MouseButton.LEFT, true)
        resumeAt = t + TouchSpec.CLICK_MS
    }

    private fun resume() {
        resumeAt = 0
        button(MouseButton.LEFT, false)
        out.add(Out.AfterClick)
        val f = fingers[pid] ?: return
        out.add(Out.MoveTo(f.x, f.y))
        button(dragButton, true)
    }

    private fun startTwo(id: Int) {
        holdAt = 0
        waitUntil = 0
        buffered.clear()
        phase = Phase.TWO
        two = Two.UNDECIDED
        sid = id
        val (a, b) = fingers[pid]!! to fingers[sid]!!
        startDist = hypot(a.x - b.x, a.y - b.y)
        pinchRef = startDist
        startCx = (a.x + b.x) / 2
        startCy = (a.y + b.y) / 2
        lastCx = startCx
        lastCy = startCy
    }

    private fun moveTwo() {
        val (a, b) = (fingers[pid] ?: return) to (fingers[sid] ?: return)
        val d = hypot(a.x - b.x, a.y - b.y)
        val (cx, cy) = (a.x + b.x) / 2 to (a.y + b.y) / 2
        if (two == Two.UNDECIDED) {
            val spread = abs(d - startDist)
            val common = hypot(cx - startCx, cy - startCy)
            val moved = common > TouchSpec.TWO_FINGER_SLOP_DP * density && spread < common
            if (spread >= TouchSpec.PINCH_STEP_DP * density) two = Two.PINCH
            else if (moved && abs(cy - startCy) > abs(cx - startCx)) { two = Two.SCROLL; scrollRef = startCy }
            else if (twoFingerTurn && moved) {
                two = Two.TURN
                button(MouseButton.RIGHT, true)
                lastCx = startCx
                lastCy = startCy
            }
        }
        if (two == Two.PINCH) pinch(d)
        if (two == Two.SCROLL) scroll(cy)
        if (two == Two.TURN) out.add(Out.MoveBy((cx - lastCx) * gain, (cy - lastCy) * gain))
        lastCx = cx
        lastCy = cy
    }

    private fun pinch(d: Float) {
        val step = TouchSpec.PINCH_STEP_DP * density
        while (d - pinchRef >= step) { out.add(Out.Wheel(1)); pinchRef += step }
        while (pinchRef - d >= step) { out.add(Out.Wheel(-1)); pinchRef -= step }
    }

    /** Fingers up = wheel down: the content follows the fingers, as on a phone screen. */
    private fun scroll(cy: Float) {
        val step = TouchSpec.SCROLL_STEP_DP * density
        while (scrollRef - cy >= step) { out.add(Out.Wheel(-1)); scrollRef -= step }
        while (cy - scrollRef >= step) { out.add(Out.Wheel(1)); scrollRef += step }
    }

    private fun startThree() {
        resumeAt = 0
        button(MouseButton.LEFT, false)
        button(MouseButton.RIGHT, false)
        phase = Phase.THREE
        multi = true
    }

    /** The most fingers that were down at once count: a gesture that ever had 4 is never a three finger tap. */
    private fun multiTap() {
        val tap = taps[most.coerceAtMost(4)] ?: return
        out.add(tap)
        out.add(Out.Haptic)
    }

    private companion object {
        const val MAX_BUFFER = 64
    }
}
