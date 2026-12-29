package app.gamenative.wow.touch

import com.winlator.inputcontrols.GamepadState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class VirtualPadTest {

    @Test
    fun `virtual pad maps to PAD session mode regardless of physical pads`() {
        assertEquals(SessionMode.PAD, sessionMode(UiMode.VIRTUAL_PAD, handoff = false, pads = 0))
        assertEquals(SessionMode.PAD, sessionMode(UiMode.VIRTUAL_PAD, handoff = true, pads = 0))
        assertEquals(SessionMode.PAD, sessionMode(UiMode.VIRTUAL_PAD, handoff = true, pads = 1))
    }

    @Test
    fun `portrait phone splits top landscape game and bottom virtual pad`() {
        val b = VirtualPadLayout.computeBounds(w = 1080, h = 2400, density = 3f)
        assertTrue(b.split)
        assertEquals(b.gameBottom, b.deckTop)
        // Top viewport stays landscape (>= 1.25:1) and leaves plenty of room for the controller below.
        assertTrue(b.gameBottom <= (1080 * 0.80f).toInt() + 1)
        assertTrue(2400 - b.deckTop >= 600)
    }

    @Test
    fun `unfolded galaxy fold splits in both portrait and landscape`() {
        val portrait = VirtualPadLayout.computeBounds(w = 1968, h = 2184, density = 3f)
        assertTrue(portrait.split)
        assertEquals(portrait.gameBottom, portrait.deckTop)
        assertTrue(portrait.gameBottom in 850..1050)

        val landscape = VirtualPadLayout.computeBounds(w = 2184, h = 1968, density = 3f)
        assertTrue(landscape.split)
        assertEquals(landscape.gameBottom, landscape.deckTop)
        assertTrue(landscape.gameBottom in 890..1000)
        // Top aspect stays within largestScreenSize's 2.5:1 cap.
        assertTrue(2184f / landscape.gameBottom <= 2.5f)
    }

    @Test
    fun `half-folded horizontal hinge aligns game above and pad below crease`() {
        val b = VirtualPadLayout.computeBounds(w = 2184, h = 1968, density = 3f, hinge = HingeBand(960, 1008))
        assertTrue(b.split)
        assertEquals(960, b.gameBottom)
        assertEquals(1008, b.deckTop)
    }

    @Test
    fun `wide landscape phone defaults to split and respects overlay config`() {
        val split = VirtualPadLayout.computeBounds(w = 2400, h = 1080, density = 3f)
        assertTrue(split.split)
        assertEquals(split.gameBottom, split.deckTop)
        assertTrue(split.gameBottom in 420..560)

        val overlay = VirtualPadLayout.computeBounds(
            w = 2400,
            h = 1080,
            density = 3f,
            config = VirtualPadConfig(wideMode = VirtualPadWideMode.OVERLAY),
        )
        assertFalse(overlay.split)
        assertEquals(1080, overlay.gameBottom)
        assertEquals(0, overlay.deckTop)
    }

    @Test
    fun `custom game height and hinge opt-out are honored`() {
        val tall = VirtualPadLayout.computeBounds(
            w = 1968,
            h = 2184,
            density = 3f,
            config = VirtualPadConfig(gameHeightFraction = 0.58f),
        )
        val compact = VirtualPadLayout.computeBounds(
            w = 1968,
            h = 2184,
            density = 3f,
            config = VirtualPadConfig(gameHeightFraction = 0.38f),
        )
        assertTrue(tall.gameBottom > compact.gameBottom)

        val ignoredHinge = VirtualPadLayout.computeBounds(
            w = 2184,
            h = 1968,
            density = 3f,
            hinge = HingeBand(960, 1008),
            config = VirtualPadConfig(followHinge = false, gameHeightFraction = 0.40f),
        )
        assertTrue(ignoredHinge.split)
        assertEquals(ignoredHinge.gameBottom, ignoredHinge.deckTop)
        assertTrue(ignoredHinge.gameBottom < 900)
    }

    @Test
    fun `nintendo ds mode keeps game full screen on foldables and falls back on narrow cover portrait`() {
        val dsConfig = VirtualPadConfig(dsMode = true, gameHeightFraction = 0.50f)

        // Unfolded Galaxy Z Fold landscape (728dp wide) -> DS dual-screen mode!
        val foldLand = VirtualPadLayout.computeBounds(w = 2184, h = 1968, density = 3f, config = dsConfig)
        assertTrue(foldLand.dsMode)
        assertFalse(foldLand.split)
        assertEquals(1968, foldLand.gameBottom)
        assertEquals(984, foldLand.deckTop)

        // Unfolded Galaxy Z Fold Flex hinge -> DS mode snaps deck below crease!
        val foldFlex = VirtualPadLayout.computeBounds(w = 2184, h = 1968, density = 3f, hinge = HingeBand(960, 1008), config = dsConfig)
        assertTrue(foldFlex.dsMode)
        assertFalse(foldFlex.split)
        assertEquals(1968, foldFlex.gameBottom)
        assertEquals(1008, foldFlex.deckTop)

        // Narrow cover screen portrait (360dp wide < 520dp) -> automatically falls back to normal handheld split!
        val coverPortrait = VirtualPadLayout.computeBounds(w = 1080, h = 2520, density = 3f, config = dsConfig)
        assertFalse(coverPortrait.dsMode)
        assertTrue(coverPortrait.split)
        assertEquals(coverPortrait.gameBottom, coverPortrait.deckTop)

        // Login / Character Select (inWorld = false) -> stays in clean top-half split until in world!
        val loginScreen = VirtualPadLayout.computeBounds(w = 2184, h = 1968, density = 3f, config = dsConfig, inWorld = false)
        assertFalse(loginScreen.dsMode)
        assertTrue(loginScreen.split)
        assertEquals(984, loginScreen.gameBottom)
        assertEquals(984, loginScreen.deckTop)
    }

    @Test
    fun `disabling trigger latch clears active latch and prevents tap lock`() {
        val model = VirtualPadModel()
        model.onButtonDown(PadButton.L2, 1000L)
        model.onButtonUp(PadButton.L2, 1100L)
        assertTrue(model.l2Latched)

        model.triggerLatchEnabled = false
        assertFalse(model.l2Latched)

        model.onButtonDown(PadButton.R2, 1200L)
        model.onButtonUp(PadButton.R2, 1280L)
        assertFalse(model.r2Latched)
    }

    @Test
    fun `quick tap latches L2 trigger while hold plus face button releases cleanly`() {
        val model = VirtualPadModel()
        val state = GamepadState()

        // Quick tap on L2 latches it ON.
        model.onButtonDown(PadButton.L2, 1000L)
        model.onButtonUp(PadButton.L2, 1120L)
        assertTrue(model.l2Latched)
        model.writeTo(state)
        assertEquals(1f, state.triggerL, 0.001f)
        assertTrue(state.isPressed(PadButton.L2.index))

        // Second quick tap unlatches L2.
        model.onButtonDown(PadButton.L2, 1300L)
        model.onButtonUp(PadButton.L2, 1400L)
        assertFalse(model.l2Latched)
        model.writeTo(state)
        assertEquals(0f, state.triggerL, 0.001f)
        assertFalse(state.isPressed(PadButton.L2.index))

        // Hold L2 + press A does NOT latch when released.
        model.onButtonDown(PadButton.L2, 2000L)
        model.onButtonDown(PadButton.A, 2050L)
        model.onButtonUp(PadButton.A, 2100L)
        model.onButtonUp(PadButton.L2, 2150L)
        assertFalse(model.l2Latched)
        model.writeTo(state)
        assertEquals(0f, state.triggerL, 0.001f)
    }

    @Test
    fun `dpad and analog sticks encode into GamepadState cleanly and reset`() {
        val model = VirtualPadModel()
        val state = GamepadState()

        model.setDpadVector(0.8f, -0.8f) // Up-Right diagonal
        model.setLeftStick(-0.5f, 0.75f)
        model.setRightStick(1f, -1f)
        model.onButtonDown(PadButton.X, 100L)
        model.onButtonDown(PadButton.MENU, 100L)
        model.writeTo(state)

        assertTrue(state.dpad[0]) // Up
        assertTrue(state.dpad[1]) // Right
        assertFalse(state.dpad[2])
        assertFalse(state.dpad[3])
        assertEquals(-0.5f, state.thumbLX, 0.001f)
        assertEquals(0.75f, state.thumbLY, 0.001f)
        assertEquals(1f, state.thumbRX, 0.001f)
        assertEquals(-1f, state.thumbRY, 0.001f)
        assertTrue(state.isPressed(PadButton.X.index))
        assertTrue(state.isPressed(PadButton.MENU.index))

        model.reset()
        model.writeTo(state)
        assertFalse(state.dpad.any { it })
        assertEquals(0f, state.thumbLX, 0.001f)
        assertEquals(0f, state.thumbRY, 0.001f)
        assertEquals(0.toShort(), state.buttons)
    }
}
