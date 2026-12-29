package com.leonida.viceradio.ui

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.asImageBitmap
import com.leonida.viceradio.model.openArtwork

object FastBlur {
    fun blurBitmap(source: Bitmap, radius: Int = 10, scaleDown: Float = 0.35f): Bitmap {
        val w = (source.width * scaleDown).toInt().coerceAtLeast(8)
        val h = (source.height * scaleDown).toInt().coerceAtLeast(8)
        val small = Bitmap.createScaledBitmap(source, w, h, true)
            .copy(Bitmap.Config.ARGB_8888, true)

        val pixels = IntArray(w * h)
        small.getPixels(pixels, 0, w, 0, 0, w, h)
        val r = radius.coerceIn(1, 20)
        val temp = IntArray(w * h)

        // Two-pass separable box blur (3 iterations approximates Gaussian blur cleanly)
        repeat(2) {
            // Horizontal pass
            for (y in 0 until h) {
                val rowOffset = y * w
                var aSum = 0; var rSum = 0; var gSum = 0; var bSum = 0
                val winSize = r * 2 + 1
                for (dx in -r..r) {
                    val px = pixels[rowOffset + dx.coerceIn(0, w - 1)]
                    aSum += (px ushr 24) and 0xFF
                    rSum += (px ushr 16) and 0xFF
                    gSum += (px ushr 8) and 0xFF
                    bSum += px and 0xFF
                }
                for (x in 0 until w) {
                    temp[rowOffset + x] =
                        ((aSum / winSize) shl 24) or
                        ((rSum / winSize) shl 16) or
                        ((gSum / winSize) shl 8) or
                        (bSum / winSize)
                    val outIdx = rowOffset + (x - r).coerceIn(0, w - 1)
                    val inIdx = rowOffset + (x + r + 1).coerceIn(0, w - 1)
                    val outPx = pixels[outIdx]
                    val inPx = pixels[inIdx]
                    aSum += ((inPx ushr 24) and 0xFF) - ((outPx ushr 24) and 0xFF)
                    rSum += ((inPx ushr 16) and 0xFF) - ((outPx ushr 16) and 0xFF)
                    gSum += ((inPx ushr 8) and 0xFF) - ((outPx ushr 8) and 0xFF)
                    bSum += (inPx and 0xFF) - (outPx and 0xFF)
                }
            }
            // Vertical pass
            for (x in 0 until w) {
                var aSum = 0; var rSum = 0; var gSum = 0; var bSum = 0
                val winSize = r * 2 + 1
                for (dy in -r..r) {
                    val px = temp[dy.coerceIn(0, h - 1) * w + x]
                    aSum += (px ushr 24) and 0xFF
                    rSum += (px ushr 16) and 0xFF
                    gSum += (px ushr 8) and 0xFF
                    bSum += px and 0xFF
                }
                for (y in 0 until h) {
                    pixels[y * w + x] =
                        ((aSum / winSize) shl 24) or
                        ((rSum / winSize) shl 16) or
                        ((gSum / winSize) shl 8) or
                        (bSum / winSize)
                    val outIdx = (y - r).coerceIn(0, h - 1) * w + x
                    val inIdx = (y + r + 1).coerceIn(0, h - 1) * w + x
                    val outPx = temp[outIdx]
                    val inPx = temp[inIdx]
                    aSum += ((inPx ushr 24) and 0xFF) - ((outPx ushr 24) and 0xFF)
                    rSum += ((inPx ushr 16) and 0xFF) - ((outPx ushr 16) and 0xFF)
                    gSum += ((inPx ushr 8) and 0xFF) - ((outPx ushr 8) and 0xFF)
                    bSum += (inPx and 0xFF) - (outPx and 0xFF)
                }
            }
        }
        small.setPixels(pixels, 0, w, 0, 0, w, h)
        return small
    }
}

data class AssetBitmapPair(
    val sharp: ImageBitmap,
    val blurred: ImageBitmap
)

