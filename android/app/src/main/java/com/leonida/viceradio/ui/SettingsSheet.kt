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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.leonida.viceradio.audio.RadioController
import com.leonida.viceradio.audio.RadioUiState
import com.leonida.viceradio.model.DJCadence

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
                    text = if (isZh) "Vice Radio 设置与音频源" else "Vice Radio Settings & Audio",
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

            // Remote sources
            SectionBox(title = if (isZh) "在线电台音频源" else "ONLINE AUDIO SOURCE") {
                ToggleRow(
                    title = if (isZh) "内置 R2 离线镜像源（含 gtamusic.fun 备用）" else "Built-in R2 Offline Mirror (gtamusic.fun Fallback)",
                    checked = libState.useGTAMusicFunSource,
                    onCheckedChange = { controller.libraryManager.setUseGTAMusicFunSource(it) }
                )
                HorizontalDivider(color = Color.White.copy(alpha = 0.1f))
                ToggleRow(
                    title = if (isZh) "自定义清单 / NAS / Cloudflare R2" else "Custom Manifest / NAS / R2",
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
                    ActionPill(if (isZh) "保存链接" else "Save URL", LeonidaTheme.aquaTeal) {
                        controller.libraryManager.saveCustomRemoteUrl(urlInput)
                    }
                    ActionPill(if (isZh) "立即同步" else "Sync Now", LeonidaTheme.coralPink) {
                        controller.libraryManager.syncRemoteSource()
                    }
                }
                libState.lastSyncMessage?.let { msg ->
                    Text(msg, color = LeonidaTheme.aquaTeal, fontSize = 11.sp)
                }
            }

            // Offline Cache
            SectionBox(title = if (isZh) "离线缓存（弱网 / 户外秒播）" else "OFFLINE CACHE") {
                ToggleRow(
                    title = if (isZh) "自动缓存收听过的电台" else "Auto-Cache Listened Stations",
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
                        text = if (isZh) "已占用本地空间：$cacheMb" else "Cached storage: $cacheMb",
                        color = LeonidaTheme.mutedIvory,
                        fontSize = 12.sp
                    )
                    ActionPill(if (isZh) "清空全部缓存" else "Clear Cache", Color(0xFFFF595E)) {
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
            SectionBox(title = if (isZh) "广播引擎与视觉" else "BROADCAST & VISUAL") {
                Text(
                    text = if (isZh) "DJ 串场频率" else "DJ VOICE-OVER CADENCE",
                    color = LeonidaTheme.mutedIvory,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    listOf(
                        DJCadence.FREQUENT to (if (isZh) "高还原" else "Frequent"),
                        DJCadence.BALANCED to (if (isZh) "均衡" else "Balanced"),
                        DJCadence.MUSIC_ONLY to (if (isZh) "纯音乐" else "Music Only")
                    ).forEach { (cad, label) ->
                        val active = state.djCadence == cad
                        ActionPill(label, if (active) LeonidaTheme.coralPink else Color.Gray) {
                            controller.setDJCadence(cad)
                        }
                    }
                }
                ToggleRow(
                    title = if (isZh) "1:1 双轨 DJ 叠播压低背景音乐" else "Dual-Deck DJ Voice-Over Mix",
                    checked = state.djVoiceOverMixEnabled,
                    onCheckedChange = { controller.setDjVoiceOverMixEnabled(it) }
                )
                ToggleRow(
                    title = if (isZh) "切换 / 缓冲时播放收音机搜台杂音" else "FM Static Search Noise",
                    checked = state.staticSfxEnabled,
                    onCheckedChange = { controller.setStaticSfxEnabled(it) }
                )
                ToggleRow(
                    title = if (isZh) "动态高清角色背景轮播" else "Leonida Backdrop Slideshow",
                    checked = state.showBackdropSlideshow,
                    onCheckedChange = { controller.setShowBackdropSlideshow(it) }
                )
                ToggleRow(
                    title = if (isZh) "中文界面 / Chinese UI" else "中文界面 / Chinese UI",
                    checked = state.isChinese,
                    onCheckedChange = { controller.setChineseLanguage(it) }
                )
            }

            // About & Open Source attribution (matches iOS LibrarySettingsView)
            SectionBox(title = if (isZh) "关于与开源声明" else "ABOUT & OPEN SOURCE") {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column {
                        Text("Vice Radio", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Black)
                        Text(
                            text = if (isZh) "版本 v1.0.14 (Android Adaptive)" else "Version v1.0.14 (Android Adaptive)",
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
