package app.gamenative.wow.touch

import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.RectF
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.children
import app.gamenative.PluviaApp
import app.gamenative.PrefManager
import app.gamenative.events.AndroidEvent
import app.gamenative.wow.GameScreen
import app.gamenative.wow.debug.DebugStrip
import app.gamenative.wow.debug.DebugTimeline
import com.winlator.widget.TouchpadView
import com.winlator.xserver.WindowManager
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
    private val ORDER = listOf("stick", "key:JUMP", "key:USE", "key:CHAT", "latch", "mic")
    private const val PAN_POLL_MS = 100L
    private const val PAN_MARGIN_DP = 8f
    // Hold DS inWorld across screen resizes, fold/rotate, /reload, and slow loading screens; only drop on real logout/char-select.
    private const val WORLD_EXIT_GRACE_MS = 20_000L
    private const val DS_GEOM_DEBOUNCE_MS = 150L

    var root: View? = null
        private set

    fun attach(
        host: FrameLayout,
        xServer: XServer,
        touchpadView: TouchpadView,
        showKeyboard: () -> Unit,
        hideKeyboard: () -> Unit,
        typeText: (String) -> Unit,
        openQuickMenu: () -> Unit,
        gameHost: View? = null,
    ) {
        val context = host.context
        val sink = XServerTouchSink(xServer, touchpadView, showKeyboard, hideKeyboard)
        val haptics = TouchHaptics(context)
        val layer = Layer(context).apply {
            isMotionEventSplittingEnabled = true
            clipChildren = false   // the voice transcript bubble draws outside its button
            this.gameHost = gameHost
            this.touchpadView = touchpadView
        }
        val cursor = CursorGestureView(context, sink)
        haptics.view = cursor
        layer.cursorView = cursor
        layer.addView(cursor)
        // The beacon strip is read from the game frame before it reaches the screen, so a black mask over it hides it from
        // the player without touching the read. Laid out by Layer from the X screen width (the game draws it in X pixels).
        layer.beaconMask = View(context).apply { setBackgroundColor(Color.BLACK); isClickable = false; isFocusable = false }
        layer.xWidth = xServer.screenInfo.width.toInt()
        layer.xHeight = xServer.screenInfo.height.toInt()
        layer.fullscreen = { xServer.renderer.isFullscreen }
        layer.letterboxed = { xServer.renderer.isLetterboxed }
        layer.addView(layer.beaconMask)
        layer.shield = View(context).apply { visibility = View.INVISIBLE; setOnTouchListener { _, _ -> true } }
        layer.addView(layer.shield)
        val deck = VirtualGamepadDeckView(
            context,
            onState = { if (layer.virtualPadActive) xServer.winHandler?.sendVirtualDeckState(it) },
            onQuickMenu = { quickOptions() },
            onToggleKeyboard = { layer.toggleKeyboard(sink) },
        ).apply {
            visibility = View.GONE
            config = VirtualPadPrefs.load(context)
        }
        layer.virtualDeck = deck
        layer.vpadConfig = deck.config
        layer.addView(deck)
        val controls = TouchLayoutStore.load(context, TouchLayoutStore.profile()).elements
            // The voice button is always built, so its switch in the Quick Menu works at once: Sync hides it while it is off.
            .filter { it.visible && (it.id == "mic" || TouchLayoutStore.enabled(context, it.id)) }
            .sortedBy { ORDER.indexOf(it.id) }
            .mapNotNull { p -> viewFor(context, p, sink, typeText)?.let { p.id to it.apply { tag = p } } }
        controls.forEach { (_, view) -> layer.addView(view) }
        layer.micView = controls.firstOrNull { (id, _) -> id == "mic" }?.second
        layer.addView(OpenerButton(context, menu = false) { it.toggleKeyboard(sink) })
        layer.addView(OpenerButton(context, menu = true) { quickOptions() })
        // The wheel already partitions the space around Use. A second shield here swallows neighbouring taps.
        layer.shielded = controls.filter { (id) -> id != "mic" && id != "key:USE" }.map { (_, view) -> view }

        TouchSession.attach(context, sink)
        BeaconReader.arm(xServer.screenInfo.width.toInt())
        haptics.start()
        val sync = Sync(context, sink, xServer, deck, listOf("cursor" to cursor) + controls, layer, host)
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
        val onResize = object : WindowManager.OnWindowModificationListener {
            override fun onScreenResized(width: Int, height: Int) {
                layer.post {
                    layer.xWidth = width
                    layer.xHeight = height
                    BeaconReader.resized(width)
                    sync.onScreenResized()
                    layer.requestLayout()
                    TouchSession.refresh()
                }
            }
        }
        xServer.windowManager?.addOnWindowModificationListener(onResize)
        layer.addOnAttachStateChangeListener(object : View.OnAttachStateChangeListener {
            override fun onViewAttachedToWindow(v: View) = Unit
            override fun onViewDetachedFromWindow(v: View) {
                unlisten()
                xServer.windowManager?.removeOnWindowModificationListener(onResize)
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

    /** Quick Options in the gear's column and the Quick Menu's own button. Fingers still down are cancelled first: unlike a four-finger tap, one may hold a control or the camera. */
    fun quickOptions() {
        val now = SystemClock.uptimeMillis()
        val cancel = MotionEvent.obtain(now, now, MotionEvent.ACTION_CANCEL, 0f, 0f, 0)
        root?.dispatchTouchEvent(cancel)
        cancel.recycle()
        TouchSession.onQuickMenu?.invoke()
    }

    private fun viewFor(context: Context, p: Placed, sink: TouchSink, typeText: (String) -> Unit): View? = when (p.id) {
        "stick" -> MoveStickView(context, sink, TouchSettings.bool(context, TouchOption.STICK_AUTORUN), deadzone = TouchSettings.stickDeadzone(context)) { TouchSettings.bool(context, TouchOption.STICK_LOCK) }
        "mic" -> VoiceTalkButton(context, sink, typeText, p.scale)
        "latch" -> ModifierLatchView(context, sink)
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
        id == "latch" -> !beacon.edit
        id == "key:USE" -> beacon.interact && !beacon.window && !beacon.edit
        // The app's Jump rect lies over the addon's Jump box: in Edit Mode the tap must reach the game.
        id == "key:JUMP" -> !beacon.edit
        else -> true
    }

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
    private class Sync(
        private val context: Context,
        private val sink: TouchSink,
        private val xServer: XServer,
        private val deck: VirtualGamepadDeckView,
        private val controls: List<Pair<String, View>>,
        private val layer: Layer,
        private val host: View,
    ) {
        private var following = true
        private var virtualPadOn = false
        private var lastVpadConfig: VirtualPadConfig? = null
        private var lastDsSent: Triple<Boolean, Int, Int>? = null
        private var pendingDsTask: Runnable? = null
        private var worldExitScheduled = false
        private val handler = Handler(Looper.getMainLooper())
        private val worldExitTask = Runnable {
            worldExitScheduled = false
            if (TouchSession.beacon != null || TouchSession.ui != null || !layer.inWorld) return@Runnable
            layer.inWorld = false
            if (virtualPadOn && layer.vpadConfig.dsMode) layer.requestLayout()
        }
        private val hingeTracker = VirtualPadHingeTracker(context) { hinge ->
            layer.hinge = hinge
            layer.requestLayout()
            run()
        }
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

        fun onScreenResized() {
            // A screen resize temporarily drops the beacon until WoW runs UpdateWindow(); extend the grace timer.
            if (worldExitScheduled) {
                handler.removeCallbacks(worldExitTask)
                handler.postDelayed(worldExitTask, WORLD_EXIT_GRACE_MS)
            }
        }

        fun release() {
            keyboard.forceHide()
            handler.removeCallbacks(panPoll)
            handler.removeCallbacks(worldExitTask)
            pendingDsTask?.let(handler::removeCallbacks)
            pendingDsTask = null
            worldExitScheduled = false
            hingeTracker.stop()
            deck.releaseAll()
            if (virtualPadOn) {
                if (lastDsSent?.first == true) TouchSession.dsViewport(false)
                lastDsSent = null
                virtualPadOn = false
                layer.virtualPadActive = false
                xServer.winHandler?.setVirtualDeckActive(false)
                layer.restoreGameViewport()
                PluviaApp.events.emit(AndroidEvent.SetAllowedOrientation(PrefManager.allowedOrientation))
            }
            lift(0f)
        }

        private fun pan() {
            val ime = ViewCompat.getRootWindowInsets(layer)?.getInsets(WindowInsetsCompat.Type.ime())?.bottom ?: 0
            val at = IntArray(2).also(layer::getLocationInWindow)
            // Use gameBottom (the full XServer game height — full screen in DS mode, top half in split mode)
            // because Beacon.lua publishes edit-box coordinates as fractions of the game frame.
            val viewH = if (layer.virtualPadActive && layer.gameBottom > 0) layer.gameBottom else layer.height
            val covered = at[1] + layer.pan + viewH - (layer.rootView.height - ime)
            val box = TouchSession.ui?.edit.takeIf { following }
            lift(KeyboardPan.shift(box, viewH.toFloat(), covered.coerceAtLeast(0f), PAN_MARGIN_DP * layer.resources.displayMetrics.density))
        }

        private fun lift(shift: Float) {
            if (shift == layer.pan) return
            layer.pan = shift
            host.translationY = -shift
        }


        fun run() {
            val (beacon, mode) = TouchSession.beacon to TouchSession.mode
            val uiMode = TouchSettings.uiMode(context)
            val vpad = uiMode == UiMode.VIRTUAL_PAD
            val vpadConfig = if (vpad) VirtualPadPrefs.load(context) else VirtualPadConfig()
            val configChanged = vpad && vpadConfig != lastVpadConfig
            val orientationChanged = vpad != virtualPadOn || (vpad && vpadConfig.orientation != lastVpadConfig?.orientation)

            if (vpad != virtualPadOn || configChanged) {
                virtualPadOn = vpad
                lastVpadConfig = if (vpad) vpadConfig else null
                layer.virtualPadActive = vpad
                layer.vpadConfig = vpadConfig
                deck.config = vpadConfig
                deck.visibility = if (vpad) View.VISIBLE else View.GONE
                if (vpad) {
                    hingeTracker.start()
                    xServer.winHandler?.setVirtualDeckActive(true)
                } else {
                    hingeTracker.stop()
                    layer.hinge = null
                    deck.releaseAll()
                    xServer.winHandler?.setVirtualDeckActive(false)
                    layer.restoreGameViewport()
                }
                if (orientationChanged) {
                    PluviaApp.events.emit(AndroidEvent.SetAllowedOrientation(VirtualPadLayout.allowedOrientations(uiMode, vpadConfig)))
                }
                GameScreen.recheck()
                layer.requestLayout()
            }
            val inMovie = TouchSession.ui?.movie == true
            if (vpad) {
                // During cinematics/movies, temporarily hide OLED wings cleanly so cutscenes play full-screen unobstructed.
                val wantDeckVis = if (inMovie) View.INVISIBLE else View.VISIBLE
                if (deck.visibility != wantDeckVis) {
                    if (inMovie) deck.releaseAll()
                    deck.visibility = wantDeckVis
                }
            }
            val hasBeacon = beacon != null || TouchSession.ui != null
            if (hasBeacon || inMovie) {
                if (worldExitScheduled) {
                    handler.removeCallbacks(worldExitTask)
                    worldExitScheduled = false
                }
                if (hasBeacon && !layer.inWorld) {
                    layer.inWorld = true
                    if (vpad && vpadConfig.dsMode) layer.requestLayout()
                }
            } else {
                // Beacon disappeared (resize, /reload, loading, or logout): clear lastDsSent so DS_ON/OFF resyncs on return,
                // and hold layer.inWorld through the 20s grace window so DS <-> split doesn't ping-pong mid-resize or loading.
                lastDsSent = null
                pendingDsTask?.let(handler::removeCallbacks)
                pendingDsTask = null
                if (layer.inWorld && !worldExitScheduled) {
                    worldExitScheduled = true
                    handler.postDelayed(worldExitTask, WORLD_EXIT_GRACE_MS)
                }
            }
            // Keep WoW's 3DS viewport & exact effective geometry (sliders, hinge, orientation) pixel-locked live!
            if (hasBeacon && !inMovie) {
                val wantDs = vpad && layer.willUseDs(vpadConfig, inWorld = true)
                val (topFrac, centerFrac) = layer.effectiveDsGeometry(vpadConfig)
                val (topCode, centerCode) = if (wantDs) TouchSession.dsGeometryCodes(topFrac, centerFrac) else (0 to 0)
                val key = Triple(wantDs, topCode, centerCode)
                if (lastDsSent != key) {
                    val onlyGeomMoved = lastDsSent?.first == true && wantDs
                    lastDsSent = key
                    pendingDsTask?.let(handler::removeCallbacks)
                    pendingDsTask = null
                    if (onlyGeomMoved) {
                        val task = Runnable {
                            pendingDsTask = null
                            TouchSession.dsViewport(true, topFrac, centerFrac)
                        }
                        pendingDsTask = task
                        handler.postDelayed(task, DS_GEOM_DEBOUNCE_MS)
                    } else {
                        TouchSession.dsViewport(wantDs, if (wantDs) topFrac else null, if (wantDs) centerFrac else null)
                    }
                }
            }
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
            layer.followScaling()
            controls.forEach { (id, view) ->
                val visible = (view.tag as? Placed)?.visible != false && shown(id, mode, beacon, padVoice) && (id != "mic" || TouchLayoutStore.enabled(context, id))
                view.visibility = if (visible && (id != "key:USE" || layer.use != null)) View.VISIBLE else View.GONE
            }
        }
    }

    /** Lays each control at its saved place; untagged children (the cursor view) fill the layer. */
    private class Layer(context: Context) : FrameLayout(context) {
        private val density = resources.displayMetrics.density
        private val margin = TouchSpec.SHIELD_DP * density
        private val tmpRect = RectF()
        var beaconMask: View? = null
        var cursorView: View? = null
        var virtualDeck: VirtualGamepadDeckView? = null
        var micView: View? = null
        var gameHost: View? = null
        var touchpadView: TouchpadView? = null
        var virtualPadActive = false
        var dsActive = false
        var inWorld = false
        var vpadConfig = VirtualPadConfig()
        var hinge: HingeBand? = null
        var gameBottom = 0
        var viewportBottom = 0
        private var pendingViewportHeight: Int? = null
        private val applyViewportTask = Runnable {
            val targetH = pendingViewportHeight ?: return@Runnable
            pendingViewportHeight = null
            applyGameViewportNow(targetH)
        }
        var fullscreen: () -> Boolean = { true }
        var letterboxed: () -> Boolean = { false }
        private var bars = false
        var use: BeaconUi.Box? = null
            set(value) {
                if (field == value) return
                field = value
                requestLayout()
            }
        var shield: View? = null
        var shielded: List<View> = emptyList()
        var xWidth = 0
        var xHeight = 0

        fun restoreGameViewport() {
            removeCallbacks(applyViewportTask)
            pendingViewportHeight = null
            applyGameViewportNow(ViewGroup.LayoutParams.MATCH_PARENT)
        }

        private fun scheduleGameViewport(split: Boolean, heightPx: Int) {
            val targetH = if (split) heightPx else ViewGroup.LayoutParams.MATCH_PARENT
            val needsChange = listOfNotNull(gameHost, touchpadView).any { (it.layoutParams?.height ?: ViewGroup.LayoutParams.MATCH_PARENT) != targetH }
            if (!needsChange) return
            if (isInLayout) {
                if (pendingViewportHeight != targetH) {
                    pendingViewportHeight = targetH
                    removeCallbacks(applyViewportTask)
                    post(applyViewportTask)
                }
            } else {
                removeCallbacks(applyViewportTask)
                pendingViewportHeight = null
                applyGameViewportNow(targetH)
            }
        }

        fun willUseDs(cfg: VirtualPadConfig, inWorld: Boolean): Boolean {
            if (!cfg.dsMode || !inWorld) return false
            if (width <= 0 || height <= 0) return dsActive
            return VirtualPadLayout.computeBounds(width, height, density, hinge, cfg, inWorld).dsMode
        }

        /** Rendered game rect `(topBar, gameH)` inside `(width, height)` — accounts for aspect-fit bars in portrait 960x960. */
        private fun renderedGameVertical(w: Int, h: Int): Pair<Float, Float> {
            if (xWidth <= 0 || xHeight <= 0 || w <= 0 || h <= 0) return 0f to h.toFloat()
            val scale = minOf(w.toFloat() / xWidth, h.toFloat() / xHeight)
            val gh = (xHeight * scale).coerceIn(1f, h.toFloat())
            val topBar = ((h - gh) * 0.5f).coerceAtLeast(0f)
            return topBar to gh
        }

        /** Snaps [rawDeckTop] to the exact 2% WoW geometry step inside the rendered game rect so wing bezel == WoW tab bar to 0px. */
        private fun alignedDsDeckTop(w: Int, h: Int, rawDeckTop: Int): Pair<Int, Float> {
            val (topBar, gh) = renderedGameVertical(w, h)
            val rawFrac = ((rawDeckTop - topBar) / gh).coerceIn(0.34f, 0.64f)
            val snappedFrac = 0.34f + ((rawFrac - 0.34f) / 0.02f).roundToInt().coerceIn(0, 15) * 0.02f
            val alignedPx = (topBar + gh * snappedFrac).roundToInt().coerceIn(0, h)
            return alignedPx to snappedFrac
        }

        /** Effective (topFrac, centerFrac) computed by Android as single geometry authority (includes hinge, letterbox & clamps). */
        fun effectiveDsGeometry(cfg: VirtualPadConfig): Pair<Float, Float> {
            val c = cfg.clamped()
            if (width <= 0 || height <= 0) return c.gameHeightFraction to c.dsCenterWidth
            val b = VirtualPadLayout.computeBounds(width, height, density, hinge, c, inWorld = true)
            if (!b.dsMode || b.deckTop <= 0) return c.gameHeightFraction to c.dsCenterWidth
            val (_, topFrac) = alignedDsDeckTop(width, height, b.deckTop)
            return topFrac to c.dsCenterWidth
        }

        private fun applyGameViewportNow(targetH: Int) {
            listOfNotNull(gameHost, touchpadView).forEach { v ->
                val cur = v.layoutParams as? FrameLayout.LayoutParams
                val parentView = v.parent as? ViewGroup
                val actualH = if (targetH == ViewGroup.LayoutParams.MATCH_PARENT) (parentView?.height ?: 0) else targetH
                val needsLp = cur == null || cur.height != targetH || cur.gravity != Gravity.TOP
                val needsSize = parentView != null && parentView.width > 0 && actualH > 0 && v.height != actualH
                if (needsLp) {
                    v.layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, targetH, Gravity.TOP)
                }
                if (needsSize) {
                    val host = parentView ?: return@forEach
                    // Compose AndroidViewHolder can defer re-measuring unchanged-constraint children; measure & lay out immediately.
                    val wSpec = MeasureSpec.makeMeasureSpec(host.width, MeasureSpec.EXACTLY)
                    val hSpec = MeasureSpec.makeMeasureSpec(actualH, MeasureSpec.EXACTLY)
                    v.measure(wSpec, hSpec)
                    v.layout(0, 0, host.width, actualH)
                }
                if (needsLp || needsSize) {
                    parentView?.requestLayout()
                }
            }
        }

        /** The picture can be stretched or put back while the game runs, and the view isn't told. */
        fun followScaling() {
            if (letterboxed() != bars) requestLayout()
        }

        /** px the host is lifted over the keyboard. XServerScreen hands touches over in unlifted coordinates. */
        var pan = 0f

        /** Keyboard plug: the activity lists keyboard|keyboardHidden in configChanges, so the view must re-read it. */
        var onConfig: (() -> Unit)? = null

        override fun onConfigurationChanged(newConfig: Configuration) {
            super.onConfigurationChanged(newConfig)
            onConfig?.invoke()
            requestLayout()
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

        // Simultaneous multi-touch routing for Nintendo 3DS mode: when thumb #0 holds a controller wing
        // (left stick / trigger) and thumb #1 taps or drags inside the bottom-center 3DS screen, route
        // thumb #1 directly to cursorView so walking and tapping the 3DS screen work simultaneously!
        private var centerPointerId = MotionEvent.INVALID_POINTER_ID
        private var centerDownTime = 0L

        private fun isPointInDsCenter(x: Float, y: Float): Boolean {
            val deck = virtualDeck ?: return false
            if (!dsActive || deck.visibility != VISIBLE) return false
            return y >= deck.top && deck.isInDsCenter(x - deck.left, y - deck.top)
        }

        private fun sendCenterPointer(action: Int, eventTime: Long, x: Float, y: Float) {
            val cursor = cursorView ?: return
            val syn = MotionEvent.obtain(centerDownTime, eventTime, action, x - cursor.left, y - cursor.top, 0)
            try {
                cursor.dispatchTouchEvent(syn)
            } finally {
                syn.recycle()
            }
        }

        // The swallow view joins the hit test only for a finger landing in a shield. It stays that finger's target until lift
        // while invisible; visible, it would also take every later finger landing anywhere, being full screen.
        private fun dispatchShielded(ev: MotionEvent): Boolean {
            val action = ev.actionMasked
            if (virtualPadActive && dsActive) {
                when (action) {
                    MotionEvent.ACTION_POINTER_DOWN -> {
                        val idx = ev.actionIndex
                        val pid = ev.getPointerId(idx)
                        val x = ev.getX(idx)
                        val y = ev.getY(idx)
                        if (centerPointerId == MotionEvent.INVALID_POINTER_ID && isPointInDsCenter(x, y)) {
                            centerPointerId = pid
                            centerDownTime = ev.eventTime
                            sendCenterPointer(MotionEvent.ACTION_DOWN, ev.eventTime, x, y)
                            return true
                        }
                    }
                    MotionEvent.ACTION_MOVE -> {
                        if (centerPointerId != MotionEvent.INVALID_POINTER_ID) {
                            val idx = ev.findPointerIndex(centerPointerId)
                            if (idx >= 0) sendCenterPointer(MotionEvent.ACTION_MOVE, ev.eventTime, ev.getX(idx), ev.getY(idx))
                        }
                    }
                    MotionEvent.ACTION_POINTER_UP -> {
                        val idx = ev.actionIndex
                        if (ev.getPointerId(idx) == centerPointerId) {
                            sendCenterPointer(MotionEvent.ACTION_UP, ev.eventTime, ev.getX(idx), ev.getY(idx))
                            centerPointerId = MotionEvent.INVALID_POINTER_ID
                            return true
                        }
                    }
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                        if (centerPointerId != MotionEvent.INVALID_POINTER_ID) {
                            val idx = ev.findPointerIndex(centerPointerId).coerceAtLeast(0)
                            val synAction = if (action == MotionEvent.ACTION_CANCEL) MotionEvent.ACTION_CANCEL else MotionEvent.ACTION_UP
                            sendCenterPointer(synAction, ev.eventTime, ev.getX(idx), ev.getY(idx))
                            centerPointerId = MotionEvent.INVALID_POINTER_ID
                        }
                    }
                }
                return super.dispatchTouchEvent(ev)
            }
            val shield = shield
            if (virtualPadActive || shield == null || (action != MotionEvent.ACTION_DOWN && action != MotionEvent.ACTION_POINTER_DOWN)) return super.dispatchTouchEvent(ev)

            val i = ev.actionIndex
            val rects = shielded.filter { it.visibility == VISIBLE }.map { floatArrayOf(it.left.toFloat(), it.top.toFloat(), it.right.toFloat(), it.bottom.toFloat()) }
            shield.visibility = if (inShield(ev.getX(i), ev.getY(i), rects, margin)) VISIBLE else INVISIBLE

            return super.dispatchTouchEvent(ev).also { shield.visibility = INVISIBLE }
        }

        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
            val (w, h) = MeasureSpec.getSize(widthMeasureSpec) to MeasureSpec.getSize(heightMeasureSpec)
            setMeasuredDimension(w, h)
            fun exactly(px: Float) = MeasureSpec.makeMeasureSpec(px.toInt().coerceAtLeast(0), MeasureSpec.EXACTLY)
            val rawBounds = if (virtualPadActive) VirtualPadLayout.computeBounds(w, h, density, hinge, vpadConfig, inWorld) else null
            val vpadBounds = if (rawBounds != null && rawBounds.dsMode) {
                rawBounds.copy(deckTop = alignedDsDeckTop(w, h, rawBounds.deckTop).first)
            } else {
                rawBounds
            }
            gameBottom = vpadBounds?.gameBottom ?: h
            children.forEach { child ->
                if (child === virtualDeck) {
                    val dh = if (vpadBounds != null) (h - vpadBounds.deckTop).coerceAtLeast(0) else 0
                    child.measure(exactly(w.toFloat()), exactly(dh.toFloat()))
                    return@forEach
                }
                if (child === cursorView && vpadBounds != null) {
                    child.measure(exactly(w.toFloat()), exactly(vpadBounds.gameBottom.toFloat()))
                    return@forEach
                }
                val (cw, ch) = (child.tag as? Placed)?.let { TouchLayoutStore.sizePx(it.id, it.scale, w.toFloat(), h.toFloat(), density) } ?: (w.toFloat() to h.toFloat())
                child.measure(exactly(cw), exactly(ch))
            }
        }

        override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
            val (w, h) = right - left to bottom - top
            val safe = TouchLayoutStore.safeArea(context)
            bars = letterboxed()
            val rawBounds = if (virtualPadActive) VirtualPadLayout.computeBounds(w, h, density, hinge, vpadConfig, inWorld) else null
            val vpadBounds = if (rawBounds != null && rawBounds.dsMode) {
                rawBounds.copy(deckTop = alignedDsDeckTop(w, h, rawBounds.deckTop).first)
            } else {
                rawBounds
            }
            gameBottom = vpadBounds?.gameBottom ?: h
            viewportBottom = if (vpadBounds != null && vpadBounds.dsMode) vpadBounds.deckTop else gameBottom
            val nextDs = vpadBounds?.dsMode == true
            if (nextDs != dsActive) {
                dsActive = nextDs
                post { TouchSession.refresh() }
            }
            if (vpadBounds != null) {
                scheduleGameViewport(vpadBounds.split, vpadBounds.gameBottom)
            } else {
                scheduleGameViewport(split = false, heightPx = ViewGroup.LayoutParams.MATCH_PARENT)
            }
            val deck = virtualDeck
            if (deck != null) {
                if (vpadBounds != null) {
                    deck.dsMode = vpadBounds.dsMode
                    deck.overlayMode = !vpadBounds.split && !vpadBounds.dsMode
                    deck.layout(0, vpadBounds.deckTop, w, h)
                } else {
                    deck.dsMode = false
                    deck.layout(0, 0, 0, 0)
                }
            }
            val viewH = vpadBounds?.gameBottom ?: h
            children.forEach { child ->
                if (child === deck) return@forEach
                if (child === beaconMask) {
                    // The strip is at the game's bottom left, which bars keep off the screen's.
                    val (gl, gt, gr, gb) = useBounds(BeaconUi.Box(0f, 0f, 1f, 1f), w, viewH, xWidth, xHeight, !bars)
                    val sx = if (xWidth > 0) (gr - gl).toFloat() / xWidth else 1f
                    val sy = if (xHeight > 0) (gb - gt).toFloat() / xHeight else sx
                    // While debugging, the addon's log flickers in rows of its own above the beacon's.
                    val (columns, rows) = if (DebugTimeline.on) DebugStrip.COLUMNS to 1 + DebugStrip.ROWS else BeaconCodec.CELLS + BeaconV2.CELLS to 1
                    val (mw, mh) = (columns * BeaconCodec.CELL_PX * sx).toInt() + 2 to (rows * BeaconCodec.CELL_PX * sy).toInt() + 2
                    // A pixel more on each side for the rounding: with bars it is black there anyway.
                    return@forEach child.layout((gl - 1).coerceAtLeast(0), gb - mh, gl + mw, (gb + 1).coerceAtMost(viewH))
                }
                if (child === cursorView) {
                    return@forEach child.layout(0, 0, w, viewH)
                }
                if (child === micView && vpadBounds != null && deck != null) {
                    deck.micSlotRect(tmpRect)
                    if (!tmpRect.isEmpty) {
                        val ml = tmpRect.left.roundToInt()
                        val mt = (vpadBounds.deckTop + tmpRect.top).roundToInt()
                        val mr = tmpRect.right.roundToInt()
                        val mb = (vpadBounds.deckTop + tmpRect.bottom).roundToInt()
                        return@forEach child.layout(ml, mt, mr, mb)
                    }
                }
                if (child is OpenerButton) return@forEach child.place(w, viewH, safe)
                val p = child.tag as? Placed
                if (p == null) return@forEach child.layout(0, 0, w, viewH)
                if (p.id == "key:USE") {
                    val rect = use ?: return@forEach child.layout(0, 0, 0, 0)
                    val (l, t, r, b) = useBounds(rect, w, viewH, xWidth, xHeight, fullscreen())
                    return@forEach child.layout(l, t, r, b)
                }
                val (l, t) = TouchLayoutStore.bounds(p, w.toFloat(), h.toFloat(), density, safe)
                child.layout(l.toInt(), t.toInt(), l.toInt() + child.measuredWidth, t.toInt() + child.measuredHeight)
            }
        }
    }
}