object AssetImageCache {
    // Full-resolution backdrops can use 8 MiB per frame. Bound each cache by decoded bytes.
    private fun pairCache(mebibytes: Int) = object : LruCache<String, AssetBitmapPair>(mebibytes * 1024 * 1024) {
        override fun sizeOf(key: String, value: AssetBitmapPair) =
            value.sharp.asAndroidBitmap().allocationByteCount + value.blurred.asAndroidBitmap().allocationByteCount
    }

    private val logoCache = pairCache(36)
    private val rawAssetCache = object : LruCache<String, ImageBitmap>(28 * 1024 * 1024) {
        override fun sizeOf(key: String, value: ImageBitmap) = value.asAndroidBitmap().allocationByteCount
    }
    private val backdropCache = pairCache(28)
    private var badgeBitmap: ImageBitmap? = null
    private var brandMarkBitmap: ImageBitmap? = null
    private var landscapeNames: List<String>? = null
    private var portraitNames: List<String>? = null

    fun gtaVIBadge(context: Context): ImageBitmap? {
        badgeBitmap?.let { return it }
        val bmp = runCatching {
            context.assets.openArtwork("StationLogos/gta-vi-badge.png").use(BitmapFactory::decodeStream)
                ?.asImageBitmap()
        }.getOrNull()
        badgeBitmap = bmp
        return bmp
    }

    fun appBrandMark(context: Context): ImageBitmap? {
        brandMarkBitmap?.let { return it }
        val bmp = runCatching {
            context.assets.openArtwork("StationLogos/app-brand-mark.png").use(BitmapFactory::decodeStream)
                ?.asImageBitmap()
        }.getOrNull()
        brandMarkBitmap = bmp
        return bmp
    }

    fun imageAsset(context: Context, assetPath: String?, sampleSize: Int = 1): ImageBitmap? {
        if (assetPath.isNullOrBlank()) return null
        val key = "$assetPath:$sampleSize"
        rawAssetCache.get(key)?.let { return it }
        val bmp = runCatching {
            val opts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
            context.assets.openArtwork(assetPath).use { BitmapFactory.decodeStream(it, null, opts) }?.asImageBitmap()
        }.getOrNull() ?: return null
        rawAssetCache.put(key, bmp)
        return bmp
    }

    fun fileImageBitmap(filePath: String?, maxSide: Int = 512): ImageBitmap? {
        if (filePath.isNullOrBlank()) return null
        val key = "file:$filePath:$maxSide"
        rawAssetCache.get(key)?.let { return it }
        val bmp = runCatching {
            val f = java.io.File(filePath)
            if (!f.exists()) return null
            val raw = BitmapFactory.decodeFile(f.absolutePath) ?: return null
            val scaled = if (raw.width > maxSide || raw.height > maxSide) {
                val r = maxSide.toFloat() / maxOf(raw.width, raw.height)
                Bitmap.createScaledBitmap(raw, maxOf(1, (raw.width * r).toInt()), maxOf(1, (raw.height * r).toInt()), true)
            } else raw
            scaled.asImageBitmap()
        }.getOrNull() ?: return null
        rawAssetCache.put(key, bmp)
        return bmp
    }

    fun invalidateFileCache(filePath: String?) {
        if (filePath.isNullOrBlank()) return
        logoCache.remove("custom:$filePath")
        rawAssetCache.remove("file:$filePath:512")
    }

    fun stationLogo(context: Context, station: com.leonida.viceradio.model.RadioStation): AssetBitmapPair? {
        val customFile = station.customLogoPath
        if (!customFile.isNullOrBlank()) {
            val cKey = "custom:$customFile"
            logoCache.get(cKey)?.let { return it }
            val bmp = runCatching {
                val f = java.io.File(customFile)
                if (f.exists()) BitmapFactory.decodeFile(f.absolutePath) else null
            }.getOrNull()
            if (bmp != null) {
                val blurred = FastBlur.blurBitmap(bmp, radius = 8, scaleDown = 0.45f)
                val pair = AssetBitmapPair(bmp.asImageBitmap(), blurred.asImageBitmap())
                logoCache.put(cKey, pair)
                return pair
            }
        }
        val path = station.logoAssetPath
        if (!path.isNullOrBlank()) {
            logoCache.get(path)?.let { return it }
            val bmp = runCatching {
                context.assets.openArtwork(path).use(BitmapFactory::decodeStream)
            }.getOrNull()
            if (bmp != null) {
                val blurred = FastBlur.blurBitmap(bmp, radius = 8, scaleDown = 0.45f)
                val pair = AssetBitmapPair(bmp.asImageBitmap(), blurred.asImageBitmap())
                logoCache.put(path, pair)
                return pair
            }
        }
        return stationLogo(context, station.logoFilename)
    }

