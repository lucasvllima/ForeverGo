package app.gamenative.wow.debug

import android.app.Application
import android.os.Looper
import android.view.MotionEvent
import android.view.View
import android.view.View.MeasureSpec
import android.view.ViewGroup
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.core.view.children
import app.gamenative.wow.debug.DevStatus.Light
import app.gamenative.wow.ui.ForeverGoApp
import app.gamenative.wow.ui.TouchTourState
import app.gamenative.wow.ui.installFakeGame
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.ExternalResource
import org.junit.rules.RuleChain
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

private const val LONG_TEXT = "Put the phone down on the table, screen up, and leave it alone until the box turns green again"
private const val LONG_BEFORE = "Comparing ZeroFG against LSFG at 2x in Orgrimmar with the camera turning slowly"

/** Runs with -Pdev only, like the code it tests. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // Real text sizes.
@Config(application = Application::class, sdk = [34])
class DevStatusBoxTest {
    @Test
    fun aLongTextAndTheStepBeforeAreShownInFull() {
        val app = RuntimeEnvironment.getApplication()
        DevStatus.save(app, DevStatus(Light.RED, LONG_TEXT, System.currentTimeMillis(), 3, 8, LONG_BEFORE))
        val box = DevStatusBox(app)
        box.refresh()
        val width = (500 * app.resources.displayMetrics.density).toInt()
        box.measure(MeasureSpec.makeMeasureSpec(width, MeasureSpec.AT_MOST), MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED))

        listOf(LONG_TEXT to box.textLayout!!, "✓ $LONG_BEFORE" to box.beforeLayout!!).forEach { (full, layout) ->
            assertEquals(full, layout.text.toString())
            assertTrue("${layout.lineCount} lines", layout.lineCount > 1)
            (0 until layout.lineCount).forEach { assertEquals(0, layout.getEllipsisCount(it)) }
        }
        val lines = box.textLayout!!.height + box.beforeLayout!!.height
        assertTrue("${box.measuredHeight} px for $lines px of text", box.measuredHeight > lines)
    }
}

/** The owner's phone: 2000 x 923 px. Runs with -Pdev only. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(application = Application::class, sdk = [34], qualifiers = "w838dp-h387dp-land-382dpi")
class DevStatusBoxLauncherTest {
    private val app get() = RuntimeEnvironment.getApplication()
    private val compose = createAndroidComposeRule<ComponentActivity>()

    // The box must be installed before the activity starts, as the app does.
    @get:Rule
    val rules: RuleChain = RuleChain.outerRule(object : ExternalResource() {
        override fun before() {
            DevStatus.save(app, DevStatus(Light.YELLOW, "Paused", System.currentTimeMillis(), 2, 7))
            DevStatusBox.install(app)
            DevStatusBox.spot = null
        }
    }).around(compose)

    private val decor get() = compose.activity.window.decorView as ViewGroup
    private val box get() = decor.children.filterIsInstance<DevStatusBox>().single()

    /** In the box's own px; false when the touch is left to the screen below. */
    private fun touch(action: Int, x: Float, y: Float) = compose.runOnUiThread<Boolean> {
        val event = MotionEvent.obtain(0, 0, action, box.x + x, box.y + y, 0).apply { offsetLocation(-box.x, -box.y) }
        box.dispatchTouchEvent(event)
    }

    private fun drag(fromX: Float, fromY: Float, byX: Float, byY: Float) {
        assertTrue(touch(MotionEvent.ACTION_DOWN, fromX, fromY))
        // The box is under the finger from the first move on, so that is where the finger lifts.
        touch(MotionEvent.ACTION_MOVE, fromX + byX, fromY + byY)
        touch(MotionEvent.ACTION_UP, fromX, fromY)
    }

    @Test
    fun takesNoRoomOnTheLauncher() {
        installFakeGame(app)
        TouchTourState.setDone(app, true)
        compose.setContent { ForeverGoApp(onPreparation = { _, _ -> }, onLaunch = {}) }
        fun places() = compose.onAllNodes(hasClickAction(), useUnmergedTree = true).fetchSemanticsNodes().map { it.boundsInWindow }
        val withBox = places()
        assertTrue(withBox.size > 5)

        DevStatus.save(app, DevStatus(Light.RED, LONG_TEXT, System.currentTimeMillis(), 3, 8, LONG_BEFORE))
        compose.runOnUiThread(DevStatusBox::refreshAll)
        compose.waitForIdle()
        assertEquals("a taller box", withBox, places())

        compose.runOnUiThread { box.visibility = View.GONE }
        compose.waitForIdle()
        assertEquals("no box", withBox, places())
    }

    @Test
    fun isDraggedAndStaysThere() {
        compose.setContent {}
        val (x, y) = box.x to box.y
        val dp = app.resources.displayMetrics.density
        assertEquals((decor.width - box.width) / 2f, x, 1f)

        drag(100 * dp, 10 * dp, -200f, 300f)
        assertEquals(x - 200, box.x, 1f)
        assertEquals(y + 300, box.y, 1f)
        compose.runOnUiThread { DevStatusBox.refreshAll(); box.requestLayout() }
        compose.waitForIdle()
        assertEquals(x - 200, box.x, 1f)

        drag(100 * dp, 10 * dp, 9_000f, 9_000f)
        assertTrue("on the screen", box.x + box.width <= decor.width && box.y + box.height <= decor.height)
    }

    /** What Dev 225 could leave behind, and what ends while the box is on screen. */
    @Test
    fun isGoneWithoutATestAndTakesNoTouches() {
        compose.setContent {}
        val now = System.currentTimeMillis()
        fun check(what: String, shown: Boolean, status: DevStatus?, state: DevTest.State) {
            DevStatus.save(app, status)
            DevTest.save(app, DevTest(state, now - 86_400_000, 2, 7))
            compose.runOnUiThread(DevStatusBox::refreshAll)
            assertEquals(what, if (shown) View.VISIBLE else View.GONE, box.visibility)
        }
        val (red, green) = DevStatus(Light.RED, "Testing", now) to DevStatus(Light.GREEN, "Phone is free", now)
        val (oldRed, oldGreen) = red.copy(atMs = now - 86_400_000) to green.copy(atMs = now - 86_400_000)
        listOf(DevTest.State.RUNNING, DevTest.State.PAUSED).forEach { state ->
            listOf(null, oldRed, oldGreen).forEach { check("$state $it", false, it, state) }
            listOf(red, red.copy(light = Light.YELLOW), green).forEach { check("$state $it", true, it, state) }
        }
        check("ready", true, null, DevTest.State.READY)

        // Nothing sends another status: the box takes itself away, and touches at its place reach the screen.
        check("green", true, green.copy(atMs = System.currentTimeMillis()), DevTest.State.RUNNING)
        val (x, y) = box.x + 20 to box.y + 20
        Thread.sleep(DevStatus.GREEN_SECONDS * 1000)
        shadowOf(Looper.getMainLooper()).idleFor(DevStatus.GREEN_SECONDS, TimeUnit.SECONDS)
        assertEquals(View.GONE, box.visibility)
        var below = false
        compose.runOnUiThread {
            decor.getChildAt(0).setOnTouchListener { _, _ -> true.also { below = true } }
            decor.dispatchTouchEvent(MotionEvent.obtain(0, 0, MotionEvent.ACTION_DOWN, x, y, 0))
        }
        assertTrue("the screen under it", below)
    }

    @Test
    fun onlyATapOfTheSquarePausesAndTouchesBesideItGoThrough() {
        compose.setContent {}
        val dp = app.resources.displayMetrics.density
        val square = box.width - 20 * dp
        drag(square, 20 * dp, 50f, 200f)
        assertTrue("a drag by the square", DevTest.load(app).isRunning)

        assertTrue(touch(MotionEvent.ACTION_DOWN, square, 20 * dp))
        touch(MotionEvent.ACTION_UP, square, 20 * dp)
        assertFalse(DevTest.load(app).isRunning)

        assertFalse("under the one line of text", touch(MotionEvent.ACTION_DOWN, 100 * dp, 44 * dp))
        assertFalse("between the text and the square", touch(MotionEvent.ACTION_DOWN, box.width - 50 * dp, 10 * dp))
    }
}
