package app.gamenative.wow.debug

import android.content.Context
import android.content.pm.PackageManager
import android.os.StatFs
import android.system.Os
import android.system.OsConstants
import com.winlator.xenvironment.ImageFs
import java.io.File
import java.util.Locale

/**
 * Zero-runtime-cost static diagnostics collected only when the user exports a debug report.
 *
 * Extracts an allowlisted set of graphics/display/audio CVars from `WTF/Config.wtf` (never account,
 * realm or identity CVars), plus memory page size, Vulkan hardware feature version, free storage
 * and shader cache sizes.
 */
internal object GameConfigSnapshot {
    // Strict allowlist: only graphics, display, performance and audio settings.
    internal val ALLOWED_CVARS = setOf(
        "gxapi",
        "gxmaximize",
        "gxwindow",
        "gxresolution",
        "gxrefresh",
        "gxtriplebuffer",
        "gxallowcachelessshadermode",
        "gxadapter",
        "graphicsquality",
        "renderscale",
        "resamplequality",
        "resamplesharpness",
        "maxfps",
        "maxfpsbk",
        "vsync",
        "msaaquality",
        "msaaalphatest",
        "ffxantialiasingmode",
        "graphicsshadowquality",
        "graphicsliquiddetail",
        "graphicsparticledensity",
        "graphicsssao",
        "graphicsdeptheffects",
        "graphicslightingquality",
        "graphicsoutlinemode",
        "graphicstextureresolution",
        "graphicsspelldensity",
        "graphicsprojectedtextures",
        "graphicsviewdistance",
        "graphicsenvironmentdetail",
        "graphicsgroundclutter",
        "graphicscomputeeffects",
        "giquality",
        "secondarylighting",
        "physicslevel",
        "raidgraphicsquality",
        "sound_enableallsound",
    )

    private val SET_LINE = Regex("""^\s*SET\s+([A-Za-z0-9_]+)\s+"([^"\r\n]*)"\s*$""", RegexOption.IGNORE_CASE)

    /** Pure, unit-testable parser returning sorted allowlisted `key = value` lines from `Config.wtf`. */
    fun parseConfigWtf(lines: Iterable<String>): List<String> {
        val found = LinkedHashMap<String, String>()
        for (raw in lines) {
            val match = SET_LINE.matchEntire(raw) ?: continue
            val key = match.groupValues[1]
            if (key.lowercase(Locale.US) in ALLOWED_CVARS) {
                found[key] = match.groupValues[2]
            }
        }
        return found.entries.sortedBy { it.key.lowercase(Locale.US) }.map { "${it.key} = ${it.value}" }
    }

    /** Formats the allowlisted Config.wtf section for `summary.txt`, or null if no Config.wtf exists. */
    fun configSection(gameFolder: File?): String? {
        val file = gameFolder?.let { File(it, "WTF/Config.wtf") } ?: return null
        if (!file.isFile) return null
        val pairs = runCatching { parseConfigWtf(file.readLines()) }.getOrDefault(emptyList())
        if (pairs.isEmpty()) return null
        return "Game graphics config (Config.wtf)\n" + pairs.joinToString("\n")
    }

    /** Memory page size (e.g. `4 KB` or `16 KB`), important for ELF alignment on Android 15/16 devices. */
    fun memoryPageSize(): String = runCatching {
        val bytes = Os.sysconf(OsConstants._SC_PAGESIZE)
        if (bytes > 0) "${bytes / 1024} KB" else "unknown"
    }.getOrDefault("unknown")