    fun stationLogo(context: Context, filename: String?): AssetBitmapPair? {
        if (filename.isNullOrBlank()) return null
        logoCache.get(filename)?.let { return it }
        val bmp = runCatching {
            context.assets.openArtwork("StationLogos/$filename").use(BitmapFactory::decodeStream)
        }.getOrNull() ?: return null
        val blurred = FastBlur.blurBitmap(bmp, radius = 8, scaleDown = 0.45f)
        val pair = AssetBitmapPair(bmp.asImageBitmap(), blurred.asImageBitmap())
        logoCache.put(filename, pair)
        return pair
    }

    fun backdropSlideCount(context: Context, isLandscape: Boolean, gameId: String = "vi", customAssets: List<String> = emptyList()): Int {
        if (gameId != "vi" && customAssets.isNotEmpty()) return customAssets.size
        return backdropList(context, isLandscape).size
    }

    fun backdropPair(
        context: Context,
        index: Int,
        isLandscape: Boolean,
        gameId: String = "vi",
        customAssets: List<String> = emptyList()
    ): AssetBitmapPair? {
        if (gameId != "vi" && customAssets.isNotEmpty()) {
            val safeIdx = ((index % customAssets.size) + customAssets.size) % customAssets.size
            val assetPath = customAssets[safeIdx]
            backdropCache.get(assetPath)?.let { return it }
            val bmp = runCatching {
                val opts = BitmapFactory.Options().apply { inSampleSize = 1 }
                context.assets.openArtwork(assetPath).use { BitmapFactory.decodeStream(it, null, opts) }
            }.getOrNull()
            if (bmp != null) {
                val blurred = FastBlur.blurBitmap(bmp, radius = 14, scaleDown = 0.25f)
                val pair = AssetBitmapPair(bmp.asImageBitmap(), blurred.asImageBitmap())
                backdropCache.put(assetPath, pair)
                return pair
            }
        }
        val list = backdropList(context, isLandscape)
        if (list.isEmpty()) return null
        val safeIdx = ((index % list.size) + list.size) % list.size
        val name = list[safeIdx]
        val folder = if (isLandscape) "Landscape" else "Portrait"
        val key = "$folder/$name"
        backdropCache.get(key)?.let { return it }

        val bmp = runCatching {
            val opts = BitmapFactory.Options().apply { inSampleSize = 1 }
            context.assets.openArtwork("Backdrops/$key").use { BitmapFactory.decodeStream(it, null, opts) }
        }.getOrNull() ?: return null

        val blurred = FastBlur.blurBitmap(bmp, radius = 14, scaleDown = 0.25f)
        val pair = AssetBitmapPair(bmp.asImageBitmap(), blurred.asImageBitmap())
        backdropCache.put(key, pair)
        return pair
    }

    private fun backdropList(context: Context, isLandscape: Boolean): List<String> {
        val cached = if (isLandscape) landscapeNames else portraitNames
        if (cached != null) return cached
        val folder = if (isLandscape) "Backdrops/Landscape" else "Backdrops/Portrait"
        val files = runCatching {
            context.assets.list(folder)?.filter { it.endsWith(".jpg", true) || it.endsWith(".webp", true) }?.sorted().orEmpty()
        }.getOrElse { emptyList() }
        if (isLandscape) landscapeNames = files else portraitNames = files
        return files
    }
}
