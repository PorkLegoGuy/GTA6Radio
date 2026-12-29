package com.leonida.viceradio.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.leonida.viceradio.audio.RadioUiState
import com.leonida.viceradio.model.GTAGame
import com.leonida.viceradio.model.RadioTier
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@Composable
fun GameSelectorHomeScreen(
    state: RadioUiState,
    onEnterGame: (GTAGame) -> Unit,
    onResumeNowPlaying: () -> Unit,
    onTogglePlayPause: () -> Unit,
    onStepNext: () -> Unit,
    onOpenScanner: () -> Unit,
    onOpenSettings: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val games = state.games
    if (games.isEmpty()) return

    val defaultPage = remember(games, state.currentGame?.id, state.isRadioMuted, state.isCustomPaused) {
        val preferredId = if ((!state.isRadioMuted || state.isCustomPaused) && state.currentGame != null) state.currentGame.id else "vi"
        games.indexOfFirst { it.id == preferredId }.takeIf { it >= 0 } ?: (games.size - 1)
    }
    val pagerState = rememberPagerState(initialPage = defaultPage, pageCount = { games.size })
    val stripListState = rememberLazyListState()
    val isZh = state.isChinese

    var isStripVisible by remember { mutableStateOf(false) }
    var stripRevealNonce by remember { mutableLongStateOf(0L) }
    var didInitialPageSync by remember { mutableStateOf(false) }

    LaunchedEffect(pagerState.isScrollInProgress) {
        if (pagerState.isScrollInProgress) {
            isStripVisible = true
            stripRevealNonce++
        }
    }

    LaunchedEffect(pagerState.currentPage) {
        stripListState.animateScrollToItem(pagerState.currentPage.coerceIn(0, games.lastIndex))
        if (didInitialPageSync) {
            isStripVisible = true
            stripRevealNonce++
        } else {
            didInitialPageSync = true
        }
    }

    LaunchedEffect(stripRevealNonce, isStripVisible) {
        if (isStripVisible) {
            delay(2500L)
            isStripVisible = false
        }
    }

    BoxWithConstraints(modifier = Modifier.fillMaxSize().background(LeonidaTheme.charcoalGlass)) {
        val isLandscape = maxWidth > maxHeight
        val isDuoWide = maxWidth >= 600.dp

        // Full-screen swipeable 12-game pager with full-bleed per-page artwork
        HorizontalPager(
            state = pagerState,
            beyondViewportPageCount = 1,
            modifier = Modifier.fillMaxSize()
        ) { page ->
            val game = games[page]
            val gAccent = LeonidaTheme.colorFromHex(game.accentHex)
            val gSecondary = LeonidaTheme.colorFromHex(game.secondaryHex)
            val backdropAsset = game.backdropAssets.firstOrNull()
            val backdropImg = remember(backdropAsset) {
                AssetImageCache.imageAsset(context, backdropAsset, sampleSize = 1)
            }
            val gameLogo = remember(game.logoAsset) {
                AssetImageCache.imageAsset(context, game.logoAsset, sampleSize = 1)
            }
            val summaryText = if (game.hasOnDemand) {
                if (isZh) "${game.stations.size} 个电台 · 7 档播客" else "${game.stations.size} Stations · 7 Podcasts"
            } else {
                if (isZh) "${game.stations.size} 个电台" else "${game.stations.size} Stations"
            }

            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .clickable { onEnterGame(game) }
            ) {
                if (backdropImg != null) {
                    Image(
                        bitmap = backdropImg,
                        contentDescription = null,
                        contentScale = ContentScale.Crop,
                        alpha = 0.84f,
                        modifier = Modifier.fillMaxSize()
                    )
                }

                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(
                            Brush.radialGradient(
                                listOf(
                                    gAccent.copy(alpha = 0.24f),
                                    gSecondary.copy(alpha = 0.12f),
                                    Color.Black.copy(alpha = 0.50f)
                                )
                            )
                        )
                )
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(
                            Brush.verticalGradient(
                                listOf(
                                    Color.Black.copy(alpha = 0.55f),
                                    Color.Black.copy(alpha = 0.16f),
                                    Color.Black.copy(alpha = 0.82f)
                                )
                            )
                        )
                )

                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .windowInsetsPadding(WindowInsets.safeDrawing)
                        .padding(horizontal = 24.dp)
                        .padding(bottom = if (isLandscape) 16.dp else 36.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center
                ) {
                    if (gameLogo != null) {
                        Image(
                            bitmap = gameLogo,
                            contentDescription = game.shortTitle,
                            contentScale = ContentScale.Fit,
                            modifier = Modifier
                                .fillMaxWidth(if (isLandscape) 0.36f else if (isDuoWide) 0.45f else 0.68f)
                                .heightIn(max = if (isLandscape) 118.dp else if (isDuoWide) 176.dp else 152.dp)
                        )
                    } else {
                        Text(
                            text = game.shortTitle,
                            color = Color.White,
                            fontSize = 34.sp,
                            fontWeight = FontWeight.Black
                        )
                    }

                    Spacer(Modifier.height(if (isLandscape) 10.dp else 16.dp))

                    Text(
                        text = game.localizedTitle(isZh),
                        color = Color.White,
                        fontSize = if (isLandscape) 19.sp else if (isDuoWide) 24.sp else 22.sp,
                        fontWeight = FontWeight.Black,
                        textAlign = TextAlign.Center
                    )

                    Spacer(Modifier.height(6.dp))

                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        LiquidGlassPill(tint = gAccent) {
                            Text(
                                text = "${game.year}",
                                color = gAccent,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Black,
                                fontFamily = FontFamily.Monospace,
                                modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
                            )
                        }
                        Text(
                            text = summaryText,
                            color = LeonidaTheme.warmIvory.copy(alpha = 0.94f),
                            fontSize = 12.5.sp,
                            fontWeight = FontWeight.Bold
                        )
                    }

                    Spacer(Modifier.height(if (isLandscape) 12.dp else 18.dp))

                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(50))
                            .background(Brush.horizontalGradient(listOf(gAccent.copy(alpha = 0.92f), gSecondary.copy(alpha = 0.90f))))
                            .border(1.dp, Color.White.copy(alpha = 0.36f), RoundedCornerShape(50))
                            .clickable { onEnterGame(game) }
                            .padding(horizontal = 28.dp, vertical = 11.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = if (isZh) "▶ 进入电台" else "▶ Enter Radio",
                            color = Color.White,
                            fontSize = 14.5.sp,
                            fontWeight = FontWeight.Black
                        )
                    }
                }
            }
        }

        // Top bar + auto-showing bottom era strip overlay
        Column(
            modifier = Modifier
                .fillMaxSize()
                .windowInsetsPadding(WindowInsets.safeDrawing)
                .padding(vertical = if (isLandscape) 4.dp else 8.dp),
            verticalArrangement = Arrangement.SpaceBetween,
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                val brandMark = remember { AssetImageCache.appBrandMark(context) }
                LiquidGlassPill {
                    Row(
                        modifier = Modifier.padding(start = 5.dp, end = 10.dp, top = 4.dp, bottom = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(7.dp)
                    ) {
                        if (brandMark != null) {
                            Image(
                                bitmap = brandMark,
                                contentDescription = null,
                                contentScale = ContentScale.Crop,
                                modifier = Modifier
                                    .size(if (isLandscape) 22.dp else 24.dp)
                                    .clip(RoundedCornerShape(6.dp))
                                    .border(0.8.dp, Color.White.copy(alpha = 0.28f), RoundedCornerShape(6.dp))
                            )
                        }
                        Text(
                            text = "VICE RADIO",
                            color = LeonidaTheme.warmIvory,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.Black,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                }

                Spacer(Modifier.weight(1f))

                Box(
                    modifier = Modifier
                        .size(if (isLandscape) 30.dp else 32.dp)
                        .clip(CircleShape)
                        .background(Color(0x88140E1D))
                        .border(1.dp, Color.White.copy(alpha = 0.24f), CircleShape)
                        .clickable(onClick = onOpenScanner),
                    contentAlignment = Alignment.Center
                ) {
                    WAiNKGradientBadge(size = if (isLandscape) 19.dp else 21.dp)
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
            }

            // Bottom Now-Playing Control Bar + auto-showing 12-era selector strip
            Column(
                modifier = Modifier.fillMaxWidth(),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                AnimatedVisibility(
                    visible = !state.isRadioMuted || state.isCustomPaused,
                    enter = fadeIn() + slideInVertically { it / 2 },
                    exit = fadeOut() + slideOutVertically { it / 2 }
                ) {
                    HomeNowPlayingControlBar(
                        state = state,
                        isLandscape = isLandscape,
                        onResume = onResumeNowPlaying,
                        onTogglePlayPause = onTogglePlayPause,
                        onStepNext = onStepNext
                    )
                }

                Box(
                    modifier = Modifier.fillMaxWidth(),
                    contentAlignment = Alignment.BottomCenter
                ) {
                androidx.compose.animation.AnimatedVisibility(
                    visible = isStripVisible,
                    enter = fadeIn() + slideInVertically { it / 2 },
                    exit = fadeOut() + slideOutVertically { it / 2 }
                ) {
                    LiquidGlassSurface(
                        cornerRadius = 18.dp,
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 12.dp, vertical = 4.dp)
                    ) {
                        LazyRow(
                            state = stripListState,
                            contentPadding = PaddingValues(horizontal = 10.dp, vertical = 6.dp),
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            itemsIndexed(games, key = { _, g -> g.id }) { idx, game ->
                                val selected = idx == pagerState.currentPage
                                val gAccent = LeonidaTheme.colorFromHex(game.accentHex)
                                val logo = remember(game.logoAsset) {
                                    AssetImageCache.imageAsset(context, game.logoAsset, sampleSize = 1)
                                }
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(12.dp))
                                        .background(if (selected) gAccent.copy(alpha = 0.28f) else Color.White.copy(alpha = 0.05f))
                                        .border(
                                            width = if (selected) 1.5.dp else 0.8.dp,
                                            color = if (selected) Color.White.copy(alpha = 0.85f) else Color.White.copy(alpha = 0.12f),
                                            shape = RoundedCornerShape(12.dp)
                                        )
                                        .alpha(if (selected) 1f else 0.50f)
                                        .clickable {
                                            isStripVisible = true
                                            stripRevealNonce++
                                            scope.launch { pagerState.animateScrollToPage(idx) }
                                        }
                                        .padding(horizontal = 8.dp, vertical = 6.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    if (logo != null) {
                                        Image(
                                            bitmap = logo,
                                            contentDescription = game.shortTitle,
                                            contentScale = ContentScale.Fit,
                                            modifier = Modifier.size(width = if (isLandscape) 48.dp else 44.dp, height = 26.dp)
                                        )
                                    } else {
                                        Text(game.shortTitle, color = Color.White, fontSize = 10.sp, fontWeight = FontWeight.Black)
                                    }
                                }
                            }
                        }
                    }
                }

                if (!isStripVisible) {
                    Box(
                        modifier = Modifier
                            .clickable {
                                isStripVisible = true
                                stripRevealNonce++
                            }
                            .padding(horizontal = 24.dp, vertical = 8.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(width = 44.dp, height = 4.dp)
                                .clip(RoundedCornerShape(50))
                                .background(Color.White.copy(alpha = 0.35f))
                        )
                    }
                }
                }
            }
        }
    }
}

