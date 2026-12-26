@file:OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)

package app.gamenative.wow.ui

import android.content.Context
import android.os.Build
import android.os.Environment
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.rounded.Warning
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.InputMode
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalInputModeManager
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.offset
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.LifecycleResumeEffect
import app.gamenative.R
import app.gamenative.ui.screen.wow.GamePath
import app.gamenative.ui.screen.wow.GpuProfile
import app.gamenative.ui.screen.wow.WowClientDownloader
import app.gamenative.utils.StorageUtils
import app.gamenative.wow.GAMENATIVE_WRAPPER
import app.gamenative.wow.GraphicsWrapper
import app.gamenative.wow.install.InstallController
import app.gamenative.wow.install.InstallRequest
import app.gamenative.wow.install.InstallUiState
import app.gamenative.wow.product.GameInstall
import app.gamenative.wow.product.GameLanguage
import app.gamenative.wow.product.GameLanguages
import app.gamenative.wow.product.GameRegion
import app.gamenative.wow.product.GameRegions
import app.gamenative.wow.product.InstallScanner
import app.gamenative.wow.product.WowProduct
import app.gamenative.wow.resolveWrapper
import app.gamenative.wow.ui.components.DownloadPaused
import app.gamenative.wow.ui.components.DownloadReadout
import app.gamenative.wow.ui.components.FwArtBackground
import app.gamenative.wow.ui.components.FwButton
import app.gamenative.wow.ui.components.FwButtonKind
import app.gamenative.wow.ui.components.FwChoiceRow
import app.gamenative.wow.ui.components.FwGroup
import app.gamenative.wow.ui.components.FwIcons
import app.gamenative.wow.ui.components.FwLink
import app.gamenative.wow.ui.components.FwNavRow
import app.gamenative.wow.ui.components.FwPickCard
import app.gamenative.wow.ui.components.FwSettingRow
import app.gamenative.wow.ui.components.fwCard
import app.gamenative.wow.ui.components.fwFocus
import app.gamenative.wow.ui.components.rememberDownloadSpeed
import app.gamenative.wow.ui.theme.Fw
import java.io.File
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private enum class Step(val label: Int) {
    WELCOME(R.string.fw_welcome),
    STORAGE(R.string.fw_storage),
    FIND(R.string.fw_find_game),
    INSTALL(R.string.fw_install),
    SIGN_IN(R.string.fw_sign_in),
}

/** Shared storage needs "All files access"; the app's own folder doesn't, but goes when the app is uninstalled. */
enum class GameStorage(@StringRes val label: Int) { SHARED(R.string.fw_storage_shared), APP(R.string.fw_storage_app) }

private enum class StepMark { Done, Current, Future }

/** How a step is laid out: its title, its buttons, and what it shows. */
private typealias StepFrame = @Composable (title: String, buttons: @Composable RowScope.() -> Unit, content: @Composable ColumnScope.() -> Unit) -> Unit

/** First launch: Welcome → choose the storage → find an existing copy → install → sign in → home (spec §5.4). */
@Composable
fun FirstRunScreen(
    launcher: LauncherController,
    onEditLogin: () -> Unit,
    onDone: () -> Unit,
    startAtInstall: Boolean = false,
    onOpenAppSettings: () -> Unit = {},
) {
    var step by remember { mutableStateOf(if (startAtInstall) Step.INSTALL else Step.WELCOME) }
    var storage by remember { mutableStateOf(GameStorage.SHARED) }
    var installedFresh by remember { mutableStateOf(false) }

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val stepperWidth = if (maxWidth < 720.dp) 168.dp else 200.dp
        FwArtBackground(Modifier.underInsets())
        Row(Modifier.fillMaxSize()) {
            SetupStepper(step, stepperWidth)

            Box(Modifier.weight(1f).fillMaxHeight()) {
                key(step) {
                    when (step) {
                        Step.WELCOME -> Welcome(launcher, onNext = { step = Step.STORAGE }, onOpenAppSettings = onOpenAppSettings)
                        Step.STORAGE -> ChooseStorage(
                            storage,
                            onPick = { storage = it },
                            onNext = { step = if (storage == GameStorage.SHARED) Step.FIND else Step.INSTALL },
                            onBack = { step = Step.WELCOME },
                        )
                        Step.FIND -> FindGame(
                            launcher,
                            onUse = { step = Step.SIGN_IN },
                            onInstall = { step = Step.INSTALL },
                            onBack = { step = Step.STORAGE },
                        )
                        Step.INSTALL -> InstallStep(launcher, onDone = {
                            installedFresh = true
                            step = Step.SIGN_IN
                        }, onBack = { step = if (storage == GameStorage.SHARED) Step.FIND else Step.STORAGE }, storage = storage)
                        Step.SIGN_IN -> SignIn(launcher, onEditLogin, onDone, installedFresh)
                    }
                }
            }
        }
    }
}

