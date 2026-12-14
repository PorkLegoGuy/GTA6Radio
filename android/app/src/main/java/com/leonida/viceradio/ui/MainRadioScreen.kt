package com.leonida.viceradio.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.border
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.leonida.viceradio.audio.RadioController
import com.leonida.viceradio.model.RadioDisplayMode
import com.leonida.viceradio.model.RadioTier
import com.leonida.viceradio.scanner.BinocularScannerScreen

@Composable
fun MainRadioScreen(controller: RadioController) {
    val state by controller.state.collectAsState()
    var showFavoritesOnly by remember { mutableStateOf(false) }
    var showSettings by remember { mutableStateOf(false) }
    var showScanner by remember { mutableStateOf(false) }
    var isShowingHome by remember { mutableStateOf(true) }

    val activeGame = state.currentGame ?: state.games.firstOrNull()
    val favoriteStations = remember(state.stations, state.favoriteStationIds) {
        state.stations.filter { it.id in state.favoriteStationIds }
    }
    val visibleStations = if (showFavoritesOnly) favoriteStations else state.stations
    val activeStation = state.currentStation ?: visibleStations.firstOrNull()

    BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
        val isLandscape = maxWidth > maxHeight

        if (isShowingHome && state.games.isNotEmpty()) {
            GameSelectorHomeScreen(
                state = state,
                onEnterGame = { game ->
                    showFavoritesOnly = false
                    controller.enterGame(game, autoPlay = true)
                    isShowingHome = false
                },
                onOpenScanner = { showScanner = true },
                onOpenSettings = { showSettings = true }
            )
        } else {
            SlowMoBackdropView(
                gameId = activeGame?.id ?: "vi",
                gameBackdropAssets = activeGame?.backdropAssets.orEmpty(),
                accentHex = activeStation?.accentHex ?: "#FF4F7A",
                secondaryHex = activeStation?.secondaryHex ?: "#8B3DFF",
                isScrubbing = state.isScrubbingSelector,
                isBuffering = state.isBuffering,
                isMuted = state.isRadioMuted,
                showSlideshow = state.showBackdropSlideshow,
                switchTrigger = state.staticFlashCounter,
                isLandscape = isLandscape
            )

            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .windowInsetsPadding(WindowInsets.safeDrawing)
            ) {
                TopHUDHeader(
                    game = activeGame,
                    activeTier = state.activeTier,
                    isChinese = state.isChinese,
                    isLandscape = isLandscape,
                    onBackHome = { isShowingHome = true },
                    onSelectTier = { controller.setActiveTier(it) },
                    onOpenScanner = { showScanner = true }
                )

                Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
                    if (state.activeTier == RadioTier.LIVE_RADIO || activeGame?.hasOnDemand != true) {
                        if (showFavoritesOnly && visibleStations.isEmpty()) {
                            EmptyFavoritesState(
                                totalCount = state.stations.size,
                                isChinese = state.isChinese,
                                onShowAll = { showFavoritesOnly = false }
                            )
                        } else if (state.displayMode == RadioDisplayMode.GTA6_CAROUSEL) {
                            GTA6RadioCarouselView(controller, state, visibleStations)
                        } else {
                            ClassicRadioWheelView(controller, state, visibleStations)
                        }
                    } else {
                        OnDemandScreen(controller, state)
                    }
                }

                BottomQuickBar(
                    controller = controller,
                    isRadioActive = !state.isRadioMuted,
                    isLiveTier = state.activeTier == RadioTier.LIVE_RADIO || activeGame?.hasOnDemand != true,
                    displayMode = state.displayMode,
                    showFavoritesOnly = showFavoritesOnly,
                    favCount = favoriteStations.size,
                    totalCount = state.stations.size,
                    isChinese = state.isChinese,
                    isLandscape = isLandscape,
                    sleepRemainingSec = state.sleepTimerRemainingSeconds,
                    sleepFormatted = state.sleepTimerFormattedRemaining,
                    onToggleMode = {
                        val next = if (state.displayMode == RadioDisplayMode.GTA6_CAROUSEL) {
                            RadioDisplayMode.CLASSIC_WHEEL
                        } else {
                            RadioDisplayMode.GTA6_CAROUSEL
                        }
                        controller.setDisplayMode(next)
                    },
                    onToggleFavFilter = { showFavoritesOnly = !showFavoritesOnly },
                    onOpenSettings = { showSettings = true }
                )
                Spacer(Modifier.height(if (isLandscape) 4.dp else 8.dp))
            }
        }

        if (showSettings) {
            SettingsSheet(controller, state, onDismiss = { showSettings = false })
        }

        if (showScanner) {
            BinocularScannerScreen(
                isChinese = state.isChinese,
                onDismiss = { showScanner = false }
            )
        }
    }
}

