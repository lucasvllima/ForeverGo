package app.gamenative.wow.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import app.gamenative.R
import app.gamenative.ui.component.QuickMenuChoice
import app.gamenative.wow.touch.Opener
import app.gamenative.wow.touch.Openers
import app.gamenative.wow.ui.components.FwGroup
import app.gamenative.wow.ui.components.FwIcons

/** What opens the keyboard and the Quick Menu in game: the same card in Settings and in the Quick Menu. */
@Composable
internal fun OpenerCard() = FwGroup {
    val context = LocalContext.current
    var openers by remember { mutableStateOf(Openers.load(context)) }
    val (keyboard, menu) = openers
    val taps = listOf(R.string.fw_open_two, R.string.fw_open_three, R.string.fw_open_four, R.string.fw_open_button).map { stringResource(it) }
    fun change(next: Openers) {
        Openers.save(context, next)
        openers = next
    }

    QuickMenuChoice(stringResource(R.string.fw_open_keyboard), FwIcons.Keyboard, taps + stringResource(R.string.fw_paddle_off), keyboard.ordinal, { change(openers.pickKeyboard(Opener.entries[it])) })

    QuickMenuChoice(stringResource(R.string.fw_open_menu), FwIcons.Gesture, taps + stringResource(R.string.fw_open_back), menu.ordinal, { change(openers.pickMenu(Opener.entries[it])) })
}
