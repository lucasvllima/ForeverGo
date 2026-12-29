package app.gamenative.wow.touch

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.window.layout.FoldingFeature
import androidx.window.layout.WindowInfoTracker
import app.gamenative.PrefManager
import app.gamenative.ui.enums.Orientation
import java.util.EnumSet
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

/**
 * Viewport split geometry for Virtual pad mode.
 * - Normal split (`split = true, dsMode = false`): game occupies `(0, 0, w, gameBottom)`, OLED pad fills `(0, deckTop, w, h)`.
 * - Nintendo DS (`split = false, dsMode = true`): game stays full-screen `(0, 0, w, h)` while WoW's `WorldFrame` renders
 *   in `(0, 0, w, deckTop)` and the pad draws left/right OLED wings around a transparent center window in `(0, deckTop, w, h)`.
 * - Overlay (`split = false, dsMode = false`): full-screen game with translucent edge controls over `(0, 0, w, h)`.
 */
data class VirtualPadBounds(
    val split: Boolean,
    val gameBottom: Int,
    val deckTop: Int,
    val dsMode: Boolean = false,
)

/** Horizontal half-open hinge coordinates in window pixels (null when flat or non-foldable). */
data class HingeBand(val top: Int, val bottom: Int)

/** Pure layout rules for Virtual pad mode, unit-tested without Android. */
object VirtualPadLayout {
    /** Landscape screens wider than this aspect (without a horizontal hinge) use translucent overlay instead of crushing the game. */
    const val WIDE_OVERLAY_ASPECT = 1.55f

    /** Top game viewport aspect cap (matches WoWForeverScreen.largestScreenSize's 2.5:1 limit with margin). */
    private const val MAX_GAME_ASPECT = 2.45f

    /** In portrait, cap game height to 0.80 * width so WoW always gets a crisp landscape (>= 1.25:1) viewport. */
    private const val PORTRAIT_MAX_HEIGHT_RATIO = 0.80f
    private const val PORTRAIT_TARGET_FRACTION = 0.45f
    private const val SQUARE_TARGET_FRACTION = 0.49f
    private const val MIN_DECK_DP = 200f
    private const val MIN_GAME_DP = 140f
    /** Minimum screen width (dp) for Nintendo DS side-wing mode (unfolded Fold, tablet, or wide landscape). */
    const val MIN_DS_WIDTH_DP = 520f

