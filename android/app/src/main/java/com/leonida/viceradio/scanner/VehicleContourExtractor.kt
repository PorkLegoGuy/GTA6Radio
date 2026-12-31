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
    val uploadJpegBytes: ByteArray,
    val vehicleDetected: Boolean = false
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
     * Trace a single closed boundary around the reticle. The radius changes along the
     * path, but distant edges must form a continuous arc to pull it into the background.
     * This overlay is not a vehicle detector and never gates recognition or audio.
     */
    fun computeContourAlphaGrid(
        pixels: IntArray, gridW: Int, gridH: Int,
        aspect: Float = gridW.toFloat() / gridH
    ): Pair<IntArray, NormalizedBox> {
        val empty = NormalizedBox(0.18f, 0.34f, 0.64f, 0.32f)
        val mask = IntArray(gridW * gridH)
        if (gridW < 8 || gridH < 8 || pixels.size < mask.size) return mask to empty
        val cx = gridW * .5f
        val cy = gridH * .55f
        val rx = gridW * min(.40f, .415f / aspect)
        val ry = gridH * (rx / gridW * aspect * .58f).coerceIn(.12f, .32f)
        val rays = 128
        val steps = 61
        val nominal = 30
        val edges = FloatArray(rays * steps)
        val previous = IntArray(edges.size)
        fun sample(x: Float, y: Float): Int = pixels[y.toInt().coerceIn(0, gridH - 1) * gridW + x.toInt().coerceIn(0, gridW - 1)]
        fun difference(a: Int, b: Int): Float {
            val red = abs((a shr 16 and 255) - (b shr 16 and 255))
            val green = abs((a shr 8 and 255) - (b shr 8 and 255))
            val blue = abs((a and 255) - (b and 255))
            return (red + 2 * green + blue) * .25f
        }
        for (i in 0 until rays) {
            val angle = i * (2 * Math.PI / rays)
            val u = Math.cos(angle).toFloat()
            val v = Math.sin(angle).toFloat()
            val dx = u * rx
            val dy = v * ry
            val length = hypot(dx, dy)
            val ux = dx / length
            val uy = dy / length
            for (j in 0 until steps) {
                val r = 1f + (j - nominal) * .02f
                val x = cx + dx * r
                val y = cy + dy * r
                val k = i * steps + j
                if (x < 1 || x > gridW - 1 || y < 1 || y > gridH - 1) {
                    edges[k] = -1000f
                    continue
                }
                var energy = 0f
                for (t in -1..1) {
                    val sx = x + t * uy
                    val sy = y - t * ux
                    energy += difference(sample(sx + ux, sy + uy), sample(sx - ux, sy - uy))
                }
                edges[k] = min(1f, energy / 105f)
            }
        }
        // Dynamic programming on a circular strip. Revisit the start to avoid a seam.
        var costs = FloatArray(steps)
        var next = FloatArray(steps)
        val overlap = rays / 4
        for (row in 0 until rays + overlap) {
            val offset = row % rays * steps
            for (j in 0 until steps) {
                var best = Float.NEGATIVE_INFINITY
                var from = j
                for (p in max(0, j - 6)..min(steps - 1, j + 6)) {
                    val candidate = costs[p] - .032f * (p - j) * (p - j)
                    if (candidate > best) { best = candidate; from = p }
                }
                val bias = j - nominal
                next[j] = best + edges[offset + j] - .00086f * bias * bias
                previous[offset + j] = from
            }
            val tmp = costs; costs = next; next = tmp
        }
        var index = costs.indices.maxBy { costs[it] }
        val radius = FloatArray(rays)
        var supported = 0
        for (row in rays + overlap - 1 downTo overlap) {
            val i = row % rays
            val k = i * steps + index
            radius[i] = 1f + (index - nominal) * .02f
            if (edges[k] >= .24f) supported++
            index = previous[k]
        }
        // Do not invent a silhouette on blank walls or very low-detail frames.
        if (supported < rays / 3) return mask to empty
        var left = gridW; var right = 0; var top = gridH; var bottom = 0
        for (y in 0 until gridH) for (x in 0 until gridW) {
            val u = (x + .5f - cx) / rx
            val v = (y + .5f - cy) / ry
            val r = hypot(u, v)
            if (r > 1.68f) continue
            val angle = (Math.atan2(v.toDouble(), u.toDouble()) * rays / (2 * Math.PI) + rays).toFloat()
            val i = angle.toInt() % rays
            val edge = radius[i] + (radius[(i + 1) % rays] - radius[i]) * (angle - angle.toInt())
            val alpha = ((edge - r) * min(rx, ry) + .5f).coerceIn(0f, 1f)
            mask[y * gridW + x] = ((alpha * 255).toInt() shl 24) or 0xFFFFFF
            if (alpha >= .5f) {
                left = min(left, x); right = max(right, x + 1)
                top = min(top, y); bottom = max(bottom, y + 1)
            }
        }
        return mask to NormalizedBox(left.toFloat() / gridW, top.toFloat() / gridH,
            (right - left).toFloat() / gridW, (bottom - top).toFloat() / gridH)
    }

    fun extractContourWithSegmenter(context: android.content.Context, bitmap: Bitmap): ExtractedVehicleContour {
        val seg = vehicleSegmenter?.segmentStill(context, bitmap)
        if (seg != null) {
            val jpeg = prepareFastUploadJpeg(bitmap, seg.normalizedBox)
            return ExtractedVehicleContour(
                maskBitmap = seg.maskBitmap,
                imageWidth = bitmap.width,
                imageHeight = bitmap.height,
                normalizedBox = seg.normalizedBox,
                vehicleDetected = true,
                uploadJpegBytes = jpeg
            )
        }
        return extractContour(bitmap)
    }

    /** Estimate an outline locally without sending the preview to a service. */
    fun extractContour(bitmap: Bitmap): ExtractedVehicleContour {
        val gridW = 144
        val gridH = max(72, ((bitmap.height.toFloat() / max(1, bitmap.width).toFloat()) * gridW).toInt().coerceIn(72, 220))
        val small = Bitmap.createScaledBitmap(bitmap, gridW, gridH, true)
        val px = IntArray(gridW * gridH)
        small.getPixels(px, 0, gridW, 0, 0, gridW, gridH)
        if (small !== bitmap) small.recycle()

        val (maskPx, box) = computeContourAlphaGrid(px, gridW, gridH, bitmap.width.toFloat() / bitmap.height)
        val maskBmp = Bitmap.createBitmap(gridW, gridH, Bitmap.Config.ARGB_8888).apply {
            setPixels(maskPx, 0, gridW, 0, 0, gridW, gridH)
        }
        // A contrast outline is only a visual hint. Avoid cropping out the actual vehicle.
        val jpeg = prepareFastUploadJpeg(bitmap)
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
