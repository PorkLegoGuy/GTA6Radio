package com.leonida.viceradio.scanner

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import ai.onnxruntime.TensorInfo
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.FloatBuffer
import kotlin.math.ceil
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

data class YoloLetterboxInfo(
    val inputSize: Int,
    val scale: Float,
    val padX: Float,
    val padY: Float,
    val scaledWidth: Float,
    val scaledHeight: Float
)

data class YoloSegmentationResult(
    val maskBitmap: Bitmap,
    val normalizedBox: NormalizedBox,
    val confidence: Float,
    val classId: Int,
    val imageWidth: Int,
    val imageHeight: Int
)

data class SegmenterUiState(
    val isBundledReady: Boolean = true,
    val isHd640Installed: Boolean = false,
    val isDownloading: Boolean = false,
    val downloadProgress: Float = 0f,
    val statusMessage: String? = null
)

object OnnxVehicleSegmenter {
    private const val BUNDLED_ASSET_NAME = "models/yolo11n_seg_384.onnx"
    private const val LOCAL_384_NAME = "yolo11n_seg_384.onnx"
    private const val LOCAL_640_NAME = "yolo11n_seg_640.onnx"

    /** COCO 80-class IDs for vehicles: car(2), motorcycle(3), bus(5), truck(7). */
    val COCO_VEHICLE_CLASSES = setOf(2, 3, 5, 7)

    private val sessionLock = Any()
    private val downloadMutex = Mutex()
    private var ortEnv: OrtEnvironment? = null
    private var session384: OrtSession? = null
    private var session640: OrtSession? = null

    private val _uiState = MutableStateFlow(SegmenterUiState())
    val uiState: StateFlow<SegmenterUiState> = _uiState.asStateFlow()

    fun isCocoVehicleClass(classId: Int): Boolean = classId in COCO_VEHICLE_CLASSES

    fun makeLetterboxInfo(origWidth: Int, origHeight: Int, inputSize: Int = 384): YoloLetterboxInfo {
        val safeW = max(1, origWidth).toFloat()
        val safeH = max(1, origHeight).toFloat()
        val target = inputSize.toFloat()
        val scale = min(target / safeW, target / safeH)
        val scaledW = safeW * scale
        val scaledH = safeH * scale
        val padX = (target - scaledW) * 0.5f
        val padY = (target - scaledH) * 0.5f
        return YoloLetterboxInfo(
            inputSize = inputSize,
            scale = scale,
            padX = padX,
            padY = padY,
            scaledWidth = scaledW,
            scaledHeight = scaledH
        )
    }

    fun unmapNormalizedPoint(xInput: Float, yInput: Float, info: YoloLetterboxInfo): Pair<Float, Float> {
        val nx = ((xInput - info.padX) / max(1f, info.scaledWidth)).coerceIn(0f, 1f)
        val ny = ((yInput - info.padY) / max(1f, info.scaledHeight)).coerceIn(0f, 1f)
        return nx to ny
    }

    /**
     * Scores a vehicle candidate box identically to iOS VisionContourExtractor.rankVehicleCandidate
     * so vehicles inside/nearest the center aiming bracket consistently win.
     */
    fun rankVehicleCandidate(box: NormalizedBox, confidence: Float): Float {
        val centerBonus = when {
            0.5f in box.minX..box.maxX && 0.5f in box.minY..box.maxY -> 2.0f
            box.maxX >= 0.42f && box.minX <= 0.58f && box.maxY >= 0.42f && box.minY <= 0.58f -> 1.0f
            else -> 0.0f
        }
        val area = max(0f, box.w * box.h)
        val sizeBoost = sqrt(area) * 1.15f
        val distPenalty = hypot(box.midX - 0.5f, box.midY - 0.5f) * 0.85f
        return centerBonus + sizeBoost - distPenalty + confidence * 0.35f
    }

    fun refreshState(context: Context) {
        val dir = File(context.filesDir, "models")
        val has640 = File(dir, LOCAL_640_NAME).let { it.exists() && it.length() > 100_000L }
        _uiState.value = _uiState.value.copy(
            isBundledReady = true,
            isHd640Installed = has640
        )
    }

