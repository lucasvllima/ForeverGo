package app.gamenative.wow.ui

import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.FirstBaseline
import kotlin.math.roundToInt
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.geometry.Offset
import androidx.compose.foundation.Image
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.Modifier
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Alignment
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.foundation.border
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.semantics
import androidx.compose.runtime.Composable
import androidx.compose.foundation.clickable
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.ui.res.stringResource
import androidx.compose.foundation.layout.size
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.MenuDefaults
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.width
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.height
import androidx.compose.ui.focus.focusProperties
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.absolutePadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.ui.unit.IntSize
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Search
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Settings
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.interaction.MutableInteractionSource

import android.content.Context
import app.gamenative.R
import app.gamenative.wow.debug.DebugTimeline
import androidx.compose.ui.platform.LocalContext
import app.gamenative.ui.screen.wow.WoWLauncherState
import app.gamenative.ui.screen.wow.auth.BattleNetBrowserLogin
import app.gamenative.wow.product.WowProduct
import app.gamenative.ui.util.rememberControllerConnected
import app.gamenative.wow.ui.components.FwIcons
import app.gamenative.wow.ui.components.FwChevron
import app.gamenative.wow.ui.components.FwDialog
import app.gamenative.wow.ui.components.ShrinkText
import app.gamenative.wow.ui.components.fwCard
import app.gamenative.wow.ui.components.keepFocus
import app.gamenative.wow.ui.components.LocalFocusReturn
import app.gamenative.wow.ui.theme.Fw
import app.gamenative.wow.ui.components.FwTone
import app.gamenative.wow.ui.components.FwBadge
import app.gamenative.wow.ui.components.fwFocus
import app.gamenative.wow.ui.components.ArtImage
import app.gamenative.wow.ui.components.ForeverArt
import app.gamenative.wow.ui.components.FwProgress
import app.gamenative.wow.ui.components.FwCheckbox
import app.gamenative.wow.ui.components.FwStatusPill
import app.gamenative.GameSessionService
import app.gamenative.PluviaApp
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.ui.window.Dialog

