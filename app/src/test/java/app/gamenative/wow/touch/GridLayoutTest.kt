package app.gamenative.wow.touch

import android.app.Application
import android.graphics.RectF
import android.os.Looper
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.core.view.children
import com.winlator.xserver.ScreenInfo
import com.winlator.xserver.XKeycode
import com.winlator.xserver.XServer
import io.mockk.mockk
import io.mockk.verify
import java.time.Duration
import kotlin.math.roundToInt
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

private const val STICK = 0
private const val JUMP = 1
private const val CHAT = 2
private const val SHIFT = 3
private const val CTRL = 4
private const val ALT = 5
private const val MIC = 6

/** The grid's places from the strip to the app's controls and back to the wheel. */
@RunWith(RobolectricTestRunner::class)
@Config(application = Application::class, sdk = [34])
class GridLayoutTest {
    private class Item(val id: Int, val x: Double, val y: Double, val w: Double, val h: Double, val flags: Int = 0)

    private val app = RuntimeEnvironment.getApplication()
    private val xServer = mockk<XServer>(relaxed = true)
    private val items = listOf(
        Item(STICK, 0.0, 0.5, 0.25, 0.5), Item(JUMP, 0.5, 0.5, 0.1, 0.2, 8), Item(CHAT, 0.6, 0.5, 0.1, 0.2),
        Item(SHIFT, 0.3, 0.1, 0.1, 0.2), Item(CTRL, 0.3, 0.3, 0.1, 0.2, 8), Item(ALT, 0.3, 0.5, 0.1, 0.2), Item(MIC, 0.3, 0.7, 0.1, 0.2, 8),
    )

    private fun places(items: List<Item>, gap: Int = 3, opacity: Int = 100): ByteArray {
        val out = mutableListOf(items.size, gap, opacity)
        items.forEach { item -> out += item.id + item.flags; listOf(item.x, item.y, item.w, item.h).forEach { v -> (v * 65535).roundToInt().let { out += it shr 8; out += it and 255 } } }
        return out.map { it.toByte() }.toByteArray()
    }

    private fun message(flags: Int, places: ByteArray = ByteArray(0)) = (byteArrayOf(flags.toByte()) + ByteArray(8) + places).let { it.copyOf((it.size + 11) / 12 * 12) }

    private fun send(items: List<Item>, gap: Int = 3, opacity: Int = 100) = TouchSession.onBeaconUi(BeaconUi.of(message(8, places(items, gap, opacity))))

    private fun wheel() = TouchSession.onBeaconUi(BeaconUi.of(message(0)))

    private fun attach(): ViewGroup {
        WowTouchLayer.attach(FrameLayout(app), xServer, mockk(relaxed = true), {}, {}, {}, {})
        TouchSession.onBeacon(1)
        val root = WowTouchLayer.root as ViewGroup
        // The real answer comes from the renderer, whose native library is not on the test machine.
        root.javaClass.getDeclaredField("fullscreen").apply { isAccessible = true }.set(root, { true })
        return root
    }

    private fun ViewGroup.control(id: String) = children.single { (it.tag as? Placed)?.id == id }

