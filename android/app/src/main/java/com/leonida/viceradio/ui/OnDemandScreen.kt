package com.leonida.viceradio.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.leonida.viceradio.audio.RadioController
import com.leonida.viceradio.audio.RadioUiState
import com.leonida.viceradio.model.OnDemandEpisode

import androidx.compose.foundation.Image
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext

@Composable
fun OnDemandScreen(
    controller: RadioController,
    state: RadioUiState,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val episodes = controller.allEpisodes()
    val currentEp = state.currentEpisode

    BoxWithConstraints(modifier = modifier.fillMaxSize()) {
        val cols = when {
            maxWidth >= 820.dp -> 2
            else -> 1
        }
        Column(
            modifier = Modifier
                .fillMaxSize()
                .widthIn(max = 980.dp)
                .padding(horizontal = 16.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            if (currentEp != null) {
                val accent = LeonidaTheme.colorFromHex(currentEp.accentHex)
                val total = maxOf(1f, currentEp.duration.toFloat())
                val elapsed = state.episodeElapsed.toFloat().coerceIn(0f, total)
                val artPair = androidx.compose.runtime.remember(currentEp.artworkName) {
                    AssetImageCache.stationLogo(context, "${currentEp.artworkName}.png")
                }

                LiquidGlassSurface(modifier = Modifier.fillMaxWidth(), cornerRadius = 18.dp, tint = accent.copy(alpha = 0.45f)) {
                    Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Box(
                                modifier = Modifier
                                    .size(56.dp)
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(accent.copy(alpha = 0.25f))
                                    .border(1.dp, Color.White.copy(alpha = 0.25f), RoundedCornerShape(10.dp)),
                                contentAlignment = Alignment.Center
                            ) {
                                if (artPair != null) {
                                    Image(bitmap = artPair.sharp, contentDescription = currentEp.showName, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
                                }
                            }
                            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                Text(
                                    text = currentEp.showName.uppercase(),
                                    color = accent,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Black,
                                    fontFamily = FontFamily.Monospace
                                )
                                Text(
                                    text = currentEp.title,
                                    color = Color.White,
                                    fontSize = 15.sp,
                                    fontWeight = FontWeight.Bold,
                                    maxLines = 2
                                )
                                Text(
                                    text = currentEp.host,
                                    color = LeonidaTheme.mutedIvory,
                                    fontSize = 11.5.sp,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                        }
                        Slider(
                            value = elapsed,
                            onValueChange = { controller.seekEpisode(it.toDouble()) },
                            valueRange = 0f..total,
                            colors = SliderDefaults.colors(
                                thumbColor = Color.White,
                                activeTrackColor = accent,
                                inactiveTrackColor = Color.White.copy(alpha = 0.18f)
                            ),
                            modifier = Modifier.fillMaxWidth().height(26.dp)
                        )
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            LiquidGlassPill(modifier = Modifier.clickable { controller.skipEpisode(-15.0) }.padding(horizontal = 12.dp, vertical = 6.dp)) {
                                Text("-15s", color = LeonidaTheme.warmIvory, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                            }
                            LiquidGlassPill(
                                tint = LeonidaTheme.coralPink,
                                modifier = Modifier.clickable { controller.togglePlayPause() }.padding(horizontal = 14.dp, vertical = 6.dp)
                            ) {
                                Text(
                                    text = if (state.isPlaying) (if (state.isChinese) "暂停" else "Pause") else (if (state.isChinese) "继续" else "Resume"),
                                    color = Color.White,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            }
                            LiquidGlassPill(modifier = Modifier.clickable { controller.skipEpisode(15.0) }.padding(horizontal = 12.dp, vertical = 6.dp)) {
                                Text("+15s", color = LeonidaTheme.warmIvory, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                            }
                            Spacer(Modifier.weight(1f))
                            Text(
                                text = "${formatTime(state.episodeElapsed)} / ${formatTime(currentEp.duration)}",
                                color = LeonidaTheme.mutedIvory,
                                fontSize = 11.sp,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                    }
                }
            }

            LazyVerticalGrid(
                columns = GridCells.Fixed(cols),
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(bottom = 12.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                items(episodes, key = { it.id }) { ep ->
                    EpisodeCard(
                        ep = ep,
                        isSelected = ep.id == currentEp?.id && state.isPlaying,
                        isChinese = state.isChinese,
                        onClick = { controller.playEpisode(ep) }
                    )
                }
            }
        }
    }
}

@Composable
private fun EpisodeCard(
    ep: OnDemandEpisode,
    isSelected: Boolean,
    isChinese: Boolean,
    onClick: () -> Unit
) {
    val context = LocalContext.current
    val accent = LeonidaTheme.colorFromHex(ep.accentHex)
    val artPair = androidx.compose.runtime.remember(ep.artworkName) {
        AssetImageCache.stationLogo(context, "${ep.artworkName}.png")
    }
    LiquidGlassSurface(
        modifier = Modifier.fillMaxWidth().clickable(onClick = onClick),
        cornerRadius = 16.dp,
        tint = if (isSelected) accent.copy(alpha = 0.55f) else Color.White.copy(alpha = 0.14f)
    ) {
        Row(
            modifier = Modifier.padding(12.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                modifier = Modifier
                    .size(54.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(accent.copy(alpha = 0.24f))
                    .border(
                        width = if (isSelected) 1.8.dp else 1.dp,
                        color = if (isSelected) Color.White else Color.White.copy(alpha = 0.22f),
                        shape = RoundedCornerShape(10.dp)
                    ),
                contentAlignment = Alignment.Center
            ) {
                if (artPair != null) {
                    Image(bitmap = artPair.sharp, contentDescription = ep.showName, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
                }
            }
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                    Text(ep.showName.uppercase(), color = accent, fontSize = 10.sp, fontWeight = FontWeight.Black, fontFamily = FontFamily.Monospace)
                    Text(formatTime(ep.duration), color = LeonidaTheme.mutedIvory, fontSize = 10.sp, fontFamily = FontFamily.Monospace)
                }
                Text(ep.title, color = LeonidaTheme.warmIvory, fontSize = 14.sp, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(
                    text = ep.host,
                    color = LeonidaTheme.mutedIvory,
                    fontSize = 11.5.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Text(
                    text = if (isSelected) (if (isChinese) "正在播放" else "PLAYING") else (if (isChinese) "点击收听" else "TAP TO PLAY"),
                    color = if (isSelected) LeonidaTheme.aquaTeal else LeonidaTheme.coralPink,
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Black,
                    fontFamily = FontFamily.Monospace
                )
            }
        }
    }
}

private fun formatTime(sec: Double): String {
    val total = sec.toInt().coerceAtLeast(0)
    val h = total / 3600
    val m = (total % 3600) / 60
    val s = total % 60
    return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%d:%02d".format(m, s)
}
