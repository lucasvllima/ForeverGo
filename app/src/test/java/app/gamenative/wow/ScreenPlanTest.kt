package app.gamenative.wow

import app.gamenative.ui.screen.wow.largestScreenSize
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Galaxy Z Fold: 2520x1080 closed, 2184x1968 open, the game started closed at 1466x628. */
class ScreenPlanTest {
    private val fitted = "1466x628"
    private val largest = largestScreenSize(fitted)

    @Test
    fun nothingBeforeTheGameIsUp() {
        val plan = ScreenPlan(fitted)
        plan.onSurface(2520, 1080)
        assertNull(plan.next(largest))
        assertEquals("known for the program that waits for the game", fitted, plan.first())
        assertTrue(plan.onGameWindow())
        assertFalse(plan.onGameWindow())
        assertEquals(fitted, plan.next(largest))
    }

    @Test
    fun followsEachFoldAndStopsWhenItFits() {
        val plan = ScreenPlan(fitted).apply { onGameWindow() }
        plan.onSurface(2520, 1080)
        assertNull(plan.next(fitted))
        plan.onSurface(2184, 1968)
        val open = plan.next(fitted)!!
        assertEquals("1010x910", open)
        assertNull(plan.next(open))
        plan.onSurface(2520, 1080)
        assertEquals(fitted, plan.next(open))
    }

    @Test
    fun aRefusedSizeIsTriedAgainOnlyAfterAnotherFold() {
        val plan = ScreenPlan(fitted).apply { onGameWindow() }
        plan.onSurface(2184, 1968)
        plan.onFailed(plan.next(fitted)!!)
        assertNull(plan.next(fitted))
        plan.onSurface(2184, 1968)
        assertNull(plan.next(fitted))
        plan.onSurface(2520, 1080)
        plan.onSurface(2184, 1968)
        assertEquals("1010x910", plan.next(fitted))
    }

    @Test
    fun everyFoldFitsTheSizeWineStartsWith() {
        val (maxWidth, maxHeight) = largest.split("x").map { it.toInt() }
        for ((w, h) in listOf(2520 to 1080, 2184 to 1968, 1968 to 2184, 2000 to 2000, 2160 to 1080)) {
            val plan = ScreenPlan(fitted).apply { onGameWindow(); onSurface(w, h) }
            val (width, height) = (plan.next("0x0")!!).split("x").map { it.toInt() }
            assertTrue("$width x $height in $largest", width <= maxWidth && height <= maxHeight)
        }
    }

    @Test
    fun portraitDsMode_triesSquareThenFallsBackToLandscapeWithinLargest() {
        val (maxWidth, maxHeight) = largest.split("x").map { it.toInt() }
        val plan = ScreenPlan(fitted, allowPortrait = { true }).apply { onGameWindow(); onSurface(1968, 2184) }
        val square = plan.next("1306x706")!!
        val (sw, sh) = square.split("x").map { it.toInt() }
        assertEquals("Expected 1:1 square for portrait DS, got $square", sw, sh)
        assertTrue("$square must fit in $largest", sw <= maxWidth && sh <= maxHeight)
        // If Wine refuses the square mode, fall back immediately to landscape fitScreenSize instead of staying stuck on 1306x706!
        plan.onFailed(square)
        val fallback = plan.next("1306x706")!!
        assertEquals("1010x910", fallback)
    }
}