    private fun ViewGroup.place(id: String): List<Int> {
        measure(View.MeasureSpec.makeMeasureSpec(1000, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(500, View.MeasureSpec.EXACTLY))
        layout(0, 0, 1000, 500)
        return control(id).run { listOf(left, top, right, bottom) }
    }

    private fun View.touch(action: Int, x: Float, y: Float, at: Long = 1000) = MotionEvent.obtain(0, at, action, x, y, 0).let { onTouchEvent(it) }

    private fun shown(root: ViewGroup) = root.children.filter { it.visibility == View.VISIBLE }.mapNotNull { (it.tag as? Placed)?.id }.toSet()

    @Before fun setUp() {
        XServer::class.java.getField("screenInfo").apply { isAccessible = true }.set(xServer, ScreenInfo(1000, 500))
        listOf(TouchOption.STICK, TouchOption.MIC, TouchOption.MOD_LATCH, TouchOption.KEY_BUTTONS).forEach { TouchSettings.set(app, it, true) }
    }

    @After fun tearDown() {
        TouchSession.detach()
        BeaconReader.disarm()
    }

    @Test fun readsEveryField() {
        val ui = BeaconUi.of(message(8, places(items, gap = 12, opacity = 20)))
        assertTrue(ui.grid)
        val (_, gap, opacity, places) = ui.places!!
        assertEquals(12 to 20, gap to opacity)
        assertEquals(setOf("stick", "key:JUMP", "key:CHAT", "latch:SHIFT", "latch:CTRL", "latch:ALT", "mic"), places.keys)
        assertTrue(places["key:JUMP"]!!.square)
        assertFalse(places["key:CHAT"]!!.square)
        assertEquals(0.25f, places["stick"]!!.box!!.right, 1e-4f)
        assertEquals(1f, places["stick"]!!.box!!.bottom, 1e-4f)
        assertEquals("saved and read back", ui.places, GridLayout.ofHex(ui.places!!.hex))
        assertNull("hidden", GridLayout.of(places(listOf(Item(MIC, 0.0, 0.0, 0.0, 0.0, 16))))!!.places["mic"]!!.box)
    }

    @Test fun badGapAndOpacityAreTheDefaults() {
        for ((gap, opacity) in listOf(13 to 19, 255 to 101)) GridLayout.of(places(items, gap, opacity))!!.let { assertEquals(3 to 100, it.gap to it.opacity) }
    }

    @Test fun damagedPlacesAreRefused() {
        val good = places(items)
        val bad = mapOf(
            "empty" to ByteArray(0), "no controls" to places(emptyList()), "cut short" to good.copyOf(good.size - 1),
            "off the right edge" to places(listOf(Item(JUMP, 0.95, 0.5, 0.1, 0.2))), "off the bottom" to places(listOf(Item(JUMP, 0.5, 0.9, 0.1, 0.2))),
            "no width" to places(listOf(Item(JUMP, 0.5, 0.5, 0.0, 0.2))), "unknown control" to places(listOf(Item(7, 0.5, 0.5, 0.1, 0.2))),
            "unknown flag" to places(listOf(Item(JUMP, 0.5, 0.5, 0.1, 0.2, 32))), "twice" to places(listOf(items[1], items[1])),
        )
        bad.forEach { (name, bytes) -> assertNull(name, GridLayout.of(bytes)) }
        assertNull(GridLayout.ofHex("zz"))
    }

    @Test fun olderMessagesHaveNoGrid() {
        for (flags in 0..7) BeaconUi.of(message(flags, places(items))).let { assertFalse(it.grid); assertNull(it.places) }
    }

    @Test fun controlsFollowTheGridAndReturnToTheWheel() {
        val root = attach()
        val ids = listOf("stick", "key:JUMP", "key:CHAT", "latch", "mic")
        val before = ids.map { root.place(it) }
        val visible = shown(root)
        val saved = TouchLayoutStore.load(app, TouchLayoutStore.profile())

        send(items, opacity = 60)
        assertEquals(listOf(0, 250, 250, 500), root.place("stick"))
        assertEquals(listOf(500, 250, 600, 350), root.place("key:JUMP"))
        assertEquals(listOf(300, 150, 400, 250), root.place("latch:CTRL"))
        assertEquals(setOf("stick", "key:JUMP", "key:CHAT", "latch:SHIFT", "latch:CTRL", "latch:ALT", "mic"), shown(root))
        assertEquals(0.6f, root.control("stick").alpha, 0f)
        assertTrue((root.control("key:JUMP") as GridControl).look!!.square)

        TouchSession.onBeaconUi(BeaconUi.of(message(8, places(listOf(Item(7, 0.5, 0.5, 0.1, 0.2))))))
        assertEquals("damaged places change nothing", listOf(500, 250, 600, 350), root.place("key:JUMP"))
        TouchSession.onBeaconUi(null)
        assertEquals("nor does a loading screen", listOf(500, 250, 600, 350), root.place("key:JUMP"))

        wheel()
        assertEquals(before, ids.map { root.place(it) })
        assertEquals(visible, shown(root))
        assertEquals(1f, root.control("stick").alpha, 0f)
        assertNull((root.control("key:JUMP") as GridControl).look)
        assertEquals("the wheel's places were never written", saved, TouchLayoutStore.load(app, TouchLayoutStore.profile()))
    }

    @Test fun lastPlacesHoldBeforeTheFirstMessage() {
        attach()
        send(items)
        TouchSession.detach()
        assertEquals(listOf(500, 250, 600, 350), attach().place("key:JUMP"))

        wheel()
        TouchSession.detach()
        val root = attach()
        assertFalse("latch:SHIFT" in shown(root))
        // Active again, its places still on their way.
        TouchSession.onBeaconUi(BeaconUi.of(message(8)))
        assertEquals(listOf(500, 250, 600, 350), root.place("key:JUMP"))
    }

    @Test fun aControlHiddenOnTheWheelCanShowOnTheGrid() {
        val profile = TouchLayoutStore.profile()
        TouchLayoutStore.save(app, profile, TouchLayoutStore.load(app, profile).let { l -> l.copy(elements = l.elements.map { if (it.id == "key:CHAT") it.copy(visible = false) else it }) })
        val root = attach()
        assertFalse("key:CHAT" in shown(root))
        send(items)
        assertTrue("key:CHAT" in shown(root))
        send(items.filter { it.id != CHAT })
        assertFalse("left out of the grid", "key:CHAT" in shown(root))
    }

    @Test fun aHeldJumpIsReleasedWhenItMoves() {
        val root = attach()
        send(items)
        root.place("key:JUMP")
        val jump = root.control("key:JUMP")
        jump.touch(MotionEvent.ACTION_DOWN, 5f, 5f)
        verify(exactly = 0) { xServer.injectKeyRelease(XKeycode.KEY_SPACE) }
        send(items.map { if (it.id == CHAT) Item(CHAT, 0.7, 0.5, 0.1, 0.2) else it })
        verify(exactly = 0) { xServer.injectKeyRelease(XKeycode.KEY_SPACE) }
        send(items.map { if (it.id == JUMP) Item(JUMP, 0.8, 0.5, 0.1, 0.2) else it })
        verify(exactly = 1) { xServer.injectKeyRelease(XKeycode.KEY_SPACE) }
        jump.touch(MotionEvent.ACTION_UP, 5f, 5f)
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(1))
        verify(exactly = 1) { xServer.injectKeyPress(XKeycode.KEY_SPACE) }
    }

