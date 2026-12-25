package com.leonida.viceradio.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.ui.layout.ContentScale
import com.leonida.viceradio.model.CustomStationConfig
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withLink
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.leonida.viceradio.audio.RadioController
import com.leonida.viceradio.audio.RadioUiState
import com.leonida.viceradio.model.DJCadence
import com.leonida.viceradio.scanner.OnnxVehicleSegmenter
import com.leonida.viceradio.scanner.ScannerSettingsSheet
import com.leonida.viceradio.scanner.ScannerSettingsStore
import com.leonida.viceradio.scanner.VehicleIdentifierService
import kotlinx.coroutines.launch
import androidx.compose.runtime.rememberCoroutineScope

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsSheet(
    controller: RadioController,
    state: RadioUiState,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val libState by controller.libraryManager.state.collectAsState()
    var urlInput by remember(libState.remoteManifestOrBaseUrl) {
        mutableStateOf(libState.remoteManifestOrBaseUrl)
    }
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val isZh = state.isChinese
    var showScannerSettings by remember { mutableStateOf(false) }

    // Self Radio editor state
    var editingStationId by remember { mutableStateOf<String?>(null) }
    var showSelfRadioEditor by remember { mutableStateOf(false) }
    var draftName by remember { mutableStateOf("") }
    var draftFreq by remember { mutableStateOf("108.0 FM") }
    var draftShuffle by remember { mutableStateOf(true) }
    var draftTreeUri by remember { mutableStateOf<String?>(null) }
    var draftFileUris by remember { mutableStateOf<List<String>>(emptyList()) }
    var draftLogoUri by remember { mutableStateOf<Uri?>(null) }

    val logoPickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.PickVisualMedia()
    ) { picked ->
        if (picked != null) draftLogoUri = picked
    }
    val folderPickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocumentTree()
    ) { treeUri ->
        if (treeUri != null) {
            runCatching {
                context.contentResolver.takePersistableUriPermission(
                    treeUri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION
                )
            }
            draftTreeUri = treeUri.toString()
            draftFileUris = emptyList()
        }
    }
    val filesPickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenMultipleDocuments()
    ) { uris ->
        if (uris.isNotEmpty()) {
            uris.forEach { u ->
                runCatching {
                    context.contentResolver.takePersistableUriPermission(
                        u,
                        Intent.FLAG_GRANT_READ_URI_PERMISSION
                    )
                }
            }
            draftFileUris = uris.map { it.toString() }
            draftTreeUri = null
        }
    }

    fun startCreateCustomStation() {
        editingStationId = null
        draftName = ""
        draftFreq = "108.0 FM"
        draftShuffle = true
        draftTreeUri = null
        draftFileUris = emptyList()
        draftLogoUri = null
        showSelfRadioEditor = true
    }

    fun startEditCustomStation(cfg: CustomStationConfig) {
        editingStationId = cfg.id
        draftName = cfg.name
        draftFreq = cfg.frequency
        draftShuffle = cfg.shuffle
        draftTreeUri = cfg.treeUri
        draftFileUris = cfg.fileUris
        draftLogoUri = null
        showSelfRadioEditor = true
    }

    fun openExternalUrl(url: String) {
        runCatching {
            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = Color(0xFF140F1F),
        contentColor = LeonidaTheme.warmIvory
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .widthIn(max = 620.dp)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = if (isZh) "设置" else "Settings",
                    color = Color.White,
                    fontSize = 18.sp,
                    fontWeight = FontWeight.Black
                )
                Spacer(Modifier.weight(1f))
                LiquidGlassPill(
                    tint = LeonidaTheme.coralPink,
                    modifier = Modifier.clickable(onClick = onDismiss).padding(horizontal = 12.dp, vertical = 5.dp)
                ) {
                    Text(if (isZh) "完成" else "Done", color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                }
            }

            // Self Radio (Custom Local Stations)
            SectionBox(title = if (isZh) "自建本地电台 (SELF RADIO)" else "SELF RADIO (CUSTOM STATIONS)") {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = if (isZh) "导入本地音乐目录或音频文件创建专属电台" else "Create custom stations from local music folders or files",
                        color = LeonidaTheme.mutedIvory,
                        fontSize = 11.5.sp,
                        modifier = Modifier.weight(1f).padding(end = 8.dp)
                    )
                    ActionPill(if (isZh) "+ 新建电台" else "+ New Station", LeonidaTheme.aquaTeal) {
                        startCreateCustomStation()
                    }
                }

                if (showSelfRadioEditor) {
                    HorizontalDivider(color = Color.White.copy(alpha = 0.1f))
                    OutlinedTextField(
                        value = draftName,
                        onValueChange = { draftName = it },
                        singleLine = true,
                        label = { Text(if (isZh) "电台名称" else "Station Name", fontSize = 11.sp) },
                        placeholder = { Text("Self Radio", fontSize = 12.sp, color = LeonidaTheme.mutedIvory) },
                        colors = OutlinedTextFieldDefaults.colors(
                            focusedTextColor = Color.White,
                            unfocusedTextColor = Color.White,
                            focusedBorderColor = LeonidaTheme.aquaTeal,
                            unfocusedBorderColor = Color.White.copy(alpha = 0.25f)
                        ),
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = draftFreq,
                        onValueChange = { draftFreq = it },
                        singleLine = true,
                        label = { Text(if (isZh) "频率" else "Frequency", fontSize = 11.sp) },
                        placeholder = { Text("108.0 FM", fontSize = 12.sp, color = LeonidaTheme.mutedIvory) },
                        colors = OutlinedTextFieldDefaults.colors(
                            focusedTextColor = Color.White,
                            unfocusedTextColor = Color.White,
                            focusedBorderColor = LeonidaTheme.aquaTeal,
                            unfocusedBorderColor = Color.White.copy(alpha = 0.25f)
                        ),
                        modifier = Modifier.fillMaxWidth()
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        ActionPill(if (isZh) "选台标图片" else "Pick Logo", LeonidaTheme.coralPink) {
                            logoPickerLauncher.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                        }
                        ActionPill(if (isZh) "选音乐文件夹" else "Pick Folder", LeonidaTheme.aquaTeal) {
                            folderPickerLauncher.launch(null)
                        }
                        ActionPill(if (isZh) "选音频文件" else "Pick Files", LeonidaTheme.deepLagoon) {
                            filesPickerLauncher.launch(arrayOf("audio/*"))
                        }
                    }
                    val sourceSummary = when {
                        draftLogoUri != null && !draftTreeUri.isNullOrBlank() ->
                            if (isZh) "已选新台标 · 已绑定音乐目录" else "New logo · Folder selected"
                        !draftTreeUri.isNullOrBlank() ->
                            if (isZh) "已绑定本地音乐目录" else "Music folder selected"
                        draftFileUris.isNotEmpty() ->
                            if (isZh) "已选 ${draftFileUris.size} 首本地音频" else "${draftFileUris.size} audio file(s) selected"
                        draftLogoUri != null ->
                            if (isZh) "已选新台标（请选择音乐文件夹或文件）" else "Logo selected (pick folder or files)"
                        else -> if (isZh) "支持 MP3 / FLAC / M4A / OGG / WAV / AAC 及内嵌封面" else "Supports MP3 / FLAC / M4A / OGG / WAV / AAC & embedded art"
                    }
                    Text(sourceSummary, color = LeonidaTheme.mutedIvory, fontSize = 11.sp)

                    ToggleRow(
                        title = if (isZh) "24/7 电台随机轮播（关闭则顺序播放）" else "24/7 Radio Shuffle (Off = Sequential)",
                        checked = draftShuffle,
                        onCheckedChange = { draftShuffle = it }
                    )

                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        ActionPill(if (isZh) "保存电台" else "Save Station", LeonidaTheme.aquaTeal) {
                            val saved = controller.libraryManager.saveCustomStation(
                                existingId = editingStationId,
                                name = draftName.ifBlank { "Self Radio" },
                                frequency = draftFreq,
                                shuffle = draftShuffle,
                                treeUri = draftTreeUri,
                                fileUris = draftFileUris,
                                logoUri = draftLogoUri
                            )
                            if (saved != null) {
                                AssetImageCache.invalidateFileCache(saved.logoPath)
                                controller.reloadCustomStationsCatalog(selectStationId = saved.id)
                                showSelfRadioEditor = false
                            }
                        }
                        ActionPill(if (isZh) "取消" else "Cancel", Color.Gray) {
                            showSelfRadioEditor = false
                        }
                    }
                }

                if (libState.customStations.isNotEmpty()) {
                    HorizontalDivider(color = Color.White.copy(alpha = 0.1f))
                    libState.customStations.forEach { cs ->
                        val trackCount = libState.librariesByStation[cs.id]?.tracks?.size ?: 0
                        Row(
                            modifier = Modifier.fillMaxWidth().padding(vertical = 3.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            val logoBmp = remember(cs.logoPath) { AssetImageCache.fileImageBitmap(cs.logoPath, 128) }
                            if (logoBmp != null) {
                                Image(
                                    bitmap = logoBmp,
                                    contentDescription = cs.name,
                                    contentScale = ContentScale.Crop,
                                    modifier = Modifier
                                        .height(34.dp)
                                        .widthIn(min = 34.dp, max = 34.dp)
                                        .clip(RoundedCornerShape(8.dp))
                                )
                            }
                            Column(modifier = Modifier.weight(1f)) {
                                Text(cs.name, color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                                Text(
                                    text = "${cs.frequency} • " + (if (isZh) "$trackCount 首曲目" else "$trackCount tracks"),
                                    color = LeonidaTheme.mutedIvory,
                                    fontSize = 11.sp
                                )
                            }
                            ActionPill(if (isZh) "播放" else "Play", LeonidaTheme.aquaTeal) {
                                controller.reloadCustomStationsCatalog(selectStationId = cs.id)
                            }
                            ActionPill(if (isZh) "编辑" else "Edit", LeonidaTheme.coralPink) {
                                startEditCustomStation(cs)
                            }
                            ActionPill(if (isZh) "删除" else "Delete", Color(0xFFFF595E)) {
                                AssetImageCache.invalidateFileCache(cs.logoPath)
                                controller.libraryManager.deleteCustomStation(cs.id)
                                controller.reloadCustomStationsCatalog(selectStationId = null)
                            }
                        }
                    }
                }
            }

            // WAiNK Scanner Settings
            SectionBox(title = if (isZh) "望尻相机 (WAiNK)" else "WAiNK SCANNER") {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = if (isZh) "切换自建 Worker 或自定义视觉模型 API" else "Configure Self-Hosted Worker or Custom Vision API",
                        color = LeonidaTheme.mutedIvory,
                        fontSize = 12.sp,
                        modifier = Modifier.weight(1f).padding(end = 8.dp)
                    )
                    ActionPill(if (isZh) "相机识别设置" else "Scanner Settings", LeonidaTheme.coralPink) {
                        showScannerSettings = true
                    }
                }
            }

            // Remote sources
            SectionBox(title = if (isZh) "音频源" else "AUDIO SOURCES") {
                val guideUrl = "https://github.com/PorkLegoGuy/GTA6Radio/blob/main/docs/CUSTOM_SOURCE_GUIDE.md"
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Column(
                        modifier = Modifier.weight(1f).padding(end = 10.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        Text(
                            text = if (isZh) "启用 gtamusic.fun 在线试用播放源" else "Enable gtamusic.fun Trial Stream Source",
                            color = LeonidaTheme.warmIvory,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Medium
                        )
                        Text(
                            text = buildAnnotatedString {
                                val linkAnnotation = LinkAnnotation.Url(
                                    url = guideUrl,
                                    styles = TextLinkStyles(
                                        style = SpanStyle(
                                            color = Color(0xFF4EA1FF),
                                            textDecoration = TextDecoration.Underline
                                        )
                                    ),
                                    linkInteractionListener = { openExternalUrl(guideUrl) }
                                )
                                if (isZh) {
                                    append("第三方公共试用源，受网络环境或站点状态影响可能随时失效；如需稳定播放，请参照 ")
                                    withLink(linkAnnotation) { append("配置文档") }
                                    append(" 接入自建源。")
                                } else {
                                    append("Public third-party trial source; availability depends on network and upstream status. For reliable playback, follow the ")
                                    withLink(linkAnnotation) { append("setup guide") }
                                    append(" to configure your own source.")
                                }
                            },
                            color = LeonidaTheme.mutedIvory,
                            fontSize = 11.sp,
                            lineHeight = 15.sp
                        )
                    }
                    Switch(
                        checked = libState.useGTAMusicFunSource,
                        onCheckedChange = { controller.libraryManager.setUseGTAMusicFunSource(it) },
                        colors = SwitchDefaults.colors(checkedThumbColor = Color.White, checkedTrackColor = LeonidaTheme.coralPink)
                    )
                }
                HorizontalDivider(color = Color.White.copy(alpha = 0.1f))
                ToggleRow(
                    title = if (isZh) "自定义远端源" else "Custom Remote Source",
                    checked = libState.useCustomRemoteSource,
                    onCheckedChange = { controller.libraryManager.setUseCustomRemoteSource(it) }
                )
                OutlinedTextField(
                    value = urlInput,
                    onValueChange = { urlInput = it },
                    singleLine = true,
                    placeholder = { Text("https://.../manifest.json", fontSize = 12.sp, color = LeonidaTheme.mutedIvory) },
                    colors = OutlinedTextFieldDefaults.colors(
                        focusedTextColor = Color.White,
                        unfocusedTextColor = Color.White,
                        focusedBorderColor = LeonidaTheme.aquaTeal,
                        unfocusedBorderColor = Color.White.copy(alpha = 0.25f)
                    ),
                    modifier = Modifier.fillMaxWidth()
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ActionPill(if (isZh) "保存" else "Save", LeonidaTheme.aquaTeal) {
                        controller.libraryManager.saveCustomRemoteUrl(urlInput)
                    }
                    ActionPill(if (isZh) "同步" else "Sync", LeonidaTheme.coralPink) {
                        controller.libraryManager.syncRemoteSource()
                    }
                }
                libState.lastSyncMessage?.let { msg ->
                    Text(msg, color = LeonidaTheme.aquaTeal, fontSize = 11.sp)
                }
            }

            // Offline Cache
            SectionBox(title = if (isZh) "离线缓存" else "OFFLINE CACHE") {
                ToggleRow(
                    title = if (isZh) "自动离线缓存" else "Auto Offline Cache",
                    checked = libState.autoCacheEnabled,
                    onCheckedChange = { controller.libraryManager.setAutoCacheEnabled(it) }
                )
                val cacheMb = "%.1f MB".format(controller.libraryManager.totalCachedBytes() / (1024.0 * 1024.0))
                val activeStation = state.currentStation
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = if (isZh) "缓存空间：$cacheMb" else "Cache: $cacheMb",
                        color = LeonidaTheme.mutedIvory,
                        fontSize = 12.sp
                    )
                    ActionPill(if (isZh) "清空缓存" else "Clear Cache", Color(0xFFFF595E)) {
                        controller.libraryManager.clearAllCache()
                    }
                }
                if (activeStation != null) {
                    val isDl = activeStation.id in libState.downloadingStations
                    val cachedN = libState.cachedClipsCountByStation[activeStation.id] ?: 0
                    val totalN = libState.totalClipsCountByStation[activeStation.id] ?: 0
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = "${activeStation.name} ($cachedN/$totalN)",
                            color = LeonidaTheme.warmIvory,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                        ActionPill(
                            text = if (isDl) (if (isZh) "缓存中..." else "Caching...") else (if (isZh) "缓存当前台" else "Cache Current"),
                            color = LeonidaTheme.coralPink
                        ) {
                            if (!isDl) controller.libraryManager.downloadStationOffline(activeStation.id)
                        }
                    }
                }
            }

            // Audio & Visual Preferences
            SectionBox(title = if (isZh) "播放设置" else "PLAYBACK") {
                Text(
                    text = if (isZh) "DJ 与广告频率" else "DJ & AD CADENCE",
                    color = LeonidaTheme.mutedIvory,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    listOf(
                        DJCadence.FREQUENT to (if (isZh) "高频" else "Frequent"),
                        DJCadence.BALANCED to (if (isZh) "标准" else "Balanced"),
                        DJCadence.MUSIC_ONLY to (if (isZh) "纯音乐" else "Music Only")
                    ).forEach { (cad, label) ->
                        val active = state.djCadence == cad
                        ActionPill(label, if (active) LeonidaTheme.coralPink else Color.Gray) {
                            controller.setDJCadence(cad)
                        }
                    }
                }
                ToggleRow(
                    title = if (isZh) "DJ 叠播混音" else "DJ Voice-Over Mix",
                    checked = state.djVoiceOverMixEnabled,
                    onCheckedChange = { controller.setDjVoiceOverMixEnabled(it) }
                )
                ToggleRow(
                    title = if (isZh) "调频电流声" else "FM Static SFX",
                    checked = state.staticSfxEnabled,
                    onCheckedChange = { controller.setStaticSfxEnabled(it) }
                )
                ToggleRow(
                    title = if (isZh) "动态背景" else "Dynamic Backdrop",
                    checked = state.showBackdropSlideshow,
                    onCheckedChange = { controller.setShowBackdropSlideshow(it) }
                )
                ToggleRow(
                    title = "中文 / Chinese",
                    checked = state.isChinese,
                    onCheckedChange = { controller.setChineseLanguage(it) }
                )
            }

            // About & Open Source attribution
            SectionBox(title = if (isZh) "关于" else "ABOUT") {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column {
                        Text("Vice Radio", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Black)
                        Text(
                            text = if (isZh) "版本 v1.0.18" else "Version v1.0.18",
                            color = LeonidaTheme.mutedIvory,
                            fontSize = 11.sp
                        )
                    }
                    Text(
                        text = "by PorkLegoGuy",
                        color = LeonidaTheme.coralPink,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold
                    )
                }
                Text(
                    text = if (isZh) {
                        "本项目设计灵感、电台曲目数据以及备用试用音源均来自原作者 ShrikarT 的开源项目 gtamusic.fun（gta-radio-player），特此致谢。"
                    } else {
                        "Design inspiration, station metadata, and backup stream come from original author ShrikarT's open-source project gtamusic.fun (gta-radio-player)."
                    },
                    color = LeonidaTheme.mutedIvory,
                    fontSize = 11.5.sp
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ActionPill(if (isZh) "本项目 GitHub" else "Project GitHub", LeonidaTheme.aquaTeal) {
                        openExternalUrl("https://github.com/PorkLegoGuy/GTA6Radio")
                    }
                    ActionPill(if (isZh) "原作者 GitHub" else "ShrikarT GitHub", LeonidaTheme.coralPink) {
                        openExternalUrl("https://github.com/ShrikarT/gta-radio-player")
                    }
                    ActionPill("gtamusic.fun", LeonidaTheme.deepLagoon) {
                        openExternalUrl("https://gtamusic.fun")
                    }
                }
                Text(
                    text = if (isZh) {
                        "采用 MIT 协议开源。所有 GTA VI 电台名称、台标与素材商标均归 Rockstar Games 及其权利人所有；本应用不包含任何受版权保护的游戏音频文件。"
                    } else {
                        "Open-sourced under the MIT License. All GTA VI station names and logos remain trademarks of Rockstar Games and their respective rights holders; this app bundles no copyrighted game audio."
                    },
                    color = LeonidaTheme.mutedIvory.copy(alpha = 0.85f),
                    fontSize = 10.5.sp
                )
            }
            Spacer(Modifier.height(16.dp))
        }
    }

    if (showScannerSettings) {
        val scannerScope = rememberCoroutineScope()
        val scannerSettings = remember { ScannerSettingsStore(context) }
        val segmenterUi by OnnxVehicleSegmenter.uiState.collectAsState()
        ScannerSettingsSheet(
            isChinese = isZh,
            settings = scannerSettings,
            segmenterUi = segmenterUi,
            initialEndpoint = scannerSettings.customEndpoint,
            initialSfx = scannerSettings.soundEffectsEnabled,
            initialCurrency = scannerSettings.currency,
            initialLogoStyle = scannerSettings.logoStyle,
            onDownload640 = { url ->
                if (url != scannerSettings.bundledModelManifestUrl) {
                    scannerSettings.modelManifestUrl = url
                }
                scannerScope.launch {
                    OnnxVehicleSegmenter.downloadHd640Model(
                        context = context,
                        manifestOrBaseUrl = url,
                        isChinese = isZh
                    )
                }
            },
            onRemove640 = {
                OnnxVehicleSegmenter.removeHd640Model(context, isZh)
            },
            onSave = { mode, endpoint, workerToken, visionEndpoint, visionKey, visionModel, visionPrompt, sfx, cur, style ->
                scannerSettings.backendMode = mode
                scannerSettings.customEndpoint = endpoint
                scannerSettings.workerAuthToken = workerToken
                scannerSettings.visionApiEndpoint = visionEndpoint
                scannerSettings.visionApiKey = visionKey
                scannerSettings.visionModelName = visionModel
                scannerSettings.visionCustomPrompt = visionPrompt
                scannerSettings.soundEffectsEnabled = sfx
                scannerSettings.currency = cur
                scannerSettings.logoStyle = style
                showScannerSettings = false
                if (mode == com.leonida.viceradio.scanner.ScannerBackendMode.WORKER) {
                    scannerScope.launch { VehicleIdentifierService.prewarmConnection(scannerSettings.effectiveWorkerEndpoint) }
                }
            },
            onDismiss = { showScannerSettings = false }
        )
    }
}

@Composable
private fun SectionBox(title: String, content: @Composable () -> Unit) {
    LiquidGlassSurface(modifier = Modifier.fillMaxWidth(), cornerRadius = 16.dp) {
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(title, color = LeonidaTheme.aquaTeal, fontSize = 11.sp, fontWeight = FontWeight.Black, fontFamily = FontFamily.Monospace)
            content()
        }
    }
}

@Composable
private fun ToggleRow(title: String, checked: Boolean, onCheckedChange: (Boolean) -> Unit) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        Text(title, color = LeonidaTheme.warmIvory, fontSize = 13.sp, modifier = Modifier.weight(1f).padding(end = 8.dp))
        Switch(
            checked = checked,
            onCheckedChange = onCheckedChange,
            colors = SwitchDefaults.colors(checkedThumbColor = Color.White, checkedTrackColor = LeonidaTheme.coralPink)
        )
    }
}

@Composable
private fun ActionPill(text: String, color: Color, onClick: () -> Unit) {
    Text(
        text = text,
        color = Color.White,
        fontSize = 11.sp,
        fontWeight = FontWeight.Bold,
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .background(color.copy(alpha = 0.35f))
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 6.dp)
    )
}
