package app.gamenative.wow.debug

import android.Manifest
import android.app.Application
import android.os.Process
import app.gamenative.wow.debug.DevStatus.Light
import app.gamenative.wow.debug.DevTest.State
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowBinder

/** Runs with -Pdev only, like the code it tests. */
@RunWith(RobolectricTestRunner::class)
@Config(application = Application::class, sdk = [34])
class DevTestTest {
    private val app get() = RuntimeEnvironment.getApplication()

    private fun provider(): DevControlProvider {
        ShadowBinder.setCallingUid(Process.SHELL_UID)
        shadowOf(app).grantPermissions(Manifest.permission.DUMP)
        return Robolectric.buildContentProvider(DevControlProvider::class.java).create().get()
    }

    @Test
    fun theButtonPausesWithTheProgressAndPlays() {
        val status = DevStatus(Light.RED, "Comparing ZeroFG", 0, 3, 8)
        val paused = DevTest(State.RUNNING).pressed(5, status)
        assertEquals(DevTest(State.PAUSED, 5, 3, 8), paused)
        assertEquals(DevStatus(Light.YELLOW, DevTest.PAUSED, 5, 3, 8), paused.shown(status.copy(text = "Next", step = 4), 5))
        assertEquals(DevTest(State.RUNNING, 9), paused.pressed(9, status))
        assertEquals(State.RUNNING, DevTest(State.READY).pressed(9, null).state)
    }

    @Test
    fun readyIsYellowAndRunningShowsTheScript() {
        val status = DevStatus(Light.RED, "Waiting", 0)
        assertEquals(status.copy(light = Light.YELLOW), DevTest(State.READY).shown(status, 0))
        assertEquals(DevTest.READY, DevTest(State.READY).shown(null, 0)?.text)
        assertEquals(status, DevTest(State.RUNNING).shown(status, 0))
        assertNull(DevTest(State.RUNNING).shown(null, 0))
        assertNull(DevTest(State.PAUSED).shown(null, 0))
    }

    @Test
    fun scriptsOnlyAskForAGoOrStart() {
        assertEquals(State.READY, DevTest.forScript(" ready", 0).state)
        assertEquals(State.RUNNING, DevTest.forScript("running", 0).state)
        listOf("paused", "RUNNING", "").forEach { assertThrows(it, IllegalArgumentException::class.java) { DevTest.forScript(it, 0) } }
    }

    @Test
    fun providerReadsAndSetsTheTestState() {
        val provider = provider()
        fun call(arg: String? = null) = provider.call("test_state", arg, null)

        assertEquals("running", call().getString("test_state"))
        assertEquals("ready", call("ready").getString("test_state"))
        assertEquals("ready", JSONObject(call().getString("json")!!).getString("test_state"))

        DevTest.press(app, 0)
        assertEquals("running", call().getString("test_state"))
        DevTest.press(app, 0)
        val refused = JSONObject(call("paused").getString("json")!!)
        assertEquals(false, refused.getBoolean("ok"))
        assertEquals("paused", refused.getString("test_state"))
    }

    @Test
    fun aStatusWhilePausedKeepsTheBoxPaused() {
        DevStatus.save(app, DevStatus(Light.RED, "One", 0, 1, 4))
        DevTest.press(app, 0)
        DevStatus.save(app, DevStatus(Light.RED, "Two", 0, 2, 4))

        val test = DevTest.load(app)
        assertEquals(DevStatus(Light.YELLOW, DevTest.PAUSED, 0, 1, 4), test.shown(DevStatus.load(app), 1))
        assertEquals("Two", test.pressed(1, DevStatus.load(app)).shown(DevStatus.load(app), 1)?.text)
    }

    /** `--method status`, whose answer needs the native renderer. */
    private fun report(arg: String) = DevTest.report(app, DevStatus.parse(arg, System.currentTimeMillis(), DevStatus.load(app)))

    private fun later(status: DevStatus, seconds: Int) = status.atMs + seconds * 1000

    @Test
    fun aGreenStatusEndsThePauseAndIsOffAfterTenSeconds() {
        report("red|One")
        DevTest.press(app, 0)
        listOf("red|Two", "yellow|Three", "off").forEach {
            report(it)
            assertEquals(it, State.PAUSED, DevTest.load(app).state)
        }
        report("green|Done")
        assertEquals(State.RUNNING, DevTest.load(app).state)

        val green = DevStatus.load(app)!!
        assertEquals("Done", DevTest.load(app).shown(green, later(green, 9))?.text)
        assertNull(DevStatus.load(app, later(green, 10)))
        assertNull(DevTest.load(app).shown(green, later(green, 10)))
        // The next test starts without the last one's text.
        DevStatus.save(app, green.copy(atMs = green.atMs - 10_000))
        assertNull(DevStatus.load(app))
        report("red|Next")
        assertNull(DevStatus.load(app)!!.before)
    }

    @Test
    fun aGreenStatusDoesNotGiveTheGo() {
        DevTest.save(app, DevTest(State.READY))
        report("green|Done")
        assertEquals(State.READY, DevTest.load(app).state)
    }

    @Test
    fun aQuietScriptHidesTheBoxAndKeepsThePause() {
        report("red|One|1/4")
        DevTest.press(app, 0)
        val one = DevStatus.load(app)!!
        assertEquals(DevTest.PAUSED, DevTest.load(app).shown(one, later(one, 599))?.text)
        assertNull(DevTest.load(app).shown(one, later(one, 600)))
        assertNull(DevTest(State.RUNNING).shown(one, later(one, 600)))
        assertEquals("One", DevTest(State.READY).shown(one, later(one, 600))?.text)

        DevStatus.save(app, one.copy(atMs = one.atMs - 600_000))
        assertEquals("paused", provider().call("test_state", null, null).getString("test_state"))
        report("yellow|Two|2/4")
        assertEquals(State.PAUSED, DevTest.load(app).state)
        val two = DevStatus.load(app)!!
        assertEquals(DevTest.PAUSED, DevTest.load(app).shown(two, two.atMs)?.text)
        DevTest.press(app, two.atMs)
        assertEquals("Two", DevTest.load(app).shown(two, two.atMs)?.text)
    }
}
