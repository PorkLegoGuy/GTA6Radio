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

@Composable
fun OnDemandScreen(
    controller: RadioController,
    state: RadioUiState,
    modifier: Modifier = Modifier
) {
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
                val progress = if (currentEp.duration > 0) {
                    (state.episodeElapsed / currentEp.duration).toFloat().coerceIn(0f, 1f)
                } else 0f

                LiquidGlassSurface(modifier = Modifier.fillMaxWidth(), cornerRadius = 18.dp, tint = accent.copy(alpha = 0.45f)) {
                    Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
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
                            fontSize = 16.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 2
                        )
                        Text(
                            text = currentEp.host,
                            color = LeonidaTheme.mutedIvory,
                            fontSize = 12.sp
                        )
                        LinearProgressIndicator(
                            progress = { progress },
                            color = accent,
                            trackColor = Color.White.copy(alpha = 0.16f),
                            modifier = Modifier.fillMaxWidth().height(5.dp).clip(RoundedCornerShape(3.dp))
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
                            LiquidGlassPill(modifier = Modifier.clickable { controller.skipEpisode(30.0) }.padding(horizontal = 12.dp, vertical = 6.dp)) {
                                Text("+30s", color = LeonidaTheme.warmIvory, fontSize = 11.sp, fontWeight = FontWeight.Bold)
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
                        isSelected = ep.id == currentEp?.id,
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
    val accent = LeonidaTheme.colorFromHex(ep.accentHex)
    LiquidGlassSurface(
        modifier = Modifier.fillMaxWidth().clickable(onClick = onClick),
        cornerRadius = 16.dp,
        tint = if (isSelected) accent.copy(alpha = 0.55f) else Color.White.copy(alpha = 0.14f)
    ) {
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
                Text(ep.showName.uppercase(), color = accent, fontSize = 10.sp, fontWeight = FontWeight.Black, fontFamily = FontFamily.Monospace)
                Text("${(ep.duration / 60).toInt()} min", color = LeonidaTheme.mutedIvory, fontSize = 10.sp, fontFamily = FontFamily.Monospace)
            }
            Text(ep.title, color = LeonidaTheme.warmIvory, fontSize = 14.sp, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(
                text = ep.description.ifBlank { ep.host },
                color = LeonidaTheme.mutedIvory,
                fontSize = 12.sp,
                maxLines = 2,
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

private fun formatTime(sec: Double): String {
    val total = sec.toInt().coerceAtLeast(0)
    val m = total / 60
    val s = total % 60
    return "%d:%02d".format(m, s)
}
