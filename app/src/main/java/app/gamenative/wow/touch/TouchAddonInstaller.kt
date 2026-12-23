package app.gamenative.wow.touch

import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Build
import android.view.Display
import android.view.InputDevice
import app.gamenative.BuildConfig
import app.gamenative.utils.writeTextSafely
import app.gamenative.wow.GameScreen
import app.gamenative.wow.debug.DevLog
import app.gamenative.wow.product.WowProduct
import com.winlator.core.FileUtils
import com.winlator.inputcontrols.ExternalController
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import timber.log.Timber

/** Keeps the companion addon and its generated Settings.lua in the game's AddOns folder. Never blocks a launch. */
object TouchAddonInstaller {
    private const val SETTINGS = "Settings.lua"

    /** Forever always gets the addon, also in controller mode, so it can drop its bindings and give the HUD layout back. */
    fun sync(context: Context, gameRoot: File, product: WowProduct, touch: Boolean) {
        val addOns = File(gameRoot, "${product.flavorDir}/Interface/AddOns")
        val target = File(addOns, TouchSpec.ADDON_FOLDER)
        try {
            // The addon was renamed; both folders would load.
            FileUtils.delete(File(addOns, TouchSpec.OLD_ADDON_FOLDER))
            if (product != WowProduct.FOREVER) {
                TouchSpec.ADDON_FOLDERS.forEach { FileUtils.delete(File(addOns, it)) }
                return
            }
            if (BuildConfig.DEV) DevLog.session("addon sync: ${product.name} touch=$touch into ${addOns.path}")
            installFolders(context, addOns)
            if (BuildConfig.DEV) DevLog.session("addon sync: folders ${TouchSpec.ADDON_FOLDERS} copied")
            // Key moves and hub settings saved in game first, so Settings.lua carries them and newer in-game changes win.
            val wtf = File(gameRoot, "${product.flavorDir}/WTF")
            renameSavedVariables(File(wtf, "Account"))
            TouchKeySync.syncFromDisk(context, wtf)
            TouchSettingsSync.syncFromDisk(context, wtf)
            // Before Settings.lua, which carries the player's originals this snapshot took.
            val pads = InputDevice.getDeviceIds().count { ExternalController.isGameController(InputDevice.getDevice(it)) }
            val mode = sessionMode(TouchSettings.uiMode(context), TouchSettings.bool(context, TouchOption.PAD_HANDOFF), pads)
            if (touch) TouchCVars.override(context, wtf, TouchCVars.wanted(mode) { TouchSettings.bool(context, it) }) else TouchCVars.restore(context, wtf)
            // Last, so the addon never reads a half-synced folder with fresh settings.
            File(target, SETTINGS).writeText(TouchSettingsLua.render(context, touch, screenOf(context)))
            if (BuildConfig.DEV) DevLog.session("addon sync: ${TouchSpec.ADDON_FOLDER}/$SETTINGS written, cvars ${if (touch) "overridden" else "restored"} for $mode")
            written = File(target, SETTINGS) to touch
            TouchHeartbeat.start(File(target, SETTINGS))
            if (touch) TouchKeySync.watch(context, wtf) else TouchKeySync.stop()
        } catch (e: Exception) {
            Timber.w(e, "Touch addon sync failed")
        }
    }

    /** The last Settings.lua written, and whether for touch. */
    @Volatile private var written: Pair<File, Boolean>? = null

    /** The phone was folded while the game runs: its new screen goes into Settings.lua, which the addon reads at its next load. */
    fun screenChanged(context: Context) {
        val (settings, touch) = written ?: return
        runCatching { TouchHeartbeat.replace(settings, TouchSettingsLua.render(context, touch, screenOf(context))) }.onFailure { Timber.w(it, "Settings.lua not updated") }
    }

