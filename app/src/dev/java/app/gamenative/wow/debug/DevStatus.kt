package app.gamenative.wow.debug

import android.content.Context
import kotlin.math.abs
import org.json.JSONObject

/**
 * What a tester at the other end of ADB is doing on this phone. Kept across app restarts, shown by [DevStatusBox] while the test goes on:
 * red and yellow until they have not been repeated for [STALE_MINUTES], green for [GREEN_SECONDS] and then it is off.
 */
internal data class DevStatus(
    val light: Light,
    val text: String,
    val atMs: Long,
    val step: Int = 0,
    /** 0 = no progress given. */
    val steps: Int = 0,
    /** The step before this one, or null for the first. */
    val before: String? = null,
) {
    enum class Light { RED, YELLOW, GREEN }

    fun minutes(nowMs: Long) = ((nowMs - atMs) / 60_000).coerceAtLeast(0)

    val endsAtMs get() = atMs + if (light == Light.GREEN) GREEN_SECONDS * 1000 else STALE_MINUTES * 60_000

    /** A stopped test must not leave the box on the phone. The clock can be set back, so a time far ahead has ended too. */
    fun hasEnded(nowMs: Long) = abs(nowMs - atMs) >= endsAtMs - atMs

    fun json(nowMs: Long): JSONObject = JSONObject()
        .put("colour", light.name.lowercase())
        .put("text", text)
        .put("age_s", ((nowMs - atMs) / 1000).coerceAtLeast(0))
        .put("stale", hasEnded(nowMs))
        .putOpt("progress", if (steps > 0) "$step/$steps" else null)

    companion object {
        /** Scripts repeat red and yellow at least every 5 minutes. */
        const val STALE_MINUTES = 10L
        const val GREEN_SECONDS = 10L
        private const val PREFS = "dev_status"
        private val PROGRESS = Regex("""(\d{1,4})/(\d{1,4})""")

        /**
         * Reads `colour|text` or `colour|text|n/m`; null is `off`. [last] is the status it replaces. Throws
         * [IllegalArgumentException] with the reason.
         */
        fun parse(arg: String, nowMs: Long, last: DevStatus?): DevStatus? {
            if (arg.trim() == "off") return null

            val parts = arg.split('|').map { it.trim().replace(Regex("\\s+"), " ") }
            require(parts.size in 2..3) { "use colour|text, colour|text|n/m or off" }
            val light = requireNotNull(Light.entries.find { it.name.lowercase() == parts[0] }) { "unknown colour '${parts[0]}', use red, yellow or green" }
            val text = parts[1]
            require(text.isNotEmpty()) { "the text is empty" }
            val (step, steps) = parts.getOrNull(2)?.let { progress ->
                val (n, m) = requireNotNull(PROGRESS.matchEntire(progress)) { "progress '$progress' isn't n/m" }.destructured
                n.toInt() to m.toInt()
            } ?: (0 to 0)
            require(parts.size == 2 || steps > 0 && step <= steps) { "progress '${parts[2]}' must be n/m with n from 0 to m" }

            // The same text with new progress is still the same step.
            val before = if (last?.text == text) last.before else last?.text
            return DevStatus(light, text, nowMs, step, steps, before)
        }

        /** A green that has had its time is off. */
        fun load(context: Context, nowMs: Long = System.currentTimeMillis()) = saved(context)?.takeUnless { it.light == Light.GREEN && it.hasEnded(nowMs) }

        private fun saved(context: Context): DevStatus? = with(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)) {
            val light = Light.entries.find { it.name == getString("light", null) } ?: return null
            DevStatus(light, getString("text", null).orEmpty(), getLong("at", 0), getInt("step", 0), getInt("steps", 0), getString("before", null))
        }

        fun save(context: Context, status: DevStatus?) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().apply {
            clear()
            status?.run {
                putString("light", light.name).putString("text", text).putLong("at", atMs)
                putInt("step", step).putInt("steps", steps).putString("before", before)
            }
        }.apply()
    }
}