    fun segmentLive384(context: Context, bitmap: Bitmap): YoloSegmentationResult? {
        val sess = ensureSession384(context) ?: return null
        return runSegmentation(sess, bitmap, inputSize = 384, scoreThreshold = 0.20f)
    }

    fun segmentStill(context: Context, bitmap: Bitmap): YoloSegmentationResult? {
        val sess640 = ensureSession640(context)
        if (sess640 != null) {
            runSegmentation(sess640, bitmap, inputSize = 640, scoreThreshold = 0.20f)?.let { return it }
        }
        val sess384 = ensureSession384(context) ?: return null
        return runSegmentation(sess384, bitmap, inputSize = 384, scoreThreshold = 0.18f)
    }

    suspend fun downloadHd640Model(context: Context, manifestOrBaseUrl: String, isChinese: Boolean) {
        downloadMutex.withLock {
            _uiState.value = _uiState.value.copy(
                isDownloading = true,
                downloadProgress = 0.05f,
                statusMessage = if (isChinese) "正在拉取高清模型清单..." else "Fetching HD model manifest..."
            )
            withContext(Dispatchers.IO) {
                try {
                    val base = manifestOrBaseUrl.trim().trimEnd('/')
                    val manifestUrl = if (base.endsWith(".json")) base else "$base/models/car_model_manifest.json"
                    val manifestJson = JSONObject(URL(manifestUrl).readText())
                    val modelUrl = manifestJson.optString("androidYolo640URL").takeIf { it.isNotBlank() }
                        ?: manifestJson.optString("yolo640URL").takeIf { it.isNotBlank() }?.replace(".mlmodel", ".onnx")
                        ?: throw IllegalStateException("androidYolo640URL missing in manifest")

                    val modelsDir = File(context.filesDir, "models").apply { mkdirs() }
                    val tempFile = File(modelsDir, "$LOCAL_640_NAME.part")
                    val destFile = File(modelsDir, LOCAL_640_NAME)

                    val conn = (URL(modelUrl).openConnection() as HttpURLConnection).apply {
                        connectTimeout = 20_000
                        readTimeout = 60_000
                    }
                    if (conn.responseCode !in 200..299) {
                        throw IllegalStateException("HTTP ${conn.responseCode}")
                    }
                    val total = conn.contentLengthLong.coerceAtLeast(1L)
                    var read = 0L
                    conn.inputStream.use { input ->
                        FileOutputStream(tempFile).use { out ->
                            val buf = ByteArray(64 * 1024)
                            while (true) {
                                val n = input.read(buf)
                                if (n <= 0) break
                                out.write(buf, 0, n)
                                read += n
                                _uiState.value = _uiState.value.copy(
                                    downloadProgress = (read.toFloat() / total.toFloat()).coerceIn(0.05f, 0.98f),
                                    statusMessage = if (isChinese) "正在下载 YOLO-640 高清模型..." else "Downloading YOLO-640 HD..."
                                )
                            }
                        }
                    }
                    if (destFile.exists()) destFile.delete()
                    tempFile.renameTo(destFile)
                    synchronized(sessionLock) {
                        session640?.close()
                        session640 = null
                    }
                    _uiState.value = SegmenterUiState(
                        isBundledReady = true,
                        isHd640Installed = true,
                        isDownloading = false,
                        downloadProgress = 1f,
                        statusMessage = if (isChinese) "YOLO-640 高清分割模型已就绪" else "YOLO-640 HD Ready"
                    )
                } catch (e: Exception) {
                    _uiState.value = _uiState.value.copy(
                        isDownloading = false,
                        downloadProgress = 0f,
                        statusMessage = if (isChinese) "下载失败：${e.message}" else "Download failed: ${e.message}"
                    )
                }
            }
        }
    }

    fun removeHd640Model(context: Context, isChinese: Boolean) {
        synchronized(sessionLock) {
            session640?.close()
            session640 = null
        }
        runCatching { File(context.filesDir, "models/$LOCAL_640_NAME").delete() }
        _uiState.value = SegmenterUiState(
            isBundledReady = true,
            isHd640Installed = false,
            isDownloading = false,
            downloadProgress = 0f,
            statusMessage = if (isChinese) "已移除 640 高清扩展模型（保留内置 384 模型）" else "Removed 640 HD model"
        )
    }

