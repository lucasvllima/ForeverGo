package app.gamenative.wow.debug

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Process
import androidx.core.content.FileProvider
import android.os.SystemClock
import app.gamenative.BuildConfig
import app.gamenative.wow.GraphicsRecovery
import app.gamenative.wow.product.InstallRegistry
import app.gamenative.wow.touch.BeaconState
import app.gamenative.wow.touch.TouchOption
import app.gamenative.wow.touch.TouchSession
import app.gamenative.wow.touch.TouchSettings
import app.gamenative.wow.ui.components.Links
import java.io.File
import java.io.RandomAccessFile
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import timber.log.Timber

/**
 * Settings, Share debug report: one zip with a summary of the device and settings, Copy diagnostics, the app's logs,
 * the game's own logs and the controller test. The [Redactor] goes over everything first, but it can miss a
 * detail in a raw log, so the zip is only for the maintainers who ask for it, never for a public issue.
 */
object DebugReport {
    private const val MAX_FILE_BYTES = 1_000_000L
    private const val MAX_LOGCAT_CHARS = 3_000_000
    private const val GAME_LOGS = 8

    // GitHub refuses links over 8 KB, and one opened signed out is encoded a second time on its way through the sign-in page.
    internal const val MAX_ISSUE_URL = 5000
    private val TEXT_FILES = setOf("txt", "log")

    /** The game's folder from the last launch, for the in-game Report issue (the quick menu has no launcher). */
    @Volatile var gameFolder: File? = null

    /** The game's folder, also before the first launch since the app started. */
    internal fun gameFolder(context: Context): File? =
        gameFolder ?: InstallRegistry(context).active()?.let { File(it.root, it.product.flavorDir) }

    /** For a text that is copied or put in a link: it can repeat a name that only the game's logs hold. */
    internal fun redactor(context: Context): Redactor {
        val game = gameFolder(context)
        val logs = game?.let { newest(File(it, "Logs"), GAME_LOGS) }.orEmpty().mapNotNull { runCatching { tail(it) }.getOrNull() }
        return Redactor.of(context, game, logs)
    }

    /** Builds the zip in the cache folder. [summary] is "label: value" lines from the caller's state. */
    fun build(context: Context, summary: List<String>, gameFolder: File?, secrets: Collection<String>): File {
        WineFlightRecorder.flushNow()
        SessionTelemetry.sampleNow("report")
        val stamp = SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).format(Date())
        val dir = File(context.cacheDir, "debug_report").apply { deleteRecursively(); mkdirs() }
        val zip = File(dir, "ForeverGo-report-$stamp.zip")
        val external = context.getExternalFilesDir(null) ?: context.filesDir
        val files = LinkedHashMap<String, String>()
        fun putFile(name: String, file: File) {
            if (file.isFile) runCatching { files[name] = tail(file) }.onFailure { Timber.w(it, "Report skipped $name") }
        }

        val graphics = lastGraphics(context)?.let { "Last graphics launch: $it" }
        val systemExtras = listOf(
            "Memory page size: ${GameConfigSnapshot.memoryPageSize()}",
            "Vulkan hardware: ${GameConfigSnapshot.vulkanHardwareSummary(context)}",
            "Free storage: ${GameConfigSnapshot.storageSummary(context, gameFolder)}",
            "Shader caches: ${GameConfigSnapshot.shaderCacheSummary(context)}",
        )
        val configSection = GameConfigSnapshot.configSection(gameFolder)?.let { "\n$it\n" }.orEmpty()
        files["summary.txt"] = summaryText(summary + systemExtras + listOfNotNull(graphics, DriverEvidence.summary(context))) +
            configSection + "\n" + LaunchHistory.report(context) + "\n" + GraphicsRecovery.exitReport(context)
        files["diagnostics.txt"] = rawDiagnostics(context)
        files["logcat.txt"] = logcat()
        files["signals.log"] = runCatching { SignalLog.report(context) }.getOrElse { "unavailable: $it" }
        putFile("app.log", File(DebugLog.dir(context), "app.log"))
        putFile("app.log.1", File(DebugLog.dir(context), "app.log.1"))
        putFile("telemetry.log", SessionTelemetry.file(context))
        putFile("telemetry.prev.log", SessionTelemetry.previousFile(context))
        val wineLogs = WineFlightRecorder.dir(context)
        putFile("wine_flight.log", File(wineLogs, WineFlightRecorder.FILE_CURRENT))
        putFile("wine_flight.prev.log", File(wineLogs, WineFlightRecorder.FILE_PREVIOUS))
        putFile("wine_debug.log", File(wineLogs, WineFlightRecorder.DEBUG_CURRENT))
        putFile("wine_debug.log.1", File(wineLogs, WineFlightRecorder.DEBUG_PREVIOUS))
        newest(File(external, "crash_logs"), 5).forEach { putFile("crash_logs/${it.name}", it) }
        gameFolder?.let { game ->
            newest(File(game, "Logs"), GAME_LOGS).forEach { putFile("game/Logs/${it.name}", it) }
            newest(File(game, "Errors"), 5).forEach { putFile("game/Errors/${it.name}", it) }
        }