@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun HomeScreen(
    launcher: LauncherController,
    addonUpdates: Int?,
    addonCount: Int?,
    onOpenAddons: () -> Unit,
    onOpenGame: () -> Unit,
    onOpenAccount: () -> Unit,
    onOpenAppSettings: () -> Unit,
    onOpenOvernight: () -> Unit = {},
) {
    val context = LocalContext.current
    val playFocus = remember { FocusRequester() }
    val gearFocus = remember { FocusRequester() }
    val addonsFocus = remember { FocusRequester() }
    val group = remember { FocusRequester() }
    var tour by remember { mutableStateOf(!TouchTourState.done(context)) }
    var askSignIn by remember { mutableStateOf<(() -> Unit)?>(null) }

    Box(Modifier.fillMaxSize()) {
        val (bleedLeft, bleedRight) = LocalHeroBleed.current
        Box(Modifier.fillMaxSize().background(Fw.Stone))
        ArtImage(ForeverArt.KEY_ART, Modifier.fillMaxSize())
        // Full-bleed like the art, not inside the padded content, where they stopped at the cutout inset. Between them the art keeps its strength.
        Box(Modifier.fillMaxWidth().height(100.dp).background(Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.45f), Color.Transparent))))
        Box(Modifier.fillMaxSize().background(FootShade))
        BoxWithConstraints(Modifier.fillMaxSize().absolutePadding(left = bleedLeft, right = bleedRight)) {
            // An 832 dp phone less its camera and the widest rail is still wide.
            val narrow = maxWidth < 700.dp
            val room = maxWidth - Edge * 2
            val density = LocalDensity.current
            var tiles by remember { mutableStateOf(with(density) { IntSize(229.dp.roundToPx(), 186.dp.roundToPx()) }) }
            val (tilesWidth, tilesHeight) = with(density) { tiles.width.toDp() to tiles.height.toDp() }
            val tilesTop = if (narrow) 56.dp else 67.dp
            val tilesBottom = tilesTop + tilesHeight
            // One line of text leaves the top of its 48 dp empty, so the shortcuts may reach into that.
            val controls = Edge + PlayHeight + LineHeight - 8.dp
            val height = maxOf(maxHeight, if (narrow) tilesBottom + controls else maxOf(tilesBottom + 12.dp, 108.dp + controls))
            val beside = room - tilesWidth - 12.dp
            // In here, where the button is there by then.
            LaunchedEffect(Unit) { runCatching { playFocus.requestFocus() } }
            // With no control to go back to, as after a touch, the way in from the rail is to Play, not to the nearest shortcut.
            val back = LocalFocusReturn.current
            val toPlay = Modifier.focusProperties { enter = { if (back.group === group) FocusRequester.Default else playFocus } }
            Box(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
                Box(Modifier.fillMaxWidth().height(height).then(toPlay).keepFocus(group)) {
                    HomeHeader()

                    Shortcuts(
                        launcher = launcher,
                        addonUpdates = addonUpdates,
                        addonCount = addonCount,
                        // Read again after a pick in the dialog; it is no Compose state.
                        browserLogin = remember(askSignIn) { BattleNetBrowserLogin.enabled(context) },
                        rowHeight = if (narrow) 56.dp else 62.dp,
                        addonsFocus = addonsFocus,
                        onOpenAddons = onOpenAddons,
                        onOpenGame = onOpenGame,
                        onOpenAccount = onOpenAccount,
                        onOpenAppSettings = onOpenAppSettings,
                        modifier = Modifier.padding(top = tilesTop).onSizeChanged { tiles = it },
                    )

                    BottomCluster(
                        launcher = launcher,
                        lineWidth = if (tilesBottom <= height - controls) room else beside,
                        textWidth = beside,
                        playFocus = playFocus,
                        gearFocus = gearFocus,
                        addonsFocus = addonsFocus,
                        onOpenGame = onOpenGame,
                        onOpenOvernight = onOpenOvernight,
                        onNeedSignIn = { askSignIn = it },
                    )

                    CornerHint()
                }
            }
        }
    }
    if (askSignIn != null) {
        SignInPickDialog(
            onPick = { browser ->
                BattleNetBrowserLogin.setEnabled(context, browser)
                val go = askSignIn
                askSignIn = null
                go?.invoke()
            },
            onDismiss = { askSignIn = null },
        )
    }
    // Sign-in picker and a live game session own the screen; the tour waits.
    if (tour && askSignIn == null && PluviaApp.xEnvironment == null) {
        TouchTour {
            TouchTourState.setDone(context, true)
            tour = false
        }
    }
}

private val Edge = 21.dp
private val PlayHeight = 52.dp

/** Always kept above Play, so nothing below it moves with what it says. */
private val LineHeight = 48.dp

private val FootShade = Brush.verticalGradient(0.55f to Color.Transparent, 0.8f to Fw.Rail.copy(alpha = 0.55f), 1f to Fw.Rail.copy(alpha = 0.7f))
private val HeroTextShadow = Shadow(Color.Black.copy(alpha = 0.8f), Offset(0f, 3f), 10f)

/**
 * Cuts a one-line Text's box down to its capitals plus [pad]. Manrope's caps are 0.72 em, under an ascent of 1.07 em and over a
 * descent of 0.3 em, and Compose ignores a single line's lineHeight below that. The glyphs still draw in full: nothing clips.
 */
private fun Modifier.capBox(fontSize: TextUnit, pad: Dp) = layout { measurable, constraints ->
    val placeable = measurable.measure(constraints)
    val baseline = placeable[FirstBaseline]
    val top = (baseline - (fontSize.toPx() * 0.72f).roundToInt() - pad.roundToPx()).coerceAtLeast(0)
    layout(placeable.width, baseline + pad.roundToPx() - top) { placeable.place(0, -top) }
}