@Composable
private fun TopHUDHeader(
    game: com.leonida.viceradio.model.GTAGame?,
    activeTier: RadioTier,
    isChinese: Boolean,
    isLandscape: Boolean,
    onBackHome: () -> Unit,
    onSelectTier: (RadioTier) -> Unit,
    onOpenScanner: () -> Unit
) {
    val context = LocalContext.current
    val gameLogo = remember(game?.logoAsset) {
        AssetImageCache.imageAsset(context, game?.logoAsset, sampleSize = 1)
    }

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = if (isLandscape) 6.dp else 10.dp),
        contentAlignment = Alignment.Center
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically
        ) {
            LiquidGlassPill(modifier = Modifier.clickable(onClick = onBackHome)) {
                Row(
                    modifier = Modifier.padding(horizontal = 9.dp, vertical = 5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                ) {
                    ChevronIcon(pointingRight = false, color = LeonidaTheme.warmIvory, modifier = Modifier.size(11.dp))
                    if (gameLogo != null) {
                        Image(bitmap = gameLogo, contentDescription = null, modifier = Modifier.height(15.dp))
                    } else {
                        Text(
                            text = game?.shortTitle ?: "VICE RADIO",
                            color = LeonidaTheme.warmIvory,
                            fontSize = 9.sp,
                            fontWeight = FontWeight.Black,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                }
            }
            Spacer(Modifier.weight(1f))
            // Compact native-style WAiNK Scanner entry button
            Box(
                modifier = Modifier
                    .size(if (isLandscape) 28.dp else 30.dp)
                    .clip(CircleShape)
                    .background(Color(0x88140E1D))
                    .border(1.dp, Color.White.copy(alpha = 0.24f), CircleShape)
                    .clickable(onClick = onOpenScanner),
                contentAlignment = Alignment.Center
            ) {
                WAiNKGradientBadge(size = if (isLandscape) 19.dp else 21.dp)
            }
        }

        if (game?.hasOnDemand != false) {
            // Centered Live / On-Demand segmented switcher
            LiquidGlassPill {
                Row(modifier = Modifier.padding(3.dp), horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                    val liveSelected = activeTier == RadioTier.LIVE_RADIO
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(50))
                            .background(if (liveSelected) Color(0xFF9C27B0) else Color.Transparent)
                            .clickable { onSelectTier(RadioTier.LIVE_RADIO) }
                            .padding(horizontal = 11.dp, vertical = 5.dp)
                    ) {
                        Text(
                            text = if (isChinese) "直播电台" else "Live Radio",
                            color = if (liveSelected) Color.White else LeonidaTheme.mutedIvory,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1
                        )
                    }
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(50))
                            .background(if (!liveSelected) Color(0xFF9C27B0) else Color.Transparent)
                            .clickable { onSelectTier(RadioTier.ON_DEMAND) }
                            .padding(horizontal = 11.dp, vertical = 5.dp)
                    ) {
                        Text(
                            text = if (isChinese) "播客点播" else "On Demand",
                            color = if (!liveSelected) Color.White else LeonidaTheme.mutedIvory,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1
                        )
                    }
                }
            }
        } else {
            LiquidGlassPill(tint = LeonidaTheme.colorFromHex(game.accentHex)) {
                Text(
                    text = game.shortTitle.uppercase(),
                    color = LeonidaTheme.warmIvory,
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Black,
                    fontFamily = FontFamily.Monospace,
                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 5.dp)
                )
            }
        }
    }
}

