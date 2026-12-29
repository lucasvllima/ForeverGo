package app.gamenative.wow.touch

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import app.gamenative.BuildConfig
import app.gamenative.wow.GraphicsRecovery
import app.gamenative.wow.SustainedPlay
import app.gamenative.wow.debug.DevLog
import com.winlator.xserver.XKeycode

enum class SessionMode { TOUCH, PAD, DESKTOP }

/** What one reducer step asks the caller to do: switch the sink/views to [mode], and/or send [send] to the addon. */
data class SessionStep(val changed: Boolean = false, val send: Control? = null)

/** The session [uiMode] asks for, given the hand-off setting and the connected controllers. Pure. */
fun sessionMode(uiMode: UiMode, handoff: Boolean, pads: Int) = when (uiMode) {
    UiMode.AUTO -> if (handoff && pads > 0) SessionMode.PAD else SessionMode.TOUCH
    UiMode.TOUCH -> SessionMode.TOUCH
    UiMode.PAD, UiMode.VIRTUAL_PAD -> SessionMode.PAD
    UiMode.DESKTOP -> SessionMode.DESKTOP
}

/**
 * Pure session rules, no Android. The app owns the wanted mode; the beacon only acknowledges it.
 * A pad change must hold for PAD_DEBOUNCE_MS (a controller that flaps while pairing must not flip the HUD),
 * except the first count after attach, which applies at once so a launch with a pad never shows the touch HUD.
 * An explicit [UiMode] wins over pads and applies at once; AUTO follows the pad count and the hand-off setting.
 */
class SessionReducer(private val attachedAt: Long) {
    var mode = SessionMode.TOUCH
        private set
    private var pads = 0
    private var handoff = true
    private var uiMode = UiMode.AUTO
    private var pendingSince = -1L
    private var lastSend = -1L
    private var blindSent = false
    private var seeded = false
    private var mismatchAt = -1L
    private var defer = false
    private var lastReload = -1L

    private fun wanted() = sessionMode(uiMode, handoff, pads)

    private fun control() = when (mode) {
        SessionMode.TOUCH -> Control.SESSION_TOUCH
        SessionMode.PAD -> Control.SESSION_PAD
        SessionMode.DESKTOP -> Control.SESSION_DESKTOP
    }

    private fun commit(now: Long): SessionStep {
        mode = wanted()
        pendingSince = -1L
        lastSend = now
        mismatchAt = -1L
        defer = false

        return SessionStep(changed = true, send = control())
    }

    private fun settle(now: Long, immediate: Boolean): SessionStep {
        if (wanted() == mode) return SessionStep().also { pendingSince = -1L }
        if (immediate) return commit(now)
        if (pendingSince < 0) pendingSince = now

        return SessionStep()
    }

    fun onPads(count: Int, now: Long): SessionStep {
        pads = count
        val first = !seeded
        seeded = true

        return settle(now, immediate = first)
    }

    fun onHandoffSetting(on: Boolean, now: Long): SessionStep {
        if (on == handoff) return SessionStep()
        handoff = on

        return settle(now, immediate = false)
    }

    fun onUiMode(chosen: UiMode, now: Long): SessionStep {
        if (chosen == uiMode) return SessionStep()
        uiMode = chosen

        return settle(now, immediate = true)
    }

    /** [beacon] must already be null when stale. Call about every 200 ms. A mismatch resends every 300 ms for the first 3 s, then every 1 s. */
    fun tick(now: Long, beacon: BeaconState?): SessionStep {
        if (pendingSince >= 0 && now - pendingSince >= TouchSpec.PAD_DEBOUNCE_MS) return commit(now)
        if (beacon == null) {
            if (blindSent || now - attachedAt < BLIND_RESEND_MS) return SessionStep()
            blindSent = true
            lastSend = now

            return SessionStep(send = control())
        }
        val touch = mode == SessionMode.TOUCH
        if (beacon.session == touch) {
            mismatchAt = -1L
            defer = false
            // The addon asks (beacon reload bit) when its loaded mode addon is not this mode's: touch code taints Blizzard's gamepad
            // UI, so only a reload into ForeverGo_Controller gives clean face buttons. Also after its voice button Edit Mode saves.
            // The gap stops a bit that stays set from reloading in a loop. Typing, an open Edit Mode or the hub hold it: a reload
            // would drop the text or the unsaved drafts.
            if (!beacon.reload || beacon.typing || beacon.edit || beacon.hub) return SessionStep()
            if (lastReload >= 0 && now - lastReload < RELOAD_GAP_MS) return SessionStep()
            lastReload = now
            return SessionStep(send = Control.RELOAD)
        }
        if (mismatchAt < 0) mismatchAt = now
        // A chord while typing would land in the edit box. The first tick after it clears sends at once.
        if (beacon.typing) {
            defer = true
            return SessionStep()
        }
        val interval = if (now - mismatchAt < FAST_WINDOW_MS) FAST_RESEND_MS else TouchSpec.RECONCILE_MS
        if (!defer && lastSend >= 0 && now - lastSend < interval) return SessionStep()
        defer = false
        lastSend = now

        return SessionStep(send = control())
    }