        // Only once everything is read: a name found in one file can be in any other.
        val redactor = Redactor.of(context, gameFolder, files.values, secrets)
        ZipOutputStream(zip.outputStream().buffered()).use { out ->
            files.forEach { (name, text) ->
                out.putNextEntry(ZipEntry(name))
                out.write(redactor.clean(text).toByteArray())
                out.closeEntry()
            }
        }
        return zip
    }

    // Keep the last launch choice available after a process crash, even if logcat has rolled over.
    internal fun recordGraphics(context: Context, summary: String) {
        context.getSharedPreferences("graphics_diagnostics", Context.MODE_PRIVATE)
            .edit().putString("last_launch", summary).apply()
    }

    /** What [recordGraphics] kept, not redacted yet, or null before the first launch. */
    private fun lastGraphics(context: Context): String? =
        context.getSharedPreferences("graphics_diagnostics", Context.MODE_PRIVATE).getString("last_launch", null)

    /** Copy diagnostics includes the last selected graphics configuration, even after a crash. */
    fun diagnostics(context: Context): String = redactor(context).clean(rawDiagnostics(context))

    private fun rawDiagnostics(context: Context): String {
        val graphics = lastGraphics(context)
        val touch = TouchOption.entries.associate { it.key to if (it.default is Boolean) TouchSettings.bool(context, it) else TouchSettings.float(context, it) }
        val extra = mapOf("uiMode" to TouchSettings.uiMode(context).key, "stickDeadzone" to TouchSettings.stickDeadzone(context), "session" to TouchSession.mode)
        val beaconAge = TouchSession.beaconAt.takeIf { it > 0 }?.let { SystemClock.uptimeMillis() - it }
        val details = diagnosticsText(
            "ForeverGo ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})",
            "${Build.MANUFACTURER} ${Build.MODEL}, Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
            touch + extra, InputRouting.recent(), TouchSession.beacon?.bits, beaconAge,
        )
        val evidence = "\n" + DriverEvidence.summary(context) + "\n\n" + GraphicsRecovery.exitReport(context)
        return if (graphics == null) details + evidence else details + "\nLast graphics launch\n" + graphics + evidence
    }

    /** Pure, unit tested. [input] is cut to its last [InputRouting.LOG_LINES]. */
    fun diagnosticsText(
        app: String,
        device: String,
        touch: Map<String, Any>,
        input: List<String>,
        beacon: Int?,
        beaconAgeMs: Long?,
    ) = buildString {
        appendLine(app)
        appendLine("Device: $device")
        appendLine()
        appendLine("Touch settings")
        touch.forEach { (key, value) -> appendLine("$key = $value") }
        appendLine()
        appendLine("Last beacon")
        appendLine(beacon?.let { "0x%06x, ${beaconAgeMs ?: "?"} ms ago: ${beaconFlags(BeaconState(it))}".format(it) } ?: "none")
        appendLine()
        appendLine("Input (last ${InputRouting.LOG_LINES})")
        input.takeLast(InputRouting.LOG_LINES).forEach { appendLine(it) }
    }

    private fun beaconFlags(b: BeaconState) = listOf(
        "session" to b.session, "window" to b.window, "uiHover" to b.uiHover, "typing" to b.typing, "edit" to b.edit, "padUi" to b.padUi,
        "combat" to b.combat, "lowHp" to b.lowHp, "noPad" to b.noPad, "cursorItem" to b.cursorItem, "alert" to b.alert,
        "interact" to b.interact, "hub" to b.hub, "dirty" to b.dirty,
    ).filter { it.second }.joinToString(" ") { it.first } + " kind=${b.kind} dock=%.2f".format(Locale.US, b.dockRight)

    fun share(context: Context, zip: File) {
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", zip)
        val send = Intent(Intent.ACTION_SEND)
            .setType("application/zip")
            .putExtra(Intent.EXTRA_STREAM, uri)
            .putExtra(Intent.EXTRA_SUBJECT, "ForeverGo debug report")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        context.startActivity(Intent.createChooser(send, "Share debug report").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    /** Quick menu Report issue: GitHub's bug form opens with the device, the version and the short report filled in. */
    fun reportIssue(context: Context) {
        val device = "${Build.MANUFACTURER} ${Build.MODEL}"
        val report = DeviceTestReport.of(context)
        Links.open(context, issueUrl(BuildConfig.GITHUB_REPO, device, soc, Build.VERSION.RELEASE, LaunchHistory.appVersion, report))
    }

    /**
     * Pure. bug_report.yml's field ids take query values. The oldest launches are left out of [report] until the link fits.
     */
    internal fun issueUrl(repo: String, device: String, soc: String, android: String, version: String, report: DeviceTestReport): String {
        fun q(s: String) = java.net.URLEncoder.encode(s, "UTF-8").replace("+", "%20")
        val form = "https://github.com/$repo/issues/new?template=bug_report.yml" +
            "&device=${q(device)}&soc=${q(soc)}&android=${q(android)}&version=${q(version)}"
        return (report.launches.size downTo 0).map { "$form&graphics=${q(report.text(launches = it))}" }
            .firstOrNull { it.length <= MAX_ISSUE_URL } ?: form
    }

    internal val soc: String
        get() {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return Build.HARDWARE
            return "${Build.SOC_MANUFACTURER} ${Build.SOC_MODEL}"
        }

    private fun summaryText(summary: List<String>) = buildString {
        appendLine("ForeverGo ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
        appendLine("Device: ${Build.MANUFACTURER} ${Build.MODEL} (${Build.DEVICE}), Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})")
        val soc = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) "${Build.SOC_MANUFACTURER} ${Build.SOC_MODEL}" else "unknown"
        appendLine("Chip: $soc, hardware ${Build.HARDWARE}")
        summary.forEach { appendLine(it) }
        appendLine()
        appendLine("Input devices")
        runCatching { InputRouting.devices().forEach { appendLine(InputRouting.describe(it)) } }
        if (ControllerTestLog.presses.isNotEmpty()) {
            appendLine()
            append(ControllerTestLog.report(emptyList()).substringBefore("\nInput devices"))
        }
    }

    /**
     * The app's part of the system log: every process running as this app, so Wine and the processes it starts
     * are included, as are Android's denials of them and an earlier run of the app that's still in the buffer.
     * Apps can read their own lines without any permission. Older logcats without `--uid` get this process only.
     */
    private fun logcat(): String = runCatching {
        val (status, text) = runLogcat("--uid", Process.myUid().toString())
        val output = if (status == 0) text else runLogcat("--pid", Process.myPid().toString()).second
        output.takeLast(MAX_LOGCAT_CHARS)
    }.getOrElse { "logcat unavailable: ${it.message}" }

    private fun runLogcat(vararg filter: String): Pair<Int, String> {
        val proc = ProcessBuilder(listOf("logcat", "-d", "-v", "threadtime") + filter).redirectErrorStream(true).start()
        val text = proc.inputStream.use { String(it.readBytes()) }
        return proc.waitFor() to text
    }

    private fun newest(dir: File, count: Int): List<File> =
        dir.listFiles { f -> f.isFile && f.extension.lowercase() in TEXT_FILES }.orEmpty().sortedByDescending { it.lastModified() }.take(count)

    /** The last [MAX_FILE_BYTES] of a file: the end of a log is where a problem shows. */
    private fun tail(file: File): String = RandomAccessFile(file, "r").use { raf ->
        val start = (raf.length() - MAX_FILE_BYTES).coerceAtLeast(0)
        raf.seek(start)
        val bytes = ByteArray((raf.length() - start).toInt())
        raf.readFully(bytes)
        (if (start > 0) "[earlier lines left out]\n" else "") + String(bytes)
    }
}
