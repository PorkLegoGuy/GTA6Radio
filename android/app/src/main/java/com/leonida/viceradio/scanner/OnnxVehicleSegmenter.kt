package com.leonida.viceradio.scanner

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import ai.onnxruntime.TensorInfo
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import org.json.JSONArray
import kotlinx.coroutines.ensureActive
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
import android.net.Uri
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.update
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.nio.file.Files
import java.nio.file.StandardCopyOption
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

internal val vehicleSegmenter: VehicleSegmenter = OnnxVehicleSegmenter

internal object OnnxVehicleSegmenter : VehicleSegmenter {
    /** COCO 80-class IDs for vehicles: car(2), motorcycle(3), bus(5), truck(7). */
    val COCO_VEHICLE_CLASSES = setOf(2, 3, 5, 7)

    private val sessionLock = Any()
    private val modelMutex = Mutex()
    private val downloadScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val downloadGate = Any()
    private var downloadJob: Job? = null
    @Volatile private var downloadConnection: HttpURLConnection? = null
    private var ortEnv: OrtEnvironment? = null
    private val sessions = mutableMapOf<Int, OrtSession>()

    private val _uiState = MutableStateFlow(SegmenterUiState())
    override val uiState: StateFlow<SegmenterUiState> = _uiState.asStateFlow()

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

    private fun directory(context: Context) = File(context.noBackupFilesDir, "vehicle-seg-v1")
    private fun file(context: Context, model: VehicleModel) = File(directory(context), model.filename)

    // These private files are only changed by install/remove, which update the state under the same lock.
    private var checkedOnDisk = false
    override suspend fun refreshState(context: Context) = withContext(Dispatchers.IO) {
        modelMutex.withLock {
            if (checkedOnDisk) return@withLock
            // A process exit may interrupt finally. Discard incomplete previous downloads on startup.
            directory(context).listFiles()?.filter { it.name.startsWith("download-") && it.name.endsWith(".part") }
                ?.forEach { it.delete() }
            val installed = VehicleModel.entries.filterTo(mutableSetOf()) { model ->
                val path = file(context, model)
                path.isFile && runCatching { path.inputStream().use { VehicleModelFile.read(it) } == model }.getOrDefault(false)
            }
            _uiState.update { it.copy(installed = installed) }
            checkedOnDisk = true
        }
    }

    override fun downloadModel(context: Context, model: VehicleModel, isChinese: Boolean) {
        val app = context.applicationContext
        synchronized(downloadGate) {
            if (downloadJob != null || _uiState.value.busy || model in _uiState.value.installed) return
            _uiState.update { it.copy(download = VehicleModelDownload(model), statusMessage = null) }
            var message = if (isChinese) "下载失败，请检查网络和可用空间后重试，也可从文件导入。"
                else "Download failed. Check your connection and free storage, then retry or import a file."
            val job = downloadScope.launch(start = CoroutineStart.LAZY) {
                var partial: File? = null
                try {
                    refreshState(app)
                    if (model !in _uiState.value.installed) {
                        val dir = directory(app).apply { mkdirs() }
                        if (dir.usableSpace < model.asset.bytes + 8 * 1024 * 1024) {
                            message = if (isChinese) "可用空间不足，请清理后重试。" else "Not enough free storage. Free space and retry."
                            throw IOException("Storage")
                        }
                        val staging = File.createTempFile("download-", ".part", dir)
                        partial = staging
                        val connection = VehicleModelTransfer.open(URL(model.downloadURL), { downloadConnection = it }, { ensureActive() })
                        try {
                            val length = connection.contentLengthLong
                            require(length < 0 || length == model.asset.bytes)
                            var lastProgress = 0L
                            connection.inputStream.use { input ->
                                staging.outputStream().use { output ->
                                    VehicleModelTransfer.copy(input, output, model, { received ->
                                        if (received - lastProgress >= 256 * 1024 || received == model.asset.bytes) {
                                            lastProgress = received
                                            _uiState.update { it.copy(download = VehicleModelDownload(model, received)) }
                                        }
                                    }, { ensureActive() })
                                }
                            }
                        } finally { connection.disconnect() }
                        ensureActive()
                        _uiState.update { it.copy(download = VehicleModelDownload(model, model.asset.bytes, installing = true)) }
                        modelMutex.withLock {
                            activate(app, staging, model) { ensureActive() }
                        }
                    }
                    message = if (isChinese) "已安装 " + model.title else "Installed " + model.title
                } catch (_: CancellationException) {
                    message = if (isChinese) "已取消下载" else "Download cancelled"
                } catch (_: IllegalArgumentException) {
                    message = if (isChinese) "模型校验失败，请重新下载，也可从文件导入。"
                        else "Model verification failed. Download again or import a file."
                } catch (_: Exception) {
                    // Keep existing models. Do not expose response bodies or redirected download URLs.
                } catch (_: OutOfMemoryError) {
                    message = if (isChinese) "内存不足，请关闭其他应用后重试。" else "Not enough memory. Close other apps and retry."
                } finally {
                    partial?.delete()
                    downloadConnection = null
                }
            }
            downloadJob = job
            // Completion also runs if cancelled before the coroutine body gets its first IO turn.
            job.invokeOnCompletion { cause ->
                synchronized(downloadGate) {
                    if (downloadJob === job) {
                        downloadJob = null
                        val note = if (cause is CancellationException) {
                            if (isChinese) "已取消下载" else "Download cancelled"
                        } else message
                        _uiState.update { it.copy(download = null, statusMessage = note) }
                    }
                }
            }
            job.start()
        }
    }

