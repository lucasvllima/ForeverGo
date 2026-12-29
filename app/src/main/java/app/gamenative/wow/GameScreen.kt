package app.gamenative.wow

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.SurfaceHolder
import app.gamenative.BuildConfig
import app.gamenative.PluviaApp
import app.gamenative.ui.screen.wow.fitScreenSize
import app.gamenative.ui.screen.wow.fitScreenSizeForSurface
import app.gamenative.ui.screen.wow.largestScreenSize
import app.gamenative.wow.debug.DevLog
import app.gamenative.wow.touch.TouchAddonInstaller
import app.gamenative.wow.touch.TouchSession
import app.gamenative.wow.touch.TouchSettings
import app.gamenative.wow.touch.UiMode
import app.gamenative.wow.touch.VirtualPadPrefs
import com.winlator.core.WineRegistryEditor
import com.winlator.xenvironment.components.BionicProgramLauncherComponent
import com.winlator.xserver.Window
import com.winlator.xserver.WindowManager
import com.winlator.xserver.XServer
import java.io.File
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import timber.log.Timber

/** What to do next with the game's screen size, pure. Every call is on the main thread. */
class ScreenPlan(
    private val fitted: String,
    private val allowPortrait: () -> Boolean = { false },
) {
    private var surface: Pair<Int, Int>? = null
    private var started = false
    private val failed = mutableSetOf<String>()

    fun onSurface(width: Int, height: Int) {
        if (width <= 0 || height <= 0 || surface == width to height) return
        surface = width to height
        failed.clear()
    }

    /** Clears prior failures when mode changes (e.g. toggling 3DS mode in portrait) may yield a new target size. */
    fun onModeChanged() {
        failed.clear()
    }

    /** The game's window is there. True the first time. */
    fun onGameWindow(): Boolean = !started.also { started = true }

    /** The size for the surface so far, for a game that is about to start. */
    fun first(): String = surface?.let { (w, h) ->
        val primary = fitScreenSizeForSurface(fitted, w, h, allowPortrait())
        if (primary in failed) fitScreenSize(fitted, w, h) else primary
    } ?: fitted

    fun onFailed(size: String) { failed += size }

    /** The size to ask for, or null when [current] is right, the game isn't up yet, or every candidate was refused. */
    fun next(current: String): String? {
        if (!started) return null
        return first().takeIf { it != current && it !in failed }
    }
}

/**
 * Keeps the game's screen in the shape of the phone's while it runs, on phones that fold. The client reads the monitor's size once,
 * at its start, and never draws past it; so Wine starts with room for every shape ([largestScreenSize]), and a small Windows program
 * gives the game's window the size that fits: at the start it waits for that window, later it runs after each fold. The picture,
 * touch and beacon follow the game's window (WindowManager.onScreenResized). When a size is refused the game keeps its last one,
 * with bars.
 */