    companion object {
        const val BLIND_RESEND_MS = 5000L
        const val FAST_RESEND_MS = 300L
        const val FAST_WINDOW_MS = 3000L
        const val RELOAD_GAP_MS = 5000L
    }
}

/**
 * Who keeps pad slot 0 connected, pure. Every input-device rescan rewrote the slot as "a physical controller or Winlator's on-screen
 * pad" and so dropped the touch stick's pad: the game announced a disconnect at each rescan and a connect at the next push. The stick
 * claims the slot at its first real push and keeps it for the session, so the game meets one pad, once. A new run starts unclaimed.
 */
class TouchPadClaim {
    @Volatile var claimed = false
        private set

    fun onStick(x: Float, y: Float) { if (x != 0f || y != 0f) claimed = true }

    fun claim() { claimed = true }

    fun slotConnected(physical: Boolean, overlayPad: Boolean) = physical || overlayPad || claimed
}

/** The debug line for a beacon change in session, window, edit or noPad; null when none of them changed. Pure. */
fun beaconChange(prev: BeaconState?, next: BeaconState?): String? {
    if ((prev == null) != (next == null)) return if (next == null) "beacon gone" else "beacon back: ${flags(next)}"
    if (prev == null || next == null) return null

    return if (flags(prev) == flags(next)) null else "beacon ${flags(prev)} -> ${flags(next)}"
}

private fun flags(b: BeaconState) = listOf("session" to b.session, "window" to b.window, "edit" to b.edit, "noPad" to b.noPad).filter { it.second }.joinToString("+") { it.first }.ifEmpty { "none" }

/**
 * AFK pad drop, pure. After a long AFK the game can drop the stick's virtual pad and never list it again, while the app still
 * writes it. With the beacon's noPad set the app re-plugs it: at most every [GAP_MS], [MAX_TRIES] times until the game lists a
 * pad again, so a pad the game refuses is not unplugged forever.
 */
class PadReplug {
    private var lastAt = Long.MIN_VALUE / 2
    private var tries = 0

    fun due(noPad: Boolean, now: Long): Boolean {
        if (!noPad) { tries = 0; return false }
        if (tries >= MAX_TRIES || now - lastAt < GAP_MS) return false

        lastAt = now
        tries++
        return true
    }

    companion object {
        const val GAP_MS = 5000L
        const val MAX_TRIES = 3
    }
}

/**
 * Phantom pad rule, pure. The virtual pad's slot reports connected only from its first non-neutral write, so the game meets the
 * pad at the first real stick push, never at login. Outside the touch session the slot belongs to a physical controller: only a
 * release (neutral) still goes through, so a stick held through the hand-off cannot leave the character running.
 */
fun stickReachesPad(mode: SessionMode, enabled: Boolean, x: Float, y: Float) = (x == 0f && y == 0f) || (enabled && mode == SessionMode.TOUCH)

private const val BEACON_STALE_MS = 1500L

/**
 * [beacon] while the game still paints it. BeaconReader hands over changes only, so [beaconAt] stops moving on a steady beacon
 * (a reload request that waits out the reducer's gap); [sampleAt] is its last valid sample, changed or not.
 */
internal fun freshBeacon(beacon: BeaconState?, beaconAt: Long, sampleAt: Long, now: Long) =
    beacon.takeIf { now - maxOf(beaconAt, sampleAt) <= BEACON_STALE_MS }

/** Wanted session mode, last beacon and the Back rule. Main thread only. */
object TouchSession {
    private const val TICK_MS = 200L
    /** Debug log tag: state changes only, never per frame. The report zip carries them (logcat). */
    const val TAG = "FGo"

    var mode = SessionMode.TOUCH
        private set
    var beacon: BeaconState? = null
        private set
    var beaconAt = 0L
        private set

    /** Strip v2 message; it stays on screen through a cinematic, when [beacon] is gone. */
    var ui: BeaconUi? = null
        private set

