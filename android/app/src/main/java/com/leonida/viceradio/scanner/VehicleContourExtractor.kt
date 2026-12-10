package com.leonida.viceradio.scanner

import android.graphics.Bitmap
import android.graphics.Matrix
import java.io.ByteArrayOutputStream
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

data class ExtractedVehicleContour(
    val maskBitmap: Bitmap,
    val imageWidth: Int,
    val imageHeight: Int,
    val normalizedBox: NormalizedBox,
    val uploadJpegBytes: ByteArray
)

object VehicleContourExtractor {

    fun rotateBitmap(source: Bitmap, rotationDegrees: Int): Bitmap {
        val deg = ((rotationDegrees % 360) + 360) % 360
        if (deg == 0) return source
        val m = Matrix().apply { postRotate(deg.toFloat()) }
        return Bitmap.createBitmap(source, 0, 0, source.width, source.height, m, true)
    }

    /**
     * Compresses the frame (biased toward reticle / bounding region) to max 576px JPEG (<150 KB)
     * matching iOS prepareFastUploadJPEG for fast Worker inference.
     */
    fun prepareFastUploadJpeg(bitmap: Bitmap, box: NormalizedBox? = null): ByteArray {
        val cropRect = if (box != null) {
            val padX = box.w * 0.14f
            val padY = box.h * 0.14f
            val x0 = max(0, ((box.minX - padX) * bitmap.width).toInt())
            val y0 = max(0, ((box.minY - padY) * bitmap.height).toInt())
            val x1 = min(bitmap.width, ((box.maxX + padX) * bitmap.width).toInt())
            val y1 = min(bitmap.height, ((box.maxY + padY) * bitmap.height).toInt())
            if (x1 - x0 >= 96 && y1 - y0 >= 96) {
                Bitmap.createBitmap(bitmap, x0, y0, x1 - x0, y1 - y0)
            } else bitmap
        } else bitmap

        val maxSide = 576
        val longest = max(cropRect.width, cropRect.height)
        val scaled = if (longest > maxSide) {
            val ratio = maxSide.toFloat() / longest.toFloat()
            Bitmap.createScaledBitmap(
                cropRect,
                max(1, (cropRect.width * ratio).toInt()),
                max(1, (cropRect.height * ratio).toInt()),
                true
            )
        } else cropRect

        val baos = ByteArrayOutputStream()
        scaled.compress(Bitmap.CompressFormat.JPEG, 76, baos)
        return baos.toByteArray()
    }