    @Test fun aHiddenModifierLetsGoOfItsLatch() {
        val root = attach()
        send(items)
        root.place("latch:SHIFT")
        val shift = root.control("latch:SHIFT")
        // The corner of a place on the grid reacts, round or square.
        shift.touch(MotionEvent.ACTION_DOWN, 1f, 1f)
        shift.touch(MotionEvent.ACTION_UP, 1f, 1f)
        verify(exactly = 1) { xServer.injectKeyPress(XKeycode.KEY_SHIFT_L) }
        verify(exactly = 0) { xServer.injectKeyRelease(XKeycode.KEY_SHIFT_L) }

        val ctrl = root.control("latch:CTRL")
        ctrl.touch(MotionEvent.ACTION_DOWN, 50f, 50f)
        // A window opens: the addon hides the modifiers.
        send(items.map { if (it.id in listOf(SHIFT, CTRL, ALT)) Item(it.id, 0.0, 0.0, 0.0, 0.0, it.flags + 16) else it })
        assertFalse("latch:SHIFT" in shown(root))
        verify(exactly = 1) { xServer.injectKeyRelease(XKeycode.KEY_SHIFT_L) }
        ctrl.touch(MotionEvent.ACTION_UP, 50f, 50f)
        verify(exactly = 0) { xServer.injectKeyPress(XKeycode.KEY_CTRL_L) }
    }

    @Test fun aLatchedModifierStaysLatchedThroughAMove() {
        val root = attach()
        send(items)
        root.place("latch:SHIFT")
        val (shift, ctrl) = root.control("latch:SHIFT") to root.control("latch:CTRL")
        shift.touch(MotionEvent.ACTION_DOWN, 50f, 50f)
        shift.touch(MotionEvent.ACTION_UP, 50f, 50f)
        ctrl.touch(MotionEvent.ACTION_DOWN, 50f, 50f)

        // A window opens: the addon moves the modifiers to the left edge.
        TouchSession.onBeacon(3)
        send(items.map { if (it.id in listOf(SHIFT, CTRL, ALT)) Item(it.id, 0.0, it.y, it.w, it.h, it.flags) else it })
        assertEquals(listOf(0, 50, 100, 150), root.place("latch:SHIFT"))
        assertTrue("latch:SHIFT" in shown(root))
        verify(exactly = 0) { xServer.injectKeyRelease(XKeycode.KEY_SHIFT_L) }
        ctrl.touch(MotionEvent.ACTION_UP, 50f, 50f)
        verify(exactly = 0) { xServer.injectKeyPress(XKeycode.KEY_CTRL_L) }

        shift.touch(MotionEvent.ACTION_DOWN, 50f, 50f, at = 5000)
        shift.touch(MotionEvent.ACTION_UP, 50f, 50f, at = 5000)
        verify(exactly = 1) { xServer.injectKeyRelease(XKeycode.KEY_SHIFT_L) }
    }