    /** Auto-run started by the stick and not cancelled yet; camera drags then steer the run. */
    @Volatile var autoRunning = false

    /** Touch layer is live: the sink exists and the HUD is the touch session's. */
    val attached get() = sink != null

    /** Opens the Quick Menu (4-finger tap, or Quick Options in the hub). */
    var onQuickMenu: (() -> Unit)? = null

    private val listeners = mutableListOf<() -> Unit>()
    private val handler = Handler(Looper.getMainLooper())
    private var sink: TouchSink? = null
    private var context: Context? = null
    private var reducer: SessionReducer? = null
    private var pads = 0
    private var replug = PadReplug()
    private var screenTries = 0
    private var screenToldAt = 0L
    private const val SCREEN_TRIES = 5
    private const val SCREEN_RESEND_MS = 3000L
    private const val DS_STEP_MS = 75L
    private val dsPending = mutableListOf<Runnable>()
    private var play = SustainedPlay()

    private val ticker = object : Runnable {
        override fun run() {
            val (current, ctx) = reducer to context
            if (current == null || ctx == null) return
            val now = SystemClock.uptimeMillis()
            apply(current.onUiMode(TouchSettings.uiMode(ctx), now))
            apply(current.onHandoffSetting(TouchSettings.bool(ctx, TouchOption.PAD_HANDOFF), now))
            val fresh = freshBeacon(beacon, beaconAt, BeaconReader.sampleAt, now)
            apply(current.tick(now, fresh))
            if (screenTries > 0 && now - screenToldAt >= SCREEN_RESEND_MS) if (fresh == null) tellScreen(now) else screenTries = 0
            if ((mode == SessionMode.TOUCH || TouchSettings.uiMode(ctx) == UiMode.VIRTUAL_PAD) && replug.due(fresh?.noPad == true, now)) sink?.replugPad("auto")
            if (play.tick(now, inGame = fresh != null)) GraphicsRecovery.onWorking()
            handler.postDelayed(this, TICK_MS)
        }
    }

    fun attach(context: Context, sink: TouchSink) {
        detach()
        screenTries = 0
        this.sink = sink
        this.context = context
        val now = SystemClock.uptimeMillis()
        val created = SessionReducer(now).also { reducer = it }
        created.onHandoffSetting(TouchSettings.bool(context, TouchOption.PAD_HANDOFF), now)
        apply(created.onUiMode(TouchSettings.uiMode(context), now))
        apply(created.onPads(pads, now))
        handler.postDelayed(ticker, TICK_MS)
    }

    /** Ends the touch layer, not the launch: XServerScreen tells GraphicsRecovery about that. */
    fun detach() {
        handler.removeCallbacks(ticker)
        cancelDsQueue()
        listeners.clear()
        beacon = null
        ui = null
        autoRunning = false
        mode = SessionMode.TOUCH
        sink = null
        context = null
        reducer = null
        replug = PadReplug()
        play = SustainedPlay()
    }

    fun listen(listener: () -> Unit): () -> Unit {
        listeners.add(listener)
        return { listeners.remove(listener) }
    }

    /** A setting the overlay reads changed: show it now. */
    fun refresh() = listeners.toList().forEach { it() }

    fun onBeacon(bits: Int?) {
        val next = bits?.let { BeaconState(it) }
        beaconChange(beacon, next)?.let { Log.i(TAG, it) }
        if (BuildConfig.DEV && next?.bits != beacon?.bits) DevLog.session("beacon ${DevLog.beacon(next)}")
        beacon = next
        if (bits != null) beaconAt = SystemClock.uptimeMillis()
        refresh()
    }

    fun onBeaconUi(ui: BeaconUi?) {
        this.ui = ui
        refresh()
    }

    /** Escape opens the game's own "skip cinematic?" dialog; the addon clears the movie flag while it is up. */
    fun skipMovie() = sink?.tap(Chord(emptyList(), XKeycode.KEY_ESC))

    /** Count of connected game controllers; remembered before attach so a launch with a pad hands off at once. */
    fun onPads(count: Int) {
        pads = count
        val current = reducer ?: return
        apply(current.onPads(count, SystemClock.uptimeMillis()))
    }

    /** Quick menu Action bars switch (wheel or grid): the addon applies it live (Settings.lua only updates on the next launch). */
    fun wheel(on: Boolean) = sink?.control(if (on) Control.WHEEL_ON else Control.WHEEL_OFF)