    /**
     * Overwritten each launch so an app update ships its addon changes. Settings.lua is written by [sync], into the core only.
     * A folder missing from the assets is skipped, not the rest: the core must still get Settings.lua and the heartbeat.
     */
    internal fun installFolders(context: Context, addOns: File) {
        for (folder in TouchSpec.ADDON_FOLDERS) {
            val asset = "wow/addons/$folder"
            val names = context.assets.list(asset)
            if (names.isNullOrEmpty()) {
                Timber.w("Touch addon assets missing: $asset")
                continue
            }
            val dir = File(addOns, folder)
            dir.mkdirs()
            names.forEach { name -> copyAsset(context, "$asset/$name", File(dir, name)) }
            dir.listFiles()?.filter { it.name !in names }?.forEach { FileUtils.delete(it) }
        }
    }

    // AssetManager.open throws on a folder (ForeverGo/Art), and that aborted the whole launch sync; folders list their children.
    private fun copyAsset(context: Context, path: String, to: File) {
        val children = context.assets.list(path)
        if (!children.isNullOrEmpty()) return to.mkdirs().let { children.forEach { copyAsset(context, "$path/$it", File(to, it)) } }

        context.assets.open(path).use { input -> to.outputStream().use { input.copyTo(it) } }
    }

    /**
     * The client loads SavedVariables by the addon's folder name, so the old addon's files (account and every character) become
     * ForeverGo's; Core.lua then adopts the old tables. An existing ForeverGo file is never overwritten, which also makes this run once.
     */
    fun renameSavedVariables(accounts: File) {
        accounts.walkTopDown().maxDepth(5).filter { it.isFile && it.parentFile?.name == "SavedVariables" }.toList().forEach { file ->
            val suffix = listOf("", ".bak").firstOrNull { file.name == TouchKeySync.OLD_FILE + it } ?: return@forEach
            val target = File(file.parentFile, TouchKeySync.FILE + suffix)
            if (!target.exists() && !file.renameTo(target)) Timber.w("SavedVariables rename failed: ${file.path}")
        }
    }

    private fun screenOf(context: Context): TouchScreen {
        val metrics = context.resources.displayMetrics
        val (w, h) = maxOf(metrics.widthPixels, metrics.heightPixels) to minOf(metrics.widthPixels, metrics.heightPixels)
        val dpi = ((metrics.xdpi + metrics.ydpi) / 2).takeIf { it > 0f } ?: 160f
        return TouchScreen(w, h, metrics.density, h / dpi, cutoutPx(context) / metrics.density, GameScreen.follows(context), TouchLayoutStore.safeArea(context))
    }

    // The game draws under the cutout; any orientation puts it on one edge, so the deepest inset is the one to clear.
    fun cutoutPx(context: Context): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return 0

        val cutout = context.getSystemService(DisplayManager::class.java)?.getDisplay(Display.DEFAULT_DISPLAY)?.cutout ?: return 0
        return maxOf(cutout.safeInsetTop, cutout.safeInsetBottom, cutout.safeInsetLeft, cutout.safeInsetRight)
    }
}

/**
 * Keeps `heartbeat` (epoch seconds) in the rendered Settings.lua fresh while the game runs: written at launch by the render,
 * then every [INTERVAL_S]. Core.lua stays inert at a UI load when it is older than 600 s, so a game started outside the app,
 * or one left running after the app was killed, loads ForeverGo off at its next login, character switch or /reload.
 */
object TouchHeartbeat {
    const val INTERVAL_S = 480L
    private val LINE = Regex("(?m)^\theartbeat = \\d+,$")
    private val pool: ScheduledExecutorService by lazy { Executors.newSingleThreadScheduledExecutor { Thread(it, "ForeverGo heartbeat").apply { isDaemon = true } } }
    private var task: ScheduledFuture<*>? = null

    fun now() = System.currentTimeMillis() / 1000

    @Synchronized
    fun start(settings: File, executor: ScheduledExecutorService = pool, clock: () -> Long = ::now) {
        stop()
        task = executor.scheduleAtFixedRate({ runCatching { beat(settings, clock()) }.onFailure { Timber.w(it, "Heartbeat write failed") } }, INTERVAL_S, INTERVAL_S, TimeUnit.SECONDS)
    }