    private fun ensureSession384(context: Context): OrtSession? {
        synchronized(sessionLock) {
            session384?.let { return it }
            return runCatching {
                val env = ortEnv ?: OrtEnvironment.getEnvironment().also { ortEnv = it }
                val modelsDir = File(context.filesDir, "models").apply { mkdirs() }
                val modelFile = File(modelsDir, LOCAL_384_NAME)
                val assetSize = runCatching { context.assets.openFd(BUNDLED_ASSET_NAME).use { it.length } }.getOrDefault(-1L)
                if (!modelFile.exists() || modelFile.length() < 100_000L || (assetSize > 0 && modelFile.length() != assetSize)) {
                    context.assets.open(BUNDLED_ASSET_NAME).use { input ->
                        FileOutputStream(modelFile).use { out -> input.copyTo(out) }
                    }
                }
                val opts = OrtSession.SessionOptions().apply {
                    setIntraOpNumThreads(2)
                    setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
                }
                env.createSession(modelFile.absolutePath, opts).also { session384 = it }
            }.getOrNull()
        }
    }

    private fun ensureSession640(context: Context): OrtSession? {
        synchronized(sessionLock) {
            session640?.let { return it }
            val modelFile = File(context.filesDir, "models/$LOCAL_640_NAME")
            if (!modelFile.exists() || modelFile.length() < 100_000L) return null
            return runCatching {
                val env = ortEnv ?: OrtEnvironment.getEnvironment().also { ortEnv = it }
                val opts = OrtSession.SessionOptions().apply {
                    setIntraOpNumThreads(2)
                    setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
                }
                env.createSession(modelFile.absolutePath, opts).also { session640 = it }
            }.getOrNull()
        }
    }

    private fun runSegmentation(
        session: OrtSession,
        bitmap: Bitmap,
        inputSize: Int,
        scoreThreshold: Float
    ): YoloSegmentationResult? {
        val env = ortEnv ?: return null
        val info = makeLetterboxInfo(bitmap.width, bitmap.height, inputSize)
        val letterboxed = makeLetterboxedBitmap(bitmap, info)
        val nchw = bitmapToNchwFloatBuffer(letterboxed, inputSize)
        if (letterboxed !== bitmap) letterboxed.recycle()

        val inputName = session.inputNames.firstOrNull() ?: "image"
        val shape = longArrayOf(1L, 3L, inputSize.toLong(), inputSize.toLong())
        var inputTensor: OnnxTensor? = null
        var result: OrtSession.Result? = null

        return try {
            inputTensor = OnnxTensor.createTensor(env, nchw, shape)
            result = session.run(mapOf(inputName to inputTensor))
            if (result.size() < 2) return null

            val detTensor = result[0] as? OnnxTensor ?: return null
            val protoTensor = result[1] as? OnnxTensor ?: return null
            val detShape = (detTensor.info as? TensorInfo)?.shape ?: return null
            val protoShape = (protoTensor.info as? TensorInfo)?.shape ?: return null
            if (detShape.size != 3 || protoShape.size != 4) return null

            val numChannels = detShape[1].toInt()
            val numAnchors = detShape[2].toInt()
            val numClasses = numChannels - 36
            if (numClasses <= 0 || protoShape[1].toInt() != 32) return null

            val mh = protoShape[2].toInt()
            val mw = protoShape[3].toInt()
            val detBuf = detTensor.floatBuffer
            val detArr = FloatArray(detBuf.remaining())
            detBuf.get(detArr)

            val protoBuf = protoTensor.floatBuffer
            val protoArr = FloatArray(protoBuf.remaining())
            protoBuf.get(protoArr)

            decodeBestVehicleMask(
                detArr = detArr,
                numChannels = numChannels,
                numAnchors = numAnchors,
                protoArr = protoArr,
                mh = mh,
                mw = mw,
                info = info,
                origWidth = bitmap.width,
                origHeight = bitmap.height,
                scoreThreshold = scoreThreshold
            )
        } catch (_: Throwable) {
            null
        } finally {
            runCatching { result?.close() }
            runCatching { inputTensor?.close() }
        }
    }