    override fun cancelDownload() {
        synchronized(downloadGate) {
            if (_uiState.value.download?.installing != false) return
            downloadJob?.cancel()
            val connection = downloadConnection
            downloadScope.launch { connection?.disconnect() }
        }
    }

    private fun open(path: File): OrtSession {
        val env = ortEnv ?: OrtEnvironment.getEnvironment().also { ortEnv = it }
        return OrtSession.SessionOptions().use { options ->
            options.setIntraOpNumThreads(2)
            options.setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
            env.createSession(path.absolutePath, options)
        }
    }

    // Keep the session alive for the entire inference when the settings sheet changes a model.
    private fun segment(context: Context, bitmap: Bitmap, size: Int, threshold: Float): VehicleSegmentation? =
        synchronized(sessionLock) {
            val model = if (size == 384) VehicleModel.LIVE else VehicleModel.STILL
            if (model !in _uiState.value.installed) return@synchronized null
            runCatching {
                val session = sessions.getOrPut(size) { open(file(context, model)) }
                runSegmentation(session, bitmap, size, threshold)
            }.getOrNull()
        }

    override fun segmentLive384(context: Context, bitmap: Bitmap) = segment(context, bitmap, 384, .20f)

    override fun segmentStill(context: Context, bitmap: Bitmap) =
        segment(context, bitmap, 640, .20f) ?: segment(context, bitmap, 384, .18f)

    private fun labels(session: OrtSession, model: VehicleModel): JSONArray {
        val side = model.side.toLong()
        val input = session.inputInfo.getValue("image").info as TensorInfo
        val output = session.outputInfo.getValue("scores").info as TensorInfo
        check(input.shape.contentEquals(longArrayOf(1, 3, side, side)))
        val count = model.classes + if (model == VehicleModel.SIGLIP) 49 else 0
        check(output.shape.contentEquals(longArrayOf(1, count.toLong())))
        return JSONArray(session.metadata.customMetadata.getValue("labels")).also { check(it.length() == model.classes) }
    }

    // Release each classifier before opening the other, especially on 32-bit devices.
    private fun score(context: Context, model: VehicleModel, photo: Bitmap, detected: Boolean,
                      ranking: OfflineVehicleRanking): Boolean {
        val side = model.side
        val scaled = Bitmap.createScaledBitmap(photo, side, side, true)
        val pixels = bitmapToNchwFloatBuffer(scaled, side)
        if (scaled !== photo) scaled.recycle()
        val shape = longArrayOf(1, 3, side.toLong(), side.toLong())
        val env = OrtEnvironment.getEnvironment()
        open(file(context, model)).use { session ->
            val labels = labels(session, model)
            OnnxTensor.createTensor(env, pixels, shape).use { input ->
                session.run(mapOf("image" to input)).use { result ->
                    val buffer = (result[0] as OnnxTensor).floatBuffer
                    val scores = FloatArray(buffer.remaining())
                    buffer.get(scores)
                    return ranking.add(model, labels, scores, detected)
                }
            }
        }
    }

