package app.gamenative.wow.touch

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

/** Galaxy Z Fold: closed 2520x1080 with a camera cutout, open 2184x1968 without one in landscape. */
@RunWith(RobolectricTestRunner::class)
class TouchScreensTest {
    private val closed = TouchScreen(2520, 1080, 2.625f, 2.562f, 38.857f, true, SafeArea(102f, 80f))
    private val open = TouchScreen(2184, 1968, 2.625f, 5.356f, 0f, true, SafeArea(0f, 40f))

    @Test
    fun remembersTheScreenTheGameLeft() {
        val context = RuntimeEnvironment.getApplication()
        assertEquals("the first launch knows no other", emptyList<TouchScreen>(), TouchScreens.others(context, closed))
        assertEquals(listOf(closed), TouchScreens.others(context, open))
        assertEquals("known at the next launch", listOf(open), TouchScreens.others(context, closed))
    }

    @Test
    fun aChangedDisplaySizeReplacesTheOldEntry() {
        val denser = closed.copy(density = 3f)
        assertEquals(listOf(open), TouchScreens.merge(listOf(closed, open), denser))
    }

    @Test
    fun badTextKnowsNothing() = assertEquals(emptyList<TouchScreen>(), TouchScreens.fromJson("[{\"w\":1}]"))

    @Test
    fun settingsCarryTheOtherScreen() {
        val rects = mapOf("stick" to listOf(0f, 0.5f, 0.4f, 1f), "key:JUMP" to listOf(0f, 0f, 1f, 1f))
        val file = AppSettingsFile(1, true, closed, keys = mapOf("stick" to TouchLayoutStore.defaults().elements.first()))
        assertFalse("as before on phones with one screen", TouchSettingsLua.render(file).contains("screens"))
        val text = TouchSettingsLua.render(file.copy(others = listOf(OtherScreen(open, rects))))
        assertTrue(text, text.contains("\tscreens = {\n\t\t{ w = 2184, h = 1968, density = 2.625, heightIn = 5.356, cutout = 0, rects = { stick = { 0, 0.5, 0.4, 1 } }, stick = { size = 316.16, height = 314.88 } },\n\t},"))
    }
}
