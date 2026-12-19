package app.gamenative.wow.debug

import android.content.Context
import android.os.Process
import android.system.Os
import app.gamenative.wow.GraphicsRecovery
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.concurrent.thread
import timber.log.Timber

/**
 * Signal test build: who sends the signal that stops Wine, for the debug report's signals.log. One file per launch, written
 * by the app, by its own signal handler and by every Wine process (signalrecorder/signal_recorder.c), with debug logging on
 * or off. The file outlives the app, so a launch that took the app down is in the next report.
 */
object SignalLog {
    const val ENV = "FOREVERGO_SIGNAL_LOG"
    const val LIBRARY = "libsignalrecorder.so"

    private const val KEEP = 8
    private const val SAMPLE_MS = 200L
    private const val SAMPLE_FOR_MS = 60_000L
    private const val MAX_FILE_CHARS = 400_000
    private const val CALLERS = 6

    private val TIME = Regex("""^(\d{13}) """, RegexOption.MULTILINE)
    private val SENDER = Regex("""SIGNAL .*si_pid=(\d+) si_uid=(\d+) """)
    private val SYSTEM_UIDS = mapOf(0 to "root", 1000 to "Android system", 2000 to "adb shell")

    @Volatile
    private var file: File? = null

    private external fun nativeWatch(path: String): Boolean

    internal fun dir(context: Context) = File(context.filesDir, "signal_logs")

    /** A new launch. Null when the folder can't be written; the launch goes on without a record then. */
    @JvmStatic
    fun start(context: Context): File? = runCatching {
        val dir = dir(context).apply { mkdirs() }
        dir.listFiles().orEmpty().sortedByDescending { it.name }.drop(KEEP - 1).forEach { it.delete() }
        val next = File(dir, "launch-${System.currentTimeMillis()}.log")
        file = next
        log("launch started by app process ${processes()[Process.myPid()]}, debug logging ${if (DebugLog.isEnabled(context)) "on" else "off"}")
        val watching = runCatching {
            System.loadLibrary("signalrecorder")
            nativeWatch(next.path)
        }.onFailure { Timber.w(it, "No signal recorder") }.getOrDefault(false)
        if (!watching) log("the app's own signals can't be watched")
        sample(next)
        next
    }.onFailure { Timber.w(it, "No signal log") }.getOrNull()

    @JvmStatic
    fun log(message: String) {
        val target = file ?: return
        runCatching { target.appendText("${System.currentTimeMillis()} APP $message\n") }
    }

    /** [log] with the code that led here, nearest first. */
    @JvmStatic
    fun logCaller(message: String) = log(
        "$message, called by " + Throwable().stackTrace.filter { it.className != SignalLog::class.java.name }.take(CALLERS)
            .joinToString(" < ") { "${it.className.substringAfterLast('.')}.${it.methodName}:${it.lineNumber}" },
    )

    /** The launched program ended. Called before the app cleans up, so the processes still there are the ones Wine left. */
    @JvmStatic
    fun exited(pid: Int, status: Int) {
        log("the launched program, pid $pid, ended: ${exitText(status)}")
        log("processes still running:\n" + processes().values.joinToString("\n") { "    $it" })
    }

    /** Java gives 128 + the signal for a process a signal ended, which a program can also return by itself. */
    internal fun exitText(status: Int) = when {
        status == 58 -> "exit code 58 (0x3a, the lowest byte of 0xC000013A, Wine's Ctrl-C exit; its EXIT line has the full status)"
        status in 129..192 -> "$status, so ended by signal ${status - 128}, or exit code $status if it has an EXIT line"
        else -> "exit code $status"
    }

    /** Keeps a name for processes that are gone by the time their signal arrives. Wine's own also write a START line. */
    private fun sample(launch: File) = thread(isDaemon = true, name = "signal-log") {
        val seen = HashMap<Int, String>()
        val end = System.currentTimeMillis() + SAMPLE_FOR_MS
        while (file == launch && System.currentTimeMillis() < end) {
            val now = processes()
            now.filter { (pid, text) -> seen[pid] != text }.forEach { (_, text) -> log("seen $text") }
            (seen.keys - now.keys).forEach { log("gone pid=$it") }
            seen.clear()
            seen.putAll(now)
            Thread.sleep(SAMPLE_MS)
        }
    }

    private fun processes(): Map<Int, String> = File("/proc").list().orEmpty().mapNotNull { it.toIntOrNull() }.sorted().mapNotNull { pid ->
        runCatching {
            if (Os.stat("/proc/$pid").st_uid != Process.myUid()) return@mapNotNull null
            pid to describe(File("/proc/$pid"))
        }.getOrNull()
    }.toMap()

    /** The same form as the native lines. */
    internal fun describe(proc: File): String {
        val stat = File(proc, "stat").readText()
        val (_, ppid, pgrp) = stat.substringAfterLast(')').trim().split(' ')
        val cmdline = File(proc, "cmdline").readText().trimEnd('\u0000').split('\u0000')
            .joinToString(" ") { if (it.startsWith('/') && it.lastIndexOf('/') > 0) it.substringAfterLast('/') else it }.take(240)
        return "pid=${proc.name} ppid=$ppid pgrp=$pgrp name=(${stat.substringAfter('(').substringBeforeLast(')')}) cmd=[$cmdline]"
    }

    /** Newest launch first. The caller redacts it with the rest of the report. */
    fun report(context: Context): String {
        val launches = dir(context).listFiles().orEmpty().sortedByDescending { it.name }
        val packages = context.packageManager
        val text = launches.joinToString("\n") { launch ->
            val all = runCatching { launch.readText() }.getOrElse { "unreadable: $it" }
            val kept = if (all.length <= MAX_FILE_CHARS) all else all.take(MAX_FILE_CHARS / 2) + "\n[middle left out]\n" + all.takeLast(MAX_FILE_CHARS / 2)
            "===== ${launch.name} =====\n" + readableTimes(kept)
        }
        val senders = SENDER.findAll(text).map { it.groupValues[1] to it.groupValues[2].toInt() }.distinct().joinToString("\n") { (pid, uid) ->
            val user = if (uid == Process.myUid()) "this app" else SYSTEM_UIDS[uid] ?: packages.getPackagesForUid(uid)?.joinToString() ?: packages.getNameForUid(uid)
            "pid $pid, uid $uid (${user ?: "no package known"}): ${lastSeen(pid, text) ?: "never seen running, see its SIGNAL line"}"
        }
        return buildString {
            appendLine("SIGNAL: a stop signal arrived. SEND: one of the game's processes sent one. EXIT: one ended by itself. APP: the app's notes.")
            appendLine("Stop signals received: ${Regex("SIGNAL (app )?got").findAll(text).count()}")
            appendLine("Senders:\n${senders.ifEmpty { "none" }}")
            appendLine()
            appendLine(GraphicsRecovery.exitReport(context))
            append(text.ifEmpty { "no launches recorded" })
        }
    }

    /** What the log knew about a process, for a sender that was gone before the signal was handled. */
    private fun lastSeen(pid: String, text: String) =
        Regex("""(?:START|seen) (pid=$pid .*)""").findAll(text).lastOrNull()?.groupValues?.get(1)

    internal fun readableTimes(text: String): String {
        val format = SimpleDateFormat("MM-dd HH:mm:ss.SSS ", Locale.US)
        return TIME.replace(text) { format.format(Date(it.groupValues[1].toLong())) }
    }
}
