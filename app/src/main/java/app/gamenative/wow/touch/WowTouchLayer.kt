package app.gamenative.wow.touch

import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.children
import app.gamenative.wow.debug.DebugStrip
import app.gamenative.wow.debug.DebugTimeline
import com.winlator.widget.TouchpadView
import com.winlator.xserver.XServer
import kotlin.math.hypot
import kotlin.math.roundToInt

/**
 * Thin touch overlay over the game surface. XServerScreen routes every touch by hand instead of through the view tree,
 * so it hands them to [root]; the layer's split dispatch gives each finger to the control under it, and every finger no
 * control claims reaches the cursor view at the bottom (finger = mouse). Action buttons are addon frames, not views here.
 */
object WowTouchLayer {
    // Bottom → top above the cursor view.
    private val ORDER = listOf("stick", "key:JUMP", "key:USE", "key:CHAT", "latch") + GridLayout.LATCHES + "mic"
    private const val PAN_POLL_MS = 100L
    private const val PAN_MARGIN_DP = 8f

    var root: View? = null
        private set

    fun attach(host: FrameLayout, xServer: XServer, touchpadView: TouchpadView, showKeyboard: () -> Unit, hideKeyboard: () -> Unit, typeText: (String) -> Unit, openQuickMenu: () -> Unit) {
        val context = host.context
        val sink = XServerTouchSink(xServer, touchpadView, showKeyboard, hideKeyboard)
        val haptics = TouchHaptics(context)
        val layer = Layer(context).apply {
            isMotionEventSplittingEnabled = true
            clipChildren = false   // the voice transcript bubble draws outside its button
        }
        val cursor = CursorGestureView(context, sink)
        haptics.view = cursor
        layer.addView(cursor)
        // The beacon strip is read from the game frame before it reaches the screen, so a black mask over it hides it from
        // the player without touching the read. Laid out by Layer from the X screen width (the game draws it in X pixels).
        layer.beaconMask = View(context).apply { setBackgroundColor(Color.BLACK); isClickable = false; isFocusable = false }
        layer.xWidth = xServer.screenInfo.width.toInt()
        layer.xHeight = xServer.screenInfo.height.toInt()
        layer.fullscreen = { xServer.renderer.isFullscreen }
        layer.addView(layer.beaconMask)
        layer.shield = View(context).apply { visibility = View.INVISIBLE; setOnTouchListener { _, _ -> true } }
        layer.addView(layer.shield)
        // Controls hidden on the wheel are built too, the grid may show them: Sync hides them.
        val controls = TouchLayoutStore.load(context, TouchLayoutStore.profile()).elements
            .flatMap { p -> if (p.id == "latch") listOf(p) + GridLayout.LATCHES.map { p.copy(id = it) } else listOf(p) }
            // The voice button is always built, so its switch in the Quick Menu works at once: Sync hides it while it is off.
            .filter { it.id == "mic" || TouchLayoutStore.enabled(context, it.id) }
            .sortedBy { ORDER.indexOf(it.id) }
            .mapNotNull { p -> viewFor(context, p, sink, typeText)?.let { p.id to it.apply { tag = p } } }
        controls.forEach { (_, view) -> layer.addView(view) }
        sink.onLatchChanged = { controls.forEach { (_, view) -> if (view is ModifierLatchView) view.invalidate() } }
        // The wheel already partitions the space around Use. A second shield here swallows neighbouring taps.
        layer.shielded = controls.filter { (id) -> id != "mic" && id != "key:USE" }.map { (_, view) -> view }

        TouchSession.attach(context, sink)
        BeaconReader.arm(xServer.screenInfo.width.toInt())
        haptics.start()
        val sync = Sync(context, sink, listOf("cursor" to cursor) + controls, layer, host)
        layer.onConfig = sync::run
        val unlisten = TouchSession.listen(sync::run)
        TouchSession.onQuickMenu = openQuickMenu
        // A key moved in the addon's Edit Mode lands here after its reload; the views take the new place at once.
        TouchKeySync.onApplied = {
            val placed = TouchLayoutStore.load(context, TouchLayoutStore.profile()).elements.associateBy { it.id }
            controls.forEach { (id, view) -> placed[id]?.let { view.tag = it } }
            layer.requestLayout()
            sync.run()
        }
        sync.run()

        host.addView(layer, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        root = layer
        layer.addOnAttachStateChangeListener(object : View.OnAttachStateChangeListener {
            override fun onViewAttachedToWindow(v: View) = Unit
            override fun onViewDetachedFromWindow(v: View) {
                unlisten()
                sync.release()
                haptics.stop()
                sink.releaseAll()
                // A newer layer may already own the session.
                if (root !== layer) return
                root = null
                TouchKeySync.onApplied = null
                BeaconReader.disarm()
                TouchSession.onQuickMenu = null
                TouchSession.detach()
            }
        })
    }

    private fun viewFor(context: Context, p: Placed, sink: TouchSink, typeText: (String) -> Unit): View? = when (p.id) {
        "stick" -> MoveStickView(context, sink, TouchSettings.bool(context, TouchOption.STICK_AUTORUN), deadzone = TouchSettings.stickDeadzone(context)) { TouchSettings.bool(context, TouchOption.STICK_LOCK) }
        "mic" -> VoiceTalkButton(context, sink, typeText, p.scale)
        "latch" -> ModifierLatchView(context, sink)
        in GridLayout.LATCHES -> ModifierLatchView(context, sink, listOf(TouchSpec.LATCH_MODS[GridLayout.LATCHES.indexOf(p.id)]))
        else -> KeyButton.entries.firstOrNull { "key:${it.id}" == p.id }?.let { KeyButtonsView(context, sink, it, p.scale) }
    }

    /**
     * Which control owns a finger landing at (x, y), given each control's bounds as (l, t, r, b): the nearest one whose bounds,
     * widened by [shield], hold the point; a tie goes to the later (upper) control. Null: the finger is the cursor's. Pure, unit tested.
     */
    fun owner(x: Float, y: Float, rects: List<FloatArray>, shield: Float) = rects.indices.reversed().filter { gap(x, y, rects[it]) <= shield }.minByOrNull { gap(x, y, rects[it]) }

    /** Whether a finger landing at (x, y) falls in a shield: near a control but outside every control. Pure, unit tested. */
    fun inShield(x: Float, y: Float, rects: List<FloatArray>, shield: Float) = owner(x, y, rects, shield)?.let { gap(x, y, rects[it]) > 0f } == true

    private fun gap(x: Float, y: Float, r: FloatArray) = hypot(maxOf(r[0] - x, 0f, x - r[2]), maxOf(r[1] - y, 0f, y - r[3]))

    /** Whether the IME follows the addon's edit-box focus. Pure, unit tested. Desktop and a hardware keyboard never lift the screen. */
    fun followsTyping(mode: SessionMode, padKeyboard: Boolean, hardwareKeyboard: Boolean = false) =
        !hardwareKeyboard && mode != SessionMode.DESKTOP && (mode != SessionMode.PAD || padKeyboard)

    /** A QWERTY keyboard that is attached and not hidden. Pure, unit tested. */
    fun hardwareKeyboardConnected(keyboard: Int, hidden: Int) =
        keyboard == Configuration.KEYBOARD_QWERTY && hidden == Configuration.HARDKEYBOARDHIDDEN_NO

    data class AddonChord(
        val keyboard: Boolean,
        val deviceId: Int,
        val virtual: Boolean,
        val ctrl: Boolean,
        val shift: Boolean,
        val keyCode: Int,
    )

    private val ADDON_CHORD_KEYS = intArrayOf(
        KeyEvent.KEYCODE_SLASH, KeyEvent.KEYCODE_SEMICOLON, KeyEvent.KEYCODE_APOSTROPHE, KeyEvent.KEYCODE_COMMA,
        KeyEvent.KEYCODE_PERIOD, KeyEvent.KEYCODE_LEFT_BRACKET, KeyEvent.KEYCODE_RIGHT_BRACKET, KeyEvent.KEYCODE_BACKSLASH,
    )

    /** Physical Ctrl+Shift and an addon control key. Injected chords are not KeyEvents (virtual or deviceId -1). */
    fun swallowsAddonChord(key: AddonChord) =
        key.keyboard && key.deviceId != -1 && !key.virtual && key.ctrl && key.shift && key.keyCode in ADDON_CHORD_KEYS

    /**
     * Which Android control shows. Pure, unit tested. No beacon = loading screen, login or character select (addons aren't
     * running there): only the cursor stays. Outside the touch session only the voice button may stay (Controller: its switch).
     * The cursor gesture layer stays in every mode: with a controller, taps still click the game UI (its drags never turn the camera).
     */
    fun shown(id: String, mode: SessionMode, beacon: BeaconState?, padVoice: Boolean) = when {
        id == "cursor" -> true
        beacon == null -> false
        mode != SessionMode.TOUCH && id != "mic" -> false
        mode == SessionMode.PAD && !padVoice -> false
        // Panels and bags dock on the left, where the stick and the voice button sit.
        id == "stick" || id == "mic" || id == "key:CHAT" -> !beacon.window && !beacon.edit
        // In Edit Mode the addon's box for the latch takes the drag.
        id == "latch" || id in GridLayout.LATCHES -> !beacon.edit
        id == "key:USE" -> beacon.interact && !beacon.window && !beacon.edit
        // The app's Jump rect lies over the addon's Jump box: in Edit Mode the tap must reach the game.
        id == "key:JUMP" -> !beacon.edit
        else -> true
    }

    /** A rectangle of the game's screen in layer px (the Use button, a place on the grid). */
    internal fun useBounds(box: BeaconUi.Box, w: Int, h: Int, gameW: Int, gameH: Int, fullscreen: Boolean): IntArray {
        val fit = !fullscreen && gameW > 0 && gameH > 0
        val scale = if (fit) minOf(w.toFloat() / gameW, h.toFloat() / gameH) else 1f
        val width = if (fit) gameW * scale else w.toFloat()
        val height = if (fit) gameH * scale else h.toFloat()
        val x = (w - width) / 2
        val y = (h - height) / 2
        return intArrayOf((x + width * box.left).roundToInt(), (y + height * box.top).roundToInt(),
            (x + width * box.right).roundToInt(), (y + height * box.bottom).roundToInt())
    }

    /** Session and beacon → which Android controls show, plus the IME following the addon's edit-box focus. */
    private class Sync(private val context: Context, private val sink: TouchSink, private val controls: List<Pair<String, View>>, private val layer: Layer, private val host: View) {
        private var following = true
        private val profile = TouchLayoutStore.profile()
        private var saved = TouchLayoutStore.grid(context, profile)
        private val handler = Handler(Looper.getMainLooper())
        private val keyboard = KeyboardFollower(sink::showKeyboard, sink::hideKeyboard) { delay, task ->
            val run = Runnable(task)
            handler.postDelayed(run, delay)
            val cancel: () -> Unit = { handler.removeCallbacks(run) }
            cancel
        }

        // The keyboard's height arrives through window insets as it animates in, with no callback this view is sure to get:
        // poll it while an edit box is focused.
        private val panPoll = object : Runnable {
            override fun run() {
                pan()
                if (following && TouchSession.ui?.edit != null) handler.postDelayed(this, PAN_POLL_MS)
            }
        }

        fun release() {
            keyboard.forceHide()
            handler.removeCallbacks(panPoll)
            lift(0f)
        }

        private fun pan() {
            val ime = ViewCompat.getRootWindowInsets(layer)?.getInsets(WindowInsetsCompat.Type.ime())?.bottom ?: 0
            val at = IntArray(2).also(layer::getLocationInWindow)
            val covered = at[1] + layer.pan + layer.height - (layer.rootView.height - ime)
            val box = TouchSession.ui?.edit.takeIf { following }
            lift(KeyboardPan.shift(box, layer.height.toFloat(), covered.coerceAtLeast(0f), PAN_MARGIN_DP * layer.resources.displayMetrics.density))
        }

        private fun lift(shift: Float) {
            if (shift == layer.pan) return
            layer.pan = shift
            host.translationY = -shift
        }

        /** The grid's places, live from the beacon; before its first message the last known ones. Only the touch session has a grid. */
        private fun applyGrid(mode: SessionMode) {
            TouchSession.ui?.let { ui ->
                // Active but without places yet: the last ones, from this launch or an earlier one.
                val now = if (ui.grid) ui.places ?: saved ?: TouchLayoutStore.lastGrid(context, profile) else null
                if (now != saved) TouchLayoutStore.saveGrid(context, profile, ui.grid, now)
                saved = now
            }
            val (old, new) = layer.grid to saved.takeIf { mode == SessionMode.TOUCH }
            if (old == new) return

            // Whatever a finger holds on a control that changes is let go first.
            val switched = (old == null) != (new == null)
            controls.forEach { (id, view) ->
                if (view !is GridControl || id == "key:USE") return@forEach
                val place = new?.places?.get(id)
                if (switched || old?.places?.get(id) != place) cancel(view)
                view.look = new?.let { GridLook(place?.square == true, it.gap * view.resources.displayMetrics.density, it.opacity / 100f) }
            }
            layer.grid = new
        }

        private fun cancel(view: View) {
            val event = MotionEvent.obtain(0, 0, MotionEvent.ACTION_CANCEL, 0f, 0f, 0)
            view.onTouchEvent(event)
            event.recycle()
        }

        /** Whether [view] is on the active layout at all: the wheel's saved visibility, or a place on the grid. */
        private fun placed(id: String, view: View): Boolean {
            val grid = layer.grid
            if (grid == null || id == "cursor" || id == "key:USE") return (view.tag as? Placed)?.visible != false && id !in GridLayout.LATCHES

            return grid.places[id]?.box != null
        }

        fun run() {
            val (beacon, mode) = TouchSession.beacon to TouchSession.mode
            applyGrid(mode)
            val config = context.resources.configuration
            val hardware = hardwareKeyboardConnected(config.keyboard, config.hardKeyboardHidden)
            val follow = followsTyping(mode, TouchSettings.bool(context, TouchOption.PAD_KEYBOARD), hardware)
            if (!follow && following) keyboard.forceHide()
            keyboard.update(follow && beacon?.typing == true)
            following = follow
            handler.removeCallbacks(panPoll)
            panPoll.run()
            val padVoice = TouchSettings.bool(context, TouchOption.PAD_VOICE)
            layer.use = TouchSession.ui?.use
            controls.forEach { (id, view) ->
                val visible = placed(id, view) && shown(id, mode, beacon, padVoice) && (id != "mic" || TouchLayoutStore.enabled(context, id))
                view.visibility = if (visible && (id != "key:USE" || layer.use != null)) View.VISIBLE else View.GONE
                if (!visible && layer.grid != null && id in GridLayout.LATCHES) (view as ModifierLatchView).letGo()
            }
        }
    }

    /** Lays each control at its saved place; untagged children (the cursor view) fill the layer. */
    private class Layer(context: Context) : FrameLayout(context) {
        private val density = resources.displayMetrics.density
        private val margin = TouchSpec.SHIELD_DP * density
        var beaconMask: View? = null
        var fullscreen: () -> Boolean = { true }
        var use: BeaconUi.Box? = null
            set(value) {
                if (field == value) return
                field = value
                requestLayout()
            }
        /** The grid's places for the controls; null = the wheel, every control at its own saved place. */
        var grid: GridLayout? = null
            set(value) {
                field = value
                requestLayout()
            }
        var shield: View? = null
        var shielded: List<View> = emptyList()
        var xWidth = 0
        var xHeight = 0

        /** px the host is lifted over the keyboard. XServerScreen hands touches over in unlifted coordinates. */
        var pan = 0f

        /** Keyboard plug: the activity lists keyboard|keyboardHidden in configChanges, so the view must re-read it. */
        var onConfig: (() -> Unit)? = null

        override fun onConfigurationChanged(newConfig: Configuration) {
            super.onConfigurationChanged(newConfig)
            onConfig?.invoke()
        }

        override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
            if (pan == 0f) return dispatchShielded(ev)
            ev.offsetLocation(0f, pan)
            try {
                return dispatchShielded(ev)
            } finally {
                ev.offsetLocation(0f, -pan)
            }
        }

        // The swallow view joins the hit test only for a finger landing in a shield. It stays that finger's target until lift
        // while invisible; visible, it would also take every later finger landing anywhere, being full screen.
        private fun dispatchShielded(ev: MotionEvent): Boolean {
            val (action, shield) = ev.actionMasked to shield
            // Grid buttons touch each other: a guard would swallow the edge of the neighbour.
            if (shield == null || grid != null || (action != MotionEvent.ACTION_DOWN && action != MotionEvent.ACTION_POINTER_DOWN)) return super.dispatchTouchEvent(ev)

            val i = ev.actionIndex
            val rects = shielded.filter { it.visibility == VISIBLE }.map { floatArrayOf(it.left.toFloat(), it.top.toFloat(), it.right.toFloat(), it.bottom.toFloat()) }
            shield.visibility = if (inShield(ev.getX(i), ev.getY(i), rects, margin)) VISIBLE else INVISIBLE

            return super.dispatchTouchEvent(ev).also { shield.visibility = INVISIBLE }
        }

        private fun gridBounds(child: View, w: Int, h: Int) =
            (child.tag as? Placed)?.let { grid?.places?.get(it.id)?.box }?.let { useBounds(it, w, h, xWidth, xHeight, fullscreen()) }

        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
            val (w, h) = MeasureSpec.getSize(widthMeasureSpec) to MeasureSpec.getSize(heightMeasureSpec)
            setMeasuredDimension(w, h)
            fun exactly(px: Float) = MeasureSpec.makeMeasureSpec(px.toInt(), MeasureSpec.EXACTLY)
            children.forEach { child ->
                gridBounds(child, w, h)?.let { (l, t, r, b) -> return@forEach child.measure(exactly((r - l).toFloat()), exactly((b - t).toFloat())) }
                val (cw, ch) = (child.tag as? Placed)?.let { TouchLayoutStore.sizePx(it.id, it.scale, w.toFloat(), h.toFloat(), density) } ?: (w.toFloat() to h.toFloat())
                child.measure(exactly(cw), exactly(ch))
            }
        }