    /** Whether a tap 3 dp above Jump gets past the app's controls, to the game and its own buttons. */
    private fun tapNextToJumpReachesTheGame(root: ViewGroup): Boolean {
        val (left, top, right) = root.place("key:JUMP")
        var reached = false
        root.children.single { it is CursorGestureView }.setOnTouchListener { _, _ -> true.also { reached = true } }
        for (action in listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP)) {
            root.dispatchTouchEvent(MotionEvent.obtain(0, 0, action, (left + right) / 2f, top - 3 * app.resources.displayMetrics.density, 0))
        }
        return reached
    }

    @Test fun theGuardAroundControlsIsOnlyTheWheels() {
        val root = attach()
        assertFalse("wheel", tapNextToJumpReachesTheGame(root))
        send(items)
        assertTrue("grid", tapNextToJumpReachesTheGame(root))
        wheel()
        assertFalse("wheel again", tapNextToJumpReachesTheGame(root))
    }

    @Test fun aMovedStickIsCentredAndItsLiftIsNoClick() {
        val sink = mockk<TouchSink>(relaxed = true)
        val stick = MoveStickView(app, sink).apply { look = GridLook(square = true, gapPx = 9f, alpha = 1f); layout(0, 0, 400, 300) }
        stick.touch(MotionEvent.ACTION_DOWN, 200f, 150f, at = 0)
        stick.touch(MotionEvent.ACTION_MOVE, 200f, 30f, at = 50)
        // The ring's radius is 0.4 of the shorter side: 120 px is full tilt.
        verify { sink.leftStick(0f, 1f) }
        stick.touch(MotionEvent.ACTION_CANCEL, 0f, 0f, at = 60)
        verify(exactly = 1) { sink.leftStick(0f, 0f) }
        stick.touch(MotionEvent.ACTION_MOVE, 200f, 30f, at = 70)
        stick.touch(MotionEvent.ACTION_UP, 200f, 150f, at = 80)
        verify(exactly = 1) { sink.leftStick(0f, 1f) }
        verify(exactly = 0) { sink.clickAt(any(), any(), any()) }
    }

    @Test fun windowDoesNotStopAStickThatStays() {
        val root = attach()
        send(items)
        root.place("stick")
        val stick = root.control("stick")
        stick.touch(MotionEvent.ACTION_DOWN, 100f, 100f)
        send(items.map { if (it.id == SHIFT) Item(SHIFT, 0.0, 0.0, 0.0, 0.0, 16) else it })
        assertTrue("still held", MoveStickView::class.java.getDeclaredField("pointerId").apply { isAccessible = true }.getInt(stick) >= 0)
        send(items.map { if (it.id == STICK) Item(STICK, 0.0, 0.4, 0.25, 0.5) else it })
        assertEquals("moved: let go", -1, MoveStickView::class.java.getDeclaredField("pointerId").apply { isAccessible = true }.getInt(stick))
    }

    @Test fun wheelModifiersStillReactOnlyInTheirCircles() {
        val latch = attach().also { it.place("latch") }.control("latch")
        assertFalse(latch.touch(MotionEvent.ACTION_DOWN, 0f, 0f))
        assertTrue(latch.touch(MotionEvent.ACTION_DOWN, latch.width / 2f, latch.width / 2f))
    }

    @Test fun theGapShrinksTheDrawingByAtMostAFifth() {
        val face = RectF()
        GridLook(square = true, gapPx = 10f, alpha = 1f).face(100, 200, face)
        assertEquals(RectF(5f, 5f, 95f, 195f), face)
        GridLook(square = true, gapPx = 90f, alpha = 1f).face(100, 200, face)
        assertEquals(RectF(20f, 20f, 80f, 180f), face)
    }

    @Test fun readerKeepsThePlacesThroughTheShortMessages() {
        BeaconReader.reset()
        val long = message(8, places(items))
        val parts = long.toList().chunked(12)
        fun cells(seq: Int, index: Int, count: Int, payload: List<Byte>): IntArray {
            val bytes = mutableListOf(0x47, 2, seq, index * 16 + count) + payload.map { it.toInt() and 255 }
            var (a, b) = 0 to 0
            bytes.forEach { a = (a + it) % 255; b = (b + a) % 255 }
            val bits = (bytes + b + a).flatMap { x -> (7 downTo 0).map { x shr it and 1 } }
            return bits.chunked(3).map { (r, g, bl) -> r * 4 + g * 2 + bl }.toIntArray()
        }
        fun feed(cells: IntArray): Boolean {
            val field = BeaconReader::class.java.getDeclaredField("stripCells").apply { isAccessible = true }
            cells.copyInto(field.get(BeaconReader) as IntArray)
            return BeaconReader.stripStep(true, 0)
        }
        fun pending() = BeaconReader::class.java.getDeclaredField("pendingUi").apply { isAccessible = true }.get(BeaconReader) as BeaconUi
        parts.dropLast(1).forEachIndexed { i, part -> assertFalse("part $i is not enough", feed(cells(1, i, parts.size, part))) }
        assertTrue(feed(cells(1, parts.lastIndex, parts.size, parts.last())))
        assertNotNull(pending().places)
        assertFalse("the short message after it says nothing new", feed(cells(2, 0, 1, message(8).toList())))
        assertNotNull(pending().places)
        assertTrue("wheel", feed(cells(3, 0, 1, message(0).toList())))
        assertNull(pending().places)
        assertArrayEquals(long, parts.flatten().toByteArray())
        BeaconReader.reset()
    }
}