@Composable
private fun HomeHeader() {
    Row(
        Modifier.fillMaxWidth().padding(start = 18.dp, end = Edge, top = 15.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.Top,
    ) {
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            Image(painterResource(R.drawable.fg_emblem), contentDescription = stringResource(R.string.app_name), modifier = Modifier.size(72.dp))

            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                val franchise = Fw.Label.copy(fontSize = 11.sp, color = Fw.Bone, shadow = HeroTextShadow)
                Text(stringResource(R.string.fw_home_franchise).uppercase(), style = franchise, maxLines = 1, modifier = Modifier.capBox(franchise.fontSize, 0.5.dp))
                Text(stringResource(R.string.fw_home_title), style = Fw.Hero.copy(shadow = HeroTextShadow), maxLines = 1, modifier = Modifier.capBox(Fw.Hero.fontSize, 0.5.dp))
            }
        }

        if (DebugTimeline.on) FwStatusPill(stringResource(R.string.fw_debugging_on), FwTone.Warn)
    }
}

@Composable
private fun BoxScope.Shortcuts(
    launcher: LauncherController,
    addonUpdates: Int?,
    addonCount: Int?,
    browserLogin: Boolean,
    rowHeight: Dp,
    addonsFocus: FocusRequester,
    onOpenAddons: () -> Unit,
    onOpenGame: () -> Unit,
    onOpenAccount: () -> Unit,
    onOpenAppSettings: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val update = launcher.appUpdate
    val divider = @Composable { HorizontalDivider(Modifier.padding(horizontal = 16.dp), color = Fw.ScrimLine) }
    // A long text first widens the card, then takes a second line.
    Column(Modifier.align(Alignment.TopEnd).padding(end = Edge).then(modifier).widthIn(229.dp, 257.dp).width(IntrinsicSize.Max).fwCard(onArt = true)) {
        Shortcut(
            title = stringResource(R.string.fw_addons),
            icon = FwIcons.Addons,
            detail = when {
                addonCount == null -> stringResource(R.string.fw_browse_and_install_addons)
                addonUpdates != null && addonUpdates > 0 -> stringResource(R.string.fw_1_s_installed_2_s_updates, addonCount, addonUpdates)
                else -> stringResource(R.string.fw_1_s_installed, addonCount)
            },
            badge = addonUpdates?.takeIf { it > 0 }?.toString(),
            height = rowHeight,
            onClick = onOpenAddons,
            modifier = Modifier.focusRequester(addonsFocus),
        )

        divider()

        Shortcut(
            title = stringResource(R.string.fw_battle_net_login),
            icon = FwIcons.Account,
            detail = stringResource(loginTileRes(browserLogin, launcher.hasSavedLogin)),
            height = rowHeight,
            onClick = onOpenAccount,
        )

        divider()

        Shortcut(
            title = stringResource(if (update != null) R.string.fw_app_update else R.string.fw_app),
            icon = FwIcons.AppInfo,
            detail = when {
                launcher.isDownloadingAppUpdate -> stringResource(R.string.fw_app_update_progress, (launcher.appUpdateProgress * 100).toInt())
                update != null -> stringResource(R.string.fw_app_1_s_available, update.version)
                else -> shownVersion
            },
            detailColor = if (launcher.isDownloadingAppUpdate || update != null) Fw.Link else Fw.Ash,
            height = rowHeight,
            onClick = onOpenAppSettings,
            below = if (launcher.isDownloadingAppUpdate) {
                { FwProgress(launcher.appUpdateProgress, Modifier.padding(top = 4.dp)) }
            } else {
                null
            },
        )

        if (launcher.canConvertToLaunch) {
            divider()

            Shortcut(
                title = stringResource(R.string.fw_game_files),
                icon = FwIcons.Files,
                detail = stringResource(R.string.fw_launch_version_available),
                detailColor = Fw.Link,
                height = rowHeight,
                onClick = onOpenGame,
            )
        }
    }
}

/** The Battle.net browser login wins at launch over a saved email login. */
internal fun loginTileRes(browserLogin: Boolean, hasSavedLogin: Boolean) = when {
    browserLogin -> R.string.fw_browser_sign_in_on_play
    hasSavedLogin -> R.string.fw_login_saved_on_this_device
    else -> R.string.fw_no_login_saved
}