@Composable
private fun HomeNowPlayingControlBar(
    state: RadioUiState,
    isLandscape: Boolean,
    onResume: () -> Unit,
    onTogglePlayPause: () -> Unit,
    onStepNext: () -> Unit
) {
    val context = LocalContext.current
    val isOnDemand = state.activeTier == RadioTier.ON_DEMAND && state.currentEpisode != null
    val episode = state.currentEpisode
    val station = state.currentStation
    val accentHex = if (isOnDemand) (episode?.accentHex ?: "#FF4F7A") else (station?.accentHex ?: "#FF4F7A")
    val accent = LeonidaTheme.colorFromHex(accentHex)
    val artSize = if (isLandscape) 36.dp else 40.dp

    val titleText = if (isOnDemand) {
        episode?.showName ?: "On Demand"
    } else {
        station?.name ?: "Vice Radio"
    }
    val subtitleText = when {
        state.isBuffering -> if (state.isChinese) "正在调频连接…" else "Tuning stream…"
        isOnDemand -> episode?.title ?: state.currentTrackTitle
        state.currentArtist.isNotBlank() && state.currentArtist != station?.name ->
            "${state.currentTrackTitle} · ${state.currentArtist}"
        else -> state.currentTrackTitle
    }

    val customCover = remember(state.currentTrackArtworkPath) {
        AssetImageCache.fileImageBitmap(state.currentTrackArtworkPath, maxSide = 256)
    }
    val episodeLogo = remember(episode?.artworkName) {
        episode?.artworkName?.let { AssetImageCache.stationLogo(context, "$it.png")?.sharp }
    }
    val stationLogo = remember(station?.id, station?.logoAssetPath, station?.logoFilename, station?.customLogoPath) {
        station?.let { AssetImageCache.stationLogo(context, it)?.sharp }
    }

    LiquidGlassSurface(
        cornerRadius = 18.dp,
        tint = accent,
        modifier = Modifier
            .widthIn(max = 480.dp)
            .fillMaxWidth()
            .padding(horizontal = 14.dp, vertical = 2.dp)
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 9.dp, end = 10.dp, top = if (isLandscape) 6.dp else 8.dp, bottom = if (isLandscape) 6.dp else 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                modifier = Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(12.dp))
                    .clickable(onClick = onResume),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                val activeArt = when {
                    isOnDemand && episodeLogo != null -> episodeLogo
                    customCover != null -> customCover
                    else -> stationLogo
                }
                Box(
                    modifier = Modifier
                        .size(artSize)
                        .clip(RoundedCornerShape(10.dp))
                        .background(
                            Brush.linearGradient(
                                listOf(
                                    accent.copy(alpha = 0.80f),
                                    LeonidaTheme.colorFromHex(station?.secondaryHex ?: "#8B3DFF").copy(alpha = 0.85f)
                                )
                            )
                        )
                        .border(0.8.dp, Color.White.copy(alpha = 0.24f), RoundedCornerShape(10.dp)),
                    contentAlignment = Alignment.Center
                ) {
                    if (activeArt != null) {
                        Image(
                            bitmap = activeArt,
                            contentDescription = titleText,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier.fillMaxSize()
                        )
                    } else {
                        Text(
                            text = titleText.take(3).uppercase(),
                            color = Color.White,
                            fontSize = 10.sp,
                            fontWeight = FontWeight.Black
                        )
                    }
                }

                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(2.dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(6.dp)
                                .clip(CircleShape)
                                .background(if (state.isCustomPaused) Color(0xFFFFB703) else LeonidaTheme.aquaTeal)
                        )
                        Text(
                            text = titleText,
                            color = LeonidaTheme.warmIvory,
                            fontSize = if (isLandscape) 12.sp else 13.sp,
                            fontWeight = FontWeight.Black,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f, fill = false)
                        )
                        state.currentGame?.shortTitle?.let { eraTag ->
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(50))
                                    .background(Color.White.copy(alpha = 0.12f))
                                    .padding(horizontal = 6.dp, vertical = 1.5.dp)
                            ) {
                                Text(
                                    text = eraTag,
                                    color = LeonidaTheme.warmIvory.copy(alpha = 0.78f),
                                    fontSize = 9.sp,
                                    fontWeight = FontWeight.Bold,
                                    fontFamily = FontFamily.Monospace,
                                    maxLines = 1
                                )
                            }
                        }
                    }

                    Text(
                        text = subtitleText,
                        color = LeonidaTheme.warmIvory.copy(alpha = 0.82f),
                        fontSize = if (isLandscape) 10.5.sp else 11.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                val btnSize = if (isLandscape) 32.dp else 34.dp
                Box(
                    modifier = Modifier
                        .size(btnSize)
                        .clip(CircleShape)
                        .background(Color.White.copy(alpha = 0.12f))
                        .border(0.8.dp, Color.White.copy(alpha = 0.22f), CircleShape)
                        .clickable(onClick = onTogglePlayPause),
                    contentAlignment = Alignment.Center
                ) {
                    Canvas(modifier = Modifier.size(13.dp)) {
                        val w = size.width
                        val h = size.height
                        if (state.isPlaying) {
                            val barW = w * 0.26f
                            drawRoundRect(
                                color = LeonidaTheme.warmIvory,
                                topLeft = Offset(w * 0.14f, h * 0.12f),
                                size = Size(barW, h * 0.76f),
                                cornerRadius = CornerRadius(2f, 2f)
                            )
                            drawRoundRect(
                                color = LeonidaTheme.warmIvory,
                                topLeft = Offset(w * 0.60f, h * 0.12f),
                                size = Size(barW, h * 0.76f),
                                cornerRadius = CornerRadius(2f, 2f)
                            )
                        } else {
                            val p = Path().apply {
                                moveTo(w * 0.20f, h * 0.12f)
                                lineTo(w * 0.88f, h * 0.50f)
                                lineTo(w * 0.20f, h * 0.88f)
                                close()
                            }
                            drawPath(p, color = LeonidaTheme.warmIvory)
                        }
                    }
                }

                Box(
                    modifier = Modifier
                        .size(btnSize)
                        .clip(CircleShape)
                        .background(Color.White.copy(alpha = 0.12f))
                        .border(0.8.dp, Color.White.copy(alpha = 0.22f), CircleShape)
                        .clickable(onClick = onStepNext),
                    contentAlignment = Alignment.Center
                ) {
                    Canvas(modifier = Modifier.size(13.dp)) {
                        val w = size.width
                        val h = size.height
                        val tri1 = Path().apply {
                            moveTo(w * 0.06f, h * 0.18f)
                            lineTo(w * 0.50f, h * 0.50f)
                            lineTo(w * 0.06f, h * 0.82f)
                            close()
                        }
                        val tri2 = Path().apply {
                            moveTo(w * 0.48f, h * 0.18f)
                            lineTo(w * 0.92f, h * 0.50f)
                            lineTo(w * 0.48f, h * 0.82f)
                            close()
                        }
                        drawPath(tri1, color = LeonidaTheme.warmIvory)
                        drawPath(tri2, color = LeonidaTheme.warmIvory)
                    }
                }
            }
        }
    }
}