    /** The game ended. */
    @Synchronized
    fun stop() {
        task?.cancel(false)
        task = null
    }

    /** Only the heartbeat line changes. */
    @Synchronized
    fun beat(settings: File, now: Long) {
        val text = settings.takeIf { it.isFile }?.readText() ?: return
        if (!LINE.containsMatchIn(text)) return

        replace(settings, text.replaceFirst(LINE, "\theartbeat = $now,"))
    }

    /** Through a temp file and a rename, so the client never reads a half-written file. */
    @Synchronized
    fun replace(settings: File, text: String) {
        val tmp = File(settings.parentFile, "${settings.name}.tmp")
        tmp.writeText(text)
        Files.move(tmp.toPath(), settings.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
    }
}

/** One file's originals per CVar we override, by the file's path under WTF; null = the file had no line (the client default). */
typealias Snapshot = Map<String, Map<String, String?>>

/**
 * CVars the touch session wants, written into Config.wtf before launch. Never set from the addon: a CVar set from addon
 * Lua is tainted for every Blizzard read of it, and on this client CharacterFrame's status bars then fail on secret values.
 * The game is usually killed rather than quit, so values it would save itself are written here every launch.
 */
object TouchCVars {
    private val GROUPS = mapOf(
        TouchOption.FEEL_TARGETING to mapOf(
            "SoftTargetEnemy" to "3", "SoftTargetInteract" to "3", "SoftTargetIconInteract" to "1", "SoftTargetIconEnemy" to "1",
            "SoftTargetIconGameObject" to "1", "SoftTargetNameplateEnemy" to "1", "SoftTargetNameplateInteract" to "1",
            "deselectOnClick" to "0", "interactOnLeftClick" to "1", "autoSelfCast" to "1",
        ),
        TouchOption.AUTO_LOOT to mapOf("autoLootDefault" to "1"),
        TouchOption.CAST_ON_DOWN to mapOf("ActionButtonUseKeyDown" to "1"),
        TouchOption.BIG_NAMEPLATES to mapOf("nameplateShowEnemies" to "1", "nameplateSize" to "3"),
        TouchOption.HIDE_TUTORIALS to mapOf("showTutorials" to "0", "showNPETutorials" to "0"),
    )

    /**
     * The client's own nameplate size: nameplateSize 2 is Enum.NamePlateSize.Medium (scale 1.0, the fallback in Blizzard_NamePlates), the
     * scales are the client's stock 1.2 / 0.8 / 1.0. Written explicitly, because a per-character config-cache.wtf keeps the huge values
     * this app once forced and a removed Config.wtf line does not undo them.
     */
    private val NAMEPLATE_DEFAULTS = mapOf("nameplateSize" to "2", "nameplateSelectedScale" to "1.2", "nameplateMinScale" to "0.8", "nameplateMaxScale" to "1")

    /**
     * Written with touch on or off. A backgrounded game (the container never suspends) drops to 8 FPS; maxFPS stays the player's.
     * synchronizeConfig 0: the client keeps account and character CVars on this phone instead of saving them to the server, from where
     * the player's PC loads them. The logout restore cannot do that job: it knows no PC value newer than the last phone session, and a
     * killed game never runs it. Key bindings, macros, chat and Edit Mode are not part of it and still sync.
     */
    val ALWAYS = mapOf("maxFPSBk" to "8", "synchronizeConfig" to "0")

    /**
     * [mode] is the session this launch starts in. The interface style is written here too: the glue screens run before the addon
     * and draw pad glyphs in the gamepad style, and the addon's own switch never reaches disk when the game is killed.
     */
    fun wanted(mode: SessionMode = SessionMode.TOUCH, on: (TouchOption) -> Boolean): Map<String, String> {
        // Always, not behind an option: the addon must not SetCVar these.
        val out = linkedMapOf("GamePadEnable" to "1", "lockActionBars" to "1")
        val pad = mode == SessionMode.PAD
        if (on(if (pad) TouchOption.PAD_STYLE else TouchOption.TOUCH_STYLE)) out["InputDeviceInterfaceStyle"] = if (pad) "1" else "0"
        out.putAll(ALWAYS)
        out.putAll(NAMEPLATE_DEFAULTS)
        GROUPS.forEach { (option, cvars) -> if (on(option)) out.putAll(cvars) }
        if (on(TouchOption.BAGS) && on(TouchOption.COMBINED_BAGS)) out["combinedBags"] = "1"
        return out
    }