@Composable
private fun Shortcut(
    title: String,
    icon: ImageVector,
    detail: String,
    height: Dp,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    detailColor: Color = Fw.Ash,
    badge: String? = null,
    below: (@Composable () -> Unit)? = null,
) {
    val interaction = remember { MutableInteractionSource() }
    Row(
        modifier
            .fillMaxWidth()
            .heightIn(min = height)
            .fwFocus(interaction, Fw.CardShape, lift = false)
            .clickable(interactionSource = interaction, indication = null, role = Role.Button, onClick = onClick)
            .padding(start = 16.dp, end = 14.dp, top = 6.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(icon, contentDescription = null, tint = Fw.SoftGold, modifier = Modifier.size(21.dp))

        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = Fw.RowTitle, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(detail, style = Fw.Data.copy(color = detailColor), maxLines = 2, overflow = TextOverflow.Ellipsis)
            below?.invoke()
        }

        if (badge != null) FwBadge(badge)

        FwChevron()
    }
}

@Composable
private fun BoxScope.BottomCluster(
    launcher: LauncherController,
    lineWidth: Dp,
    textWidth: Dp,
    playFocus: FocusRequester,
    gearFocus: FocusRequester,
    addonsFocus: FocusRequester,
    onOpenGame: () -> Unit,
    onOpenOvernight: () -> Unit,
    onNeedSignIn: (() -> Unit) -> Unit,
) {
    val anywayFocus = remember { FocusRequester() }
    val launchAnyway = launcher.versionStatus?.isOutdated == true && !launcher.busy && !launcher.filesMissing
    Column(Modifier.align(Alignment.BottomStart).padding(start = Edge, end = Edge, bottom = Edge)) {
        StatusLine(launcher, textWidth, Modifier.widthIn(max = lineWidth)) {
            if (launchAnyway) LaunchAnyway(launcher, Modifier.focusRequester(anywayFocus).focusProperties { down = playFocus }, onNeedSignIn)
        }

        PlayRow(
            launcher = launcher,
            playFocus = playFocus,
            gearFocus = gearFocus,
            addonsFocus = addonsFocus,
            above = anywayFocus.takeIf { launchAnyway },
            onOpenGame = onOpenGame,
            onOpenOvernight = onOpenOvernight,
            onNeedSignIn = onNeedSignIn,
        )
    }
}

/**
 * What the game is up to, in one place for every state: a dot, the text, and [action] at its end. A text of more than two lines
 * grows upwards, away from Play. [textWidth] is the room beside the shortcuts, which only such a text can reach.
 */
@Composable
private fun StatusLine(launcher: LauncherController, textWidth: Dp, modifier: Modifier = Modifier, action: @Composable () -> Unit) {
    val version = launcher.versionStatus
    val busy = launcher.busy
    val error = launcher.errorMessage.takeIf { !busy }
    val dot = when {
        busy -> Fw.Accent
        error != null -> Fw.Warn
        launcher.filesMissing -> Fw.Muted
        version?.isOutdated == true || launcher.canConvertToLaunch -> Fw.Accent
        version == null || launcher.isCheckingVersion || !launcher.versionChecked -> Fw.Muted
        else -> Fw.Ok
    }
    Box(modifier.heightIn(min = LineHeight), contentAlignment = Alignment.CenterStart) {
        // The action stays right above Play: higher up it would lie on the shortcuts.
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            // Under the text of a running update is its bar.
            Row(Modifier.weight(1f, fill = false).widthIn(max = textWidth).heightIn(min = LineHeight).wrapContentHeight().padding(vertical = if (busy) 13.dp else 6.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                // As high as the first line of the text, so it stands beside that one.
                Box(Modifier.padding(start = 2.dp).height(with(LocalDensity.current) { LineText.lineHeight.toDp() }), contentAlignment = Alignment.Center) {
                    Box(Modifier.size(7.dp).background(dot, CircleShape))
                }

                when {
                    busy -> Text(if (launcher.isUpdating) launcher.updateStatusText else launcher.statusText, style = LineStrong, maxLines = 3, overflow = TextOverflow.Ellipsis)
                    error != null -> Text(error, style = LineStrong, maxLines = 6, overflow = TextOverflow.Ellipsis)
                    launcher.filesMissing -> Column {
                        Text(stringResource(R.string.fw_game_not_installed), style = LineStrong)
                        Text(stringResource(R.string.fw_download_the_game_or_find_the_copy), style = LineText)
                    }
                    version?.isOutdated == true -> Versions(version.localVersion, version.remoteVersion)
                    else -> StateAndVersion(launcher)
                }
            }

            action()
        }

        // LauncherController stores the status line, not a 0..1 fraction.
        if (busy) FwProgress(null, Modifier.align(Alignment.BottomStart).padding(bottom = 6.dp).width(245.dp))
    }
}

