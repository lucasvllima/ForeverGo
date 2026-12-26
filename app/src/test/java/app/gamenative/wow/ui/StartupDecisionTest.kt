package app.gamenative.wow.ui

import android.Manifest
import android.app.ActivityManager
import android.app.Application
import android.content.Context
import android.content.pm.FeatureInfo
import android.content.pm.PackageManager
import androidx.test.core.app.ApplicationProvider
import app.gamenative.GameSessionService
import app.gamenative.PluviaApp
import app.gamenative.events.AndroidEvent
import app.gamenative.ui.screen.wow.GpuProfile
import app.gamenative.ui.screen.wow.WoWLauncherState
import app.gamenative.ui.screen.wow.auth.BattleNetBrowserLogin
import app.gamenative.wow.EXITS_BEFORE_RECOVERY
import app.gamenative.wow.GameCloser
import app.gamenative.wow.GameGraphicsPresets
import app.gamenative.wow.product.DeviceMemory
import app.gamenative.wow.GraphicsOption
import app.gamenative.wow.GraphicsRecovery
import app.gamenative.wow.GraphicsTuning
import app.gamenative.wow.GraphicsWrapper
import app.gamenative.wow.WrapperSettings
import app.gamenative.wow.debug.DebugLog
import app.gamenative.wow.product.RenderSize
import app.gamenative.wow.product.RenderSizes
import app.gamenative.wow.product.WowProduct
import java.io.File
import java.time.Duration
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.TestScope
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowSystemClock

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class StartupDecisionTest {
    private val context: Context = ApplicationProvider.getApplicationContext()

    /** A player for whom nothing stands in the way: box ticked, browser sign-in picked, notifications answered. */
    @Before
    fun setUp() {
        WoWLauncherState.setStartsOnOpen(context, true)
        WoWLauncherState.shouldAutoLaunch = true
        BattleNetBrowserLogin.setEnabled(context, true)
        shadowOf(context as Application).grantPermissions(Manifest.permission.POST_NOTIFICATIONS)
        GameGraphicsPresets.markPromptSeen(context)
    }

    @After
    fun tearDown() {
        PluviaApp.keepAlive = false
        if (GameCloser.closing) GameCloser.stopNow()
        GraphicsRecovery.live = null
        GraphicsRecovery.handOff(null)
        RenderSizes.selected = RenderSize.DEFAULT
        WoWLauncherState.shouldAutoLaunch = true
        DebugLog.setEnabled(context, false)
    }

    @Test
    fun launchesOnlyWhenNothingNeedsTheUserFirst() {
        assertTrue(shouldAutoLaunch(gameOutdated = false, appUpdate = false, switchToLaunch = false, waitsForPlayer = false, startOnOpen = true))
        assertFalse(shouldAutoLaunch(gameOutdated = true, appUpdate = false, switchToLaunch = false, waitsForPlayer = false, startOnOpen = true))
        assertFalse(shouldAutoLaunch(gameOutdated = false, appUpdate = true, switchToLaunch = false, waitsForPlayer = false, startOnOpen = true))
        assertFalse(shouldAutoLaunch(gameOutdated = false, appUpdate = false, switchToLaunch = true, waitsForPlayer = false, startOnOpen = true))
        assertFalse(shouldAutoLaunch(gameOutdated = false, appUpdate = false, switchToLaunch = false, waitsForPlayer = true, startOnOpen = true))
        assertFalse(shouldAutoLaunch(gameOutdated = false, appUpdate = false, switchToLaunch = false, waitsForPlayer = false, startOnOpen = false))
    }

    @Test
    fun browserSignInWithoutASavedLoginStartsOnlyWithTheBoxOn() {
        assertStarts(true)

        WoWLauncherState.setStartsOnOpen(context, false)
        assertStarts(false)
    }

    @Test
    fun waitsWherePlayWouldAskHowToSignIn() {
        context.getSharedPreferences("battle_net_browser_login", Context.MODE_PRIVATE).edit().clear().commit()
        assertTrue(asksForSignIn(context, WowProduct.FOREVER))
        assertStarts(false)

        BattleNetBrowserLogin.setEnabled(context, false)
        assertStarts(true)
    }

    @Test
    fun waitsWherePlayWouldAskForNotifications() {
        shadowOf(context as Application).denyPermissions(Manifest.permission.POST_NOTIFICATIONS)
        assertStarts(false)

        assertTrue("looking doesn't use the question up", GameSessionService.claimNotificationPrompt(context))
        assertStarts(true)
    }

    @Test
    fun waitsOnAGpuPlayWouldWarnAbout() {
        assertStarts(false, GpuProfile.forRenderer("PowerVR D-Series", 34))
        assertStarts(false, GpuProfile.forRenderer("Xclipse 940", 34))
    }

    @Test
    fun maliWaitsUntilItHasWorkedOnce() {
        val mali = GpuProfile.forRenderer("Mali-G715", 34)
        assertTrue(mali.supported && !mali.isAdreno)
        assertStarts(false, mali)

        playWith { GraphicsRecovery.onWorking() }
        assertStarts(true, mali)
    }

    @Test
    fun graphicsChosenByHandWaitUntilTheyHaveWorkedOnce() {
        playWith { GraphicsRecovery.onWorking() }
        WrapperSettings.choose(context, GraphicsWrapper.STANDARD)
        assertStarts(false)

        playWith { GraphicsRecovery.onWorking() }
        assertStarts(true)

        RenderSizes.selected = RenderSize.entries.first { it != RenderSizes.selected }
        assertStarts(true)

        GraphicsTuning.choose(context, GraphicsOption.RENDER, "gmem")
        assertStarts(false)
    }

    @Test
    fun aRecoveryQuestionStopsACrashingSetupEvenIfItOnceWorked() {
        playWith { GraphicsRecovery.onWorking() }
        repeat(EXITS_BEFORE_RECOVERY) {
            assertStarts(true)
            playWith { GraphicsRecovery.guestExited(context, 128 + 11) }
        }
        assertStarts(false)
    }

    @Test
    fun debugLoggingKeepsTheGameFromStartingByItself() {
        DebugLog.setEnabled(context, true)
        assertStarts(false)
    }

    @Test
    fun noSplashWithoutAGameOrOnceTheStartIsDecided() {
        WoWLauncherState.shouldAutoLaunch = false
        installFakeGame(context)
        assertFalse(showsStartSplash(context) { GpuProfile.ADRENO_740 })

        WoWLauncherState.shouldAutoLaunch = true
        assertTrue(showsStartSplash(context) { GpuProfile.ADRENO_740 })
        File(context.filesDir, "WoW Forever").deleteRecursively()
        assertFalse(showsStartSplash(context) { GpuProfile.ADRENO_740 })
    }

    @Test
    fun theSettingIsOffUntilThePlayerTurnsItOn() {
        context.getSharedPreferences("wow_settings", Context.MODE_PRIVATE).edit().clear().commit()
        assertFalse(WoWLauncherState.startsOnOpen(context))
        assertFalse(decide())

        WoWLauncherState.setStartsOnOpen(context, true)
        assertTrue(WoWLauncherState.startsOnOpen(context))
        assertTrue(decide())

        WoWLauncherState.setStartsOnOpen(context, false)
        assertFalse(WoWLauncherState.startsOnOpen(context))
        assertFalse(decide())
    }

    @Test
    fun theSettingOnDoesNotOverruleDebugLoggingOrAPendingUpdate() {
        WoWLauncherState.setStartsOnOpen(context, true)
        assertTrue(decide())
        assertFalse(decide(waitsForPlayer = true))
        assertFalse(decide(appUpdate = true))
        assertFalse(decide(gameOutdated = true))
    }

    @Test
    fun changingTheSettingDropsAStartThatIsStillWaiting() {
        listOf(false, true).forEach { enabled ->
            WoWLauncherState.shouldAutoLaunch = true
            WoWLauncherState.setStartsOnOpen(context, enabled)
            assertFalse(WoWLauncherState.shouldAutoLaunch)
        }
    }

    private fun setRam(gib: Long) {
        val memory = ActivityManager.MemoryInfo().apply { totalMem = gib * 1024 * 1024 * 1024 }
        shadowOf(context.getSystemService(ActivityManager::class.java)).setMemoryInfo(memory)
    }

    private fun forgetPresetPrompt() {
        context.getSharedPreferences("wow_settings", Context.MODE_PRIVATE).edit().remove("graphics_preset_prompt_seen").commit()
    }

    @Test
    fun waitsWherePlayWouldWarnAboutMemoryOrAskForAPreset() {
        setRam(5)
        assertStarts(false)
        DeviceMemory.dismissWarning(context)
        assertStarts(true)

        forgetPresetPrompt()
        assertStarts(false)
        File(context.filesDir, "WoW Forever/${WowProduct.FOREVER.flavorDir}/WTF").mkdirs()
        File(context.filesDir, "WoW Forever/${WowProduct.FOREVER.flavorDir}/WTF/Config.wtf").writeText("SET portal \"EU\"")
        assertStarts(true)
    }

    @Test
    fun playSaysTheDriverIsTooOldAndCanStillTry() {
        val vulkan11 = FeatureInfo().apply {
            name = PackageManager.FEATURE_VULKAN_HARDWARE_VERSION
            version = (1 shl 22) or (1 shl 12)
        }
        shadowOf(context.packageManager).addSystemAvailableFeature(vulkan11)
        val launcher = launcherWithGame().apply { useGpu(GpuProfile.forRenderer("Mali-G710 MC10", 34)) }
        launcher.launchGame()
        assertEquals("1.1", launcher.oldDriverVulkan)
        assertFalse(launcher.isLaunching)

        launcher.oldDriverVulkan = null
        launcher.launchGame(confirmedUnsupported = true, confirmedLowRam = true, confirmedPreset = true, confirmedRestart = true)
        assertNull(launcher.oldDriverVulkan)
        assertTrue(launcher.isLaunching)
    }

    @Test
    fun playAsksEachQuestionOnceAndInOrder() {
        setRam(5)
        forgetPresetPrompt()
        ShadowSystemClock.advanceBy(Duration.ofDays(60))
        val launcher = launcherWithGame().apply { useGpu(GpuProfile.forRenderer("PowerVR D-Series", 34)) }
        fun asked() = buildList {
            if (launcher.unsupportedDeviceWarning) add("gpu")
            if (launcher.lowRamWarningGb != null) add("memory")
            if (launcher.showPresetPrompt) add("preset")
            if (launcher.restartWarningDays != null) add("restart")
            if (launcher.isLaunching) add("start")
        }

        launcher.launchGame()
        assertEquals(listOf("gpu"), asked())
        launcher.unsupportedDeviceWarning = false
        launcher.launchGame(confirmedUnsupported = true)
        assertEquals(listOf("memory"), asked())
        launcher.lowRamWarningGb = null
        launcher.launchGame(confirmedUnsupported = true, confirmedLowRam = true)
        assertEquals(listOf("preset"), asked())
        launcher.showPresetPrompt = false
        launcher.skipGraphicsPresetAndLaunch()
        assertEquals(listOf("restart"), asked())
        launcher.restartWarningDays = null
        assertEquals("closing a question starts nothing", emptyList<String>(), asked())
        launcher.launchGame(confirmedUnsupported = true, confirmedLowRam = true, confirmedPreset = true, confirmedRestart = true)
        assertEquals(listOf("start"), asked())
    }

    @Test
    fun playStartsTheGameWithTheSettingOff() {
        WoWLauncherState.setStartsOnOpen(context, false)
        val launcher = launcherWithGame()
        assertFalse(launcher.isLaunching)

        launcher.launchGame(confirmedUnsupported = true, confirmedRestart = true)
        assertTrue(launcher.isLaunching)
    }

    @Test
    fun aFinishedGameUpdateStartsTheGameOnlyWithTheSettingOn() {
        assertFalse(startsAfterUpdate(onAtTap = false, onAtEnd = false))
        assertTrue(startsAfterUpdate(onAtTap = true, onAtEnd = true))
        // Changed while the update ran: turning it on waits for the next opening, turning it off counts.
        assertFalse(startsAfterUpdate(onAtTap = false, onAtEnd = true))
        assertFalse(startsAfterUpdate(onAtTap = true, onAtEnd = false))
    }

    @Test
    fun debugLoggingHoldsTheStartAfterAnUpdateToo() {
        DebugLog.setEnabled(context, true)
        assertFalse(startsAfterUpdate(onAtTap = true, onAtEnd = true))
    }

    @Test
    fun playUsesUpTheStartThatWaitsForTheUpdateChecks() {
        play()
        assertFalse(WoWLauncherState.shouldAutoLaunch)
    }

    @Test
    fun noWayToEndTheGameStartsItAgain() {
        val exits = mapOf<String, () -> Unit>(
            "Exit in the Quick Menu, Close now" to { exitAndCloseNow {} },
            "Exit in the notification, Close now" to { exitAndCloseNow { PluviaApp.events.emit(AndroidEvent.ForceCloseApp) } },
            "Exit while the game still starts" to { GameCloser.close { PluviaApp.events.emit(AndroidEvent.ForceCloseApp) } },
            "Exit Game in the game, or a game that closes after Exit" to { PluviaApp.events.emit(AndroidEvent.GuestProgramTerminated) },
            "a crash of the game" to {
                GraphicsRecovery.guestExited(context, 128 + 11)
                PluviaApp.events.emit(AndroidEvent.GuestProgramTerminated)
            },
        )
        exits.forEach { (name, exit) ->
            WoWLauncherState.shouldAutoLaunch = true
            play()
            exit()
            assertHomeStays(name)
        }
    }

    @Test
    fun tickingTheBoxDuringTheGameDoesNotStartItAfterExit() {
        WoWLauncherState.setStartsOnOpen(context, false)
        WoWLauncherState.shouldAutoLaunch = true
        play()
        WoWLauncherState.setStartsOnOpen(context, true)
        exitAndCloseNow {}
        assertHomeStays("ticked, then Exit")

        // A new process starts with the mark set.
        WoWLauncherState.shouldAutoLaunch = true
        assertStarts(true)
    }

    private fun play() {
        val launcher = launcherWithGame().apply { useGpu(GpuProfile.ADRENO_740) }
        launcher.launchGame(confirmedRestart = true)
        assertTrue(launcher.isLaunching)
    }

    private fun exitAndCloseNow(stop: () -> Unit) {
        PluviaApp.keepAlive = true
        GameCloser.close(stop = stop)
        assertTrue(GameCloser.closing)
        GameCloser.stopNow()
        PluviaApp.keepAlive = false
    }

    /** The home screen is built again after a game, with a new launcher that runs the start-up sequence. */
    private fun assertHomeStays(exit: String) {
        assertFalse("$exit: splash", showsStartSplash(context) { GpuProfile.ADRENO_740 })
        val launcher = launcherWithGame().apply { useGpu(GpuProfile.ADRENO_740) }
        runBlocking { launcher.start() }
        assertFalse("$exit: start", launcher.isLaunching)
    }

    private fun startsAfterUpdate(onAtTap: Boolean, onAtEnd: Boolean): Boolean {
        WoWLauncherState.setStartsOnOpen(context, onAtEnd)
        val launcher = launcherWithGame().apply { useGpu(GpuProfile.ADRENO_740) }
        launcher.finishUpdate("1.60.1.1", autoStart = onAtTap)
        assertFalse(launcher.isUpdating)
        if (!launcher.isLaunching) assertTrue(launcher.canPlay)
        return launcher.isLaunching
    }

    // The test scope never runs the preparation itself: only whether a start is accepted matters here.
    private fun launcherWithGame() = installFakeGame(context).let { LauncherController(context, TestScope()) {} }

    /** The start and its splash have to agree. */
    private fun assertStarts(expected: Boolean, gpu: GpuProfile = GpuProfile.ADRENO_740) {
        assertEquals("start", expected, launcherWithGame().apply { useGpu(gpu) }.startsByItself())
        assertEquals("splash", expected, showsStartSplash(context) { gpu })
    }

    /** A game started with the graphics chosen now, which then ends the way [end] says. */
    private fun playWith(end: () -> Unit) {
        GraphicsRecovery.handOff(GraphicsRecovery.current(context, "driver"))
        GraphicsRecovery.begin(context)
        end()
    }

    private fun decide(gameOutdated: Boolean = false, appUpdate: Boolean = false, waitsForPlayer: Boolean = false) =
        shouldAutoLaunch(gameOutdated, appUpdate, switchToLaunch = false, waitsForPlayer, WoWLauncherState.startsOnOpen(context))
}