    private fun nameOf(line: String) = line.trim().takeIf { it.startsWith("SET ", ignoreCase = true) }?.substring(4)?.substringBefore(' ')

    /** Replaces each wanted CVar's SET line (or appends it); every other line stays as it was. */
    fun apply(lines: List<String>, cvars: Map<String, String>): String {
        val kept = lines.filterNot { line -> nameOf(line)?.let { name -> cvars.keys.any { it.equals(name, ignoreCase = true) } } == true }
        return (kept + cvars.map { (name, value) -> "SET $name \"$value\"" }).joinToString("\n", postfix = "\n")
    }

    /** A cache file only gets the wanted nameplate / combinedBags CVars it already has; nothing is appended. Returns the lines unchanged otherwise. */
    fun replaceCached(lines: List<String>, cvars: Map<String, String>): List<String> = lines.map { line ->
        val key = nameOf(line)?.takeIf(::cached)?.let { n -> cvars.keys.firstOrNull { it.equals(n, ignoreCase = true) } }
        if (key == null) line else "SET $key \"${cvars.getValue(key)}\""
    }

    // The server-synced cache loads after Config.wtf, so a cached combinedBags or SoftTarget* "0" would win over ours.
    private fun cached(name: String) = listOf("nameplate", "SoftTarget").any { name.startsWith(it, ignoreCase = true) } || name.equals("combinedBags", ignoreCase = true)

    /** Never given back: the pad and locked bars are this app's own, and [ALWAYS] applies with touch off too. */
    private val KEEP = setOf("GamePadEnable", "lockActionBars") + ALWAYS.keys

    const val CONFIG = "Config.wtf"
    private const val PREFS = "wow_settings"
    private const val KEY_SNAPSHOT = "touch_cvar_originals"

    /** Lower-cased CVar name to its value, for every SET line. */
    fun valuesOf(lines: List<String>): Map<String, String> = lines.mapNotNull { line ->
        nameOf(line)?.let { it.lowercase() to line.trim().substring(4).substringAfter(' ').trim().removeSurrounding("\"") }
    }.toMap()

    /**
     * A file's originals after this launch. First sight takes the file's value; a value that is neither ours nor the original is the
     * player's own change on another client and replaces it. A missing line says nothing (the client drops a line equal to its default).
     * Our own value is never taken: seen first with ours already in place (an older app forced it), the original is the client default.
     */
    fun snapshot(old: Map<String, String?>, file: Map<String, String>, ours: Map<String, String>): Map<String, String?> =
        old + ours.mapNotNull { (name, value) ->
            val now = file[name.lowercase()]
            when {
                name !in old -> name to now?.takeIf { it != value }
                now != null && now != value && now != old[name] -> name to now
                else -> null
            }
        }

    /** Puts [originals] back: an absent one drops the SET line, a value replaces it, and only [append] (Config.wtf) re-adds a dropped line. */
    fun putBack(lines: List<String>, originals: Map<String, String?>, append: Boolean): List<String> {
        val keyOf = { line: String -> nameOf(line)?.let { n -> originals.keys.firstOrNull { it.equals(n, ignoreCase = true) } } }
        val out = lines.mapNotNull { line -> keyOf(line)?.let { key -> originals[key]?.let { "SET $key \"$it\"" } } ?: line.takeIf { keyOf(it) == null } }
        val missing = if (append) originals.filter { (key, value) -> value != null && lines.none { keyOf(it) == key } } else emptyMap()
        return out + missing.map { (key, value) -> "SET $key \"$value\"" }
    }