    internal fun decodeBestVehicleMask(
        detArr: FloatArray,
        numChannels: Int,
        numAnchors: Int,
        protoArr: FloatArray,
        mh: Int,
        mw: Int,
        info: YoloLetterboxInfo,
        origWidth: Int,
        origHeight: Int,
        scoreThreshold: Float
    ): YoloSegmentationResult? {
        val numClasses = numChannels - 36
        val maskOffset = 4 + numClasses
        val inputF = info.inputSize.toFloat()

        var bestAnchor = -1
        var bestClass = 2
        var bestScore = 0f
        var bestRank = Float.NEGATIVE_INFINITY
        var bestBox = NormalizedBox(0.2f, 0.3f, 0.6f, 0.4f)

        for (a in 0 until numAnchors) {
            var topClass = -1
            var topConf = 0f
            for (cid in COCO_VEHICLE_CLASSES) {
                if (cid >= numClasses) continue
                val conf = detArr[(4 + cid) * numAnchors + a]
                if (conf > topConf) {
                    topConf = conf
                    topClass = cid
                }
            }
            if (topConf < scoreThreshold) continue

            val cx = detArr[0 * numAnchors + a]
            val cy = detArr[1 * numAnchors + a]
            val bw = detArr[2 * numAnchors + a]
            val bh = detArr[3 * numAnchors + a]

            val (x0, y0) = unmapNormalizedPoint(cx - bw * 0.5f, cy - bh * 0.5f, info)
            val (x1, y1) = unmapNormalizedPoint(cx + bw * 0.5f, cy + bh * 0.5f, info)
            val candBox = NormalizedBox(
                x = x0,
                y = y0,
                w = max(0.01f, x1 - x0),
                h = max(0.01f, y1 - y0)
            )
            val area = candBox.w * candBox.h
            if (area < 0.015f || area > 0.92f) continue

            val rank = rankVehicleCandidate(candBox, topConf)
            if (rank > bestRank) {
                bestRank = rank
                bestScore = topConf
                bestClass = topClass
                bestAnchor = a
                bestBox = candBox
            }
        }

        if (bestAnchor < 0) return null

        val cx = detArr[0 * numAnchors + bestAnchor]
        val cy = detArr[1 * numAnchors + bestAnchor]
        val bw = detArr[2 * numAnchors + bestAnchor]
        val bh = detArr[3 * numAnchors + bestAnchor]
        val maskCoeffs = FloatArray(32) { k -> detArr[(maskOffset + k) * numAnchors + bestAnchor] }

        val x1 = max(0f, cx - bw * 0.5f)
        val x2 = min(inputF, cx + bw * 0.5f)
        val y1 = max(0f, cy - bh * 0.5f)
        val y2 = min(inputF, cy + bh * 0.5f)

        val bx1 = max(0, floor(x1 / inputF * mw).toInt() - 1)
        val bx2 = min(mw, ceil(x2 / inputF * mw).toInt() + 1)
        val by1 = max(0, floor(y1 / inputF * mh).toInt() - 1)
        val by2 = min(mh, ceil(y2 / inputF * mh).toInt() + 1)
        if (bx2 <= bx1 || by2 <= by1) return null

        val logitGrid = FloatArray(mw * mh) { -10f }
        val hw = mw * mh
        var foregroundCount = 0
        for (py in by1 until by2) {
            val rowOff = py * mw
            for (px in bx1 until bx2) {
                var sum = 0f
                val pixOff = rowOff + px
                for (c in 0 until 32) {
                    sum += maskCoeffs[c] * protoArr[c * hw + pixOff]
                }
                logitGrid[pixOff] = sum
                if (sum > 0.45f) foregroundCount++
            }
        }
        if (foregroundCount < 10) return null

        // 4x bilinear upsample with inward-eroded threshold [0.63..0.75] matching iOS CoreMLVehicleModelManager
        val scaleUp = 4
        val outW = ((info.scaledWidth / inputF) * mw * scaleUp).roundToInt().coerceIn(64, 512)
        val outH = ((info.scaledHeight / inputF) * mh * scaleUp).roundToInt().coerceIn(64, 512)
        val alphaPixels = IntArray(outW * outH)

        var minAx = outW; var maxAx = 0; var minAy = outH; var maxAy = 0
        for (oy in 0 until outH) {
            val v = (oy + 0.5f) / outH
            val yIn = info.padY + v * info.scaledHeight
            if (yIn < y1 || yIn > y2) continue
            val fy = (yIn / inputF * mh - 0.5f).coerceIn(0f, (mh - 1).toFloat())
            val y0i = floor(fy).toInt()
            val y1i = min(mh - 1, y0i + 1)
            val wy = fy - y0i
            val row0 = y0i * mw
            val row1 = y1i * mw
            val outRow = oy * outW

            for (ox in 0 until outW) {
                val u = (ox + 0.5f) / outW
                val xIn = info.padX + u * info.scaledWidth
                if (xIn < x1 || xIn > x2) continue
                val fx = (xIn / inputF * mw - 0.5f).coerceIn(0f, (mw - 1).toFloat())
                val x0i = floor(fx).toInt()
                val x1i = min(mw - 1, x0i + 1)
                val wx = fx - x0i

                val l00 = logitGrid[row0 + x0i]
                val l10 = logitGrid[row0 + x1i]
                val l01 = logitGrid[row1 + x0i]
                val l11 = logitGrid[row1 + x1i]
                val top = l00 + (l10 - l00) * wx
                val bot = l01 + (l11 - l01) * wx
                val logit = top + (bot - top) * wy

                val prob = 1f / (1f + exp(-logit))
                val soft = ((prob - 0.63f) / 0.12f).coerceIn(0f, 1f)
                if (soft > 0f) {
                    val a = (soft * 255f).roundToInt().coerceIn(0, 255)
                    alphaPixels[outRow + ox] = (a shl 24) or 0x00FFFFFF
                    if (a >= 120) {
                        if (ox < minAx) minAx = ox
                        if (ox > maxAx) maxAx = ox
                        if (oy < minAy) minAy = oy
                        if (oy > maxAy) maxAy = oy
                    }
                }
            }
        }

        val refinedBox = if (maxAx > minAx + 4 && maxAy > minAy + 4) {
            NormalizedBox(
                x = (minAx.toFloat() / outW).coerceIn(0f, 0.95f),
                y = (minAy.toFloat() / outH).coerceIn(0f, 0.95f),
                w = ((maxAx - minAx).toFloat() / outW).coerceIn(0.05f, 1f),
                h = ((maxAy - minAy).toFloat() / outH).coerceIn(0.05f, 1f)
            )
        } else bestBox

        val maskBmp = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888).apply {
            setPixels(alphaPixels, 0, outW, 0, 0, outW, outH)
        }