    private fun cancelDsQueue() {
        dsPending.forEach { handler.removeCallbacks(it) }
        dsPending.clear()
    }

    /** Encodes effective DS top/center fractions into 4-bit codes (2% steps) matching Control.lua's consumeDsGeom. */
    internal fun dsGeometryCodes(topFrac: Float, centerFrac: Float): Pair<Int, Int> {
        val topPct = (topFrac * 100f).toInt()
        val centerPct = (centerFrac * 100f).toInt()
        val topCode = ((topPct - 34 + 1) / 2).coerceIn(0, 15)
        val centerCode = ((centerPct - 42 + 1) / 2).coerceIn(0, 15)
        return topCode to centerCode
    }

    /** Nintendo DS dual-screen viewport + live geometry sync (paces base-4 digit chords + DS_ON commit). */
    fun dsViewport(on: Boolean, topFrac: Float? = null, centerFrac: Float? = null) {
        cancelDsQueue()
        val target = sink ?: return
        if (!on) {
            target.control(Control.DS_OFF)
            return
        }
        if (topFrac == null || centerFrac == null) {
            target.control(Control.DS_ON)
            return
        }
        val (topCode, centerCode) = dsGeometryCodes(topFrac, centerFrac)
        val digits = arrayOf(Control.DS_G0, Control.DS_G1, Control.DS_G2, Control.DS_G3)
        val seq = listOf(
            digits[topCode / 4],
            digits[topCode % 4],
            digits[centerCode / 4],
            digits[centerCode % 4],
            Control.DS_ON,
        )
        seq.forEachIndexed { idx, ctrl ->
            if (idx == 0) {
                target.control(ctrl)
            } else {
                val r = Runnable { sink?.control(ctrl) }
                dsPending += r
                handler.postDelayed(r, idx * DS_STEP_MS)
            }
        }
    }

    /** Quick menu row: opens the ForeverGo settings hub in game (the addon refuses in combat). */
    fun openHub() = sink?.control(Control.OPEN_HUB)

    /** The addon follows Debug Log while the game runs; Settings.lua carries it from the next UI load. */
    fun debug(on: Boolean) = handler.post {
        sink?.control(if (on) Control.DEBUG_ON else Control.DEBUG_OFF)
        // The black mask over the addon's strips is taller and wider while debugging; only a layout pass resizes it.
        WowTouchLayer.root?.requestLayout()
    }

    /**
     * The game's window has a new size: the addon asks the game to take it, then wants a reload for the new Settings.lua. The
     * beacon can't be read until the game did, so it is told again until the beacon is back.
     */
    fun screenChanged() {
        screenTries = SCREEN_TRIES
        tellScreen(SystemClock.uptimeMillis())
    }

    private fun tellScreen(now: Long) {
        screenTries--
        screenToldAt = now
        sink?.control(Control.SCREEN)
    }

    /** Mark problem: the addon writes its full state into the log. */
    fun markProblem() = handler.post { sink?.control(Control.DEBUG_MARK) }

    /** Quick menu Reload: lets go of every held key, button and latch, re-plugs the stick's pad and reloads the addon UI. */
    fun reload() {
        val target = sink ?: return
        Log.i(TAG, "reload from the quick menu")
        if (BuildConfig.DEV) DevLog.session("reload from the quick menu")
        target.releaseAll()
        target.replugPad("manual")
        target.control(Control.RELOAD)
    }

    /** Lets go of every held key, button and latch before the app closes the game. */
    fun releaseAll() = sink?.releaseAll()

    /** Back in the touch session is Esc: returns true when sent (caller stops). False opens the Quick Menu: outside touch mode, or when Back is its way in. */
    fun onBack(): Boolean {
        val target = sink
        if (target == null || mode != SessionMode.TOUCH) return false
        if (context?.let { Openers.load(it).menu } == Opener.NONE) return false
        target.tap(Chord(emptyList(), XKeycode.KEY_ESC))
        target.hideKeyboard()

        return true
    }

    private fun apply(step: SessionStep) {
        val target = sink ?: return
        val reduced = reducer ?: return
        // The sink stays enabled in every mode: taps must still click the game UI while a controller is connected.
        if (step.changed) {
            if (mode != reduced.mode) Log.i(TAG, "mode ${mode} -> ${reduced.mode}")
            if (BuildConfig.DEV && mode != reduced.mode) DevLog.session("mode $mode -> ${reduced.mode}")
            mode = reduced.mode
            target.releaseAll()
        }
        step.send?.let(target::control)
        if (step.changed) refresh()
    }
}
