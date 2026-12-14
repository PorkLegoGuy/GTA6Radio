package com.leonida.viceradio.ui

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.leonida.viceradio.model.RadioStation

object LeonidaTheme {
    val charcoalGlass = Color(0xFF0A0710)
    val cardGlass = Color(0xCC161122)
    val coralPink = Color(0xFFFF4F7A)
    val aquaTeal = Color(0xFF00F5D4)
    val deepLagoon = Color(0xFF0F6B8A)
    val warmIvory = Color(0xFFF6EEF2)
    val mutedIvory = Color(0xFFAFA7B8)
    val hudBorder = Color.White.copy(alpha = 0.22f)

    fun colorFromHex(hex: String, fallback: Color = coralPink): Color {
        val clean = hex.trim().removePrefix("#")
        return runCatching {
            when (clean.length) {
                6 -> Color(("FF$clean").toLong(16).toInt())
                8 -> Color(clean.toLong(16).toInt())
                else -> fallback
            }
        }.getOrDefault(fallback)
    }
}

@Composable
fun LiquidGlassSurface(
    modifier: Modifier = Modifier,
    cornerRadius: Dp = 18.dp,
    tint: Color? = null,
    content: @Composable BoxScope.() -> Unit
) {
    val bgBrush = if (tint != null) {
        Brush.verticalGradient(
            listOf(
                tint.copy(alpha = 0.24f),
                LeonidaTheme.charcoalGlass.copy(alpha = 0.72f)
            )
        )
    } else {
        Brush.verticalGradient(
            listOf(
                Color.White.copy(alpha = 0.14f),
                LeonidaTheme.charcoalGlass.copy(alpha = 0.70f)
            )
        )
    }
    Box(
        modifier = modifier
            .clip(RoundedCornerShape(cornerRadius))
            .background(bgBrush)
            .border(1.dp, (tint ?: Color.White).copy(alpha = 0.25f), RoundedCornerShape(cornerRadius)),
        content = content
    )
}

@Composable
fun LiquidGlassPill(
    modifier: Modifier = Modifier,
    tint: Color? = null,
    content: @Composable BoxScope.() -> Unit
) {
    val bgColor = tint?.copy(alpha = 0.24f) ?: Color(0x88140E1D)
    val borderColor = tint?.copy(alpha = 0.55f) ?: Color.White.copy(alpha = 0.24f)
    Box(
        modifier = modifier
            .clip(RoundedCornerShape(50))
            .background(bgColor)
            .border(1.dp, borderColor, RoundedCornerShape(50)),
        contentAlignment = Alignment.Center,
        content = content
    )
}

@Composable
fun SegmentBadge(
    text: String,
    color: Color,
    modifier: Modifier = Modifier
) {
    Surface(
        modifier = modifier,
        color = color.copy(alpha = 0.24f),
        shape = RoundedCornerShape(6.dp),
        border = BorderStroke(1.dp, color.copy(alpha = 0.55f))
    ) {
        Text(
            text = text.uppercase(),
            color = LeonidaTheme.warmIvory,
            fontSize = 10.sp,
            fontWeight = FontWeight.Black,
            fontFamily = FontFamily.Monospace,
            maxLines = 1,
            modifier = Modifier.padding(horizontal = 7.dp, vertical = 2.dp)
        )
    }
}

