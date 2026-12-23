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
import app.gamenative.ui.screen.wow.largestScreenSize
import app.gamenative.wow.debug.DevLog
import app.gamenative.wow.touch.TouchAddonInstaller
import app.gamenative.wow.touch.TouchSession
import com.winlator.core.WineRegistryEditor
import com.winlator.xenvironment.components.BionicProgramLauncherComponent
import com.winlator.xserver.Window
import com.winlator.xserver.WindowManager
import com.winlator.xserver.XServer
import java.io.File
import java.util.concurrent.Executors
import timber.log.Timber

/** What to do next with the game's screen size, pure. Every call is on the main thread. */
class ScreenPlan(private val fitted: String) {
    private var surface: Pair<Int, Int>? = null
    private var started = false
    private var failed: String? = null

    fun onSurface(width: Int, height: Int) {
        if (width <= 0 || height <= 0 || surface == width to height) return
        surface = width to height
        failed = null
    }

    /** The game's window fills the screen it started with. True the first time. */
    fun onGameWindow(): Boolean = !started.also { started = true }

    fun onFailed(size: String) { failed = size }

    /** The size to ask for, or null when [current] is right, the game isn't up yet, or that size was refused for this surface. */
    fun next(current: String): String? {
        if (!started) return null
        val target = surface?.let { (w, h) -> fitScreenSize(fitted, w, h) } ?: fitted
        return target.takeIf { it != current && it != failed }
    }
}

/**
 * Keeps the game's screen in the shape of the phone's while it runs, on phones that fold. The client reads the monitor's size once,
 * at its start, and never draws past it; so Wine starts with room for every shape ([largestScreenSize]), and as soon as the game's
 * window is up a small Windows program gives it the size that fits, again after each fold. The picture, touch and beacon follow the
 * game's window (WindowManager.onScreenResized). When a size is refused the game keeps its last one, with bars.
 */
class GameScreen private constructor(private val context: Context, private val xServer: XServer, private val fitted: String) :
    WindowManager.OnWindowModificationListener {
    private val main = Handler(Looper.getMainLooper())
    private val plan = ScreenPlan(fitted)
    private val largest = xServer.screenInfo.toString()
    @Volatile private var fits = false
    private var running = false
    private val step = Runnable { step() }

    override fun onMapWindow(window: Window) = look(window)

    override fun onUpdateWindowGeometry(window: Window, resized: Boolean) = look(window)

    /** X thread. The game's window is a child of Wine's desktop, which is the root's. */
    private fun look(window: Window) {
        val desktop = window.parent ?: return
        if (desktop.parent !== xServer.windowManager.rootWindow || !window.attributes.isMapped) return
        if ("${window.width}x${window.height}" != largest) return
        main.post { if (plan.onGameWindow()) schedule(START_MS) }
    }

    private fun onSurface(width: Int, height: Int) {
        plan.onSurface(width, height)
        schedule(SETTLE_MS)
    }

    private fun schedule(delay: Long) {
        main.removeCallbacks(step)
        main.postDelayed(step, delay)
    }

    private fun step() {
        if (running) return
        val size = plan.next(xServer.screenInfo.toString()) ?: return
        running = true
        worker.execute {
            val done = runCatching { ask(size) }.onFailure { Timber.w(it, "Screen size $size failed") }.getOrDefault(false)
            // Settings.lua was written for the size of the launch.
            val tell = done && (fits || size != fitted)
            if (tell) TouchAddonInstaller.screenChanged(context)
            main.post {
                running = false
                log("screen $size ${if (done) "set" else "refused, stays ${xServer.screenInfo}"}")
                if (done) fits = true else plan.onFailed(size)
                if (tell) TouchSession.screenChanged()
                // The phone may have been folded again meanwhile.
                schedule(SETTLE_MS)
            }
        }
    }

    private fun ask(size: String): Boolean {
        val launcher = PluviaApp.xEnvironment?.getComponent(BionicProgramLauncherComponent::class.java) ?: return false
        val prefix = File(launcher.container?.rootDir ?: return false, ".wine/drive_c/$FOLDER").apply { mkdirs() }
        context.assets.open(ASSET).use { input -> File(prefix, ASSET).outputStream().use { input.copyTo(it) } }
        // On the game's own desktop, like taskkill in GameCloser.
        val said = launcher.execShellCommand("wine explorer.exe /desktop=shell C:/$FOLDER/$ASSET ${size.replace('x', ' ')}", true, null, null, TIMEOUT_S)
        val until = SystemClock.uptimeMillis() + FOLLOW_MS
        while (xServer.screenInfo.toString() != size && SystemClock.uptimeMillis() < until) Thread.sleep(100)

        return (xServer.screenInfo.toString() == size).also { if (!it) Timber.w("Screen size $size: ${said.takeLast(300)}") }
    }

    private fun log(text: String) {
        Timber.i(text)
        if (BuildConfig.DEV) DevLog.session(text)
    }

    companion object {
        private const val ASSET = "wow-screen-size.exe"
        private const val FOLDER = "wow-session"
        private const val START_MS = 1500L
        private const val SETTLE_MS = 700L
        private const val TIMEOUT_S = 15
        private const val FOLLOW_MS = 5000L
        private val worker by lazy { Executors.newSingleThreadExecutor { Thread(it, "GameScreen").apply { isDaemon = true } } }
        private var current: GameScreen? = null

        /** Phones with a hinge. Everything else keeps the size of its launch, as before. */
        fun follows(context: Context) = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_SENSOR_HINGE_ANGLE) &&
            runCatching { context.assets.open(ASSET).use { it.read() >= 0 } }.getOrDefault(false)

        /** The size Wine and the X server start with. */
        fun startSize(context: Context, fitted: String) = if (follows(context)) largestScreenSize(fitted) else fitted

        /** Before Wine starts: the size asked for in the last run must not be this one's. */
        fun forget(context: Context, userReg: File) {
            if (follows(context) && userReg.isFile) WineRegistryEditor(userReg).use { it.removeValue("Software\\Wine\\Explorer\\Desktops", "Default") }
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