class GameScreen internal constructor(
    private val context: Context,
    private val xServer: XServer,
    fitted: String,
    private val worker: Executor = background,
    // Tests put their own in place of the Windows program: the size and the seconds it may wait for the game.
    private val program: ((String, Int) -> Unit)? = null,
) : WindowManager.OnWindowModificationListener {
    private val main = Handler(Looper.getMainLooper())
    private val plan = ScreenPlan(fitted) {
        TouchSettings.uiMode(context) == UiMode.VIRTUAL_PAD && VirtualPadPrefs.load(context).dsMode
    }
    // The size the addon knows: Settings.lua was written for the one of the launch.
    private var told = fitted
    private var running = false
    private var early = false
    private val step = Runnable { step() }

    override fun onMapWindow(window: Window) = look(window)

    override fun onUpdateWindowGeometry(window: Window, resized: Boolean) = look(window)

    override fun onScreenResized(width: Int, height: Int) = gameUp()

    /** X thread. The game's window is a child of Wine's desktop, which is the root's, and fills it at first. */
    private fun look(window: Window) {
        val root = xServer.windowManager.rootWindow
        val desktop = window.parent ?: return
        if (!window.attributes.isMapped) return
        if (desktop === root) main.post { beforeGame() }
        if (desktop.parent === root && window.width >= root.width && window.height >= root.height) gameUp()
    }

    private fun gameUp() {
        main.post { if (plan.onGameWindow()) schedule(START_MS) }
    }

    internal fun onSurface(width: Int, height: Int) {
        plan.onSurface(width, height)
        schedule(SETTLE_MS)
    }

    private fun schedule(delay: Long) {
        main.removeCallbacks(step)
        main.postDelayed(step, delay)
    }

    /**
     * Wine's desktop is up, the game is not: the program is started now, as that takes seconds, and waits for the window by itself.
     * [step] looks at the result once the game is up, and asks again if it came to nothing.
     */
    private fun beforeGame() {
        if (early) return
        early = true
        val size = plan.first()
        worker.execute { runCatching { start(size, WAIT_S) }.onFailure { Timber.w(it, "Screen size $size not prepared") } }
    }

    private fun step() {
        if (running) return
        val current = xServer.screenInfo.toString()
        val size = plan.next(current) ?: return tell(current)
        running = true
        worker.execute {
            val done = runCatching { ask(size) }.onFailure { Timber.w(it, "Screen size $size failed") }.getOrDefault(false)
            main.post {
                running = false
                log("screen $size ${if (done) "set" else "refused, stays ${xServer.screenInfo}"}")
                if (done) {
                    // The game's window just moved to `size`, so any previously told size is stale even if plan.first() moved back.
                    told = ""
                    tell(size)
                } else {
                    plan.onFailed(size)
                }
                // The phone may have been folded again meanwhile.
                schedule(SETTLE_MS)
            }
        }
    }

    /** The addon takes [size] over, with that screen's measures. */
    private fun tell(size: String) {
        if (size == told || size != plan.first()) return
        told = size
        worker.execute {
            TouchAddonInstaller.screenChanged(context)
            main.post { TouchSession.screenChanged() }
        }
    }

    private fun ask(size: String): Boolean {
        val said = start(size)
        val until = SystemClock.uptimeMillis() + FOLLOW_MS
        while (xServer.screenInfo.toString() != size && SystemClock.uptimeMillis() < until) Thread.sleep(100)

        return (xServer.screenInfo.toString() == size).also { if (!it) Timber.w("Screen size $size: ${said.takeLast(300)}") }
    }

    /** Runs the program on the game's own desktop, like taskkill in GameCloser. Wine's explorer doesn't wait for it to end. */
    private fun start(size: String, wait: Int = 0): String {
        program?.let { it(size, wait); return "" }
        val launcher = PluviaApp.xEnvironment?.getComponent(BionicProgramLauncherComponent::class.java) ?: return ""
        val folder = File(launcher.container?.rootDir ?: return "", ".wine/drive_c/$FOLDER").apply { mkdirs() }
        context.assets.open(ASSET).use { input -> File(folder, ASSET).outputStream().use { input.copyTo(it) } }
        val sizes = size.replace('x', ' ') + if (wait > 0) " $wait" else ""

        return launcher.execShellCommand("wine explorer.exe /desktop=shell C:/$FOLDER/$ASSET $sizes", true, null, null, TIMEOUT_S)
    }

    private fun log(text: String) {
        Timber.i(text)
        if (BuildConfig.DEV) DevLog.session(text)
    }

    companion object {
        private const val ASSET = "wow-screen-size.exe"
        private const val FOLDER = "wow-session"
        private const val START_MS = 4000L
        private const val SETTLE_MS = 700L
        private const val TIMEOUT_S = 15
        private const val WAIT_S = 120
        private const val FOLLOW_MS = 5000L
        private val background by lazy { Executors.newSingleThreadExecutor { Thread(it, "GameScreen").apply { isDaemon = true } } }
        private var current: GameScreen? = null

        /** Phones with a hinge, or Virtual pad mode (which resizes the game into the top viewport). */
        fun follows(context: Context) = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
            (context.packageManager.hasSystemFeature(PackageManager.FEATURE_SENSOR_HINGE_ANGLE) ||
                TouchSettings.uiMode(context) == UiMode.VIRTUAL_PAD) &&
            runCatching { context.assets.open(ASSET).use { it.read() >= 0 } }.getOrDefault(false)

        /** The size Wine and the X server start with. */
        fun startSize(context: Context, fitted: String) = if (follows(context)) largestScreenSize(fitted) else fitted

        /** Before Wine starts: the size asked for in the last run must not be this one's. */
        fun forget(context: Context, userReg: File) {
            if (follows(context) && userReg.isFile) WineRegistryEditor(userReg).use { it.removeValue("Software\\Wine\\Explorer\\Desktops", "Default") }
        }

        /** Re-evaluates the target game resolution after a UI mode / 3DS toggle while running. */
        fun recheck() {
            val screen = current ?: return
            screen.main.post {
                screen.plan.onModeChanged()
                screen.schedule(SETTLE_MS)
            }
        }

        /** Main thread. [holder] is the view the game is drawn in; the activity can bring a new one for a game that runs already. */
        fun attach(context: Context, xServer: XServer, fitted: String, holder: SurfaceHolder) {
            if (!follows(context)) return
            xServer.windowManager.setScreenFollowsGame(true)
            val screen = current?.takeIf { it.xServer === xServer }
                ?: GameScreen(context.applicationContext, xServer, fitted).also { xServer.windowManager.addOnWindowModificationListener(it) }
            current = screen
            holder.addCallback(object : SurfaceHolder.Callback {
                override fun surfaceCreated(holder: SurfaceHolder) = Unit
                override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) = screen.onSurface(width, height)
                override fun surfaceDestroyed(holder: SurfaceHolder) = Unit
            })
        }
    }
}
