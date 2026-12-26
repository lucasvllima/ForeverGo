package app.gamenative.wow.touch

import android.app.Activity
import android.app.Application
import android.os.Looper
import android.os.SystemClock
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.core.view.children
import app.gamenative.wow.touch.Opener.BUTTON
import app.gamenative.wow.touch.Opener.FOUR
import app.gamenative.wow.touch.Opener.NONE
import app.gamenative.wow.touch.Opener.THREE
import app.gamenative.wow.touch.Opener.TWO
import com.winlator.xserver.ScreenInfo
import com.winlator.xserver.XServer
import io.mockk.mockk
import java.time.Duration
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(application = Application::class, sdk = [34])
class OpenersTest {
    private val app = RuntimeEnvironment.getApplication()
    private var keyboards = 0
    private var menus = 0

    @Before fun clean() {
        app.getSharedPreferences("wow_settings", 0).edit().clear().commit()
    }

    @After fun release() {
        TouchSession.detach()
        BeaconReader.disarm()
    }

    @Test fun withoutAChoiceNothingChanges() {
        assertEquals(Openers(THREE, FOUR), Openers.load(app))
        assertEquals(mapOf(3 to Out.Keyboard, 4 to Out.QuickMenu), Openers.load(app).taps)
    }

    @Test fun aKeyboardSwitchedOffBeforeTheUpdateStaysOff() {
        TouchSettings.set(app, TouchOption.KB_SWIPE, false)
        assertEquals(Openers(NONE, FOUR), Openers.load(app))
    }

    @Test fun everyPickFromEveryPairIsValidAndSurvivesARestart() {
        val pairs = Opener.entries.flatMap { k -> Opener.entries.map { Openers(k, it) } }.filter { (k, m) -> k != m || k.fingers == 0 }
        for (from in pairs) for (next in Opener.entries) {
            for ((picked, own) in listOf(from.pickKeyboard(next).let { it to it.keyboard }, from.pickMenu(next).let { it to it.menu })) {
                val (keyboard, menu) = picked
                assertEquals("$from, $next", next, own)
                assertFalse("$from, $next: same tap", keyboard == menu && keyboard.fingers > 0)
                Openers.save(app, picked)
                assertEquals(picked, Openers.load(app))
                assertEquals(keyboard != NONE, TouchSettings.bool(app, TouchOption.KB_SWIPE))
            }
        }
    }

    @Test fun aTakenTapSwaps() {
        assertEquals(Openers(FOUR, THREE), Openers().pickKeyboard(FOUR))
        assertEquals(Openers(FOUR, THREE), Openers().pickMenu(THREE))
        assertEquals(Openers(THREE, BUTTON), Openers(BUTTON, THREE).pickKeyboard(THREE))
        assertEquals("both may have a button", Openers(BUTTON, BUTTON), Openers(BUTTON, TWO).pickMenu(BUTTON))
        assertEquals("a swap never switches the other one off", Openers(FOUR, THREE), Openers(NONE, FOUR).pickKeyboard(FOUR))
        assertEquals(Openers(FOUR, THREE), Openers(THREE, NONE).pickMenu(THREE))
    }

    @Test fun brokenSavedValuesBecomeAValidPair() {
        assertEquals(Openers(THREE, FOUR), Openers.of(true, "x", "y"))
        assertEquals(Openers(FOUR, THREE), Openers.of(true, "three", "three"))
        assertEquals("switched on again by an older version", Openers(FOUR, THREE), Openers.of(true, "none", "three"))
    }

    private fun layer(): ViewGroup {
        val xServer = mockk<XServer>(relaxed = true)
        XServer::class.java.getField("screenInfo").apply { isAccessible = true }.set(xServer, ScreenInfo(1280, 720))
        // In a window, so taps and long presses are posted as in the game.
        val host = FrameLayout(app)
        Robolectric.buildActivity(Activity::class.java).setup().get().setContentView(host, FrameLayout.LayoutParams(W, H))
        WowTouchLayer.attach(host, xServer, mockk(relaxed = true), { keyboards++ }, {}, {}, { menus++ })
        return (WowTouchLayer.root as ViewGroup).also(::layOut)
    }