        override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
            val (w, h) = right - left to bottom - top
            val safe = TouchLayoutStore.safeArea(context)
            children.forEach { child ->
                if (child === beaconMask) {
                    val sx = if (xWidth > 0) w.toFloat() / xWidth else 1f
                    val sy = if (xHeight > 0) h.toFloat() / xHeight else sx
                    // While debugging, the addon's log flickers in rows of its own above the beacon's.
                    val (columns, rows) = if (DebugTimeline.on) DebugStrip.COLUMNS to 1 + DebugStrip.ROWS else BeaconCodec.CELLS + BeaconV2.CELLS to 1
                    val (mw, mh) = (columns * BeaconCodec.CELL_PX * sx).toInt() + 2 to (rows * BeaconCodec.CELL_PX * sy).toInt() + 2
                    return@forEach child.layout(0, h - mh, mw, h)
                }
                val p = child.tag as? Placed
                if (p == null) return@forEach child.layout(0, 0, w, h)
                if (p.id == "key:USE") {
                    val rect = use ?: return@forEach child.layout(0, 0, 0, 0)
                    val (l, t, r, b) = useBounds(rect, w, h, xWidth, xHeight, fullscreen())
                    return@forEach child.layout(l, t, r, b)
                }
                gridBounds(child, w, h)?.let { (l, t, r, b) -> return@forEach child.layout(l, t, r, b) }
                val (l, t) = TouchLayoutStore.bounds(p, w.toFloat(), h.toFloat(), density, safe)
                child.layout(l.toInt(), t.toInt(), l.toInt() + child.measuredWidth, t.toInt() + child.measuredHeight)
            }
        }
    }
}
