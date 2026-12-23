package app.gamenative.wow.touch

import android.content.res.Configuration
import android.view.KeyEvent

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TouchSessionTest {
    private fun beacon(session: Boolean, typing: Boolean = false, reload: Boolean = false, edit: Boolean = false, hub: Boolean = false) =
        BeaconState(
            (if (session) 1 else 0) or (if (typing) 1 shl 3 else 0) or (if (edit) 1 shl 4 else 0) or (if (hub) 1 shl 20 else 0) or
                (if (reload) 1 shl 24 else 0),
        )

    private fun reducer() = SessionReducer(0).also { it.onPads(0, 0) }

    @Test fun padDebouncesBothWays() {
        val r = reducer()
        assertFalse(r.onPads(1, 1000).changed)
        assertFalse(r.tick(1500, null).changed)
        val on = r.tick(1600, null)
        assertTrue(on.changed)
        assertEquals(Control.SESSION_PAD, on.send)
        assertEquals(SessionMode.PAD, r.mode)

        assertFalse(r.onPads(0, 5000).changed)
        assertFalse(r.tick(5599, null).changed)
        val off = r.tick(5600, null)
        assertTrue(off.changed)
        assertEquals(Control.SESSION_TOUCH, off.send)
    }

    @Test fun flapShorterThanDebounceDoesNothing() {
        val r = reducer()
        r.onPads(1, 1000)
        r.onPads(0, 1300)
        assertFalse(r.tick(2000, null).changed)
        assertEquals(SessionMode.TOUCH, r.mode)
    }

    @Test fun launchWithPadIsImmediate() {
        val r = SessionReducer(0)
        val step = r.onPads(1, 10)
        assertTrue(step.changed)
        assertEquals(Control.SESSION_PAD, step.send)
    }

    @Test fun resendOnlyOnAckMismatchWithBeacon() {
        val r = reducer()
        r.onPads(1, 1000)
        r.tick(1600, beacon(true))
        assertNull(r.tick(1700, beacon(false)).send)
        assertNull(r.tick(1899, beacon(true)).send)
        assertEquals(Control.SESSION_PAD, r.tick(1900, beacon(true)).send)
        assertNull(r.tick(2199, beacon(true)).send)
        assertEquals(Control.SESSION_PAD, r.tick(2200, beacon(true)).send)
        assertNull(r.tick(4800, beacon(false)).send)
    }

    @Test fun mismatchResendsFastThenSlow() {
        val r = reducer()
        r.onUiMode(UiMode.PAD, 0)
        assertNull(r.tick(0, beacon(true)).send)
        assertNull(r.tick(299, beacon(true)).send)
        assertEquals(Control.SESSION_PAD, r.tick(300, beacon(true)).send)
        assertEquals(Control.SESSION_PAD, r.tick(2700, beacon(true)).send)
        assertNull(r.tick(2999, beacon(true)).send)
        assertNull(r.tick(3699, beacon(true)).send)
        assertEquals(Control.SESSION_PAD, r.tick(3700, beacon(true)).send)
    }

    @Test fun typingDefersResendUntilItEnds() {
        val r = reducer()
        r.onUiMode(UiMode.PAD, 0)
        assertNull(r.tick(1000, beacon(true, typing = true)).send)
        assertNull(r.tick(4000, beacon(true, typing = true)).send)
        assertEquals(Control.SESSION_PAD, r.tick(4010, beacon(true)).send)
        assertNull(r.tick(4200, beacon(true)).send)
    }

    @Test fun agreementStopsResends() {
        val r = reducer()
        r.onUiMode(UiMode.PAD, 0)
        assertEquals(Control.SESSION_PAD, r.tick(300, beacon(true)).send)
        assertNull(r.tick(600, beacon(false)).send)
        assertNull(r.tick(5000, beacon(false)).send)
    }

    @Test fun reloadOnlyWhenTheAddonAsks() {
        val r = reducer()
        r.onUiMode(UiMode.PAD, 0)
        assertNull("a pad ack alone: no reload", r.tick(300, beacon(false)).send)
        assertNull("typing waits", r.tick(400, beacon(false, typing = true, reload = true)).send)
        assertEquals("the old mode's beacon gets the mode again, not a reload", Control.SESSION_PAD, r.tick(500, beacon(true, reload = true)).send)
        assertEquals(Control.RELOAD, r.tick(600, beacon(false, reload = true)).send)
        assertNull("once per 5 s", r.tick(5599, beacon(false, reload = true)).send)
        assertEquals(Control.RELOAD, r.tick(5600, beacon(false, reload = true)).send)
        assertNull(r.tick(9000, beacon(false)).send)
        r.onUiMode(UiMode.TOUCH, 10000)
        assertNull(r.tick(10100, beacon(true)).send)
        assertEquals("touch asks too (back from the pad)", Control.RELOAD, r.tick(10700, beacon(true, reload = true)).send)
    }

    @Test fun reloadWaitsForEditModeAndHub() {
        val r = reducer()
        r.onUiMode(UiMode.PAD, 0)
        assertNull("Edit Mode open holds it", r.tick(300, beacon(false, reload = true, edit = true)).send)
        assertNull("the hub open holds it", r.tick(400, beacon(false, reload = true, hub = true)).send)
        assertEquals("both closed: reload at once", Control.RELOAD, r.tick(500, beacon(false, reload = true)).send)
    }

    @Test fun aSteadyBeaconStaysFreshWhileSampled() {
        // BeaconReader delivers changes only: a reload request that never changes keeps beaconAt at 600.
        val r = reducer()
        r.onUiMode(UiMode.PAD, 0)
        val asks = beacon(false, reload = true)
        assertEquals(Control.RELOAD, r.tick(600, freshBeacon(asks, 600, 600, 600)).send)
        assertNull(r.tick(3000, freshBeacon(asks, 600, 3000, 3000)).send)
        assertEquals("the gap ends while still sampled: asks again", Control.RELOAD, r.tick(5600, freshBeacon(asks, 600, 5600, 5600)).send)
        assertNull("no sample for 1.5 s: stale", freshBeacon(asks, 600, 5600, 7101))
        assertNotNull(freshBeacon(asks, 7000, 5600, 7101))
    }

    @Test fun noBeaconSendsOnceAfterFiveSeconds() {
        val r = reducer()
        assertNull(r.tick(4999, null).send)
        assertEquals(Control.SESSION_TOUCH, r.tick(5000, null).send)
        assertNull(r.tick(9000, null).send)
    }

    @Test fun handoffOffIgnoresPads() {
        val r = reducer()
        r.onHandoffSetting(false, 0)
        r.onPads(1, 100)
        assertFalse(r.tick(2000, null).changed)
        assertEquals(SessionMode.TOUCH, r.mode)
    }

    @Test fun handoffOffWhilePadReverts() {
        val r = reducer()
        r.onPads(1, 0)
        r.tick(700, null)
        r.onHandoffSetting(false, 1000)
        assertTrue(r.tick(1700, null).changed)
        assertEquals(SessionMode.TOUCH, r.mode)
    }

    @Test fun explicitModeIsImmediateAndIgnoresPads() {
        val r = reducer()
        val desk = r.onUiMode(UiMode.DESKTOP, 100)
        assertTrue(desk.changed)
        assertEquals(Control.SESSION_DESKTOP, desk.send)
        assertEquals(SessionMode.DESKTOP, r.mode)
        assertFalse(r.onPads(1, 200).changed)
        assertFalse(r.tick(2000, null).changed)
        assertEquals(SessionMode.DESKTOP, r.mode)

        assertEquals(Control.SESSION_TOUCH, r.onUiMode(UiMode.TOUCH, 2100).send)
        assertFalse(r.tick(4000, null).changed)
        assertEquals(SessionMode.TOUCH, r.mode)

        assertEquals(Control.SESSION_PAD, r.onUiMode(UiMode.PAD, 4100).send)
        assertFalse(r.onUiMode(UiMode.PAD, 4200).changed)
    }

    @Test fun autoFollowsPadsAgainImmediately() {
        val r = reducer()
        r.onUiMode(UiMode.TOUCH, 0)
        r.onPads(1, 100)
        val auto = r.onUiMode(UiMode.AUTO, 200)
        assertTrue(auto.changed)
        assertEquals(SessionMode.PAD, r.mode)
    }

    @Test fun desktopReconcilesLikePad() {
        val r = reducer()
        r.onUiMode(UiMode.DESKTOP, 0)
        assertNull(r.tick(1500, beacon(false)).send)
        assertEquals(Control.SESSION_DESKTOP, r.tick(1600, beacon(true)).send)
    }

    @Test fun controlVisibilityPerMode() {
        val b = BeaconState(0)
        listOf("stick", "key:JUMP", "latch", "mic").forEach { assertTrue(WowTouchLayer.shown(it, SessionMode.TOUCH, b, padVoice = false)) }
        listOf("stick", "key:JUMP", "key:USE", "latch").forEach { id ->
            SessionMode.entries.filter { it != SessionMode.TOUCH }.forEach { assertFalse(WowTouchLayer.shown(id, it, b, padVoice = true)) }
        }
        assertTrue(WowTouchLayer.shown("mic", SessionMode.PAD, b, padVoice = true))
        assertFalse(WowTouchLayer.shown("mic", SessionMode.PAD, b, padVoice = false))
        assertTrue(WowTouchLayer.shown("mic", SessionMode.DESKTOP, b, padVoice = false))
        assertFalse(WowTouchLayer.shown("mic", SessionMode.DESKTOP, BeaconState(1 shl 1), padVoice = true))
        assertFalse(WowTouchLayer.shown("mic", SessionMode.TOUCH, null, padVoice = true))

        assertTrue(WowTouchLayer.followsTyping(SessionMode.TOUCH, padKeyboard = false))
        assertFalse(WowTouchLayer.followsTyping(SessionMode.DESKTOP, padKeyboard = false))
        assertFalse(WowTouchLayer.followsTyping(SessionMode.DESKTOP, padKeyboard = true))
        assertTrue(WowTouchLayer.followsTyping(SessionMode.PAD, padKeyboard = true))
        assertFalse(WowTouchLayer.followsTyping(SessionMode.PAD, padKeyboard = false))
        assertFalse(WowTouchLayer.followsTyping(SessionMode.TOUCH, padKeyboard = true, hardwareKeyboard = true))
        assertFalse(WowTouchLayer.followsTyping(SessionMode.PAD, padKeyboard = true, hardwareKeyboard = true))
        assertTrue(WowTouchLayer.hardwareKeyboardConnected(Configuration.KEYBOARD_QWERTY, Configuration.HARDKEYBOARDHIDDEN_NO))
        assertFalse(WowTouchLayer.hardwareKeyboardConnected(Configuration.KEYBOARD_QWERTY, Configuration.HARDKEYBOARDHIDDEN_YES))
        assertFalse(WowTouchLayer.hardwareKeyboardConnected(Configuration.KEYBOARD_NOKEYS, Configuration.HARDKEYBOARDHIDDEN_NO))
    }

    @Test fun physicalCtrlShiftChordIsSwallowed() {
        val keys = intArrayOf(
            KeyEvent.KEYCODE_SLASH, KeyEvent.KEYCODE_SEMICOLON, KeyEvent.KEYCODE_APOSTROPHE, KeyEvent.KEYCODE_COMMA,
            KeyEvent.KEYCODE_PERIOD, KeyEvent.KEYCODE_LEFT_BRACKET, KeyEvent.KEYCODE_RIGHT_BRACKET, KeyEvent.KEYCODE_BACKSLASH,
        )
        keys.forEach { assertTrue(WowTouchLayer.swallowsAddonChord(chord(it))) }
        assertFalse(WowTouchLayer.swallowsAddonChord(chord(KeyEvent.KEYCODE_A)))
        assertFalse(WowTouchLayer.swallowsAddonChord(chord(KeyEvent.KEYCODE_SEMICOLON, ctrl = false)))
        assertFalse(WowTouchLayer.swallowsAddonChord(chord(KeyEvent.KEYCODE_SEMICOLON, shift = false)))
        assertFalse(WowTouchLayer.swallowsAddonChord(chord(KeyEvent.KEYCODE_SEMICOLON, virtual = true)))
        assertFalse(WowTouchLayer.swallowsAddonChord(chord(KeyEvent.KEYCODE_SEMICOLON, deviceId = -1)))
        assertFalse(WowTouchLayer.swallowsAddonChord(chord(KeyEvent.KEYCODE_SEMICOLON, keyboard = false)))
    }

    private fun chord(
        keyCode: Int,
        keyboard: Boolean = true,
        deviceId: Int = 7,
        virtual: Boolean = false,
        ctrl: Boolean = true,
        shift: Boolean = true,
    ) = WowTouchLayer.AddonChord(keyboard, deviceId, virtual, ctrl, shift, keyCode)

    @Test fun briefDropWhileOnPadKeepsPad() {
        val r = SessionReducer(0).also { it.onPads(1, 0) }
        assertEquals(SessionMode.PAD, r.mode)
        r.onPads(0, 1000)
        r.onPads(1, 1400)
        assertFalse(r.tick(3000, null).changed)
        assertEquals(SessionMode.PAD, r.mode)
    }

    @Test fun cursorLayerStaysInEveryMode() {
        listOf(BeaconState(0), null).forEach { b ->
            assertTrue(WowTouchLayer.shown("cursor", SessionMode.TOUCH, b, padVoice = false))
            assertTrue(WowTouchLayer.shown("cursor", SessionMode.DESKTOP, b, padVoice = false))
            assertTrue(WowTouchLayer.shown("cursor", SessionMode.PAD, b, padVoice = false))
        }
    }

    @Test fun stickReachesPadOnlyOnTouch() {
        assertTrue(stickReachesPad(SessionMode.TOUCH, enabled = true, 0.5f, 0f))
        listOf(SessionMode.PAD, SessionMode.DESKTOP).forEach { assertFalse(stickReachesPad(it, enabled = true, 0.5f, 0f)) }
        assertFalse(stickReachesPad(SessionMode.TOUCH, enabled = false, 0f, 1f))
        SessionMode.entries.forEach { assertTrue(stickReachesPad(it, enabled = false, 0f, 0f)) }
    }

    /** Replays stick pushes and device rescans against pad slot 0 and counts what the game would announce. */
    private fun announcements(events: List<String>, slot: (TouchPadClaim) -> Boolean): Pair<Int, Int> {
        val claim = TouchPadClaim()
        var connected = false
        var (on, off) = 0 to 0
        fun set(next: Boolean) { if (next && !connected) on++ else if (!next && connected) off++; connected = next }
        events.forEach { event ->
            when (event) {
                "push" -> { claim.onStick(0.6f, 0f); set(true) }
                "release" -> claim.onStick(0f, 0f)
                "rescan" -> set(slot(claim))
            }
        }
        return on to off
    }

    @Test fun touchPadConnectsOnceAndSurvivesRescans() {
        val play = listOf("rescan", "release", "push", "release", "rescan", "push", "release", "rescan", "rescan", "push")
        assertEquals(3 to 2, announcements(play) { false })
        assertEquals(1 to 0, announcements(play) { it.slotConnected(physical = false, overlayPad = false) })
    }

    @Test fun touchPadClaimNeedsARealPush() {
        val claim = TouchPadClaim()
        claim.onStick(0f, 0f)
        assertFalse(claim.claimed)
        assertFalse(claim.slotConnected(physical = false, overlayPad = false))
        assertTrue(claim.slotConnected(physical = true, overlayPad = false))
        assertTrue(claim.slotConnected(physical = false, overlayPad = true))
        claim.onStick(0f, -0.2f)
        assertTrue(claim.claimed)
        claim.onStick(0f, 0f)
        assertTrue(claim.slotConnected(physical = false, overlayPad = false))
    }

    @Test fun controlKeysMatchControlLua() {
        val lua = listOf("src/main", "app/src/main").map { java.io.File(it, "assets/wow/addons/ForeverGo/Control.lua") }.first { it.isFile }.readText()
        val names = mapOf(';' to "SEMICOLON", '\'' to "APOSTROPHE", ',' to "COMMA", '.' to "PERIOD", '/' to "SLASH", '[' to "BRACKET_LEFT", ']' to "BRACKET_RIGHT", '\\' to "BACKSLASH", '=' to "EQUAL", '-' to "MINUS", '`' to "GRAVE")
        val keys = Regex("""(\w+) = "CTRL-SHIFT-(\\\\|F\d+|.)"""").findAll(lua).associate { it.groupValues[1] to "KEY_" + it.groupValues[2].let { key -> key.takeIf { it.length > 1 && it[0] == 'F' } ?: names.getValue(key.last()) } }
        assertEquals(keys, Control.entries.associate { it.name to it.key.name })
    }

    @Test
    fun padReplugIsRateLimitedAndCapped() {
        val r = PadReplug()
        assertFalse("no drop, no re-plug", r.due(false, 0))
        assertTrue(r.due(true, 1000))
        assertFalse("5 s apart", r.due(true, 1000 + PadReplug.GAP_MS - 1))
        assertTrue(r.due(true, 1000 + PadReplug.GAP_MS))
        assertTrue(r.due(true, 1000 + 2 * PadReplug.GAP_MS))
        assertFalse("three tries, then it stops", r.due(true, 1000 + 9 * PadReplug.GAP_MS))
        assertFalse(r.due(false, 1000 + 10 * PadReplug.GAP_MS))
        assertTrue("a listed pad resets the count", r.due(true, 1000 + 11 * PadReplug.GAP_MS))
    }

    @Test
    fun beaconChangeLogsOnlyTheTrackedFlags() {
        val session = BeaconState(1)
        assertEquals("beacon back: session", beaconChange(null, session))
        assertEquals("beacon session -> session+noPad", beaconChange(session, BeaconState(1 or (1 shl 8))))
        assertNull("a press flip is not logged", beaconChange(session, BeaconState(1 or (1 shl 22))))
        assertEquals("beacon gone", beaconChange(session, null))
    }
}