@Composable
private fun BottomQuickBar(
    controller: RadioController,
    isRadioActive: Boolean,
    isLiveTier: Boolean,
    displayMode: RadioDisplayMode,
    showFavoritesOnly: Boolean,
    favCount: Int,
    totalCount: Int,
    isChinese: Boolean,
    isLandscape: Boolean,
    sleepRemainingSec: Int?,
    sleepFormatted: String,
    onToggleMode: () -> Unit,
    onToggleFavFilter: () -> Unit,
    onOpenSettings: () -> Unit
) {
    var showSleepMenu by remember { mutableStateOf(false) }
    var showCustomSleepDialog by remember { mutableStateOf(false) }
    var customSleepMinutesText by remember { mutableStateOf("30") }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 12.dp, vertical = if (isLandscape) 4.dp else 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        if (isLiveTier) {
            LiquidGlassPill(modifier = Modifier.clickable(onClick = onToggleMode)) {
                Text(
                    text = if (displayMode == RadioDisplayMode.GTA6_CAROUSEL) {
                        if (isChinese) "轮盘模式" else "Wheel"
                    } else {
                        if (isChinese) "横条模式" else "Bar"
                    },
                    color = LeonidaTheme.warmIvory,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp)
                )
            }

            LiquidGlassPill(
                tint = if (showFavoritesOnly) LeonidaTheme.coralPink else null,
                modifier = Modifier.clickable(onClick = onToggleFavFilter)
            ) {
                Text(
                    text = if (showFavoritesOnly) {
                        if (isChinese) "仅看收藏 ($favCount)" else "Fav ($favCount)"
                    } else {
                        if (isChinese) "全部 $totalCount 台" else "All $totalCount"
                    },
                    color = if (showFavoritesOnly) LeonidaTheme.coralPink else LeonidaTheme.warmIvory,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp)
                )
            }
        }

        Spacer(Modifier.weight(1f))

        // Native Sleep Timer + Settings + OFF/ON Power button
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Box {
                if (sleepRemainingSec != null) {
                    LiquidGlassPill(
                        tint = LeonidaTheme.aquaTeal,
                        modifier = Modifier.clickable { showSleepMenu = true }
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 9.dp, vertical = if (isLandscape) 6.dp else 7.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            MoonTimerIcon(color = LeonidaTheme.aquaTeal)
                            Text(
                                text = sleepFormatted,
                                color = LeonidaTheme.aquaTeal,
                                fontSize = 10.5.sp,
                                fontWeight = FontWeight.Black,
                                fontFamily = FontFamily.Monospace,
                                maxLines = 1
                            )
                        }
                    }
                } else {
                    Box(
                        modifier = Modifier
                            .size(if (isLandscape) 30.dp else 32.dp)
                            .clip(CircleShape)
                            .background(Color(0x88140E1D))
                            .border(1.dp, Color.White.copy(alpha = 0.24f), CircleShape)
                            .clickable { showSleepMenu = true },
                        contentAlignment = Alignment.Center
                    ) {
                        MoonTimerIcon(color = LeonidaTheme.warmIvory)
                    }
                }

                DropdownMenu(
                    expanded = showSleepMenu,
                    onDismissRequest = { showSleepMenu = false },
                    containerColor = Color(0xFF171124)
                ) {
                    listOf(15, 30, 45, 60, 90).forEach { mins ->
                        DropdownMenuItem(
                            text = {
                                Text(
                                    text = if (isChinese) "$mins 分钟后关闭" else "$mins min",
                                    color = LeonidaTheme.warmIvory,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.SemiBold
                                )
                            },
                            onClick = {
                                controller.setSleepTimer(mins)
                                showSleepMenu = false
                            }
                        )
                    }
                    HorizontalDivider(color = Color.White.copy(alpha = 0.12f))
                    DropdownMenuItem(
                        text = {
                            Text(
                                text = if (isChinese) "自定义时间…" else "Custom…",
                                color = LeonidaTheme.aquaTeal,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        },
                        onClick = {
                            customSleepMinutesText = if (sleepRemainingSec != null && sleepRemainingSec > 0) {
                                "${kotlin.math.max(1, kotlin.math.ceil(sleepRemainingSec / 60.0).toInt())}"
                            } else {
                                "30"
                            }
                            showSleepMenu = false
                            showCustomSleepDialog = true
                        }
                    )
                    if (sleepRemainingSec != null) {
                        HorizontalDivider(color = Color.White.copy(alpha = 0.12f))
                        DropdownMenuItem(
                            text = {
                                Text(
                                    text = if (isChinese) "取消定时关闭" else "Cancel Sleep Timer",
                                    color = LeonidaTheme.coralPink,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            },
                            onClick = {
                                controller.cancelSleepTimer()
                                showSleepMenu = false
                            }
                        )
                    }
                }
            }

            Box(
                modifier = Modifier
                    .size(if (isLandscape) 30.dp else 32.dp)
                    .clip(CircleShape)
                    .background(Color(0x88140E1D))
                    .border(1.dp, Color.White.copy(alpha = 0.24f), CircleShape)
                    .clickable(onClick = onOpenSettings),
                contentAlignment = Alignment.Center
            ) {
                SettingsSlidersIcon(color = LeonidaTheme.warmIvory)
            }

            LiquidGlassPill(
                tint = if (isRadioActive) null else LeonidaTheme.coralPink,
                modifier = Modifier.clickable { controller.togglePlayPause() }
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                ) {
                    val powerColor = if (isRadioActive) LeonidaTheme.warmIvory else LeonidaTheme.coralPink
                    PowerIcon(color = powerColor)
                    Text(
                        text = if (isRadioActive) (if (isChinese) "关闭" else "OFF") else (if (isChinese) "开启" else "ON"),
                        color = powerColor,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Black,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                }
            }
        }
    }

    if (showCustomSleepDialog) {
        AlertDialog(
            onDismissRequest = { showCustomSleepDialog = false },
            containerColor = Color(0xFF171124),
            title = {
                Text(
                    text = if (isChinese) "自定义定时关闭" else "Custom Sleep Timer",
                    color = Color.White,
                    fontWeight = FontWeight.Bold
                )
            },
            text = {
                OutlinedTextField(
                    value = customSleepMinutesText,
                    onValueChange = { next ->
                        if (next.length <= 3 && next.all { it.isDigit() }) {
                            customSleepMinutesText = next
                        }
                    },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    label = {
                        Text(
                            text = if (isChinese) "分钟 (1-480)" else "Minutes (1-480)",
                            color = LeonidaTheme.mutedIvory
                        )
                    },
                    colors = OutlinedTextFieldDefaults.colors(
                        focusedTextColor = Color.White,
                        unfocusedTextColor = Color.White,
                        focusedBorderColor = LeonidaTheme.aquaTeal,
                        unfocusedBorderColor = Color.White.copy(alpha = 0.25f)
                    )
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        val mins = customSleepMinutesText.trim().toIntOrNull()
                        if (mins != null && mins in 1..480) {
                            controller.setSleepTimer(mins)
                            showCustomSleepDialog = false
                        }
                    }
                ) {
                    Text(if (isChinese) "确定" else "Set", color = LeonidaTheme.aquaTeal, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = { showCustomSleepDialog = false }) {
                    Text(if (isChinese) "取消" else "Cancel", color = LeonidaTheme.mutedIvory)
                }
            }
        )
    }
}

