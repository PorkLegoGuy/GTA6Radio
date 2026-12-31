package com.leonida.viceradio.scanner

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL

internal object VehicleRemoteLogo {
    private val cache by lazy { object : LruCache<String, Bitmap>(4 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap) = value.byteCount
    } }
    @Volatile private var brands: Map<String, String>? = null
    private fun key(name: String) = VehicleBrandCatalog.normalizeRawMake(name).lowercase().filter { it.isLetterOrDigit() }
    internal fun catalog(lines: Sequence<String>) = buildMap {
        for (line in lines.filter { it.isNotBlank() }) {
            val fields = line.split('|')
            for (name in fields) put(key(name), fields.first())
        }
    }
    internal fun slug(make: String, style: ScannerLogoStyle, names: Map<String, String>): String? =
        if (style == ScannerLogoStyle.REAL) names[key(make)] else null

    fun cached(make: String, style: ScannerLogoStyle): Bitmap? =
        brands?.let { slug(make, style, it) }?.let { cache.get(it) }

    suspend fun load(context: Context, make: String, style: ScannerLogoStyle): Bitmap? = withContext(Dispatchers.IO) {
        if (style != ScannerLogoStyle.REAL) return@withContext null
        try {
            val names = brands ?: context.assets.open("vehicle-makes.txt").bufferedReader().useLines { catalog(it) }
                .also { brands = it }
            val id = slug(make, style, names) ?: return@withContext null
            cache.get(id) ?: download(id)?.also { cache.put(id, it) }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (_: Exception) {
            // A missing or malformed optional logo must leave the vehicle card usable.
            null
        } catch (_: OutOfMemoryError) {
            null
        }
    }

    internal fun sampleSize(width: Int, height: Int): Int {
        var sample = 1
        while (maxOf(width, height) / sample > 384) sample *= 2
        return sample
    }

    private fun download(id: String): Bitmap? {
        val connection = URL("https://raw.githubusercontent.com/filippofilip95/car-logos-dataset/master/logos/optimized/$id.png")
            .openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 4000
            connection.readTimeout = 4000
            connection.instanceFollowRedirects = false
            if (connection.responseCode != 200) return null
            val buffer = ByteArrayOutputStream()
            connection.inputStream.use { input ->
                val chunk = ByteArray(8192)
                while (true) {
                    val n = input.read(chunk)
                    if (n < 0) break
                    if (buffer.size() + n > 2_097_152) return null
                    buffer.write(chunk, 0, n)
                }
            }
            val bytes = buffer.toByteArray()
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
            if (options.outMimeType != "image/png" || options.outWidth !in 1..4096 || options.outHeight !in 1..4096) return null
            options.inJustDecodeBounds = false
            // BitmapFactory.Options starts with inSampleSize = 0. Dividing by that
            // default used to crash as soon as an online result loaded its logo.
            options.inSampleSize = sampleSize(options.outWidth, options.outHeight)
            return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        } finally { connection.disconnect() }
    }
}