private val LineText = Fw.Secondary.copy(lineHeight = 17.sp, fontSize = 12.5.sp, color = Fw.Symbol, shadow = Shadow(Color.Black.copy(alpha = 0.9f), Offset(0f, 2f), 6f))
private val LineStrong = LineText.copy(fontWeight = FontWeight(680), color = Fw.Bone)

@Composable
private fun LineRule() = Box(Modifier.size(1.dp, 12.dp).background(Fw.Ash.copy(alpha = 0.5f)))

@Composable
private fun Versions(installed: String, available: String) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(installed, style = LineText, maxLines = 1)
        Icon(FwIcons.Arrow, contentDescription = null, tint = Fw.Accent, modifier = Modifier.size(15.dp))
        Text(available, style = LineStrong, maxLines = 1)
    }
}

@Composable
private fun StateAndVersion(launcher: LauncherController) {
    val version = launcher.versionStatus
    val state = when {
        launcher.canConvertToLaunch -> R.string.fw_wow_forever_is_out
        launcher.isCheckingVersion || !launcher.versionChecked -> R.string.fw_checking_for_game_updates
        version == null -> R.string.fw_game_version_unknown_offline
        else -> R.string.fw_game_up_to_date
    }
    // The title above already says Forever; any other version of the game is named here.
    val name = launcher.files.product?.takeIf { it != WowProduct.FOREVER }?.displayName
    val detail = listOfNotNull(name, version?.localVersion).joinToString(" · ")
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(stringResource(state), style = LineStrong, modifier = Modifier.weight(1f, fill = false))
        if (detail.isNotEmpty()) {
            LineRule()
            Text(detail, style = LineText, maxLines = 1)
        }
    }
}

@Composable
private fun PlayRow(
    launcher: LauncherController,
    playFocus: FocusRequester,
    gearFocus: FocusRequester,
    addonsFocus: FocusRequester,
    /** What Up from the main button goes to, when something is there. */
    above: FocusRequester?,
    onOpenGame: () -> Unit,
    onOpenOvernight: () -> Unit,
    onNeedSignIn: (() -> Unit) -> Unit,
) {
    val version = launcher.versionStatus
    val context = LocalContext.current
    val notifications = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { launcher.launchGame() }
    val play = { if (GameSessionService.claimNotificationPrompt(context)) notifications.launch(android.Manifest.permission.POST_NOTIFICATIONS) else launcher.launchGame() }
    val focus = Modifier.focusRequester(playFocus).focusProperties {
        right = if (launcher.filesMissing) addonsFocus else gearFocus
        above?.let { up = it }
    }
    Row(horizontalArrangement = Arrangement.spacedBy(9.dp), verticalAlignment = Alignment.CenterVertically) {
        when {
            launcher.busy -> PlayButton(stringResource(R.string.fw_working), null, false, {}, focus)
            launcher.filesMissing -> PlayButton(stringResource(R.string.fw_install), FwIcons.Download, true, onOpenGame, focus)
            version?.isOutdated == true -> PlayButton(stringResource(R.string.fw_update), FwIcons.Download, true, launcher::performUpdate, focus)
            else -> PlayButton(stringResource(R.string.fw_play), FwIcons.Play, launcher.canPlay, { signInFirst(launcher, context, onNeedSignIn, play) }, focus)
        }

        if (!launcher.filesMissing) {
            GearButton(gearFocus, playFocus, onOpenGame, onOpenOvernight)

            // Weighted, so a long label gives way before Play and the options do.
            AutoStartCheckbox(stringResource(R.string.fw_auto_start), Modifier.weight(1f, fill = false).height(PlayHeight), onArt = true)
        }
    }
}