/** On to the screen's edges, behind the camera and the bars the shell has padded for. */
@Composable
internal fun Modifier.underInsets(): Modifier {
    val insets = WindowInsets.displayCutout.union(WindowInsets.systemBars)
    return layout { measurable, constraints ->
        val (left, top) = insets.getLeft(this, layoutDirection) to insets.getTop(this)
        val (right, bottom) = insets.getRight(this, layoutDirection) to insets.getBottom(this)
        val placeable = measurable.measure(constraints.offset(left + right, top + bottom))
        layout(constraints.maxWidth, constraints.maxHeight) { placeable.place(-left, -top) }
    }
}

/** A step of the setup: the content scrolls, the buttons stay at the bottom. */
@Composable
private fun SetupPage(title: String, buttons: @Composable RowScope.() -> Unit, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.widthIn(max = 760.dp).fillMaxSize()) {
        Column(
            Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 21.dp, end = 21.dp, top = 16.dp, bottom = 8.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(title, style = Fw.Title, modifier = Modifier.semantics { heading() })

            content()
        }

        StepButtons(Modifier.padding(start = 21.dp, end = 21.dp, top = 8.dp, bottom = 12.dp), buttons)
    }
}

/** A step inside another page, which has the title in its bar and scrolls. */
@Composable
private fun PlainStep(title: String?, buttons: @Composable RowScope.() -> Unit, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        title?.let { Text(it.uppercase(), style = Fw.Label) }

        content()

        StepButtons(Modifier, buttons)
    }
}

/** A controller starts on this button, not on the first thing of the page. */
@Composable
private fun Modifier.startFocus(): Modifier {
    val button = remember { FocusRequester() }
    // After a touch, a button only takes the focus once a controller or keyboard is used.
    val mode = LocalInputModeManager.current.inputMode
    LaunchedEffect(mode) { if (mode == InputMode.Keyboard) button.requestFocus() }
    return focusRequester(button)
}

/** The way back at the start, the one main action at the end. */
@Composable
private fun StepButtons(modifier: Modifier, buttons: @Composable RowScope.() -> Unit) = Row(
    modifier.fillMaxWidth(),
    verticalAlignment = Alignment.CenterVertically,
    horizontalArrangement = Arrangement.spacedBy(8.dp),
    content = buttons,
)

/** Back, and the room between it and what follows. */
@Composable
private fun RowScope.BackButton(onBack: () -> Unit) {
    FwButton(stringResource(R.string.fw_back_2), onBack, kind = FwButtonKind.Quiet)

    Spacer(Modifier.weight(1f))
}

@Composable
private fun SetupStepper(step: Step, width: Dp) {
    val current = step.ordinal
    val insets = WindowInsets.displayCutout.union(WindowInsets.systemBars)
    Column(
        Modifier
            .width(width)
            .fillMaxHeight()
            .drawBehind {
                // On to the screen's edges, like the rail of the other screens.
                val top = -insets.getTop(this).toFloat()
                val bottom = size.height + insets.getBottom(this)
                val left = -insets.getLeft(this, layoutDirection).toFloat()
                drawRect(Fw.Rail, Offset(left, top), Size(size.width - left, bottom - top))
                val x = size.width - 0.5.dp.toPx()
                drawLine(Fw.Rule, Offset(x, top), Offset(x, bottom), 1.dp.toPx())
            }
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 16.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(stringResource(R.string.fw_setup).uppercase(), style = Fw.Label)
        Step.entries.forEachIndexed { index, item ->
            val mark = when {
                index < current -> StepMark.Done
                index == current -> StepMark.Current
                else -> StepMark.Future
            }
            StepperEntry(index + 1, stringResource(item.label), mark)
        }
        StepperEntry(Step.entries.size + 1, stringResource(R.string.fw_home), StepMark.Future)
    }
}

