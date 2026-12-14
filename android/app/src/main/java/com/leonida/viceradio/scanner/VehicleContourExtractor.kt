package com.leonida.viceradio.scanner

import android.graphics.Bitmap
import android.graphics.Matrix
import java.io.ByteArrayOutputStream
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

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
        if (scaled !== cropRect && scaled !== bitmap) scaled.recycle()
        if (cropRect !== bitmap) cropRect.recycle()
        return baos.toByteArray()
    }

    /**
     * Pure-Kotlin foreground segmentation + Sobel contour refinement with a coverage guarantee
     * so bright/white or multi-tone vehicles never yield an empty mask.
     */
    fun computeContourAlphaGrid(
        pixels: IntArray,
        gridW: Int,
        gridH: Int
    ): Pair<IntArray, NormalizedBox> {
        val total = gridW * gridH
        val rArr = FloatArray(total)
        val gArr = FloatArray(total)
        val bArr = FloatArray(total)
        val lum = FloatArray(total)

        // 4 outer border background clusters (top, bottom, left, right) + center vehicle core sample
        val bgR = FloatArray(4); val bgG = FloatArray(4); val bgB = FloatArray(4); val bgN = IntArray(4)
        var fgR = 0f; var fgG = 0f; var fgB = 0f; var fgN = 0

        for (y in 0 until gridH) {
            val ny = y.toFloat() / max(1, gridH - 1).toFloat()
            for (x in 0 until gridW) {
                val idx = y * gridW + x
                val c = pixels[idx]
                val r = ((c ushr 16) and 0xFF).toFloat()
                val g = ((c ushr 8) and 0xFF).toFloat()
                val b = (c and 0xFF).toFloat()
                rArr[idx] = r; gArr[idx] = g; bArr[idx] = b
                lum[idx] = 0.299f * r + 0.587f * g + 0.114f * b

                val nx = x.toFloat() / max(1, gridW - 1).toFloat()
                when {
                    ny < 0.09f -> { bgR[0] += r; bgG[0] += g; bgB[0] += b; bgN[0]++ }
                    ny > 0.91f -> { bgR[1] += r; bgG[1] += g; bgB[1] += b; bgN[1]++ }
                    nx < 0.09f -> { bgR[2] += r; bgG[2] += g; bgB[2] += b; bgN[2]++ }
                    nx > 0.91f -> { bgR[3] += r; bgG[3] += g; bgB[3] += b; bgN[3]++ }
                    abs(nx - 0.50f) < 0.16f && abs(ny - 0.50f) < 0.12f -> {
                        fgR += r; fgG += g; fgB += b; fgN++
                    }
                }
            }
        }
        for (k in 0..3) {
            if (bgN[k] > 0) {
                bgR[k] /= bgN[k]; bgG[k] /= bgN[k]; bgB[k] /= bgN[k]
            }
        }
        if (fgN > 0) { fgR /= fgN; fgG /= fgN; fgB /= fgN }

        var maxCenterBgDist = 0f
        for (k in 0..3) {
            if (bgN[k] == 0) continue
            val d = hypot(fgR - bgR[k], hypot(fgG - bgG[k], fgB - bgB[k]))
            if (d > maxCenterBgDist) maxCenterBgDist = d
        }

        // Sobel edge energy to detect paint/body boundaries & windshields
        val edgeMag = FloatArray(total)
        for (y in 1 until gridH - 1) {
            for (x in 1 until gridW - 1) {
                val gx = -lum[(y - 1) * gridW + (x - 1)] + lum[(y - 1) * gridW + (x + 1)] -
                    2f * lum[y * gridW + (x - 1)] + 2f * lum[y * gridW + (x + 1)] -
                    lum[(y + 1) * gridW + (x - 1)] + lum[(y + 1) * gridW + (x + 1)]
                val gy = -lum[(y - 1) * gridW + (x - 1)] - 2f * lum[(y - 1) * gridW + x] - lum[(y - 1) * gridW + (x + 1)] +
                    lum[(y + 1) * gridW + (x - 1)] + 2f * lum[(y + 1) * gridW + x] + lum[(y + 1) * gridW + (x + 1)]
                edgeMag[y * gridW + x] = hypot(gx, gy)
            }
        }

        val raw = FloatArray(total)
        for (y in 0 until gridH) {
            val ny = y.toFloat() / max(1, gridH - 1).toFloat()
            for (x in 0 until gridW) {
                val nx = x.toFloat() / max(1, gridW - 1).toFloat()
                val idx = y * gridW + x
                val r = rArr[idx]; val g = gArr[idx]; val b = bArr[idx]

                var dBgMin = Float.MAX_VALUE
                for (k in 0..3) {
                    if (bgN[k] == 0) continue
                    val d = hypot(r - bgR[k], hypot(g - bgG[k], b - bgB[k]))
                    if (d < dBgMin) dBgMin = d
                }
                if (dBgMin == Float.MAX_VALUE) dBgMin = 0f

                val dFg = hypot(r - fgR, hypot(g - fgG, b - fgB))
                val rx = (nx - 0.50f) / 0.42f
                val ry = (ny - 0.52f) / 0.30f
                val ellipseRad = sqrt(rx * rx + ry * ry)

                val colorPref = if (maxCenterBgDist > 16f) {
                    (dBgMin / (dBgMin + dFg * 0.72f + 14f)).coerceIn(0f, 1f)
                } else {
                    0.5f
                }
                val spatialPrior = (1.0f - ellipseRad).coerceIn(0f, 1f)
                val edgeBoost = if (ellipseRad < 1.0f) (edgeMag[idx] / 180f).coerceIn(0f, 0.25f) else 0f
                val edgeGuard = if (nx < 0.05f || nx > 0.95f || ny < 0.09f || ny > 0.91f) 0f else 1f
                raw[idx] = (colorPref * 0.52f + spatialPrior * 0.42f + edgeBoost * 0.18f) * edgeGuard
            }
        }

        // 3x3 smooth pass
        val blurred = FloatArray(total)
        for (y in 1 until gridH - 1) {
            for (x in 1 until gridW - 1) {
                var sum = 0f
                for (dy in -1..1) for (dx in -1..1) {
                    sum += raw[(y + dy) * gridW + (x + dx)]
                }
                blurred[y * gridW + x] = sum / 9f
            }
        }

        // Horizontal interior hole-fill so dark windshields / grilles stay part of the vehicle silhouette
        val filled = blurred.copyOf()
        val xLowBound = (gridW * 0.10f).toInt().coerceAtLeast(1)
        val xHighBound = (gridW * 0.90f).toInt().coerceAtMost(gridW - 2)
        for (y in (gridH * 0.22f).toInt()..(gridH * 0.80f).toInt().coerceAtMost(gridH - 2)) {
            var left = -1
            var right = -1
            for (x in xLowBound..xHighBound) {
                if (blurred[y * gridW + x] >= 0.48f) {
                    if (left == -1) left = x
                    right = x
                }
            }
            if (left != -1 && right - left >= 4) {
                for (x in left..right) {
                    if (filled[y * gridW + x] < 0.54f) {
                        filled[y * gridW + x] = max(filled[y * gridW + x], 0.58f)
                    }
                }
            }
        }

        val maskPx = IntArray(total)
        var minX = gridW; var maxX = 0; var minY = gridH; var maxY = 0
        var centralCoreCount = 0
        var centralTotalCount = 0

        for (y in 0 until gridH) {
            val ny = y.toFloat() / max(1, gridH - 1).toFloat()
            val inCentralY = ny in 0.28f..0.72f
            for (x in 0 until gridW) {
                val nx = x.toFloat() / max(1, gridW - 1).toFloat()
                val v = filled[y * gridW + x]
                val alphaF = ((v - 0.42f) / 0.20f).coerceIn(0f, 1f)
                val alpha = (alphaF * 255f).toInt()
                maskPx[y * gridW + x] = (alpha shl 24) or 0x00FFFFFF
                if (inCentralY && nx in 0.16f..0.84f) {
                    centralTotalCount++
                    if (alpha >= 160) centralCoreCount++
                }
                if (alpha >= 160) {
                    if (x < minX) minX = x
                    if (x > maxX) maxX = x
                    if (y < minY) minY = y
                    if (y > maxY) maxY = y
                }
            }
        }

        val coverage = if (centralTotalCount > 0) centralCoreCount.toFloat() / centralTotalCount.toFloat() else 0f
        if (coverage < 0.08f || coverage > 0.78f) {
            // Coverage safeguard: derive smooth contoured car silhouette from strong Sobel edges near center
            var eMinX = gridW; var eMaxX = 0; var eMinY = gridH; var eMaxY = 0; var edgeHits = 0
            for (y in (gridH * 0.26f).toInt()..(gridH * 0.76f).toInt().coerceAtMost(gridH - 2)) {
                for (x in (gridW * 0.10f).toInt()..(gridW * 0.90f).toInt().coerceAtMost(gridW - 2)) {
                    if (edgeMag[y * gridW + x] > 42f) {
                        edgeHits++
                        if (x < eMinX) eMinX = x
                        if (x > eMaxX) eMaxX = x
                        if (y < eMinY) eMinY = y
                        if (y > eMaxY) eMaxY = y
                    }
                }
            }
            val boxX0 = if (edgeHits >= 24 && eMaxX - eMinX >= gridW / 5) (eMinX.toFloat() / gridW).coerceIn(0.14f, 0.34f) else 0.18f
            val boxX1 = if (edgeHits >= 24 && eMaxX - eMinX >= gridW / 5) (eMaxX.toFloat() / gridW).coerceIn(0.66f, 0.86f) else 0.82f
            val boxY0 = if (edgeHits >= 24 && eMaxY - eMinY >= gridH / 8) (eMinY.toFloat() / gridH).coerceIn(0.28f, 0.42f) else 0.34f
            val boxY1 = if (edgeHits >= 24 && eMaxY - eMinY >= gridH / 8) (eMaxY.toFloat() / gridH).coerceIn(0.58f, 0.72f) else 0.66f
            val cx = (boxX0 + boxX1) * 0.5f
            val cy = (boxY0 + boxY1) * 0.5f
            val halfW = max(0.22f, (boxX1 - boxX0) * 0.5f)
            val halfH = max(0.14f, (boxY1 - boxY0) * 0.5f)

            minX = gridW; maxX = 0; minY = gridH; maxY = 0
            for (y in 0 until gridH) {
                val ny = y.toFloat() / max(1, gridH - 1).toFloat()
                val dyNorm = (ny - cy) / halfH
                // Narrower cabin roof in upper third, wider lower fenders & bumpers
                val widthFactor = if (dyNorm < -0.15f) 0.78f else 1.0f
                for (x in 0 until gridW) {
                    val nx = x.toFloat() / max(1, gridW - 1).toFloat()
                    val dxNorm = (nx - cx) / (halfW * widthFactor)
                    val superEllipse = hypot(dxNorm * dxNorm, dyNorm * dyNorm)
                    val synthAlpha = (((1.08f - superEllipse) / 0.18f).coerceIn(0f, 1f) * 255f).toInt()
                    val existingAlpha = (maskPx[y * gridW + x] ushr 24) and 0xFF
                    val finalAlpha = if (coverage > 0.78f) synthAlpha else max(existingAlpha, synthAlpha)
                    maskPx[y * gridW + x] = (finalAlpha shl 24) or 0x00FFFFFF
                    if (finalAlpha >= 160) {
                        if (x < minX) minX = x
                        if (x > maxX) maxX = x
                        if (y < minY) minY = y
                        if (y > maxY) maxY = y
                    }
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
            NormalizedBox(0.18f, 0.34f, 0.64f, 0.32f)
        }

        return maskPx to box
    }

    /**
     * Extracts a clean foreground alpha mask prioritizing bundled/downloaded YOLO11n-seg ONNX
     * with heuristic 4-edge cluster + Sobel fallback.
     */
    fun extractContourWithSegmenter(context: android.content.Context, bitmap: Bitmap): ExtractedVehicleContour {
        val seg = OnnxVehicleSegmenter.segmentStill(context, bitmap)
        if (seg != null) {
            val jpeg = prepareFastUploadJpeg(bitmap, seg.normalizedBox)
            return ExtractedVehicleContour(
                maskBitmap = seg.maskBitmap,
                imageWidth = bitmap.width,
                imageHeight = bitmap.height,
                normalizedBox = seg.normalizedBox,
                uploadJpegBytes = jpeg
            )
        }
        return extractContour(bitmap)
    }

    /**
     * Pure-Kotlin heuristic fallback: extracts foreground alpha mask centered at the reticle
     * via 4-edge cluster contrast + Sobel edges + hole fill + coverage safeguard.
     */
    fun extractContour(bitmap: Bitmap): ExtractedVehicleContour {
        val gridW = 144
        val gridH = max(72, ((bitmap.height.toFloat() / max(1, bitmap.width).toFloat()) * gridW).toInt().coerceIn(72, 220))
        val small = Bitmap.createScaledBitmap(bitmap, gridW, gridH, true)
        val px = IntArray(gridW * gridH)
        small.getPixels(px, 0, gridW, 0, 0, gridW, gridH)
        if (small !== bitmap) small.recycle()

        val (maskPx, box) = computeContourAlphaGrid(px, gridW, gridH)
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