@Composable
fun SignalWaveformView(
    isActive: Boolean,
    accentColor: Color,
    barCount: Int = 22,
    modifier: Modifier = Modifier
) {
    val transition = rememberInfiniteTransition(label = "wave")
    val phase by transition.animateFloat(
        initialValue = 0f,
        targetValue = 6.2831855f,
        animationSpec = infiniteRepeatable(
            animation = tween(durationMillis = 1200),
            repeatMode = RepeatMode.Restart
        ),
        label = "phase"
    )
    Row(
        modifier = modifier.height(18.dp),
        horizontalArrangement = Arrangement.spacedBy(2.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        for (i in 0 until barCount) {
            val factor = if (isActive) {
                (0.28f + 0.72f * kotlin.math.abs(kotlin.math.sin(phase + i * 0.45f))).coerceIn(0.2f, 1f)
            } else {
                0.18f
            }
            Box(
                modifier = Modifier
                    .size(width = 3.dp, height = 18.dp * factor)
                    .clip(RoundedCornerShape(2.dp))
                    .background(if (isActive) accentColor.copy(alpha = 0.88f) else Color.White.copy(alpha = 0.24f))
            )
        }
    }
}

@Composable
fun StationEmblemView(
    station: RadioStation,
    size: Dp,
    isSelected: Boolean,
    isMuted: Boolean,
    modifier: Modifier = Modifier,
    isCircular: Boolean = false
) {
    val context = LocalContext.current
    val pair = remember(station.id, station.logoFilename, station.logoAssetPath) {
        AssetImageCache.stationLogo(context, station)
    }
    val accent = LeonidaTheme.colorFromHex(station.accentHex)
    val secondary = LeonidaTheme.colorFromHex(station.secondaryHex)
    val halfSatFilter = remember {
        ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation(0.35f) })
    }
    val shape = if (isCircular) CircleShape else RoundedCornerShape(12.dp)

    Box(
        modifier = modifier
            .size(size)
            .alpha(if (isMuted) 0.52f else if (isSelected) 1f else 0.90f)
            .then(
                if (isSelected) Modifier.shadow(14.dp, shape, ambientColor = accent, spotColor = accent)
                else Modifier
            )
            .clip(shape)
            .background(Brush.linearGradient(listOf(accent.copy(alpha = 0.75f), secondary.copy(alpha = 0.85f))))
            .border(
                width = if (isSelected) 2.5.dp else 1.dp,
                color = if (isSelected) Color.White else Color.White.copy(alpha = 0.25f),
                shape = shape
            ),
        contentAlignment = Alignment.Center
    ) {
        if (pair != null) {
            Image(
                bitmap = if (isMuted) pair.blurred else pair.sharp,
                contentDescription = station.name,
                contentScale = ContentScale.Crop,
                colorFilter = if (isMuted) halfSatFilter else null,
                modifier = Modifier.fillMaxSize()
            )
        } else {
            Text(
                text = station.name.take(3).uppercase(),
                color = Color.White,
                fontSize = (size.value * 0.24f).sp,
                fontWeight = FontWeight.Black
            )
        }
    }
}

@Composable
fun PowerIcon(color: Color, modifier: Modifier = Modifier) {
    Canvas(modifier = modifier.size(13.dp)) {
        val stroke = 2.dp.toPx()
        drawArc(
            color = color,
            startAngle = -55f,
            sweepAngle = 290f,
            useCenter = false,
            topLeft = Offset(stroke, stroke),
            size = Size(size.width - stroke * 2, size.height - stroke * 2),
            style = Stroke(width = stroke, cap = StrokeCap.Round)
        )
        drawLine(
            color = color,
            start = Offset(size.width / 2f, 0f),
            end = Offset(size.width / 2f, size.height * 0.48f),
            strokeWidth = stroke,
            cap = StrokeCap.Round
        )
    }
}

@Composable
fun SettingsSlidersIcon(color: Color, modifier: Modifier = Modifier) {
    Canvas(modifier = modifier.size(15.dp)) {
        val stroke = 1.7.dp.toPx()
        val ys = floatArrayOf(0.22f, 0.50f, 0.78f)
        val knobs = floatArrayOf(0.35f, 0.72f, 0.45f)
        ys.forEachIndexed { idx, yFrac ->
            val y = size.height * yFrac
            drawLine(color, Offset(0f, y), Offset(size.width, y), strokeWidth = stroke, cap = StrokeCap.Round)
            drawCircle(color, radius = 2.1.dp.toPx(), center = Offset(size.width * knobs[idx], y))
        }
    }
}

@Composable
fun HeartIcon(filled: Boolean, color: Color, modifier: Modifier = Modifier) {
    Canvas(modifier = modifier.size(15.dp)) {
        val w = size.width
        val h = size.height
        val path = androidx.compose.ui.graphics.Path().apply {
            moveTo(w * 0.5f, h * 0.86f)
            cubicTo(w * 0.1f, h * 0.58f, 0f, h * 0.30f, w * 0.25f, h * 0.16f)
            cubicTo(w * 0.40f, h * 0.08f, w * 0.5f, h * 0.24f, w * 0.5f, h * 0.30f)
            cubicTo(w * 0.5f, h * 0.24f, w * 0.60f, h * 0.08f, w * 0.75f, h * 0.16f)
            cubicTo(w, h * 0.30f, w * 0.9f, h * 0.58f, w * 0.5f, h * 0.86f)
            close()
        }
        if (filled) {
            drawPath(path, color = color)
        } else {
            drawPath(path, color = color, style = Stroke(width = 1.6.dp.toPx()))
        }
    }
}

