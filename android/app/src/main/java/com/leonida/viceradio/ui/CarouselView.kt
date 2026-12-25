package com.leonida.viceradio.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.foundation.gestures.snapping.rememberSnapFlingBehavior
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.snapshotFlow
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.collectLatest
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import androidx.compose.ui.unit.sp
import com.leonida.viceradio.audio.RadioController
import com.leonida.viceradio.audio.RadioUiState
import com.leonida.viceradio.model.RadioStation
import kotlin.math.abs

@Composable
fun GTA6RadioCarouselView(
    controller: RadioController,
    state: RadioUiState,
    stations: List<RadioStation>,
    modifier: Modifier = Modifier
) {
    val activeStation = state.currentStation ?: stations.firstOrNull() ?: return
    val activeIndex = stations.indexOfFirst { it.id == activeStation.id }.coerceAtLeast(0)
    val accent = LeonidaTheme.colorFromHex(activeStation.accentHex)
    val listState = rememberLazyListState()

    LaunchedEffect(activeIndex, stations.size) {
        if (activeIndex in stations.indices) {
            listState.animateScrollToItem(index = activeIndex, scrollOffset = 0)
        }
    }

    LaunchedEffect(listState, stations) {
        snapshotFlow { listState.isScrollInProgress }
            .distinctUntilChanged()
            .collectLatest { scrolling ->
                controller.setScrubbingSelector(scrolling)
                if (!scrolling && stations.size > 1) {
                    delay(140L)
                    val layoutInfo = listState.layoutInfo
                    val viewportCenter = (layoutInfo.viewportStartOffset + layoutInfo.viewportEndOffset) / 2
                    val centerItem = layoutInfo.visibleItemsInfo.minByOrNull { item ->
                        abs((item.offset + item.size / 2) - viewportCenter)
                    }
                    if (centerItem != null && centerItem.index in stations.indices) {
                        val settled = stations[centerItem.index]
                        if (settled.id != state.currentStation?.id) {
                            controller.tuneToStation(settled, playStatic = true)
                        }
                    }
                }
            }
    }

    BoxWithConstraints(modifier = modifier.fillMaxSize()) {
        val isLandscape = maxWidth > maxHeight
        val isTablet = min(maxWidth, maxHeight) >= 580.dp
        val isSplitTablet = isLandscape && isTablet && maxWidth >= 860.dp

        val itemSize: Dp = when {
            isSplitTablet -> (maxHeight * 0.28f).coerceIn(104.dp, 146.dp)
            isLandscape -> (maxHeight - 134.dp).coerceIn(92.dp, 148.dp)
            isTablet -> (maxWidth * 0.16f).coerceIn(112.dp, 148.dp)
            else -> (maxWidth * 0.22f).coerceIn(82.dp, 102.dp)
        }

        if (isSplitTablet) {
            Row(
                modifier = Modifier.fillMaxSize().padding(horizontal = 24.dp, vertical = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(24.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(
                    modifier = Modifier.weight(1.15f).fillMaxHeight(),
                    verticalArrangement = Arrangement.Center,
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    CarouselStrip(
                        controller = controller,
                        state = state,
                        stations = stations,
                        activeStation = activeStation,
                        itemSize = itemSize,
                        listState = listState
                    )
                    Spacer(Modifier.height(10.dp))
                    BumperScrubberBar(controller, stations, activeIndex, modifier = Modifier.fillMaxWidth(0.75f))
                    Spacer(Modifier.height(16.dp))
                    CenteredMetadataStack(activeStation, state, isCompact = false)
                }

                Box(modifier = Modifier.weight(0.85f).widthIn(max = 480.dp)) {
                    SecondaryStatusCard(controller, state, activeStation, accent)
                }
            }
        } else if (isLandscape) {
            Column(
                modifier = Modifier.fillMaxSize().padding(horizontal = 14.dp, vertical = 2.dp),
                verticalArrangement = Arrangement.SpaceEvenly,
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                CarouselStrip(controller, state, stations, activeStation, itemSize, listState)
                BumperScrubberBar(controller, stations, activeIndex, modifier = Modifier.fillMaxWidth(0.76f))
                LandscapeBottomCard(controller, state, activeStation, accent, modifier = Modifier.fillMaxWidth().padding(horizontal = 4.dp))
            }
        } else {
            Column(
                modifier = Modifier.fillMaxSize().padding(top = if (isTablet) 24.dp else 10.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.SpaceBetween
            ) {
                Spacer(Modifier.height(if (isTablet) 24.dp else 10.dp))
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    CarouselStrip(controller, state, stations, activeStation, itemSize, listState)
                    Spacer(Modifier.height(8.dp))
                    BumperScrubberBar(
                        controller = controller,
                        stations = stations,
                        activeIndex = activeIndex,
                        modifier = Modifier.fillMaxWidth().padding(horizontal = if (isTablet) 64.dp else 22.dp)
                    )
                    Spacer(Modifier.height(if (isTablet) 22.dp else 14.dp))
                    CenteredMetadataStack(activeStation, state, isCompact = false)
                }
                Box(
                    modifier = Modifier
                        .widthIn(max = 560.dp)
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 10.dp)
                ) {
                    SecondaryStatusCard(controller, state, activeStation, accent)
                }
            }
        }
    }
}

@Composable
private fun CarouselStrip(
    controller: RadioController,
    state: RadioUiState,
    stations: List<RadioStation>,
    activeStation: RadioStation,
    itemSize: Dp,
    listState: androidx.compose.foundation.lazy.LazyListState
) {
    val canStep = stations.size > 1
    val snapFling = rememberSnapFlingBehavior(lazyListState = listState)
    Row(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        CircleStepButton(enabled = canStep, pointingRight = false) {
            controller.stepStation(-1, onlyFavorites = stations.size < state.stations.size)
        }
        BoxWithConstraints(
            modifier = Modifier.weight(1f).height(itemSize * 1.24f),
            contentAlignment = Alignment.Center
        ) {
            val sidePad = ((maxWidth - itemSize) / 2f).coerceAtLeast(0.dp)
            val gap = maxOf(12.dp, itemSize * 0.14f)
            LazyRow(
                state = listState,
                flingBehavior = snapFling,
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(horizontal = sidePad),
                horizontalArrangement = Arrangement.spacedBy(gap),
                verticalAlignment = Alignment.CenterVertically
            ) {
                itemsIndexed(stations, key = { _, s -> s.id }) { _, station ->
                    val isCurrent = station.id == activeStation.id
                    StationEmblemView(
                        station = station,
                        size = itemSize,
                        isSelected = isCurrent,
                        isMuted = state.isRadioMuted,
                        modifier = Modifier
                            .graphicsLayer {
                                val s = if (isCurrent) 1.07f else 0.91f
                                scaleX = s
                                scaleY = s
                            }
                            .clickable {
                                if (isCurrent) controller.togglePlayPause()
                                else controller.tuneToStation(station, playStatic = true)
                            }
                    )
                }
            }
        }
        CircleStepButton(enabled = canStep, pointingRight = true) {
            controller.stepStation(+1, onlyFavorites = stations.size < state.stations.size)
        }
    }
}

@Composable
private fun CircleStepButton(enabled: Boolean, pointingRight: Boolean, onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .size(30.dp)
            .clip(CircleShape)
            .background(Color(0x88140E1D))
            .clickable(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        ChevronIcon(
            pointingRight = pointingRight,
            color = LeonidaTheme.warmIvory.copy(alpha = if (enabled) 0.92f else 0.35f)
        )
    }
}

@Composable
private fun BumperScrubberBar(
    controller: RadioController,
    stations: List<RadioStation>,
    activeIndex: Int,
    modifier: Modifier = Modifier
) {
    val canStep = stations.size > 1
    val ratio = if (stations.size <= 1) 0.5f else activeIndex.toFloat() / (stations.size - 1).toFloat()

    Row(
        modifier = modifier,
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        KeycapLabel("L1", enabled = canStep) { controller.stepStation(-1) }
        BoxWithConstraints(
            modifier = Modifier.weight(1f).height(14.dp),
            contentAlignment = Alignment.CenterStart
        ) {
            val thumbW = 18.dp
            val usable = (maxWidth - thumbW).coerceAtLeast(1.dp)
            Box(
                modifier = Modifier.fillMaxWidth().height(2.dp).background(Color.White.copy(alpha = 0.24f))
            )
            Box(
                modifier = Modifier
                    .offset(x = usable * ratio)
                    .width(thumbW)
                    .height(5.dp)
                    .clip(RoundedCornerShape(1.dp))
                    .background(Color.White)
            )
        }
        KeycapLabel("R1", enabled = canStep) { controller.stepStation(+1) }
    }
}

@Composable
private fun KeycapLabel(text: String, enabled: Boolean, onClick: () -> Unit) {
    Surface(
        shape = RoundedCornerShape(5.dp),
        color = Color.White.copy(alpha = if (enabled) 0.14f else 0.06f),
        border = BorderStroke(1.dp, Color.White.copy(alpha = 0.25f)),
        modifier = Modifier.clickable(enabled = enabled, onClick = onClick)
    ) {
        Text(
            text = text,
            color = LeonidaTheme.warmIvory.copy(alpha = if (enabled) 0.95f else 0.38f),
            fontSize = 10.sp,
            fontWeight = FontWeight.Black,
            fontFamily = FontFamily.Monospace,
            modifier = Modifier.padding(horizontal = 7.dp, vertical = 2.dp)
        )
    }
}

@Composable
private fun CenteredMetadataStack(
    activeStation: RadioStation,
    state: RadioUiState,
    isCompact: Boolean
) {
    val isMuted = state.isRadioMuted
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = Modifier.padding(horizontal = 16.dp)
    ) {
        Text(
            text = activeStation.name.uppercase(),
            color = Color.White,
            fontSize = if (isCompact) 17.sp else 21.sp,
            fontWeight = FontWeight.Black,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
        Spacer(Modifier.height(3.dp))
        Text(
            text = (if (isMuted) {
                if (state.isChinese) "广播已静音" else "AUDIO MUTED"
            } else {
                state.currentTrackTitle
            }).uppercase(),
            color = LeonidaTheme.warmIvory,
            fontSize = if (isCompact) 13.sp else 15.sp,
            fontWeight = FontWeight.Bold,
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis
        )
        if (!isMuted && state.currentArtist.isNotEmpty()) {
            Spacer(Modifier.height(2.dp))
            Text(
                text = state.currentArtist.uppercase(),
                color = Color.White.copy(alpha = 0.85f),
                fontSize = if (isCompact) 11.sp else 13.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
        if (!isMuted && (state.currentAlbum.isNotEmpty() || state.currentYear.isNotEmpty())) {
            val sub = listOf(state.currentAlbum, state.currentYear).filter { it.isNotBlank() }.joinToString(" · ")
            Spacer(Modifier.height(2.dp))
            Text(
                text = sub,
                color = LeonidaTheme.mutedIvory,
                fontSize = 11.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
fun SelfRadioTrackControlsRow(
    controller: RadioController,
    state: RadioUiState,
    accent: Color,
    compact: Boolean = false
) {
    if (!state.isCustomStationControllable) return
    val context = LocalContext.current
    val coverBmp = remember(state.currentTrackArtworkPath) {
        AssetImageCache.fileImageBitmap(state.currentTrackArtworkPath, 180)
    }
    val total = maxOf(1.0, state.customTrackDuration)
    val elapsed = state.customTrackElapsed.coerceIn(0.0, total)
    fun fmt(sec: Double): String {
        val s = sec.toInt().coerceAtLeast(0)
        return "%d:%02d".format(s / 60, s % 60)
    }

    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            if (coverBmp != null) {
                Image(
                    bitmap = coverBmp,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier
                        .size(if (compact) 30.dp else 38.dp)
                        .clip(RoundedCornerShape(8.dp))
                )
            }
            Text(
                text = "${state.customTrackIndex}/${state.customTrackCount}",
                color = accent,
                fontSize = 11.sp,
                fontWeight = FontWeight.Black,
                fontFamily = FontFamily.Monospace
            )
            Spacer(Modifier.weight(1f))
            KeycapLabel("⏮", enabled = true) { controller.stepCustomTrack(-1) }
            KeycapLabel(if (state.isPlaying) "⏸" else "▶", enabled = true) { controller.togglePlayPause() }
            KeycapLabel("⏭", enabled = true) { controller.stepCustomTrack(+1) }
        }
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Text(fmt(elapsed), color = LeonidaTheme.mutedIvory, fontSize = 10.sp, fontFamily = FontFamily.Monospace)
            Slider(
                value = elapsed.toFloat(),
                onValueChange = { controller.seekCustomTrack(it.toDouble()) },
                valueRange = 0f..total.toFloat(),
                colors = SliderDefaults.colors(
                    thumbColor = Color.White,
                    activeTrackColor = accent,
                    inactiveTrackColor = Color.White.copy(alpha = 0.2f)
                ),
                modifier = Modifier.weight(1f).height(22.dp)
            )
            Text(fmt(total), color = LeonidaTheme.mutedIvory, fontSize = 10.sp, fontFamily = FontFamily.Monospace)
        }
    }
}

@Composable
private fun SecondaryStatusCard(
    controller: RadioController,
    state: RadioUiState,
    activeStation: RadioStation,
    accent: Color
) {
    val isFav = activeStation.id in state.favoriteStationIds
    LiquidGlassSurface(
        modifier = Modifier.fillMaxWidth(),
        cornerRadius = 18.dp,
        tint = accent.copy(alpha = 0.45f)
    ) {
        Column(
            modifier = Modifier.padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                SegmentBadge(state.currentSegmentKind.localizedBadge(state.isChinese), accent)
                SegmentBadge(state.currentSourceStatus.localizedBadge(state.isChinese), LeonidaTheme.deepLagoon)
                if (state.isBuffering) {
                    CircularProgressIndicator(
                        color = accent,
                        strokeWidth = 2.dp,
                        modifier = Modifier.size(12.dp)
                    )
                    Text(
                        text = if (state.isChinese) "调频中" else "TUNING",
                        color = accent,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Black,
                        fontFamily = FontFamily.Monospace
                    )
                }
                Spacer(Modifier.weight(1f))
                Box(
                    modifier = Modifier
                        .size(30.dp)
                        .clip(CircleShape)
                        .background(if (isFav) LeonidaTheme.coralPink.copy(alpha = 0.22f) else Color.White.copy(alpha = 0.1f))
                        .clickable { controller.toggleFavorite(activeStation.id) },
                    contentAlignment = Alignment.Center
                ) {
                    HeartIcon(
                        filled = isFav,
                        color = if (isFav) LeonidaTheme.coralPink else LeonidaTheme.warmIvory
                    )
                }
            }

            if (activeStation.hosts.isNotEmpty() && !state.isRadioMuted) {
                Text(
                    text = if (state.isChinese) {
                        "主持人：${activeStation.hosts} • ${activeStation.frequency}"
                    } else {
                        "Hosted by ${activeStation.hosts} • ${activeStation.frequency}"
                    },
                    color = LeonidaTheme.mutedIvory,
                    fontSize = 12.sp,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
            }

            if (state.isCustomStationControllable) {
                SelfRadioTrackControlsRow(controller = controller, state = state, accent = accent)
            }

            SignalWaveformView(
                isActive = !state.isRadioMuted,
                accentColor = accent,
                barCount = 26
            )
        }
    }
}

@Composable
private fun LandscapeBottomCard(
    controller: RadioController,
    state: RadioUiState,
    activeStation: RadioStation,
    accent: Color,
    modifier: Modifier = Modifier
) {
    val isFav = activeStation.id in state.favoriteStationIds
    LiquidGlassSurface(
        modifier = modifier,
        cornerRadius = 18.dp,
        tint = accent.copy(alpha = 0.45f)
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    SegmentBadge(state.currentSegmentKind.localizedBadge(state.isChinese), accent)
                    SegmentBadge(state.currentSourceStatus.localizedBadge(state.isChinese), LeonidaTheme.deepLagoon)
                    Text(
                        text = activeStation.name.uppercase(),
                        color = Color.White,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Black,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                Text(
                    text = if (state.isRadioMuted) {
                        if (state.isChinese) "广播已静音" else "AUDIO MUTED"
                    } else if (state.currentArtist.isEmpty()) {
                        state.currentTrackTitle
                    } else {
                        "${state.currentTrackTitle} — ${state.currentArtist}"
                    },
                    color = LeonidaTheme.warmIvory,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            SignalWaveformView(isActive = !state.isRadioMuted, accentColor = accent, barCount = 14)
            Box(
                modifier = Modifier
                    .size(30.dp)
                    .clip(CircleShape)
                    .background(if (isFav) LeonidaTheme.coralPink.copy(alpha = 0.22f) else Color.White.copy(alpha = 0.1f))
                    .clickable { controller.toggleFavorite(activeStation.id) },
                contentAlignment = Alignment.Center
            ) {
                HeartIcon(filled = isFav, color = if (isFav) LeonidaTheme.coralPink else LeonidaTheme.warmIvory)
            }
        }
    }
}
