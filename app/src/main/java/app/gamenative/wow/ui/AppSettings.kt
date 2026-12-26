package app.gamenative.wow.ui

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.gamenative.BuildConfig
import app.gamenative.PrefManager
import app.gamenative.R
import app.gamenative.utils.AppUpdater
import app.gamenative.utils.LocaleHelper
import app.gamenative.utils.renderReleaseNotes
import app.gamenative.wow.ui.components.FwButton
import app.gamenative.wow.ui.components.FwButtonKind
import app.gamenative.wow.ui.components.FwChevron
import app.gamenative.wow.ui.components.FwGroup
import app.gamenative.wow.ui.components.FwIcons
import app.gamenative.wow.ui.components.FwNavRow
import app.gamenative.wow.ui.components.FwProgress
import app.gamenative.wow.ui.components.FwSettingRow
import app.gamenative.wow.ui.components.Links
import app.gamenative.wow.ui.components.fwCard
import app.gamenative.wow.ui.theme.Fw
import kotlinx.coroutines.launch

/** Settings, App. */
@Composable
internal fun AppPane(launcher: LauncherController, onShowTour: () -> Unit, onOpen: (SettingsPage) -> Unit) {
    val context = LocalContext.current

    VersionCard(launcher)

    SettingsPair(
        {
            FwGroup {
                AppLanguageRow(onOpen = { onOpen(SettingsPage.APP_LANGUAGE) })

                FwNavRow(stringResource(R.string.fw_set_tour), onShowTour, tip = stringResource(R.string.fw_set_tour_tip), icon = FwIcons.Touch)
            }
        },
        {
            FwGroup {
                FwSettingRow(stringResource(R.string.fw_set_made_by), onClick = { Links.open(context, AUTHOR_LINKS.first().second) }, tip = stringResource(R.string.fw_set_made_by_tip), icon = FwIcons.Heart) { FwChevron(FwIcons.External) }

                FwNavRow(stringResource(R.string.fw_set_credits), { onOpen(SettingsPage.CREDITS) }, tip = stringResource(R.string.fw_set_credits_tip), icon = FwIcons.Report)
            }
        },
    )
}

/** For the screens: the owner tells dev builds apart by their number. Reports and the updater use the full name. */
internal val shownVersion = if (BuildConfig.DEV) "Dev ${BuildConfig.VERSION_CODE}" else BuildConfig.VERSION_NAME

/** The app's version and everything about its update. */
@Composable
internal fun VersionCard(launcher: LauncherController, testBuild: Boolean = AppUpdater.isTestBuild()) {
    val context = LocalContext.current
    val update = launcher.appUpdate
    val version = if (BuildConfig.DEV) shownVersion else "v$shownVersion"
    val state = when {
        update != null -> stringResource(R.string.fw_version_1_s_is_available, update.version)
        launcher.appUpdateCheckFailed -> stringResource(R.string.fw_couldn_t_reach_github_to_check_for)
        testBuild -> stringResource(R.string.fw_test_build_no_updates)
        launcher.appUpdateChecked -> stringResource(R.string.fw_set_up_to_date)
        launcher.isCheckingAppUpdate -> stringResource(R.string.fw_checking)
        else -> null
    }
    Column(Modifier.fillMaxWidth().fwCard().padding(14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Image(painterResource(R.drawable.fg_emblem), contentDescription = null, modifier = Modifier.size(44.dp))

            Column(Modifier.weight(1f)) {
                Text("ForeverGo", style = Fw.Title.copy(fontSize = 18.sp, lineHeight = 24.sp))

                if (update == null && !launcher.appUpdateCheckFailed) {
                    Text(listOfNotNull(version, state).joinToString(" · "), style = Fw.Data)
                } else {
                    Text(version, style = Fw.Data)
                    Text(state.orEmpty(), style = Fw.Data.copy(color = if (update != null) Fw.Accent else Fw.Warn))
                }
            }

            when {
                testBuild -> FwButton(stringResource(R.string.fw_get_release), { Links.open(context, "${Links.REPO}/releases/latest") }, kind = FwButtonKind.Ghost, small = true)
                update == null -> FwButton(stringResource(R.string.fw_set_check_updates), launcher::checkAppUpdate, kind = FwButtonKind.Ghost, small = true)
                !launcher.isDownloadingAppUpdate ->
                    FwButton(if (launcher.downloadedApk?.exists() == true) stringResource(R.string.fw_install_update) else stringResource(R.string.fw_update_app), launcher::performAppUpdate, icon = FwIcons.Download, small = true)
            }
        }

        if (update == null) return@Column
        if (launcher.isDownloadingAppUpdate) {
            Text(stringResource(R.string.fw_app_update_progress, (launcher.appUpdateProgress * 100).toInt()), style = Fw.Data)
            FwProgress(launcher.appUpdateProgress)
        }
        if (update.notes.isNotBlank()) Text(renderReleaseNotes(update.notes), style = Fw.Secondary)
    }
}