    override suspend fun identify(context: Context, contour: ExtractedVehicleContour, isChinese: Boolean) =
        withContext(Dispatchers.Default) {
            modelMutex.withLock {
                val state = _uiState.value
                if (!state.offlineReady) return@withLock VehicleIdentificationOutcome.NeedsBackendConfiguration
                val models = VehicleModel.entries.filter { it.classifier && it in state.installed }
                val notCar = VehicleIdentificationOutcome.NotAVehicle(
                    if (isChinese) "未检测到车辆，请靠近车身再试" else "No vehicle detected. Move closer and try again.")
                if (!contour.vehicleDetected && VehicleModel.SIGLIP !in models) return@withLock notCar
                try {
                    val ranking = OfflineVehicleRanking(models.size == 2)
                    val bytes = contour.uploadJpegBytes
                    val photo = requireNotNull(BitmapFactory.decodeByteArray(bytes, 0, bytes.size))
                    try {
                        for (model in models) {
                            ensureActive()
                            if (!score(context, model, photo, contour.vehicleDetected, ranking)) return@withLock notCar
                        }
                    } finally { photo.recycle() }
                    ensureActive()
                    val guesses = ranking.best()
                    val top = guesses.firstOrNull() ?: return@withLock VehicleIdentificationOutcome.Failed(
                        if (isChinese) "无法确定车型，换个角度再试" else "Uncertain match. Try a different angle.")
                    VehicleIdentificationOutcome.Identified(VehicleScanResult(
                        make = top.make.uppercase(), model = top.model, years = top.year,
                        offline = true, alternatives = guesses.drop(1).map { it.make + " " + it.model },
                        chassisCode = "—", accessStatus = "—", isLockedStatus = false, securityLevel = "—",
                        trackerLevel = "—", estimatedPrice = "—", distinctiveFeature = "—", vehicleClass = "—"))
                } catch (cancel: CancellationException) {
                    throw cancel
                } catch (_: Exception) {
                    VehicleIdentificationOutcome.Failed(if (isChinese) "离线识车失败，请在设置中检查模型" else "Offline scan failed. Check the installed models.")
                } catch (_: OutOfMemoryError) {
                    VehicleIdentificationOutcome.Failed(if (isChinese) "内存不足，请关闭其他应用后重试" else "Not enough memory. Close other apps and retry.")
                }
            }
        }

    private fun install(context: Context, uri: Uri): VehicleModel {
        val dir = directory(context).apply { mkdirs() }
        val partial = File.createTempFile("scan-", ".part", dir)
        try {
            val model = requireNotNull(context.contentResolver.openInputStream(uri)).use { input ->
                partial.outputStream().use { output -> VehicleModelFile.read(input, output) }
            }
            activate(context, partial, model)
            return model
        } finally {
            partial.delete()
        }
    }

    private fun activate(context: Context, partial: File, model: VehicleModel, checkActive: () -> Unit = {}) {
        synchronized(sessionLock) {
            // Validate on this device before replacing a working model.
            open(partial).use {
                if (model.classifier) labels(it, model)
                else check(it.numInputs == 1L && it.numOutputs == 2L)
            }
            checkActive()
            Files.move(partial.toPath(), file(context, model).toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
            sessions.remove(model.side)?.close()
            _uiState.update { it.copy(installed = it.installed + model) }
        }
    }

    override suspend fun importModels(context: Context, uris: List<Uri>, isChinese: Boolean) = withContext(Dispatchers.IO) {
        modelMutex.withLock {
            val reserved = synchronized(downloadGate) {
                if (_uiState.value.download != null || _uiState.value.busy) false
                else { _uiState.update { it.copy(busy = true, statusMessage = null) }; true }
            }
            if (!reserved) return@withLock
            val loaded = mutableSetOf<VehicleModel>()
            var failed = 0
            try {
                for (uri in uris.distinct()) {
                    try {
                        loaded.add(install(context, uri))
                    } catch (cancel: CancellationException) {
                        throw cancel
                    } catch (_: Exception) {
                        failed++
                    }
                }
            } finally {
                val message = buildList {
                    val names = loaded.sorted().joinToString(" / ") { it.title }
                    if (loaded.isNotEmpty()) add(if (isChinese) "已导入 $names" else "Imported $names")
                    if (failed > 0) add(if (isChinese) "$failed 个文件导入失败，请使用本版 .onnx 文件" else "$failed failed. Select .onnx files from this release.")
                }.joinToString(" · ")
                _uiState.update { it.copy(busy = false, statusMessage = message) }
            }
        }
    }

    override suspend fun removeModel(context: Context, model: VehicleModel, isChinese: Boolean) = withContext(Dispatchers.IO) {
        modelMutex.withLock {
            val reserved = synchronized(downloadGate) {
                if (_uiState.value.download != null || _uiState.value.busy) false
                else { _uiState.update { it.copy(busy = true) }; true }
            }
            if (!reserved) return@withLock
            try { synchronized(sessionLock) {
                val path = file(context, model)
                val removed = !path.exists() || path.delete()
                if (removed) sessions.remove(model.side)?.close()
                _uiState.update { it.copy(installed = if (removed) it.installed - model else it.installed, statusMessage = when {
                    !removed -> if (isChinese) "移除失败" else "Could not remove model"
                    isChinese -> "已移除 " + model.title
                    else -> "Removed " + model.title
                }) }
            } } finally { _uiState.update { it.copy(busy = false) } }
        }
    }

    private fun runSegmentation(
        session: OrtSession,
        bitmap: Bitmap,
        inputSize: Int,
        scoreThreshold: Float
    ): VehicleSegmentation? {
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
    ): VehicleSegmentation? {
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

        return VehicleSegmentation(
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