@Composable
private fun EmptyFavoritesState(totalCount: Int, isChinese: Boolean, onShowAll: () -> Unit) {
    Box(modifier = Modifier.fillMaxSize().padding(24.dp), contentAlignment = Alignment.Center) {
        LiquidGlassSurface(cornerRadius = 22.dp, tint = LeonidaTheme.coralPink.copy(alpha = 0.3f)) {
            Column(
                modifier = Modifier.padding(24.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                HeartIcon(filled = false, color = LeonidaTheme.coralPink, modifier = Modifier.size(34.dp))
                Text(
                    text = if (isChinese) "暂无收藏电台" else "No Favorite Stations",
                    color = Color.White,
                    fontSize = 18.sp,
                    fontWeight = FontWeight.Black
                )
                Text(
                    text = if (isChinese) "点击信息卡右上角的 ♡ 即可收藏常听频道" else "Tap the heart button on any station card",
                    color = LeonidaTheme.mutedIvory,
                    fontSize = 13.sp
                )
                LiquidGlassPill(
                    tint = LeonidaTheme.coralPink,
                    modifier = Modifier.clickable(onClick = onShowAll)
                ) {
                    Text(
                        text = if (isChinese) "查看全部 $totalCount 个电台" else "Browse All $totalCount Stations",
                        color = LeonidaTheme.warmIvory,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 9.dp)
                    )
                }
            }
        }
    }
}