    /** System Vulkan hardware level & API version reported by Android's PackageManager (zero native/driver risk). */
    fun vulkanHardwareSummary(context: Context): String = runCatching {
        val features = context.packageManager.systemAvailableFeatures.orEmpty()
        val level = features.firstOrNull { it.name == PackageManager.FEATURE_VULKAN_HARDWARE_LEVEL }?.version
        val version = features.firstOrNull { it.name == PackageManager.FEATURE_VULKAN_HARDWARE_VERSION }?.version
        if (level == null && version == null) return@runCatching "not advertised"
        val parts = mutableListOf<String>()
        level?.let { parts.add("level $it") }
        version?.let { v ->
            val major = (v shr 22) and 0x3FF
            val minor = (v shr 12) and 0x3FF
            val patch = v and 0xFFF
            parts.add("version $major.$minor.$patch")
        }
        parts.joinToString(", ")
    }.getOrDefault("unknown")

    /** The packed Vulkan version Android states for the phone's own driver, 0 when it states none. */
    fun vulkanHardwareVersion(context: Context): Int = runCatching {
        context.packageManager.systemAvailableFeatures.orEmpty().firstOrNull { it.name == PackageManager.FEATURE_VULKAN_HARDWARE_VERSION }?.version
    }.getOrNull() ?: 0

    /** Free space in internal app storage and (if present) the game folder. */
    fun storageSummary(context: Context, gameFolder: File?): String = buildList {
        freeGb(context.filesDir)?.let { add("internal %.1f GB free".format(Locale.US, it)) }
        gameFolder?.takeIf { it.exists() }?.let { dir ->
            freeGb(dir)?.let { add("game storage %.1f GB free".format(Locale.US, it)) }
        }
    }.joinToString(", ").ifEmpty { "unknown" }

    private fun freeGb(dir: File): Double? = runCatching {
        StatFs(dir.absolutePath).availableBytes.toDouble() / (1024.0 * 1024.0 * 1024.0)
    }.getOrNull()

    /** Total sizes of Mesa shader cache and DXVK state/Vulkan pipeline caches inside imagefs. */
    fun shaderCacheSummary(context: Context): String = runCatching {
        val cacheDir = File(ImageFs.find(context).rootDir, ImageFs.CACHE_PATH)
        shaderCacheSummary(cacheDir)
    }.getOrDefault("unavailable")

    internal fun shaderCacheSummary(cacheDir: File): String {
        if (!cacheDir.isDirectory) return "empty"
        var mesaBytes = 0L
        var dxvkStateBytes = 0L
        var dxvkVkBytes = 0L
        var dxvkVkCount = 0
        for (entry in cacheDir.listFiles().orEmpty()) {
            val name = entry.name
            when {
                name.startsWith("mesa_shader_cache") -> mesaBytes += dirSizeBounded(entry)
                name.endsWith(".dxvk-cache") && entry.isFile -> dxvkStateBytes += entry.length()
                (name.endsWith(".vk-pipeline-cache") || name.endsWith(".dxvk-vkcache")) && entry.isFile -> {
                    dxvkVkBytes += entry.length()
                    dxvkVkCount++
                }
            }
        }
        return "mesa=%s, dxvk_state=%s, dxvk_vk=%s (%d files)".format(
            Locale.US,
            formatSize(mesaBytes),
            formatSize(dxvkStateBytes),
            formatSize(dxvkVkBytes),
            dxvkVkCount,
        )
    }

    private fun dirSizeBounded(root: File, maxEntries: Int = 5_000): Long {
        if (root.isFile) return root.length()
        if (!root.isDirectory) return 0L
        var total = 0L
        var seen = 0
        val stack = ArrayDeque<File>()
        stack.addLast(root)
        while (stack.isNotEmpty() && seen < maxEntries) {
            val cur = stack.removeLast()
            for (child in cur.listFiles().orEmpty()) {
                seen++
                if (child.isFile) total += child.length()
                else if (child.isDirectory) stack.addLast(child)
                if (seen >= maxEntries) break
            }
        }
        return total
    }

    private fun formatSize(bytes: Long): String = when {
        bytes <= 0L -> "0 B"
        bytes < 1024L * 1024L -> "%.0f KB".format(Locale.US, bytes / 1024.0)
        else -> "%.1f MB".format(Locale.US, bytes / (1024.0 * 1024.0))
    }
}
