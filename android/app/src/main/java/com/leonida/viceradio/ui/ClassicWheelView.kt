package com.leonida.viceradio.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import androidx.compose.ui.unit.sp
import com.leonida.viceradio.audio.RadioController
import com.leonida.viceradio.audio.RadioUiState
import com.leonida.viceradio.model.RadioStation
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.roundToInt
import kotlin.math.sin

@Composable
fun ClassicRadioWheelView(
    controller: RadioController,
    state: RadioUiState,
    stations: List<RadioStation>,
    modifier: Modifier = Modifier
) {
    if (stations.isEmpty()) return

    var hoveredIndex by remember { mutableIntStateOf(0) }
    var isDragging by remember { mutableStateOf(false) }

    val currentIdx = stations.indexOfFirst { it.id == state.currentStation?.id }.coerceAtLeast(0)
    val activeIndex = if (isDragging) hoveredIndex.coerceIn(0, stations.lastIndex) else currentIdx
    val displayedStation = stations[activeIndex]

    BoxWithConstraints(modifier = modifier.fillMaxSize()) {
        val isLandscape = maxWidth > maxHeight
        val isTablet = min(maxWidth, maxHeight) >= 580.dp

        if (isLandscape) {
            val wheelSide = min(maxHeight - 14.dp, min(maxWidth * 0.44f, if (isTablet) 420.dp else 310.dp))
            Row(
                modifier = Modifier.fillMaxSize().padding(horizontal = 20.dp),
                horizontalArrangement = Arrangement.spacedBy(24.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                WheelDial(
                    side = wheelSide,
                    stations = stations,
                    activeIndex = activeIndex,
                    hoveredIndex = hoveredIndex,
                    isDragging = isDragging,
                    displayedStation = displayedStation,
                    controller = controller,
                    state = state,
                    onHoverChanged = { idx, dragging ->
                        if (dragging && idx != hoveredIndex) {
                            controller.triggerDetentClick()
                        }
                        hoveredIndex = idx
                        isDragging = dragging
                    }
                )
                Box(modifier = Modifier.weight(1f).widthIn(max = 460.dp)) {
                    LandscapeWheelInfoPanel(controller, state, displayedStation, isDragging)
                }
            }
        } else {
            val wheelSide = min(maxWidth - 24.dp, min(maxHeight - 28.dp, if (isTablet) 500.dp else 410.dp))
            Box(
                modifier = Modifier.fillMaxSize(),
                contentAlignment = Alignment.Center
            ) {
                WheelDial(
                    side = wheelSide,
                    stations = stations,
                    activeIndex = activeIndex,
                    hoveredIndex = hoveredIndex,
                    isDragging = isDragging,
                    displayedStation = displayedStation,
                    controller = controller,
                    state = state,
                    onHoverChanged = { idx, dragging ->
                        if (dragging && idx != hoveredIndex) {
                            controller.triggerDetentClick()
                        }
                        hoveredIndex = idx
                        isDragging = dragging
                    }
                )
            }
        }
    }
}

@Composable
private fun WheelDial(
    side: Dp,
    stations: List<RadioStation>,
    activeIndex: Int,
    hoveredIndex: Int,
    isDragging: Boolean,
    displayedStation: RadioStation,
    controller: RadioController,
    state: RadioUiState,
    onHoverChanged: (Int, Boolean) -> Unit
) {
    val density = LocalDensity.current
    val sidePx = with(density) { side.toPx() }
    val radiusPx = sidePx * 0.40f
    val emblemSize = if (stations.size > 18) maxOf(28.dp, side * 0.105f) else maxOf(34.dp, side * 0.12f)
    val accent = LeonidaTheme.colorFromHex(displayedStation.accentHex)

    val latestStations by rememberUpdatedState(stations)
    val latestActiveIndex by rememberUpdatedState(activeIndex)
    val latestHoveredIndex by rememberUpdatedState(hoveredIndex)
    val latestSidePx by rememberUpdatedState(sidePx)
    val latestRadiusPx by rememberUpdatedState(radiusPx)
    val latestOnHoverChanged by rememberUpdatedState(onHoverChanged)

    Box(
        modifier = Modifier
            .size(side)
            .clip(CircleShape)
            .background(Color(0xD80A0710))
            .border(1.5.dp, Color.White.copy(alpha = 0.22f), CircleShape)
            .pointerInput(stations.size) {
                var gestureSelectedIdx = latestActiveIndex
                detectDragGestures(
                    onDragStart = { offset ->
                        controller.setScrubbingSelector(true)
                        val curStations = latestStations
                        if (curStations.isEmpty()) return@detectDragGestures
                        val sPx = latestSidePx
                        val rPx = latestRadiusPx
                        val dx = offset.x - sPx / 2f
                        val dy = offset.y - sPx / 2f
                        gestureSelectedIdx = if (hypot(dx, dy) >= rPx * 0.26f) {
                            slotIndexFromPointer(dx, dy, curStations.size)
                        } else {
                            latestActiveIndex.coerceIn(0, curStations.lastIndex)
                        }
                        latestOnHoverChanged(gestureSelectedIdx, true)
                    },
                    onDragEnd = {
                        controller.setScrubbingSelector(false)
                        val curStations = latestStations
                        if (curStations.isNotEmpty()) {
                            val target = gestureSelectedIdx.coerceIn(0, curStations.lastIndex)
                            latestOnHoverChanged(target, false)
                            controller.tuneToStation(curStations[target], playStatic = true)
                        }
                    },
                    onDragCancel = {
                        controller.setScrubbingSelector(false)
                        latestOnHoverChanged(latestActiveIndex, false)
                    },
                    onDrag = { change, _ ->
                        val curStations = latestStations
                        if (curStations.isEmpty()) return@detectDragGestures
                        val sPx = latestSidePx
                        val rPx = latestRadiusPx
                        val dx = change.position.x - sPx / 2f
                        val dy = change.position.y - sPx / 2f
                        if (hypot(dx, dy) >= rPx * 0.26f) {
                            val nextIdx = slotIndexFromPointer(dx, dy, curStations.size)
                            gestureSelectedIdx = nextIdx
                            latestOnHoverChanged(nextIdx, true)
                        }
                    }
                )
            },
        contentAlignment = Alignment.Center
    ) {
        if (stations.size > 1) {
            val sectorSpan = 360f / stations.size.toFloat()
            val centerDeg = 90f + (activeIndex.toFloat() / stations.size.toFloat()) * 360f
            Canvas(modifier = Modifier.fillMaxSize()) {
                drawArc(
                    brush = Brush.radialGradient(
                        listOf(accent.copy(alpha = 0.45f), accent.copy(alpha = 0.08f))
                    ),
                    startAngle = centerDeg - sectorSpan / 2f,
                    sweepAngle = sectorSpan,
                    useCenter = true
                )
            }
        }

        stations.forEachIndexed { index, station ->
            val deg = 90.0 + (index.toDouble() / stations.size.toDouble()) * 360.0
            val rad = deg * PI / 180.0
            val cx = (cos(rad) * radiusPx).roundToInt()
            val cy = (sin(rad) * radiusPx).roundToInt()
            val isSelected = index == activeIndex
            val isHovered = isDragging && index == hoveredIndex
            val scale = if (isHovered) 1.56f else if (isSelected) 1.18f else 1.0f

            StationEmblemView(
                station = station,
                size = emblemSize,
                isSelected = isSelected,
                isMuted = state.isRadioMuted,
                isCircular = true,
                modifier = Modifier
                    .offset { IntOffset(cx, cy) }
                    .graphicsLayer { scaleX = scale; scaleY = scale }
                    .clickable {
                        onHoverChanged(index, false)
                        if (isSelected) controller.togglePlayPause()
                        else controller.tuneToStation(station, playStatic = true)
                    }
            )
        }

        val showMuted = state.isRadioMuted && !isDragging
        Column(
            modifier = Modifier
                .size(side * 0.46f)
                .clip(CircleShape)
                .background(LeonidaTheme.charcoalGlass.copy(alpha = 0.90f))
                .border(1.5.dp, accent.copy(alpha = 0.6f), CircleShape)
                .clickable { controller.togglePlayPause() }
                .padding(10.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center
        ) {
            Text(
                text = if (showMuted) (if (state.isChinese) "已关闭" else "OFF") else displayedStation.frequency,
                color = accent,
                fontSize = 10.sp,
                fontWeight = FontWeight.Bold,
                fontFamily = FontFamily.Monospace
            )
            Text(
                text = displayedStation.name.uppercase(),
                color = LeonidaTheme.warmIvory,
                fontSize = if (side < 290.dp) 11.sp else 13.sp,
                fontWeight = FontWeight.Black,
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
            Text(
                text = if (isDragging) controller.livePreviewSubtitle(displayedStation) else state.currentTrackTitle,
                color = LeonidaTheme.mutedIvory,
                fontSize = 10.sp,
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
            Spacer(Modifier.height(4.dp))
            if (state.isCustomStationControllable && !isDragging) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = "⏮",
                        color = Color.White,
                        fontSize = 12.sp,
                        modifier = Modifier.clickable { controller.stepCustomTrack(-1) }.padding(horizontal = 4.dp)
                    )
                    Text(
                        text = "${state.customTrackIndex}/${state.customTrackCount}",
                        color = accent,
                        fontSize = 9.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                    Text(
                        text = "⏭",
                        color = Color.White,
                        fontSize = 12.sp,
                        modifier = Modifier.clickable { controller.stepCustomTrack(+1) }.padding(horizontal = 4.dp)
                    )
                }
            } else {
                SignalWaveformView(isActive = !state.isRadioMuted, accentColor = accent, barCount = 8)
            }
        }
    }
}

@Composable
private fun LandscapeWheelInfoPanel(
    controller: RadioController,
    state: RadioUiState,
    station: RadioStation,
    isDragging: Boolean
) {
    val accent = LeonidaTheme.colorFromHex(station.accentHex)
    val showMuted = state.isRadioMuted && !isDragging
    val isFav = station.id in state.favoriteStationIds

    LiquidGlassSurface(modifier = Modifier.fillMaxWidth(), cornerRadius = 22.dp, tint = accent.copy(alpha = 0.45f)) {
        Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                SegmentBadge(state.currentSegmentKind.localizedBadge(state.isChinese), accent)
                SegmentBadge(state.currentSourceStatus.localizedBadge(state.isChinese), LeonidaTheme.deepLagoon)
                Spacer(Modifier.weight(1f))
                Box(
                    modifier = Modifier
                        .size(30.dp)
                        .clip(CircleShape)
                        .background(if (isFav) LeonidaTheme.coralPink.copy(alpha = 0.22f) else Color.White.copy(alpha = 0.1f))
                        .clickable { controller.toggleFavorite(station.id) },
                    contentAlignment = Alignment.Center
                ) {
                    HeartIcon(filled = isFav, color = if (isFav) LeonidaTheme.coralPink else LeonidaTheme.warmIvory)
                }
            }
            Text(station.name.uppercase(), color = LeonidaTheme.warmIvory, fontSize = 19.sp, fontWeight = FontWeight.Black, maxLines = 1)
            Text(
                text = if (showMuted) (if (state.isChinese) "广播已关闭" else "AUDIO OFF") else "${station.frequency} • ${station.genre}",
                color = accent,
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
                fontFamily = FontFamily.Monospace
            )
            HorizontalDivider(color = Color.White.copy(alpha = 0.14f))
            Text(
                text = if (isDragging) controller.livePreviewSubtitle(station) else state.currentTrackTitle,
                color = LeonidaTheme.warmIvory,
                fontSize = 15.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 2
            )
            if (station.hosts.isNotEmpty() && !showMuted) {
                Text(
                    text = if (state.isChinese) "主持人：${station.hosts}" else "Hosted by ${station.hosts}",
                    color = LeonidaTheme.mutedIvory,
                    fontSize = 12.sp,
                    maxLines = 1
                )
            }
            if (state.isCustomStationControllable && !isDragging) {
                SelfRadioTrackControlsRow(controller = controller, state = state, accent = accent, compact = true)
            }
            SignalWaveformView(isActive = !state.isRadioMuted, accentColor = accent, barCount = 22)
        }
    }
}

private fun slotIndexFromPointer(dx: Float, dy: Float, total: Int): Int {
    if (total <= 1) return 0
    var deg = atan2(dy.toDouble(), dx.toDouble()) * 180.0 / PI - 90.0
    while (deg < 0.0) deg += 360.0
    val sector = 360.0 / total.toDouble()
    val idx = (((deg + sector / 2.0) % 360.0) / sector).toInt()
    return idx.coerceIn(0, total - 1)
}
