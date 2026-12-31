package com.leonida.viceradio.scanner

import android.graphics.Bitmap
import android.os.SystemClock
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import kotlinx.coroutines.delay
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.roundToInt

internal object VehicleScanTiming {
    const val REVEAL_MS = 230L
    const val SWEEP_MS = 600L
    const val MIN_SWEEP_MS = 430L
    const val CARD_MS = 100L

    fun lockAt(startedAt: Long, shapeReady: Long) = maxOf(startedAt + REVEAL_MS + SWEEP_MS, shapeReady + MIN_SWEEP_MS)
    fun fadeAt(startedAt: Long, resultShown: Long) = maxOf(startedAt + 2460L, resultShown + 400L)
}

internal class VehicleScanGeometry(box: NormalizedBox, imageWidth: Int, imageHeight: Int, viewport: Size, fit: Boolean = false) {
    val imageRect: Rect
    val bounds: Rect
    val origin: Offset
    val reach: Float
    val gradientEnd: Offset

    init {
        val scaleX = viewport.width / imageWidth.coerceAtLeast(1)
        val scaleY = viewport.height / imageHeight.coerceAtLeast(1)
        val scale = if (fit) minOf(scaleX, scaleY) else max(scaleX, scaleY)
        val w = imageWidth * scale
        val h = imageHeight * scale
        val x = (viewport.width - w) / 2
        val y = (viewport.height - h) / 2
        imageRect = Rect(x, y, x + w, y + h)
        val screen = Rect(Offset.Zero, viewport)
        val projected = Rect(x + box.minX * w, y + box.minY * h, x + box.maxX * w, y + box.maxY * h)
        bounds = projected.intersect(screen).let { if (it.isEmpty) screen else it }
        val dx = 0.48f / max(1f, bounds.width)
        val dy = 0.52f / max(1f, bounds.height)
        gradientEnd = bounds.topLeft + Offset(dx, dy) / (dx * dx + dy * dy)
        origin = Offset(
            (screen.center.x - bounds.width * 0.17f).coerceIn(bounds.left + bounds.width * 0.18f, bounds.center.x),
            (screen.center.y + bounds.height * 0.12f).coerceIn(bounds.top + bounds.height * 0.42f, bounds.top + bounds.height * 0.68f)
        )
        reach = (1.13f * hypot(bounds.right - origin.x,
            max(origin.y - bounds.top, bounds.bottom - origin.y))).coerceAtLeast(1f)
    }

    fun radius(progress: Float) = reach * progress.coerceIn(0f, 1f)
}

@Composable
internal fun VehicleScanOverlay(
    maskBitmap: Bitmap?,
    imageWidth: Int,
    imageHeight: Int,
    normalizedBox: NormalizedBox,
    startedAt: Long?,
    completed: Boolean,
    fit: Boolean
) {
    val reveal = remember { Animatable(0f) }
    val finish = remember { Animatable(0f) }
    val available = maskBitmap != null
    LaunchedEffect(available, startedAt) {
        if (!available || startedAt == null) return@LaunchedEffect
        val start = startedAt + VehicleScanTiming.REVEAL_MS
        delay(start - SystemClock.elapsedRealtime())
        val now = SystemClock.elapsedRealtime()
        val duration = (VehicleScanTiming.lockAt(startedAt, now) - now).toInt()
        reveal.animateTo(1f, tween(duration, easing = LinearEasing))
    }
    LaunchedEffect(completed, startedAt) {
        if (!completed || startedAt == null) return@LaunchedEffect
        val now = SystemClock.elapsedRealtime()
        delay(VehicleScanTiming.fadeAt(startedAt, now) - now)
        finish.animateTo(1f, tween(180, easing = LinearEasing))
    }
    if (maskBitmap == null || finish.value >= 1f) return
    val mask = remember(maskBitmap) { maskBitmap.asImageBitmap() }
    Spacer(Modifier.fillMaxSize()
        .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
        .drawWithCache {
            val geometry = VehicleScanGeometry(normalizedBox, imageWidth, imageHeight, size, fit)
            val image = geometry.imageRect
            val dst = IntOffset(image.left.roundToInt(), image.top.roundToInt())
            val extent = IntSize(image.width.roundToInt().coerceAtLeast(1), image.height.roundToInt().coerceAtLeast(1))
            val box = geometry.bounds
            val tint = if (startedAt == null) {
                Brush.linearGradient(listOf(Color(0xFF00C8F0), Color(0xFF18B4EA), Color(0xFF4C6EF5),
                    Color(0xFF8A50EB)), Offset.Zero, Offset(size.width, size.height))
            } else {
                Brush.linearGradient(
                    0f to Color(0xFF00BBF0), 0.27f to Color(0xFF009AEA), 0.47f to Color(0xFF9C79D1),
                    0.72f to Color(0xFFC658BC), 1f to Color(0xFFFF28B9), start = box.topLeft, end = geometry.gradientEnd
                )
            }
            onDrawBehind {
                val p = reveal.value
                val opacity = 1f - finish.value
                if (startedAt == null) {
                    drawRect(tint, alpha = 0.48f)
                } else {
                    if (p <= 0f) return@onDrawBehind
                    drawRect(tint, alpha = 0.20f * opacity * (p * 3.5f).coerceAtMost(1f))
                    if (p < 1f) {
                        val radius = geometry.radius(p).coerceAtLeast(1f)
                        drawRect(Brush.radialGradient(
                            0.54f to Color.White.copy(alpha = 0f), 0.76f to Color(0x0FF6CAED),
                            0.87f to Color(0x30F6CAED), 1f to Color.White.copy(alpha = 0f),
                            center = geometry.origin, radius = radius
                        ), alpha = minOf(1f, (1 - p) * 8f, p * 3.5f))
                        drawRect(Brush.radialGradient(
                            0.83f to Color.White, 0.92f to Color.White.copy(alpha = 0.58f), 1f to Color.Transparent,
                            center = geometry.origin, radius = radius
                        ), blendMode = BlendMode.DstIn)
                    }
                }
                drawImage(mask, dstOffset = dst, dstSize = extent, blendMode = BlendMode.DstIn)
            }
        })
}