/** Also in the game's Quick Menu. It only saves the choice: ticking it never starts the game right away. */
@Composable
internal fun AutoStartCheckbox(label: String, modifier: Modifier = Modifier, maxLines: Int = 1, onArt: Boolean = false) {
    val context = LocalContext.current
    var on by remember { mutableStateOf(WoWLauncherState.startsOnOpen(context)) }
    FwCheckbox(
        label = label,
        checked = on,
        onCheckedChange = {
            on = it
            WoWLauncherState.setStartsOnOpen(context, it)
        },
        modifier = modifier,
        maxLines = maxLines,
        onArt = onArt,
    )
}

@Composable
private fun LaunchAnyway(launcher: LauncherController, focus: Modifier, onNeedSignIn: (() -> Unit) -> Unit) {
    val context = LocalContext.current
    val interaction = remember { MutableInteractionSource() }
    Row(verticalAlignment = Alignment.CenterVertically) {
        LineRule()

        Row(
            focus
                .height(LineHeight)
                .widthIn(min = 48.dp)
                .clickable(interactionSource = interaction, indication = null, role = Role.Button) { signInFirst(launcher, context, onNeedSignIn, launcher::launchGame) }
                .padding(horizontal = 6.dp, vertical = 9.dp)
                .fwFocus(interaction, Fw.ButtonShape, lift = false)
                .padding(horizontal = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(stringResource(R.string.fw_launch_anyway), style = LineStrong.copy(color = Fw.Link), maxLines = 1)
            Icon(FwIcons.Next, contentDescription = null, tint = Fw.Link, modifier = Modifier.size(17.dp))
        }
    }
}

/** Whether Play first asks how to sign in. */
internal fun asksForSignIn(context: Context, product: WowProduct?) = product == WowProduct.FOREVER && !BattleNetBrowserLogin.chosen(context)

private fun signInFirst(launcher: LauncherController, context: Context, onNeedSignIn: (() -> Unit) -> Unit, go: () -> Unit) {
    if (asksForSignIn(context, launcher.files.product)) onNeedSignIn(go) else go()
}

@Composable
private fun SignInPickDialog(onPick: (Boolean) -> Unit, onDismiss: () -> Unit) {
    FwDialog(
        title = stringResource(R.string.fw_sign_in_with),
        message = null,
        confirm = null,
        onConfirm = {},
        onDismiss = onDismiss,
        dismiss = stringResource(R.string.fw_close),
        wide = true,
    ) {
        SignInMethodPicker(selected = true, onPick = onPick)

        Text(stringResource(R.string.fw_sign_in_change_in_account), style = Fw.Secondary)
    }
}

/** The one main action, as wide in every state. */
@Composable
private fun PlayButton(label: String, icon: ImageVector?, enabled: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val interaction = remember { MutableInteractionSource() }
    val ink = if (enabled) Fw.OnAction else Fw.Disabled
    Row(
        modifier
            .size(184.dp, PlayHeight)
            .fwFocus(interaction, Fw.ButtonShape, lift = false)
            .background(if (enabled) Fw.Action else Fw.Raised, Fw.ButtonShape)
            .border(1.dp, if (enabled) Fw.ActionLine else Fw.Line, Fw.ButtonShape)
            // Not disabled for Compose, which would take the focus of a controller away while the game updates.
            .clickable(interactionSource = interaction, indication = null, role = Role.Button) { if (enabled) onClick() }
            .semantics { if (!enabled) disabled() }
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(7.dp, Alignment.CenterHorizontally),
    ) {
        icon?.let { Icon(it, contentDescription = null, tint = ink, modifier = Modifier.size(24.dp)) }
        ShrinkText(label, Fw.Heading.copy(fontSize = 18.sp, lineHeight = 24.sp, fontWeight = FontWeight(750), color = ink), Modifier.weight(1f, fill = false))
    }
}

@Composable
private fun GearButton(
    gearFocus: FocusRequester,
    playFocus: FocusRequester,
    onOpenGame: () -> Unit,
    onOpenOvernight: () -> Unit,
) {
    var open by remember { mutableStateOf(false) }
    val interaction = remember { MutableInteractionSource() }
    Box {
        Box(
            Modifier
                .size(PlayHeight)
                .focusRequester(gearFocus)
                .focusProperties { left = playFocus }
                .fwFocus(interaction, Fw.ButtonShape, lift = false)
                .background(Fw.Stone2, Fw.ButtonShape)
                .border(1.dp, Fw.Control, Fw.ButtonShape)
                .clickable(interactionSource = interaction, indication = null, role = Role.Button) { open = true },
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                FwIcons.Settings,
                contentDescription = stringResource(R.string.fw_game_options),
                tint = Fw.Bone,
                modifier = Modifier.size(22.dp),
            )
        }
        HomeMenu(open, { open = false }) {
            GearItem(stringResource(R.string.fw_install_or_repair), FwIcons.Wrench) {
                open = false
                onOpenGame()
            }
            GearItem(stringResource(R.string.fw_find_an_existing_copy), FwIcons.Search) {
                open = false
                onOpenGame()
            }
            GearItem(stringResource(R.string.fw_download_all_game_data), FwIcons.Download) {
                open = false
                onOpenGame()
            }
            GearItem(stringResource(R.string.fw_overnight_mode), FwIcons.Night) {
                open = false
                onOpenOvernight()
            }
            GearItem(stringResource(R.string.fw_game_files), FwIcons.Files) {
                open = false
                onOpenGame()
            }
            HorizontalDivider(color = Fw.Rule)
            GearItem(stringResource(R.string.fw_clear_game_data), FwIcons.Delete, danger = true) {
                open = false
                onOpenGame()
            }
        }
    }
}