        return YoloSegmentationResult(
            maskBitmap = maskBmp,
            normalizedBox = refinedBox,
            confidence = bestScore,
            classId = bestClass,
            imageWidth = origWidth,
            imageHeight = origHeight
        )
    }

    private fun makeLetterboxedBitmap(src: Bitmap, info: YoloLetterboxInfo): Bitmap {
        val out = Bitmap.createBitmap(info.inputSize, info.inputSize, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        canvas.drawColor(Color.rgb(114, 114, 114))
        val dst = RectF(info.padX, info.padY, info.padX + info.scaledWidth, info.padY + info.scaledHeight)
        val paint = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
        canvas.drawBitmap(src, null, dst, paint)
        return out
    }

    private fun bitmapToNchwFloatBuffer(bmp: Bitmap, size: Int): FloatBuffer {
        val hw = size * size
        val pixels = IntArray(hw)
        bmp.getPixels(pixels, 0, size, 0, 0, size, size)
        val floats = FloatArray(3 * hw)
        val inv255 = 1f / 255f
        for (i in 0 until hw) {
            val c = pixels[i]
            floats[i] = ((c ushr 16) and 0xFF) * inv255
            floats[hw + i] = ((c ushr 8) and 0xFF) * inv255
            floats[2 * hw + i] = (c and 0xFF) * inv255
        }
        return FloatBuffer.wrap(floats)
    }
}