    fun computeBounds(
        w: Int,
        h: Int,
        density: Float,
        hinge: HingeBand? = null,
        config: VirtualPadConfig = VirtualPadConfig(),
        inWorld: Boolean = true,
    ): VirtualPadBounds {
        if (w <= 0 || h <= 0) return VirtualPadBounds(split = false, gameBottom = h.coerceAtLeast(0), deckTop = 0)
        val c = config.clamped()
        val safeDensity = density.coerceAtLeast(1f)
        val minDeckPx = (MIN_DECK_DP * safeDensity).roundToInt().coerceAtMost((h * 0.52f).roundToInt())
        val minGamePx = minOf((MIN_GAME_DP * safeDensity).roundToInt(), (h * 0.35f).roundToInt())
        // On login / character select / loading screens (inWorld = false), addons haven't clipped WorldFrame yet,
        // so stay in clean top-half split mode until the character is actually in the world.
        val canDs = c.dsMode && inWorld && (w / safeDensity) >= MIN_DS_WIDTH_DP

        // 1. Half-folded horizontal tabletop hinge: align game above and controller below the fold.
        if (c.followHinge && hinge != null && hinge.bottom >= hinge.top) {
            val topSpace = hinge.top
            val bottomSpace = h - hinge.bottom
            if (topSpace >= minGamePx && bottomSpace >= minDeckPx) {
                return if (canDs) {
                    VirtualPadBounds(split = false, gameBottom = h, deckTop = hinge.bottom, dsMode = true)
                } else {
                    VirtualPadBounds(split = true, gameBottom = hinge.top, deckTop = hinge.bottom)
                }
            }
        }

        // 2. Nintendo DS dual-screen mode on wide/unfolded screens: full-screen XServer + bottom-half side wings around live WoW bar.
        if (canDs) {
            val maxByDeck = (h - minDeckPx).coerceAtLeast(minGamePx)
            // Snap to the exact 2% geometry step transmitted to WoW (TouchSession.dsGeometryCodes) so the Android wing
            // bezel and WoW's 3DS tab bar align pixel-for-pixel at every slider setting.
            val snappedFrac = (0.34f + ((c.gameHeightFraction - 0.34f) / 0.02f).roundToInt().coerceIn(0, 15) * 0.02f)
            val deckTop = (h * snappedFrac).roundToInt().coerceIn(minGamePx, maxByDeck)
            return VirtualPadBounds(split = false, gameBottom = h, deckTop = deckTop, dsMode = true)
        }

        // 3. Portrait (regular phones and unfolded foldables held vertically): handheld top-screen / bottom-pad split.
        if (h > w) {
            val target = (h * c.gameHeightFraction).roundToInt()
            val maxByAspect = (w * PORTRAIT_MAX_HEIGHT_RATIO).roundToInt()
            val maxByDeck = (h - minDeckPx).coerceAtLeast(0)
            val gameBottom = target
                .coerceAtMost(maxByAspect)
                .coerceAtMost(maxByDeck)
                .coerceAtLeast(minGamePx.coerceAtMost(h / 2))
            return VirtualPadBounds(split = true, gameBottom = gameBottom, deckTop = gameBottom)
        }

        // 4. Wide landscape without a horizontal hinge: respect the player's wideMode (Split vs Overlay).
        if (w.toFloat() / h >= WIDE_OVERLAY_ASPECT && c.wideMode == VirtualPadWideMode.OVERLAY) {
            return VirtualPadBounds(split = false, gameBottom = h, deckTop = 0)
        }

        // 5. Landscape split (Fold unfolded or wide landscape in Split mode): game on top, OLED controller below.
        val maxByDeck = (h - minDeckPx).coerceAtLeast(minGamePx)
        val gameBottom = (h * c.gameHeightFraction)
            .roundToInt()
            .coerceIn(minGamePx, maxByDeck)
        return VirtualPadBounds(split = true, gameBottom = gameBottom, deckTop = gameBottom)
    }

    /** Orientations allowed for [uiMode] and [config]: Virtual pad follows the user's orientation preference. */
    fun allowedOrientations(
        uiMode: UiMode,
        config: VirtualPadConfig = VirtualPadConfig(),
    ): EnumSet<Orientation> {
        if (uiMode != UiMode.VIRTUAL_PAD) return PrefManager.allowedOrientation
        return when (config.orientation) {
            VirtualPadOrientation.AUTO -> EnumSet.of(Orientation.PORTRAIT, Orientation.LANDSCAPE, Orientation.REVERSE_LANDSCAPE)
            VirtualPadOrientation.PORTRAIT -> EnumSet.of(Orientation.PORTRAIT)
            VirtualPadOrientation.LANDSCAPE -> EnumSet.of(Orientation.LANDSCAPE, Orientation.REVERSE_LANDSCAPE)
        }
    }
}

/** Observes Jetpack WindowManager for a half-opened horizontal fold hinge so tabletop mode snaps cleanly to the crease. */
internal class VirtualPadHingeTracker(
    context: Context,
    private val onHingeChanged: (HingeBand?) -> Unit,
) {
    private val activity = findActivity(context)
    private var scope: CoroutineScope? = null
    private var job: Job? = null
    private var last: HingeBand? = null

    fun start() {
        val act = activity ?: return
        if (job != null) return
        val s = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
        scope = s
        job = s.launch {
            runCatching {
                WindowInfoTracker.getOrCreate(act).windowLayoutInfo(act).collect { info ->
                    val feature = info.displayFeatures
                        .filterIsInstance<FoldingFeature>()
                        .firstOrNull {
                            it.orientation == FoldingFeature.Orientation.HORIZONTAL &&
                                it.state == FoldingFeature.State.HALF_OPENED
                        }
                    val next = feature?.bounds?.let { HingeBand(it.top, it.bottom) }
                    if (next != last) {
                        last = next
                        onHingeChanged(next)
                    }
                }
            }
        }
    }

    fun stop() {
        job?.cancel()
        job = null
        scope = null
        last = null
    }

    private fun findActivity(context: Context): Activity? {
        var c: Context? = context
        while (c is ContextWrapper) {
            if (c is Activity) return c
            c = c.baseContext
        }
        return null
    }
}