    private fun layOut(layer: ViewGroup) {
        layer.measure(View.MeasureSpec.makeMeasureSpec(W, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(H, View.MeasureSpec.EXACTLY))
        layer.layout(0, 0, W, H)
    }

    private fun touch(layer: ViewGroup, action: Int, x: Float, y: Float) {
        val now = SystemClock.uptimeMillis()
        MotionEvent.obtain(now, now, action, x, y, 0).also(layer::dispatchTouchEvent).recycle()
    }

    private fun tap(layer: ViewGroup, view: View) {
        val (x, y) = (view.left + view.right) / 2f to (view.top + view.bottom) / 2f
        touch(layer, MotionEvent.ACTION_DOWN, x, y)
        touch(layer, MotionEvent.ACTION_UP, x, y)
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(200))
    }

    @Test fun buttonsFollowTheChoiceWhileTheGameRunsAndOpen() {
        val layer = layer()
        val (keyboard, menu) = layer.children.filterIsInstance<OpenerButton>().toList()
        assertEquals(listOf(View.GONE, View.GONE), listOf(keyboard.visibility, menu.visibility))

        Openers.save(app, Openers(BUTTON, BUTTON))
        assertEquals("no beacon: also at login", listOf(View.VISIBLE, View.VISIBLE), listOf(keyboard.visibility, menu.visibility))
        layOut(layer)
        assertTrue("side by side", keyboard.right <= menu.left && menu.right <= W)

        tap(layer, keyboard)
        assertEquals(1 to 0, keyboards to menus)
        tap(layer, menu)
        assertEquals(1 to 1, keyboards to menus)

        Openers.save(app, Openers())
        assertEquals(listOf(View.GONE, View.GONE), listOf(keyboard.visibility, menu.visibility))
    }

    /** In dp, as Robolectric's screen has 1 px per dp. 37.6 is the inset of a phone where the two lay on top of each other. */
    @Test fun defaultPlacesKeepTheirGapInsideAnySafeArea() {
        val (keyboard, menu) = listOf(false, true).map { OpenerButton(app, it) {} }
        for (side in listOf(0f, 20f, 37.6f, 60f)) for (corner in listOf(0f, 40f)) {
            val safe = SafeArea(side, corner)
            listOf(keyboard, menu).forEach { it.place(832, 384, safe) }
            assertEquals("$safe", 8f, (menu.left - keyboard.right).toFloat(), 1f)
            assertTrue("$safe", keyboard.left >= side && menu.right <= 832 - side)
        }
    }

    @Test fun aSavedPlaceIgnoresTheSafeArea() {
        app.getSharedPreferences("wow_settings", 0).edit().putFloat("touch_menuButtonX", 0.97f).putFloat("touch_menuButtonY", 0.5f).commit()
        val menu = OpenerButton(app, true) {}
        val places = listOf(SafeArea(), SafeArea(37.6f, 40f)).map { safe -> menu.place(832, 384, safe).let { menu.left to menu.top } }
        assertEquals(listOf(790 to 175, 790 to 175), places)
    }

    @Test fun holdingAButtonMovesItAndKeepsThePlaceWithoutOpening() {
        Openers.save(app, Openers(THREE, BUTTON))
        val layer = layer()
        val menu = layer.children.filterIsInstance<OpenerButton>().last()
        touch(layer, MotionEvent.ACTION_DOWN, menu.left + 5f, menu.top + 5f)
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(1000))
        touch(layer, MotionEvent.ACTION_MOVE, 400f, 200f)
        touch(layer, MotionEvent.ACTION_UP, 400f, 200f)
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(200))
        assertEquals(0, menus)
        layOut(layer)
        assertEquals(400f, (menu.left + menu.right) / 2f, 1.5f)
        assertEquals(200f, (menu.top + menu.bottom) / 2f, 1.5f)
    }

    @Test fun backOpensTheQuickMenuOnlyWhenItIsTheChoice() {
        layer()
        assertTrue("Escape", TouchSession.onBack())
        Openers.save(app, Openers().pickMenu(NONE))
        assertFalse("the caller opens the Quick Menu", TouchSession.onBack())
    }

    private companion object {
        const val W = 1280
        const val H = 720
    }
}
