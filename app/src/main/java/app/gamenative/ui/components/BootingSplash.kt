package app.gamenative.ui.components

import android.view.KeyEvent
import android.view.MotionEvent
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.Modifier
import androidx.compose.ui.Alignment
import androidx.compose.material3.Text
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.runtime.Composable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow

import app.gamenative.R
import app.gamenative.PluviaApp
import app.gamenative.ui.util.rememberControllerConnected
import app.gamenative.wow.ui.theme.Fw
import app.gamenative.events.AndroidEvent
import app.gamenative.wow.ui.components.ArtImage
import app.gamenative.wow.ui.components.ForeverArt
import app.gamenative.wow.ui.components.FwIconButton
import app.gamenative.wow.ui.components.FwIcons
import app.gamenative.wow.ui.components.FwProgress
import app.gamenative.wow.ui.components.fwCard
import kotlinx.coroutines.delay

/** A usual start takes 20 to 30 s; the first one after a game update took over 2 minutes on a member's phone. */
internal const val SLOW_START_MS = 30_000L

private val SplashTextShadow = Shadow(Color.Black.copy(alpha = 0.8f), Offset(0f, 3f), 10f)

@Composable
fun BootingSplash(
    visible: Boolean = true,
    text: String = "Initializing...",
    progress: Float = -1f,
    /** The game itself is starting. After [SLOW_START_MS] of that a line says why it can take long. */
    launching: Boolean = false,
    onAbort: (() -> Unit)? = null,
) {
    if (visible && onAbort != null) {
        DisposableEffect(visible) {
            var start = false
            var select = false
            var l2 = false
            var r2 = false
            var aborted = false

            fun check(): Boolean = (!aborted && start && select && l2 && r2).also {
                if (it) {
                    aborted = true
                    onAbort()
                }
            }

            val keyHandler: (AndroidEvent.KeyEvent) -> Boolean = keyHandler@ { event ->
                val down = event.event.action == KeyEvent.ACTION_DOWN
                when (event.event.keyCode) {
                    KeyEvent.KEYCODE_BUTTON_START -> start = down
                    KeyEvent.KEYCODE_BUTTON_SELECT, KeyEvent.KEYCODE_BACK -> select = down
                    KeyEvent.KEYCODE_BUTTON_L2 -> l2 = down
                    KeyEvent.KEYCODE_BUTTON_R2 -> r2 = down
                    else -> return@keyHandler false
                }
                check() || (down && (start || select || l2 || r2))
            }

            val motionHandler: (AndroidEvent.MotionEvent) -> Boolean = { event ->
                event.event?.let { me ->
                    l2 = maxOf(me.getAxisValue(MotionEvent.AXIS_LTRIGGER), me.getAxisValue(MotionEvent.AXIS_BRAKE)) >= 0.3f
                    r2 = maxOf(me.getAxisValue(MotionEvent.AXIS_RTRIGGER), me.getAxisValue(MotionEvent.AXIS_GAS)) >= 0.3f
                    check()
                } ?: false
            }

            PluviaApp.events.on<AndroidEvent.KeyEvent, Boolean>(keyHandler)
            PluviaApp.events.on<AndroidEvent.MotionEvent, Boolean>(motionHandler)
            onDispose {
                PluviaApp.events.off<AndroidEvent.KeyEvent, Boolean>(keyHandler)
                PluviaApp.events.off<AndroidEvent.MotionEvent, Boolean>(motionHandler)
            }
        }
    }

    var slow by remember(launching) { mutableStateOf(false) }
    LaunchedEffect(launching) {
        if (!launching) return@LaunchedEffect
        delay(SLOW_START_MS)
        slow = true
    }

    AnimatedVisibility(
        visible = visible,
        enter = fadeIn(animationSpec = tween(durationMillis = 400)),
        exit = fadeOut(animationSpec = tween(durationMillis = 300)),
    ) {
        Box(modifier = Modifier.fillMaxSize().background(Fw.Ground)) {
            ArtImage(ForeverArt.KEY_ART, Modifier.fillMaxSize())
            Box(Modifier.fillMaxSize().background(Fw.Ground.copy(alpha = 0.6f)))
            Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.displayCutout.union(WindowInsets.systemBars))) {
                Column(
                    modifier = Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(horizontal = 21.dp, vertical = 24.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Text(
                        text = stringResource(R.string.fw_starting_wow),
                        style = Fw.Hero.copy(fontSize = 22.sp, lineHeight = 28.sp, letterSpacing = (-0.5).sp, shadow = SplashTextShadow),
                    )

                    FwProgress(fraction = progress.takeIf { it >= 0f }, modifier = Modifier.widthIn(max = 320.dp))

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(16.dp),
                    ) {
                        val status = Fw.Secondary.copy(color = Fw.Bone, shadow = SplashTextShadow)
                        Text(text = text, style = status, modifier = Modifier.weight(1f))
                        if (rememberControllerConnected()) Text(text = stringResource(R.string.fw_return_to_setup), style = status, textAlign = TextAlign.End)
                    }

                    if (slow) Text(stringResource(R.string.fw_slow_first_start), style = Fw.Secondary.copy(shadow = SplashTextShadow))
                }

                if (onAbort != null) {
                    FwIconButton(FwIcons.Back, stringResource(R.string.fw_back), onAbort, Modifier.align(Alignment.TopStart).padding(12.dp).fwCard(onArt = true))
                }
            }
        }
    }
}
