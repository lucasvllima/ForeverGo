package app.gamenative.wow.ui

import android.content.Context
import android.view.WindowManager
import androidx.annotation.StringRes
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.automirrored.filled.Help
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalInputModeManager
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import app.gamenative.R
import app.gamenative.wow.touch.Opener
import app.gamenative.wow.touch.Openers
import app.gamenative.wow.ui.components.FwButton
import app.gamenative.wow.ui.components.FwButtonKind
import app.gamenative.wow.ui.components.FwIcons
import app.gamenative.wow.ui.components.Links
import app.gamenative.wow.ui.theme.Fw
import kotlin.math.PI
import kotlin.math.sin

/** Missing key counts as not done, so an update shows the tour once. */
object TouchTourState {
    private const val PREFS = "wow_settings"
    private const val KEY = "touch_tour_done"

    fun done(ctx: Context): Boolean =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(KEY, false)

    fun setDone(ctx: Context, done: Boolean) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(KEY, done).apply()
    }
}

private enum class Demo { INTRO, TAP_HOLD, LOOK, KEYBOARD, QUICK_MENU, SETTINGS, HELP }

private data class TourStep(@StringRes val title: Int, @StringRes val body: Int, val demo: Demo)

private val TOUR_STEPS = listOf(
    TourStep(R.string.fw_tour_play_title, R.string.fw_tour_play_body, Demo.INTRO),
    TourStep(R.string.fw_tour_tap_title, R.string.fw_tour_tap_body, Demo.TAP_HOLD),
    TourStep(R.string.fw_tour_look_title, R.string.fw_tour_look_body, Demo.LOOK),
    TourStep(R.string.fw_tour_keyboard_title, R.string.fw_tour_keyboard_body, Demo.KEYBOARD),
    TourStep(R.string.fw_tour_menu_title, R.string.fw_tour_menu_body, Demo.QUICK_MENU),
    TourStep(R.string.fw_tour_change_title, R.string.fw_tour_change_body, Demo.SETTINGS),
    TourStep(R.string.fw_tour_more_title, R.string.fw_tour_more_body, Demo.HELP),
)

private const val LOOP_MS = 2800

@Composable
fun TouchTour(onDone: () -> Unit) {
    val context = LocalContext.current
    // The tour teaches three and four fingers: a step whose tap the player changed is left out.
    val steps = remember {
        val (keyboard, menu) = Openers.load(context)
        TOUR_STEPS.filterNot { (it.demo == Demo.KEYBOARD && keyboard != Opener.THREE) || (it.demo == Demo.QUICK_MENU && menu != Opener.FOUR) }
    }
    // Saveable: locking the phone recreates the activity, and a plain remember restarted the tour at step 1.
    var index by rememberSaveable { mutableIntStateOf(0) }
    val page = rememberUpdatedState(index)
    val last = index == steps.lastIndex
    val nextFocus = remember { FocusRequester() }
    Dialog(
        onDismissRequest = onDone,
        properties = DialogProperties(usePlatformDefaultWidth = false, dismissOnClickOutside = false, decorFitsSystemWindows = false),
    ) {
        val inputMode = LocalInputModeManager.current.inputMode
        // The dialog window attaches after this frame, so focus lands on Next. By touch nothing takes it, so this runs again with
        // the first press of a controller, which would land on Skip.
        LaunchedEffect(index, inputMode) {
            withFrameNanos { }
            runCatching { nextFocus.requestFocus() }
        }
        // A dialog window stops at the camera cutout by default, which left an undimmed strip beside the scrim.
        val dialogWindow = (LocalView.current.parent as? DialogWindowProvider)?.window
        SideEffect {
            val window = dialogWindow ?: return@SideEffect
            window.attributes = window.attributes.apply { layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES }
            // Its own window also brings the system bars back; hide them like MainActivity does.
            WindowCompat.getInsetsController(window, window.decorView).run {
                hide(WindowInsetsCompat.Type.systemBars())
                systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            }
        }
        Box(Modifier.fillMaxSize().background(Fw.Dim).windowInsetsPadding(WindowInsets.displayCutout.union(WindowInsets.systemBars)).padding(12.dp), contentAlignment = Alignment.Center) {
            Column(
                Modifier
                    // The cap goes first: after fillMaxWidth the width is fixed and a later widthIn has no effect.
                    .widthIn(max = 560.dp)
                    .fillMaxWidth()
                    .focusGroup()
                    .background(Fw.Dialog, Fw.SheetShape)
                    .border(1.dp, Fw.DialogLine, Fw.SheetShape)
                    .padding(horizontal = 16.dp, vertical = 10.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                    FwButton(stringResource(R.string.fw_tour_skip), onDone, kind = FwButtonKind.Quiet)
                }
                AnimatedContent(
                    targetState = index,
                    modifier = Modifier.fillMaxWidth().pointerInput(Unit) {
                        val threshold = 60.dp.toPx()
                        var dragged = 0f
                        detectHorizontalDragGestures(
                            onDragStart = { dragged = 0f },
                            onHorizontalDrag = { _, amount -> dragged += amount },
                            onDragEnd = {
                                val i = page.value
                                if (dragged <= -threshold && i < steps.lastIndex) index = i + 1
                                else if (dragged >= threshold && i > 0) index = i - 1
                            },
                        )
                    },
                    contentAlignment = Alignment.CenterStart,
                    transitionSpec = {
                        val dir = if (targetState > initialState) 1 else -1
                        (slideInHorizontally { width -> dir * width } + fadeIn()) togetherWith
                            (slideOutHorizontally { width -> -dir * width } + fadeOut())
                    },
                ) { stepIndex ->
                    val (title, body, demo) = steps[stepIndex]
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 120.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(20.dp),
                    ) {
                        TouchDemo(demo)
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(stringResource(title), style = Fw.Title.copy(fontSize = 18.sp, lineHeight = 23.sp))
                            Text(stringResource(body), style = Fw.Secondary)
                            TourDots(stepIndex, steps.size)
                        }
                    }
                }
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (index > 0) FwButton(stringResource(R.string.fw_back), { index -= 1 }, kind = FwButtonKind.Quiet)

                    Spacer(Modifier.weight(1f))

                    if (last) {
                        FwButton(stringResource(R.string.fw_tour_open_help), {
                            Links.open(context, Links.GUIDES)
                            onDone()
                        }, kind = FwButtonKind.Ghost)
                    }

                    FwButton(
                        stringResource(if (last) R.string.fw_tour_done else R.string.fw_tour_next),
                        { if (last) onDone() else index += 1 },
                        Modifier.focusRequester(nextFocus),
                    )
                }
            }
        }
    }
}