    /**
     * Touch launch: snapshots the player's values, then writes ours into Config.wtf and the caches. A CVar we no longer override (its
     * option was switched off) gets its original back and leaves the snapshot. Returns the new snapshot.
     */
    fun override(wtf: File, wanted: Map<String, String>, snap: Snapshot): Snapshot {
        val ours = wanted.filterKeys { it !in KEEP }
        return files(wtf).map { (key, file) ->
            runCatching {
                val lines = file.readLines()
                val values = valuesOf(lines)
                val config = key == CONFIG
                val mine = if (config) ours else ours.filterKeys { cached(it) && it.lowercase() in values }
                val taken = snapshot(snap[key].orEmpty(), values, mine)
                val dropped = taken.filterKeys { it !in mine }
                val back = putBack(lines, dropped, config)
                write(file, lines, if (config) TouchCVars.apply(back, wanted).trimEnd('\n').lines() else replaceCached(back, wanted))
                key to taken.filterKeys { it in mine }
            }.onFailure { Timber.w(it, "CVar override failed: ${file.path}") }.getOrElse { key to snap[key].orEmpty() }
        }.toMap()
    }

    /** Puts the player's values back in every file. Config.wtf keeps [ALWAYS]. The snapshot stays for the next launch. */
    fun restore(wtf: File, snap: Snapshot) = files(wtf).forEach { (key, file) ->
        runCatching {
            val lines = file.readLines()
            val back = putBack(lines, snap[key].orEmpty(), key == CONFIG)
            write(file, lines, if (key == CONFIG) TouchCVars.apply(back, ALWAYS).trimEnd('\n').lines() else back)
        }.onFailure { Timber.w(it, "CVar restore failed: ${file.path}") }
    }

    /** What the client would run with without us: a cache's value wins over Config.wtf's, as it loads later. For the addon's logout restore. */
    fun originals(snap: Snapshot): Map<String, String?> =
        snap[CONFIG].orEmpty() + snap.filterKeys { it != CONFIG }.values.flatMap { it.entries }.filter { it.value != null }.associate { it.key to it.value }

    private fun write(file: File, before: List<String>, after: List<String>) {
        if (after != before) file.writeTextSafely(after.joinToString("\n", postfix = "\n"))
    }

    /** Config.wtf and every `Account/<account>[/<realm>/<character>]/config-cache.wtf`, by path under WTF. */
    private fun files(wtf: File): Map<String, File> {
        val caches = File(wtf, "Account").walkTopDown().maxDepth(4).filter { it.isFile && it.name.equals("config-cache.wtf", ignoreCase = true) }
        return (sequenceOf(File(wtf, CONFIG)).filter { it.exists() } + caches).associateBy { it.relativeTo(wtf).path }
    }

    // The game runs in this process, so the touch launch that wrote our values is the one whose exit restores them.
    @Volatile private var last: Pair<Context, File>? = null

    @Synchronized
    fun override(context: Context, wtf: File, wanted: Map<String, String>) {
        prefs(context).edit().putString(KEY_SNAPSHOT, encode(override(wtf, wanted, load(context)))).apply()
        last = context.applicationContext to wtf
    }

    @Synchronized
    fun restore(context: Context, wtf: File) = restore(wtf, load(context))

    /** The game process ended: the last touch launch's files get the player's values back. Call off the main thread. */
    fun restoreLast() = last?.let { (context, wtf) -> restore(context, wtf) }

    fun load(context: Context) = decode(prefs(context).getString(KEY_SNAPSHOT, null).orEmpty())

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    // One "file<TAB>cvar[<TAB>value]" per line; no value = absent. Paths, CVar names and values never hold a tab or a newline.
    fun encode(snap: Snapshot) = snap.flatMap { (file, cvars) -> cvars.map { (name, value) -> listOfNotNull(file, name, value).joinToString("\t") } }.joinToString("\n")

    fun decode(text: String): Snapshot = text.lines().map { it.split('\t') }.filter { it.size >= 2 }
        .groupBy({ it[0] }, { it[1] to it.getOrNull(2) }).mapValues { (_, pairs) -> pairs.toMap() }
}