@Composable
fun ChevronIcon(pointingRight: Boolean, color: Color, modifier: Modifier = Modifier) {
    Canvas(modifier = modifier.size(13.dp)) {
        val stroke = 2.dp.toPx()
        val midY = size.height / 2f
        if (pointingRight) {
            drawLine(color, Offset(size.width * 0.32f, size.height * 0.16f), Offset(size.width * 0.68f, midY), stroke, StrokeCap.Round)
            drawLine(color, Offset(size.width * 0.68f, midY), Offset(size.width * 0.32f, size.height * 0.84f), stroke, StrokeCap.Round)
        } else {
            drawLine(color, Offset(size.width * 0.68f, size.height * 0.16f), Offset(size.width * 0.32f, midY), stroke, StrokeCap.Round)
            drawLine(color, Offset(size.width * 0.32f, midY), Offset(size.width * 0.68f, size.height * 0.84f), stroke, StrokeCap.Round)
        }
    }
}

@Composable
fun MoonTimerIcon(color: Color, modifier: Modifier = Modifier) {
    Canvas(modifier = modifier.size(14.dp)) {
        val w = size.width
        val h = size.height
        val moonPath = androidx.compose.ui.graphics.Path().apply {
            addOval(androidx.compose.ui.geometry.Rect(w * 0.12f, h * 0.10f, w * 0.86f, h * 0.88f))
        }
        val cutout = androidx.compose.ui.graphics.Path().apply {
            addOval(androidx.compose.ui.geometry.Rect(w * 0.40f, h * 0.04f, w * 1.06f, h * 0.72f))
        }
        val crescent = androidx.compose.ui.graphics.Path.combine(
            androidx.compose.ui.graphics.PathOperation.Difference,
            moonPath,
            cutout
        )
        drawPath(crescent, color = color)
        drawCircle(color = color, radius = 1.2.dp.toPx(), center = Offset(w * 0.78f, h * 0.24f))
    }
}

@Composable
fun WAiNKGradientBadge(
    size: Dp,
    petalRotation: Float = 0f,
    petalScale: Float = 1.0f,
    modifier: Modifier = Modifier
) {
    val gradBrush = remember {
        Brush.linearGradient(
            colors = listOf(
                Color(0xFF58DCF0),
                Color(0xFFA989E8),
                Color(0xFFF261A6)
            )
        )
    }
    Box(
        modifier = modifier
            .size(size)
            .clip(CircleShape)
            .background(gradBrush)
            .border(maxOf(0.8.dp, size * 0.03f), Color.White.copy(alpha = 0.28f), CircleShape),
        contentAlignment = Alignment.Center
    ) {
        WAiNKPetalCanvas(
            color = Color.White.copy(alpha = 0.96f),
            rotationDeg = petalRotation,
            scale = petalScale,
            modifier = Modifier.size(size * 0.72f)
        )
    }
}

@Composable
fun WAiNKPetalCanvas(
    color: Color,
    rotationDeg: Float = 0f,
    scale: Float = 1f,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier) {
        val c = Offset(size.width / 2f, size.height / 2f)
        val r = kotlin.math.min(size.width, size.height) * 0.45f * scale
        for (i in 0 until 6) {
            val angleRad = (rotationDeg + i * 60f - 90f) * kotlin.math.PI.toFloat() / 180f
            val tip = Offset(c.x + kotlin.math.cos(angleRad) * r, c.y + kotlin.math.sin(angleRad) * r)
            val baseOffset = 0.18f * r
            val perpX = -kotlin.math.sin(angleRad)
            val perpY = kotlin.math.cos(angleRad)
            val midDist = r * 0.52f
            val width = r * 0.16f
            val pStart = Offset(c.x + kotlin.math.cos(angleRad) * baseOffset, c.y + kotlin.math.sin(angleRad) * baseOffset)
            val cp1 = Offset(c.x + kotlin.math.cos(angleRad) * midDist + perpX * width, c.y + kotlin.math.sin(angleRad) * midDist + perpY * width)
            val cp2 = Offset(c.x + kotlin.math.cos(angleRad) * midDist - perpX * width, c.y + kotlin.math.sin(angleRad) * midDist - perpY * width)
            val path = androidx.compose.ui.graphics.Path().apply {
                moveTo(pStart.x, pStart.y)
                quadraticTo(cp1.x, cp1.y, tip.x, tip.y)
                quadraticTo(cp2.x, cp2.y, pStart.x, pStart.y)
                close()
            }
            drawPath(path, color = color)
        }
    }
}