@Composable
private fun TourDots(current: Int, count: Int) {
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        repeat(count) { i ->
            Box(Modifier.size(6.dp).background(if (i == current) Fw.Accent else Fw.Rule, CircleShape))
        }
    }
}

@Composable
private fun TouchDemo(kind: Demo) {
    if (kind == Demo.SETTINGS || kind == Demo.HELP) DemoGlyph(kind) else DemoMotion(kind)
}

@Composable
private fun DemoMotion(kind: Demo) {
    val transition = rememberInfiniteTransition()
    val t by transition.animateFloat(
        initialValue = 0f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(tween(LOOP_MS, easing = LinearEasing), RepeatMode.Restart),
    )
    Canvas(Modifier.size(168.dp, 120.dp)) {
        phoneOutline()
        val c = Offset(size.width / 2f, size.height / 2f)
        when (kind) {
            Demo.INTRO -> tourDot(c, t)
            // Tap fills the first half; the hold ring sweeps the remaining 0.8s.
            Demo.TAP_HOLD -> if (t < 0.5f) tourDot(c, t / 0.5f) else {
                tourDot(c, 1f)
                holdRing(c, (t - 0.5f) / 0.5f * 360f)
            }
            Demo.LOOK -> if (t < 0.5f) {
                val p = t / 0.5f
                tourDot(Offset(c.x + (p * 2f - 1f) * 44.dp.toPx(), c.y), (p / 0.4f).coerceAtMost(1f))
            } else {
                val p = (t - 0.5f) / 0.5f
                val spread = sin(p * PI).toFloat() * 26.dp.toPx()
                val gap = 12.dp.toPx()
                val ripple = (p / 0.3f).coerceAtMost(1f)
                tourDot(Offset(c.x - gap - spread, c.y), ripple)
                tourDot(Offset(c.x + gap + spread, c.y), ripple)
            }
            Demo.KEYBOARD -> fingerRow(3, (t / 0.55f).coerceAtMost(1f))
            Demo.QUICK_MENU -> fingerRow(4, (t / 0.55f).coerceAtMost(1f))
            Demo.SETTINGS, Demo.HELP -> Unit
        }
    }
}

@Composable
private fun DemoGlyph(kind: Demo) {
    Box(Modifier.size(168.dp, 120.dp), contentAlignment = Alignment.Center) {
        if (kind == Demo.HELP) {
            Icon(FwIcons.Help, contentDescription = null, tint = Fw.Accent, modifier = Modifier.size(56.dp))
        } else {
            Box(
                Modifier.size(80.dp).background(Fw.Raised, Fw.CardShape).border(1.dp, Fw.Rule, Fw.CardShape),
                contentAlignment = Alignment.Center,
            ) {
                Icon(FwIcons.Settings, contentDescription = null, tint = Fw.Accent, modifier = Modifier.size(56.dp))
            }
        }
    }
}

private fun DrawScope.phoneOutline() {
    val inset = 16.dp.toPx()
    val radius = 18.dp.toPx()
    drawRoundRect(
        color = Fw.Rule,
        topLeft = Offset(inset, inset),
        size = Size(size.width - inset * 2, size.height - inset * 2),
        cornerRadius = CornerRadius(radius, radius),
        style = Stroke(2.dp.toPx()),
    )
}

private fun DrawScope.tourDot(at: Offset, ripple: Float) {
    val dotR = 9.dp.toPx()
    val p = ripple.coerceIn(0f, 1f)
    if (p < 1f) {
        drawCircle(
            color = Fw.Accent.copy(alpha = 0.9f * (1f - p)),
            radius = dotR + (17.dp.toPx() - dotR) * p,
            center = at,
            style = Stroke(2.dp.toPx()),
        )
    }
    drawCircle(color = Fw.Accent.copy(alpha = 0.9f), radius = dotR, center = at)
}

private fun DrawScope.holdRing(at: Offset, sweep: Float) {
    val r = 14.dp.toPx()
    drawArc(
        color = Fw.Accent.copy(alpha = 0.9f),
        startAngle = -90f,
        sweepAngle = sweep,
        useCenter = false,
        topLeft = Offset(at.x - r, at.y - r),
        size = Size(r * 2f, r * 2f),
        style = Stroke(width = 2.dp.toPx(), cap = StrokeCap.Round),
    )
}

private fun DrawScope.fingerRow(count: Int, ripple: Float) {
    val gap = if (count >= 4) 26.dp.toPx() else 34.dp.toPx()
    val mid = (count - 1) / 2f
    val y = size.height / 2f
    val x0 = size.width / 2f
    repeat(count) { i -> tourDot(Offset(x0 + (i - mid) * gap, y), ripple) }
}