@Composable
private fun StepperEntry(number: Int, label: String, mark: StepMark) {
    val color = when (mark) {
        StepMark.Done -> Fw.Ash
        StepMark.Current -> Fw.Bone
        StepMark.Future -> Fw.Muted
    }
    Row(
        Modifier.fillMaxWidth().height(36.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        StepGlyph(number, mark)
        Text(
            label,
            style = Fw.Heading.copy(fontSize = 13.sp, lineHeight = 16.sp, color = color),
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun StepGlyph(number: Int, mark: StepMark) {
    Box(Modifier.size(24.dp), contentAlignment = Alignment.Center) {
        when (mark) {
            StepMark.Done -> {
                Box(Modifier.matchParentSize().border(1.5.dp, Fw.Ok, CircleShape))
                Icon(FwIcons.Check, contentDescription = null, tint = Fw.Ok, modifier = Modifier.size(15.dp))
            }
            StepMark.Current -> {
                Box(Modifier.matchParentSize().background(Fw.Action, CircleShape))
                Text("$number", style = Fw.Heading.copy(fontSize = 12.sp, lineHeight = 12.sp, color = Fw.OnAction))
            }
            StepMark.Future -> {
                Box(Modifier.matchParentSize().border(1.5.dp, Fw.Control, CircleShape))
                Text("$number", style = Fw.Heading.copy(fontSize = 12.sp, lineHeight = 12.sp, color = Fw.Muted))
            }
        }
    }
}

@Composable
private fun Welcome(launcher: LauncherController, onNext: () -> Unit, onOpenAppSettings: () -> Unit) {
    val context = LocalContext.current
    val check = remember { DeviceCheck.run(context, launcher.gpu) }
    SetupPage(
        stringResource(R.string.fw_device_welcome, launcher.version.displayName),
        buttons = {
            Box(Modifier.weight(1f)) { FwLink(stringResource(R.string.fw_playing_another_version_of_wow), onOpenAppSettings) }

            FwButton(stringResource(R.string.fw_get_started), onNext, modifier = Modifier.startFocus())
        },
    ) {
        Text(stringResource(R.string.fw_this_app_installs_blizzard_s_wow_forever), style = Fw.Secondary)

        FwGroup {
            check.zip(CheckIcons).forEach { (result, icon) ->
                val (label, ok) = result
                FwSettingRow(label, icon = icon) {
                    Icon(if (ok) FwIcons.Checked else Icons.Rounded.Warning, contentDescription = null, tint = if (ok) Fw.Ok else Fw.Warn, modifier = Modifier.size(20.dp))
                }
            }
        }

        if (check.any { !it.second }) Text(stringResource(R.string.fw_the_game_may_not_run_well_on), style = Fw.Secondary.copy(color = Fw.Warn))
    }
}

/** For the rows of [DeviceCheck], in its order. */
private val CheckIcons get() = listOf(FwIcons.Picture, FwIcons.Chip, FwIcons.Phone)

internal object DeviceCheck {
    fun run(context: Context, gpu: GpuProfile): List<Pair<String, Boolean>> {
        val is64 = Build.SUPPORTED_64_BIT_ABIS.contains("arm64-v8a")
        val gpuLabel = when {
            resolveWrapper(gpu, GraphicsWrapper.AUTO) == GAMENATIVE_WRAPPER ->
                context.getString(R.string.fw_gpu_experimental, gpu.label)
            gpu.isAdreno -> "Adreno GPU (${runCatching { com.winlator.core.GPUInformation.getRenderer(context) }.getOrNull() ?: gpu.label})"
            else -> context.getString(R.string.fw_gpu_unverified, gpu.edition)
        }
        return listOf(
            gpuLabel to gpu.supported,
            context.getString(R.string.fw_64_bit_arm_processor) to is64,
            "Android ${Build.VERSION.RELEASE}" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q),
        )
    }
}

@Composable
private fun ChooseStorage(storage: GameStorage, onPick: (GameStorage) -> Unit, onNext: () -> Unit, onBack: () -> Unit) {
    BackHandler(onBack = onBack)

    SetupPage(
        stringResource(R.string.fw_storage_question),
        buttons = {
            BackButton(onBack)

            FwButton(stringResource(R.string.fw_continue), onNext, modifier = Modifier.startFocus())
        },
    ) {
        Column(Modifier.selectableGroup(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            StorageCard(GameStorage.SHARED, storage, FwIcons.Files, R.string.fw_storage_shared_tag, R.string.fw_storage_shared_detail, onPick)

            StorageCard(GameStorage.APP, storage, FwIcons.Phone, R.string.fw_storage_app_tag, R.string.fw_storage_app_detail, onPick)
        }

        Text(stringResource(R.string.fw_storage_change_later), style = Fw.Data)
    }
}

@Composable
private fun StorageCard(option: GameStorage, picked: GameStorage, icon: ImageVector, @StringRes tag: Int, @StringRes detail: Int, onPick: (GameStorage) -> Unit) {
    val selected = option == picked
    RadioCard(selected, onClick = { onPick(option) }, modifier = Modifier.fillMaxWidth()) {
        Icon(icon, contentDescription = null, tint = if (selected) Fw.Sky else Fw.Symbol, modifier = Modifier.size(22.dp))

        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(stringResource(option.label), style = Fw.RowTitle)
                Text(stringResource(tag), style = Fw.Data.copy(fontSize = 11.sp, color = Fw.Link), modifier = Modifier.align(Alignment.CenterVertically))
            }
            Text(stringResource(detail), style = Fw.Data.copy(color = if (selected) Fw.SkyText else Fw.Ash))
        }

        RadioDot(selected)
    }
}

/** The icon, name and folder of an install on a [RadioCard]. */
@Composable
internal fun RowScope.InstallTexts(name: String, root: String, selected: Boolean, icon: ImageVector = FwIcons.Files) {
    Icon(icon, contentDescription = null, tint = if (selected) Fw.Sky else Fw.Symbol, modifier = Modifier.size(22.dp))

    Column(Modifier.weight(1f)) {
        Text(name, style = Fw.RowTitle, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(root, style = Fw.Data.copy(color = if (selected) Fw.SkyText else Fw.Ash), maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

private const val SHARED_ROOT = "/storage/emulated/0"

@Composable
private fun FindGame(launcher: LauncherController, onUse: () -> Unit, onInstall: () -> Unit, onBack: () -> Unit) {
    val context = LocalContext.current
    var found by remember { mutableStateOf<List<GameInstall>?>(null) }
    var selectedIndex by remember { mutableIntStateOf(0) }
    var canLook by remember { mutableStateOf(StorageUtils.hasStoragePermission(context, SHARED_ROOT)) }
    val scope = rememberCoroutineScope()
    // Rescans whenever the screen comes back, e.g. after granting "All files access" in Settings.
    LifecycleResumeEffect(Unit) {
        canLook = StorageUtils.hasStoragePermission(context, SHARED_ROOT)
        val job = scope.launch {
            found = withContext(Dispatchers.IO) { InstallScanner.scan(InstallScanner.storageRoots(context) + InstallScanner.appRoots(context)) }
        }
        onPauseOrDispose { job.cancel() }
    }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        val path = StorageUtils.getPathFromTreeUri(context, uri) ?: return@rememberLauncherForActivityResult
        val root = GamePath.findGameRoot(File(path))
        if (root == null) {
            launcher.errorMessage = context.getString(R.string.fw_no_install_in_folder, launcher.version.displayName, path)
        } else {
            launcher.useGameRoot(root.absolutePath)
            onUse()
        }
    }
    val installs = found
    val picked = installs?.takeIf { it.isNotEmpty() }?.let { it[selectedIndex.coerceIn(it.indices)] }

    val name = launcher.version.displayName
    BackHandler(onBack = onBack)

    SetupPage(
        stringResource(R.string.fw_where_s_the_game),
        buttons = {
            BackButton(onBack)

            when {
                picked != null -> FwButton(stringResource(R.string.fw_use), {
                    launcher.selectInstall(picked)
                    onUse()
                })
                !canLook -> FwButton(stringResource(R.string.fw_allow_file_access), launcher::openStorageSettings)
                else -> FwButton(stringResource(R.string.fw_install_fresh), onInstall)
            }
        },
    ) {
        if (!canLook) Text(stringResource(R.string.fw_find_game_permission), style = Fw.Secondary.copy(color = Fw.Bone))
        when {
            installs == null -> Text(stringResource(R.string.fw_looking_on_internal_storage_and_sd_cards), style = Fw.Secondary)
            installs.isEmpty() -> if (canLook) Text(stringResource(R.string.fw_no_copy_of_1_s_found_on, name), style = Fw.Secondary)
            else -> {
                Text(stringResource(R.string.fw_found_installs, installs.size), style = Fw.Secondary)

                Column(Modifier.selectableGroup(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    installs.forEachIndexed { index, install ->
                        val (root, product, version) = install
                        val selected = install == picked
                        key(root) {
                            RadioCard(selected, onClick = { selectedIndex = index }, modifier = Modifier.fillMaxWidth()) {
                                InstallTexts("${product.displayName} · $version", root, selected)

                                Text(storageLocation(root), style = Fw.Data, modifier = Modifier.widthIn(max = 140.dp))

                                RadioDot(selected)
                            }
                        }
                    }
                }
            }
        }
        launcher.errorMessage?.let { Text(it, style = Fw.Secondary.copy(color = Fw.Warn)) }

        // The other ways on. What the button at the bottom does isn't listed again.
        FwGroup {
            if (picked != null && !canLook) FwNavRow(stringResource(R.string.fw_allow_file_access), launcher::openStorageSettings, icon = FwIcons.Lock)

            FwNavRow(stringResource(R.string.fw_choose_folder), { picker.launch(null) }, icon = FwIcons.Files)

            if (picked != null || !canLook) FwNavRow(stringResource(R.string.fw_install_fresh), onInstall, icon = FwIcons.Download)
        }
    }
}

@Composable
private fun storageLocation(path: String): String {
    val internal = Environment.getExternalStorageDirectory().absolutePath.trimEnd('/')
    val normalized = path.trimEnd('/')
    val onInternal = normalized == internal || normalized.startsWith("$internal/")
    return stringResource(if (onInternal) R.string.fw_internal_storage else R.string.fw_sd_card_external_storage)
}

/**
 * Storage choice, product, language, then live progress from [InstallController]. [storage] is the choice made before
 * this step; null asks here.
 */
@Composable
fun InstallStep(
    launcher: LauncherController,
    onDone: () -> Unit,
    onBack: () -> Unit,
    repair: GameInstall? = null,
    storage: GameStorage? = null,
) {
    // In the setup, which passes the storage, this is a page of its own; from Files it is inside one.
    val frame: StepFrame = if (storage != null) { title, buttons, content -> SetupPage(title, buttons, content) } else { title, buttons, content -> PlainStep(title.takeIf { repair == null }, buttons, content) }
    val context = LocalContext.current
    val state by InstallController.state.collectAsState()
    var picked by remember { mutableStateOf(storage ?: GameStorage.SHARED) }
    val roots = remember(picked) { if (picked == GameStorage.APP) InstallScanner.appRoots(context) else InstallScanner.storageRoots(context) }
    var rootIndex by remember(picked) { mutableStateOf(if (roots.size > 1) 1 else 0) }
    val root = roots.getOrNull(rootIndex)
    var allowed by remember(root) { mutableStateOf(root == null || StorageUtils.hasStoragePermission(context, root.path)) }
    LifecycleResumeEffect(root) {
        allowed = root == null || StorageUtils.hasStoragePermission(context, root.path)
        onPauseOrDispose {}
    }
    var product by remember { mutableStateOf<WowProduct?>(null) }
    var region by remember { mutableStateOf(GameRegions.effective(null)) }
    val locale = remember { GameLanguages.chosen?.code ?: deviceLocale() }
    // Android 13+ hides the progress notification unless the app may post notifications. The download
    // starts either way; this only asks once per screen visit.
    val notifications = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {}
    fun start(req: InstallRequest) {
        if (Build.VERSION.SDK_INT >= 33) notifications.launch(android.Manifest.permission.POST_NOTIFICATIONS)
        InstallController.start(context, req)
    }

    LaunchedEffect(Unit) {
        // The launch game; the beta only if Blizzard lists no launch build yet.
        product = withContext(Dispatchers.IO) {
            if (runCatching { WowClientDownloader.isProductLive(WowProduct.FOREVER) }.getOrDefault(false)) WowProduct.FOREVER else WowProduct.BETA
        }
    }
    LaunchedEffect(state) {
        // A finished full download belongs to Game files, not to this install.
        (state as? InstallUiState.Done)?.takeIf { !it.full }?.let {
            launcher.selectInstall(it.install)
            InstallController.reset()
            onDone()
        }
    }

    val name = launcher.version.displayName
    val title = stringResource(R.string.fw_install_1_s, name)
    val speed = rememberDownloadSpeed((state as? InstallUiState.Running)?.progress)
    // Forgets the attempt; what is downloaded stays for the next one.
    val leave = { InstallController.cancel(context); onBack() }
    if (storage != null && state !is InstallUiState.Running) BackHandler(onBack = if (state is InstallUiState.Paused || state is InstallUiState.Failed) leave else onBack)

    // Inside another page, that page's arrow is the way back.
    val stepBack: @Composable RowScope.(() -> Unit) -> Unit = { back -> if (storage != null) BackButton(back) else Spacer(Modifier.weight(1f)) }

    when (val s = state) {
        is InstallUiState.Running -> frame(title, {
            Spacer(Modifier.weight(1f))

            FwButton(stringResource(R.string.fw_cancel_download), { InstallController.cancel(context) }, kind = FwButtonKind.Ghost)

            FwButton(stringResource(R.string.fw_pause), { InstallController.pause(context) }, kind = FwButtonKind.Ghost)
        }) {
            val (request, progress) = s
            FwGroup {
                DownloadReadout(stringResource(R.string.fw_downloading_the_game), progress, speed, Modifier.padding(horizontal = 14.dp, vertical = 12.dp))

                InstallPlace(request)
            }

            Text(stringResource(R.string.fw_downloading_to, request.root), style = Fw.Data)

            Text(stringResource(R.string.fw_streaming_note), style = Fw.Data)
        }
        is InstallUiState.Paused -> frame(title, {
            stepBack(leave)

            FwButton(stringResource(R.string.fw_cancel_download), { InstallController.cancel(context) }, kind = FwButtonKind.Ghost)

            FwButton(stringResource(R.string.fw_resume), { InstallController.resume(context) })
        }) {
            FwGroup {
                DownloadPaused(s, Modifier.padding(horizontal = 14.dp, vertical = 12.dp))

                InstallPlace(s.request)
            }
        }
        is InstallUiState.Failed -> frame(title, {
            stepBack(leave)

            FwButton(stringResource(R.string.fw_try_again), { InstallController.resume(context) })
        }) {
            FwGroup {
                Column(Modifier.padding(horizontal = 14.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(stringResource(R.string.fw_the_download_stopped_1_s, s.message), style = Fw.Secondary.copy(color = Fw.Warn))
                    Text(stringResource(R.string.fw_files_already_downloaded_are_kept_and_checked), style = Fw.Data)
                }

                InstallPlace(s.request)
            }
        }
        else -> if (repair != null) {
            frame(title, {
                stepBack(onBack)

                FwButton(stringResource(R.string.fw_check_and_repair), { start(InstallRequest(File(repair.root), repair.product, locale)) })
            }) { Text(stringResource(R.string.fw_repair_at, repair.root), style = Fw.Secondary) }
        } else {
            frame(title, {
                stepBack(onBack)

                if (allowed) {
                    FwButton(
                        stringResource(R.string.fw_download_and_install),
                        {
                            val p = product ?: return@FwButton
                            val target = root ?: return@FwButton
                            GameRegions.save(context, region)
                            start(InstallRequest(File(target, launcher.version.defaultFolder), p, locale, region = region.code))
                        },
                        enabled = product != null && root != null,
                    )
                } else {
                    FwButton(stringResource(R.string.fw_allow_file_access), launcher::openStorageSettings)
                }
            }) {
                Text(stringResource(R.string.fw_choose_where_to_put_the_game_it), style = Fw.Secondary)

                Column(Modifier.selectableGroup(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    roots.forEachIndexed { i, option ->
                        val selected = i == rootIndex
                        RadioCard(selected, onClick = { rootIndex = i }, modifier = Modifier.fillMaxWidth()) {
                            InstallTexts(stringResource(if (i == 0) R.string.fw_internal_storage else R.string.fw_sd_card_external_storage), "${File(option, launcher.version.defaultFolder)}", selected, FwIcons.Storage)

                            FreeSpace(option)

                            RadioDot(selected)
                        }
                    }
                }

                if (!allowed) Text(stringResource(R.string.fw_find_game_permission), style = Fw.Secondary.copy(color = Fw.Bone))

                FwGroup {
                    if (storage == null) FwChoiceRow(stringResource(R.string.fw_storage), GameStorage.entries.map { stringResource(it.label) }, picked.ordinal, { picked = GameStorage.entries[it] }, icon = FwIcons.Storage)

                    FwChoiceRow(stringResource(R.string.fw_region), GameRegion.entries.map { regionLabel(it) }, region.ordinal, { region = GameRegion.entries[it] }, icon = FwIcons.Language)
                }

                Text(stringResource(R.string.fw_version_and_language, product?.displayName ?: stringResource(R.string.fw_checking), locale), style = Fw.Data)
            }
        }
    }
}

private const val ROOMY_BYTES = 80e9

@Composable
private fun FreeSpace(folder: File) {
    val free = folder.usableSpace
    Text(stringResource(R.string.fw_free_space, free / 1e9), style = Fw.Data.copy(color = if (free > ROOMY_BYTES) Fw.Ok else Fw.Warn))
}

/** Where [request] installs to, and which version and language. */
@Composable
private fun InstallPlace(request: InstallRequest) {
    val (root, product, locale) = request
    FwSettingRow(storageLocation(root.path), subtitle = stringResource(R.string.fw_version_and_language, product.displayName, locale), icon = FwIcons.Storage) {
        // The folder is made when the download starts.
        FreeSpace(generateSequence(root) { it.parentFile }.first { it.exists() })
    }
}

/** The device language if WoW ships it, or its closest variant, else English (spec §6.6). */
private fun deviceLocale(): String = GameLanguage.forDevice(Locale.getDefault()).code

@Composable
private fun SignIn(launcher: LauncherController, onEditLogin: () -> Unit, onDone: () -> Unit, installedFresh: Boolean) {
    val portal = remember(launcher.gamePath) { launcher.gamePortal() }
    val saved = launcher.hasSavedLogin
    SetupPage(
        stringResource(R.string.fw_sign_in),
        buttons = {
            if (!saved) FwButton(stringResource(R.string.fw_skip_for_now), onDone, kind = FwButtonKind.Quiet)

            Spacer(Modifier.weight(1f))

            if (saved) FwButton(stringResource(R.string.fw_continue), onDone) else FwButton(stringResource(R.string.fw_save_login), onEditLogin)
        },
    ) {
        Text(stringResource(R.string.fw_save_your_battle_net_email_and_password), style = Fw.Secondary)

        FwGroup {
            FwSettingRow(stringResource(R.string.fw_battle_net_login), subtitle = regionLabel(GameRegions.shown(null, portal)), icon = FwIcons.Account) {
                if (saved) {
                    Icon(FwIcons.Checked, contentDescription = null, tint = Fw.Ok, modifier = Modifier.size(18.dp))
                    Text(stringResource(R.string.fw_login_saved), style = Fw.Data.copy(color = Fw.Ok))
                    FwButton(stringResource(R.string.fw_change_login), onEditLogin, kind = FwButtonKind.Ghost, small = true)
                }
            }
        }

        if (installedFresh) Text(stringResource(R.string.fw_first_start_note), style = Fw.Data)
    }
}

/** One of a choice that needs more than [FwPickCard] holds. Put the cards in a `selectableGroup()`. */
@Composable
internal fun RadioCard(
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    content: @Composable RowScope.() -> Unit,
) {
    val interaction = remember { MutableInteractionSource() }
    val look = if (selected) Modifier.fwCard(true) else Modifier.background(Fw.Raised, Fw.CardShape).border(1.dp, Fw.Line, Fw.CardShape)
    Row(
        modifier
            .heightIn(min = 52.dp)
            .fwFocus(interaction, Fw.CardShape, lift = false)
            .then(look)
            .selectable(selected, interaction, indication = null, enabled = enabled, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 9.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        content = content,
    )
}

/** The round check of what is chosen, an empty ring on the others. */
@Composable
internal fun RadioDot(selected: Boolean) {
    if (selected) Icon(FwIcons.Checked, contentDescription = null, tint = Fw.Sky, modifier = Modifier.size(19.dp))
    else Box(Modifier.size(19.dp).padding(1.5.dp).border(1.5.dp, Fw.Control, CircleShape))
}