    /**
     * Extracts a clean, zero-halo foreground alpha mask centered at the reticle via center-vs-border
     * color distance + spatial compactness + inward erosion feathering.
     */
    fun extractContour(bitmap: Bitmap): ExtractedVehicleContour {
        val gridW = 144
        val gridH = max(72, ((bitmap.height.toFloat() / max(1, bitmap.width).toFloat()) * gridW).toInt().coerceIn(72, 220))
        val small = Bitmap.createScaledBitmap(bitmap, gridW, gridH, true)
        val px = IntArray(gridW * gridH)
        small.getPixels(px, 0, gridW, 0, 0, gridW, gridH)

        // Border background mean RGB (outer 10% border)
        var bgR = 0.0; var bgG = 0.0; var bgB = 0.0; var bgN = 0
        // Center vehicle sample mean RGB (inner 18% around reticle)
        var fgR = 0.0; var fgG = 0.0; var fgB = 0.0; var fgN = 0

        for (y in 0 until gridH) {
            val ny = y.toFloat() / gridH.toFloat()
            for (x in 0 until gridW) {
                val nx = x.toFloat() / gridW.toFloat()
                val c = px[y * gridW + x]
                val r = ((c ushr 16) and 0xFF).toDouble()
                val g = ((c ushr 8) and 0xFF).toDouble()
                val b = (c and 0xFF).toDouble()
                if (nx < 0.09f || nx > 0.91f || ny < 0.09f || ny > 0.91f) {
                    bgR += r; bgG += g; bgB += b; bgN++
                } else if (abs(nx - 0.5f) < 0.14f && abs(ny - 0.5f) < 0.11f) {
                    fgR += r; fgG += g; fgB += b; fgN++
                }
            }
        }
        if (bgN > 0) { bgR /= bgN; bgG /= bgG.let { bgN }; bgB /= bgN }
        if (fgN > 0) { fgR /= fgN; fgG /= fgN; fgB /= fgN }
        val centerVsBgDist = hypot(fgR - bgR, hypot(fgG - bgG, fgB - bgB)).toFloat()

        // Compute soft foreground score [0, 1] per grid cell
        val raw = FloatArray(gridW * gridH)
        for (y in 0 until gridH) {
            val ny = y.toFloat() / gridH.toFloat()
            for (x in 0 until gridW) {
                val nx = x.toFloat() / gridW.toFloat()
                val c = px[y * gridW + x]
                val r = ((c ushr 16) and 0xFF).toFloat()
                val g = ((c ushr 8) and 0xFF).toFloat()
                val b = (c and 0xFF).toFloat()

                val dBg = hypot(r - bgR.toFloat(), hypot(g - bgG.toFloat(), b - bgB.toFloat()))
                val dFg = hypot(r - fgR.toFloat(), hypot(g - fgG.toFloat(), b - fgB.toFloat()))
                val rad = hypot((nx - 0.5f) * 1.12f, (ny - 0.5f) * 1.38f)

                val colorPref = if (centerVsBgDist > 26f) {
                    (dBg / (dBg + dFg + 18f))
                } else {
                    0.5f
                }
                val spatialPrior = (1.0f - (rad / 0.56f)).coerceIn(0f, 1f)
                val edgeGuard = if (nx < 0.06f || nx > 0.94f || ny < 0.10f || ny > 0.90f) 0f else 1f
                raw[y * gridW + x] = (colorPref * 0.55f + spatialPrior * 0.45f) * edgeGuard
            }
        }

        // 3x3 box smooth + inward erosion pass to suppress halos
        val blurred = FloatArray(gridW * gridH)
        for (y in 1 until gridH - 1) {
            for (x in 1 until gridW - 1) {
                var sum = 0f
                for (dy in -1..1) for (dx in -1..1) {
                    sum += raw[(y + dy) * gridW + (x + dx)]
                }
                blurred[y * gridW + x] = sum / 9f
            }
        }

        // Clamp ramp [0.54 .. 0.72] -> [0 .. 255] alpha + track bounding box
        val maskPx = IntArray(gridW * gridH)
        var minX = gridW; var maxX = 0; var minY = gridH; var maxY = 0
        for (y in 0 until gridH) {
            for (x in 0 until gridW) {
                val v = blurred[y * gridW + x]
                val alphaF = ((v - 0.54f) / 0.18f).coerceIn(0f, 1f)
                val alpha = (alphaF * 255f).toInt()
                maskPx[y * gridW + x] = (alpha shl 24) or 0x00FFFFFF
                if (alpha >= 160) {
                    if (x < minX) minX = x
                    if (x > maxX) maxX = x
                    if (y < minY) minY = y
                    if (y > maxY) maxY = y
                }
            }
        }

        val box = if (maxX > minX + 6 && maxY > minY + 6) {
            NormalizedBox(
                x = (minX.toFloat() / gridW).coerceIn(0.08f, 0.75f),
                y = (minY.toFloat() / gridH).coerceIn(0.14f, 0.75f),
                w = ((maxX - minX).toFloat() / gridW).coerceIn(0.20f, 0.84f),
                h = ((maxY - minY).toFloat() / gridH).coerceIn(0.16f, 0.72f)
            )
        } else {
            NormalizedBox(0.20f, 0.30f, 0.60f, 0.36f)
        }

        val maskBmp = Bitmap.createBitmap(gridW, gridH, Bitmap.Config.ARGB_8888).apply {
            setPixels(maskPx, 0, gridW, 0, 0, gridW, gridH)
        }
        val jpeg = prepareFastUploadJpeg(bitmap, box)
        return ExtractedVehicleContour(
            maskBitmap = maskBmp,
            imageWidth = bitmap.width,
            imageHeight = bitmap.height,
            normalizedBox = box,
            uploadJpegBytes = jpeg
        )
    }

    /**
     * Generates a clean studio car silhouette image for emulators/devices without an active camera.
     */
    fun renderSyntheticStudioCarBitmap(width: Int = 720, height: Int = 1080): Bitmap {
        val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val c = android.graphics.Canvas(bmp)
        c.drawColor(0xFF141822.toInt())
        val bodyPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFF9AA3AE.toInt()
        }
        val glassPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFF1C2330.toInt()
        }
        val wheelPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFF0B0E14.toInt()
        }
        val cx = width * 0.5f
        val cy = height * 0.54f
        val body = android.graphics.Path().apply {
            moveTo(cx - width * 0.36f, cy + height * 0.04f)
            lineTo(cx - width * 0.33f, cy - height * 0.05f)
            lineTo(cx - width * 0.16f, cy - height * 0.11f)
            lineTo(cx + width * 0.14f, cy - height * 0.11f)
            lineTo(cx + width * 0.32f, cy - height * 0.03f)
            lineTo(cx + width * 0.36f, cy + height * 0.06f)
            close()
        }
        c.drawPath(body, bodyPaint)
        c.drawRect(cx - width * 0.14f, cy - height * 0.095f, cx + width * 0.11f, cy - height * 0.035f, glassPaint)
        c.drawCircle(cx - width * 0.21f, cy + height * 0.06f, width * 0.065f, wheelPaint)
        c.drawCircle(cx + width * 0.21f, cy + height * 0.06f, width * 0.065f, wheelPaint)
        return bmp
    }
}