@Composable
private fun BoxScope.CornerHint() {
    if (!rememberControllerConnected()) return
    Text(
        stringResource(R.string.fw_a_select_b_back),
        style = Fw.Data,
        modifier = Modifier
            .align(Alignment.BottomEnd)
            .padding(end = Edge, bottom = 16.dp)
            .background(Fw.Scrim, Fw.Shape)
            .padding(horizontal = 8.dp, vertical = 4.dp),
    )
}

@Composable
private fun HomeMenu(expanded: Boolean, onDismiss: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    DropdownMenu(
        expanded = expanded,
        onDismissRequest = onDismiss,
        shape = Fw.CardShape,
        containerColor = Fw.Dialog,
        tonalElevation = 0.dp,
        shadowElevation = 0.dp,
        border = BorderStroke(1.dp, Fw.DialogLine),
        content = content,
    )
}

@Composable
private fun GearItem(label: String, icon: ImageVector, danger: Boolean = false, onClick: () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    val color = if (danger) Fw.Danger else Fw.Bone
    DropdownMenuItem(
        text = { Text(label, style = Fw.RowTitle.copy(color = color), maxLines = 1) },
        onClick = onClick,
        modifier = Modifier.heightIn(min = 48.dp).fwFocus(interaction, Fw.Shape, lift = false),
        leadingIcon = { Icon(icon, contentDescription = null, tint = color, modifier = Modifier.size(20.dp)) },
        colors = menuColors(color),
        interactionSource = interaction,
    )
}

@Composable
private fun menuColors(color: Color) = MenuDefaults.itemColors(
    textColor = color,
    leadingIconColor = color,
    trailingIconColor = Fw.Ash,
    disabledTextColor = Fw.Disabled,
    disabledLeadingIconColor = Fw.Disabled,
    disabledTrailingIconColor = Fw.Disabled,
)