/** Settings, App: compact entry showing the active app language and opening [AppLanguagePage]. */
@Composable
internal fun AppLanguageRow(onOpen: () -> Unit) {
    val context = LocalContext.current
    val current = remember {
        PrefManager.init(context.applicationContext)
        LocaleHelper.normalizeLanguageCode(PrefManager.appLanguage)
    }
    val currentLabel = if (current.isEmpty()) {
        stringResource(R.string.fw_app_language_system)
    } else {
        LocaleHelper.getLanguageDisplayName(current)
    }
    FwNavRow(stringResource(R.string.fw_app_language), onOpen, value = currentLabel, icon = FwIcons.Language)
}

/** Settings › App › App language: 2 columns on landscape phones. */
@Composable
internal fun AppLanguagePage(onClose: () -> Unit, onLanguageApplied: (() -> Unit)? = null) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var current by remember {
        PrefManager.init(context.applicationContext)
        mutableStateOf(LocaleHelper.normalizeLanguageCode(PrefManager.appLanguage))
    }
    var applying by remember { mutableStateOf(false) }
    val entries = remember { LocaleHelper.SUPPORTED_LANGUAGES.entries.toList() }

    Column(Modifier.fillMaxSize()) {
        SettingsPageHeader(stringResource(R.string.fw_app_language), onClose)

        val pick = pick@{ code: String ->
            if (applying || code == current) return@pick
            applying = true
            current = code
            scope.launch {
                PrefManager.setAppLanguage(code)
                onClose()
                if (onLanguageApplied != null) {
                    onLanguageApplied()
                    applying = false
                } else {
                    context.findActivity()?.recreate() ?: run { applying = false }
                }
            }
        }
        Column(
            Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 21.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(stringResource(R.string.fw_app_language_explanation), style = Fw.Secondary)

            CardGrid(
                entries.map { (code, name) -> { LanguageRow(if (code.isEmpty()) stringResource(R.string.fw_app_language_system) else name, code, code == current) { pick(code) } } },
                Modifier.selectableGroup(),
            )
        }
    }
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}

private const val SOURCE_URL = "https://github.com/racha/ForeverGo"

// Shown in Credits and licenses; URLs mirror THIRD_PARTY_NOTICES.
private val AUTHOR_LINKS = listOf(
    "GitHub" to "https://github.com/racha",
    "CurseForge" to "https://www.curseforge.com/members/houselegend/projects",
)

private val UPSTREAM_PROJECTS = listOf(
    "WoW Foreverywhere" to "https://github.com/YoruDev-Ryland/WoWForeverywhere",
    "wow-forever-android" to "https://github.com/jaredgei/wow-forever-android",
    "GameNative" to "https://github.com/utkarshdalal/GameNative",
    "Winlator" to "https://github.com/brunodev85/winlator",
    "ZeroFG" to "https://github.com/ZeroFGLabs/ZeroFG",
    "WinNative (WFG)" to "https://github.com/WinNative-Emu/WinNative",
)

/** Settings, App, Credits and licenses. */
@Composable
internal fun CreditsPage(onBack: () -> Unit) {
    val context = LocalContext.current
    val link: @Composable (Pair<String, String>) -> Unit = { (title, url) ->
        FwSettingRow(title, subtitle = url.removePrefix("https://"), onClick = { Links.open(context, url) }, icon = FwIcons.Language) { FwChevron(FwIcons.External) }
    }
    SettingsPageHeader(stringResource(R.string.fw_set_credits), onBack)

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SettingsHeading(stringResource(R.string.fw_about_made_by))

        FwGroup {
            AUTHOR_LINKS.forEach { link(it) }

            link(stringResource(R.string.fw_source_code_on_github) to SOURCE_URL)
        }
    }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SettingsHeading(stringResource(R.string.fw_about_built_on))

        Text(stringResource(R.string.fw_about_built_on_note), style = Fw.Secondary)

        val (first, second) = UPSTREAM_PROJECTS.chunked((UPSTREAM_PROJECTS.size + 1) / 2)
        SettingsPair({ FwGroup { first.forEach { link(it) } } }, { FwGroup { second.forEach { link(it) } } })
    }

    Text(stringResource(R.string.fw_about_project), style = Fw.Secondary)
}
