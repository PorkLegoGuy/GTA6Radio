package com.leonida.viceradio.scanner

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.RectF
import android.net.Uri
import android.provider.MediaStore
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageCapture
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.leonida.viceradio.ui.LeonidaTheme
import com.leonida.viceradio.ui.SettingsSlidersIcon
import com.leonida.viceradio.ui.WAiNKGradientBadge
import com.leonida.viceradio.ui.WAiNKPetalCanvas
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

private enum class ScanPhase {
    AIMING,
    ACQUIRED,
    IDENTIFYING,
    COMPLETED
}

@Composable
fun BinocularScannerScreen(
    isChinese: Boolean,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val scope = rememberCoroutineScope()

    val settings = remember { ScannerSettingsStore(context) }
    val historyStore = remember { VehicleScanHistoryStore(context) }
    val soundEngine = remember { ScannerSoundEngine(context) }
    val segmenterUi by OnnxVehicleSegmenter.uiState.collectAsState()

    var hasCameraPerm by remember {
        mutableStateOf(
            ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
        )
    }
    var cameraUnavailable by remember { mutableStateOf(false) }
    var boundCamera by remember { mutableStateOf<Camera?>(null) }
    var isTorchOn by remember { mutableStateOf(false) }
    var previewViewRef by remember { mutableStateOf<PreviewView?>(null) }
    var imageCaptureRef by remember { mutableStateOf<ImageCapture?>(null) }

    var phase by remember { mutableStateOf(ScanPhase.AIMING) }
    var scanProgress by remember { mutableFloatStateOf(0f) }
    var lockFlash by remember { mutableFloatStateOf(0f) }
    var isPressingScan by remember { mutableStateOf(false) }
    var sfxEnabled by remember { mutableStateOf(settings.soundEffectsEnabled) }
    var currency by remember { mutableStateOf(settings.currency) }
    var logoStyle by remember { mutableStateOf(settings.logoStyle) }

    var frozenBitmap by remember { mutableStateOf<Bitmap?>(null) }
    var frozenMask by remember { mutableStateOf<Bitmap?>(null) }
    var frozenBox by remember { mutableStateOf<NormalizedBox?>(null) }
    var liveMask by remember { mutableStateOf<Bitmap?>(null) }
    var liveBox by remember { mutableStateOf(NormalizedBox(0.22f, 0.32f, 0.56f, 0.36f)) }
    var liveImgW by remember { mutableIntStateOf(720) }
    var liveImgH by remember { mutableIntStateOf(1280) }
    var missedLiveFrames by remember { mutableIntStateOf(0) }
    var activeResult by remember { mutableStateOf<VehicleScanResult?>(null) }
    var errorBanner by remember { mutableStateOf<String?>(null) }

    var historyList by remember { mutableStateOf(historyStore.load()) }
    var showHistorySheet by remember { mutableStateOf(false) }
    var showSettingsSheet by remember { mutableStateOf(false) }

    var holdJob by remember { mutableStateOf<Job?>(null) }
    var identifyJob by remember { mutableStateOf<Job?>(null) }
    var preflightJob by remember { mutableStateOf<Job?>(null) }
    var preflightFrame by remember { mutableStateOf<Bitmap?>(null) }
    var preflightContour by remember { mutableStateOf<ExtractedVehicleContour?>(null) }

    val studioFallbackBitmap = remember { VehicleContourExtractor.renderSyntheticStudioCarBitmap() }

    val permLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        hasCameraPerm = granted
        if (!granted) cameraUnavailable = true
    }

    val photoPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            val bmp = withContext(Dispatchers.IO) {
                runCatching {
                    context.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it) }
                }.getOrNull()
            }
            if (bmp != null) {
                launchIdentification(
                    context = context,
                    frame = bmp,
                    precomputedContour = null,
                    isChinese = isChinese,
                    settings = settings,
                    currency = currency,
                    sfxEnabled = sfxEnabled,
                    soundEngine = soundEngine,
                    historyStore = historyStore,
                    scope = scope,
                    onPhase = { phase = it },
                    onProgress = { scanProgress = it },
                    onLockFlash = { lockFlash = it },
                    onFrozen = { f, m, b -> frozenBitmap = f; frozenMask = m; frozenBox = b },
                    onResult = { res ->
                        activeResult = res
                        historyList = historyStore.load()
                    },
                    onError = { msg -> errorBanner = msg },
                    onIdentifyJob = { identifyJob = it }
                )
            }
        }
    }

    LaunchedEffect(Unit) {
        soundEngine.preload()
        OnnxVehicleSegmenter.refreshState(context)
        if (!hasCameraPerm) {
            permLauncher.launch(Manifest.permission.CAMERA)
        }
        if (settings.backendMode == ScannerBackendMode.WORKER) {
            VehicleIdentifierService.prewarmConnection(settings.effectiveWorkerEndpoint)
        }
    }

    DisposableEffect(Unit) {
        onDispose {
            holdJob?.cancel()
            identifyJob?.cancel()
            preflightJob?.cancel()
            soundEngine.stopScanningLoop()
        }
    }

    fun showTempBanner(msg: String) {
        errorBanner = msg
        scope.launch {
            delay(3200L)
            if (errorBanner == msg) errorBanner = null
        }
    }

    fun resetToAiming() {
        holdJob?.cancel()
        identifyJob?.cancel()
        preflightJob?.cancel()
        soundEngine.playDismiss(sfxEnabled)
        isPressingScan = false
        phase = ScanPhase.AIMING
        scanProgress = 0f
        lockFlash = 0f
        frozenBitmap = null
        frozenMask = null
        frozenBox = null
        liveMask = null
        missedLiveFrames = 0
        activeResult = null
        errorBanner = null
        preflightFrame = null
        preflightContour = null
    }

    fun beginHoldToScan() {
        if (phase == ScanPhase.COMPLETED || phase == ScanPhase.IDENTIFYING || isPressingScan) return
        if (!settings.isBackendReady) {
            soundEngine.playScanError(sfxEnabled)
            showTempBanner(if (isChinese) "请先在设置中配置识车 Worker 或视觉模型 API" else "Configure scanner Worker or Vision API first")
            showSettingsSheet = true
            return
        }

        errorBanner = null
        isPressingScan = true
        phase = ScanPhase.ACQUIRED
        scanProgress = 0.0f
        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        soundEngine.startScanningLoop(sfxEnabled)

        preflightFrame = null
        preflightContour = null
        val snap = previewViewRef?.bitmap ?: studioFallbackBitmap
        preflightFrame = snap
        preflightJob?.cancel()

        holdJob?.cancel()
        holdJob = scope.launch {
            val steps = 9
            for (step in 1..steps) {
                delay(50L)
                if (!isPressingScan || phase != ScanPhase.ACQUIRED) return@launch
                scanProgress = (step.toFloat() / steps.toFloat()) * 0.80f
                if (step == 2) {
                    val freshSnap = previewViewRef?.bitmap ?: snap
                    preflightFrame = freshSnap
                    preflightJob = scope.launch {
                        val extracted = withContext(Dispatchers.Default) {
                            VehicleContourExtractor.extractContourWithSegmenter(context, freshSnap)
                        }
                        if (isPressingScan || phase == ScanPhase.ACQUIRED || phase == ScanPhase.IDENTIFYING) {
                            preflightContour = extracted
                        }
                    }
                }
            }
            if (!isPressingScan || phase != ScanPhase.ACQUIRED) return@launch

            val frame = preflightFrame ?: snap
            val contour = preflightContour
            isPressingScan = false
            launchIdentification(
                context = context,
                frame = frame,
                precomputedContour = contour,
                isChinese = isChinese,
                settings = settings,
                currency = currency,
                sfxEnabled = sfxEnabled,
                soundEngine = soundEngine,
                historyStore = historyStore,
                scope = scope,
                onPhase = { phase = it },
                onProgress = { scanProgress = it },
                onLockFlash = { lockFlash = it },
                onFrozen = { f, m, b -> frozenBitmap = f; frozenMask = m; frozenBox = b },
                onResult = { res ->
                    activeResult = res
                    historyList = historyStore.load()
                },
                onError = { msg -> showTempBanner(msg) },
                onIdentifyJob = { identifyJob = it }
            )
        }
    }

    fun endHoldToScan() {
        isPressingScan = false
        if (phase == ScanPhase.ACQUIRED) {
            holdJob?.cancel()
            preflightJob?.cancel()
            soundEngine.stopScanningLoop()
            phase = ScanPhase.AIMING
            scanProgress = 0f
            preflightFrame = null
            preflightContour = null
        }
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
    ) {
        val isLandscape = maxWidth > maxHeight
        val vpWidthPx = constraints.maxWidth.toFloat().coerceAtLeast(1f)
        val vpHeightPx = constraints.maxHeight.toFloat().coerceAtLeast(1f)

        // 1. Live CameraX preview OR Frozen still OR studio car fallback
        if (frozenBitmap != null) {
            Image(
                bitmap = frozenBitmap!!.asImageBitmap(),
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize()
            )
        } else if (hasCameraPerm && !cameraUnavailable) {
            CameraXPreviewSurface(
                lifecycleOwner = lifecycleOwner,
                isLiveAnalysisActive = (phase == ScanPhase.AIMING || phase == ScanPhase.ACQUIRED),
                onLiveFrame = { uprightBmp ->
                    val seg = OnnxVehicleSegmenter.segmentLive384(context, uprightBmp)
                    if (uprightBmp.isRecycled.not()) {
                        uprightBmp.recycle()
                    }
                    scope.launch(Dispatchers.Main.immediate) {
                        if (phase != ScanPhase.AIMING && phase != ScanPhase.ACQUIRED) return@launch
                        if (seg != null) {
                            val wasEmpty = (liveMask == null)
                            missedLiveFrames = 0
                            liveMask = seg.maskBitmap
                            liveBox = seg.normalizedBox
                            liveImgW = seg.imageWidth
                            liveImgH = seg.imageHeight
                            if (wasEmpty && phase == ScanPhase.AIMING) {
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                soundEngine.playTargetAcquire(sfxEnabled)
                            }
                        } else {
                            missedLiveFrames += 1
                            if (missedLiveFrames >= 2) {
                                liveMask = null
                            }
                        }
                    }
                },
                onPreviewCreated = { pv, cap, cam ->
                    previewViewRef = pv
                    imageCaptureRef = cap
                    boundCamera = cam
                },
                onCameraError = { cameraUnavailable = true }
            )
        } else {
            Image(
                bitmap = studioFallbackBitmap.asImageBitmap(),
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize()
            )
        }

        // 2. Translucent 3-layer chromatic glass silhouette fill (1:1 iOS cyan->violet shader)
        val displayMask = frozenMask ?: preflightContour?.maskBitmap ?: liveMask
        val displayBox = frozenBox ?: preflightContour?.normalizedBox ?: liveBox
        val displayImgW = frozenBitmap?.width ?: preflightContour?.imageWidth ?: liveImgW
        val displayImgH = frozenBitmap?.height ?: preflightContour?.imageHeight ?: liveImgH
        val animatedProgress by animateFloatAsState(
            targetValue = when (phase) {
                ScanPhase.AIMING -> 0f
                ScanPhase.ACQUIRED, ScanPhase.IDENTIFYING -> scanProgress
                ScanPhase.COMPLETED -> 1.0f
            },
            animationSpec = tween(durationMillis = 55),
            label = "scanFill"
        )
        if (displayMask != null && (phase == ScanPhase.COMPLETED || phase == ScanPhase.ACQUIRED || phase == ScanPhase.IDENTIFYING)) {
            VehicleGlassSilhouetteOverlay(
                maskBitmap = displayMask,
                imageWidth = displayImgW,
                imageHeight = displayImgH,
                normalizedBox = displayBox,
                viewportWidthPx = vpWidthPx,
                viewportHeightPx = vpHeightPx,
                fillFraction = if (phase == ScanPhase.COMPLETED) 1.0f else animatedProgress,
                isScanning = (phase == ScanPhase.ACQUIRED || phase == ScanPhase.IDENTIFYING),
                lockFlash = lockFlash
            )
        }

        // 3. Tap-to-dismiss backdrop when Dossier Card is visible
        if (phase == ScanPhase.COMPLETED) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .clickable { resetToAiming() }
            )
        }

        // 4. Compact 3-stage Focus Brackets + Spinning 6-petal 菊花
        FocusBracketReticleOverlay(
            phase = phase,
            hasTarget = (liveMask != null),
            modifier = Modifier.align(Alignment.Center)
        )

        // 5. Adaptive Portrait / Landscape HUD Chrome
        Column(
            modifier = Modifier
                .fillMaxSize()
                .windowInsetsPadding(WindowInsets.safeDrawing)
        ) {
            ScannerTopToolbar(
                isChinese = isChinese,
                isLandscape = isLandscape,
                hasTorch = boundCamera?.cameraInfo?.hasFlashUnit() == true && (phase == ScanPhase.AIMING || phase == ScanPhase.ACQUIRED),
                isTorchOn = isTorchOn,
                sfxEnabled = sfxEnabled,
                backendReady = settings.isBackendReady,
                onToggleTorch = {
                    val next = !isTorchOn
                    isTorchOn = next
                    boundCamera?.cameraControl?.enableTorch(next)
                },
                onClose = {
                    soundEngine.stopScanningLoop()
                    onDismiss()
                },
                onPickPhoto = {
                    photoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                },
                onOpenHistory = { showHistorySheet = true },
                onOpenSettings = { showSettingsSheet = true },
                onToggleSfx = {
                    sfxEnabled = !sfxEnabled
                    settings.soundEffectsEnabled = sfxEnabled
                }
            )

            Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
                val res = activeResult
                if (phase == ScanPhase.COMPLETED && res != null) {
                    CompletedDossierContent(
                        result = res,
                        logoStyle = logoStyle,
                        isChinese = isChinese,
                        isLandscape = isLandscape,
                        onShare = {
                            shareCompositePhoto(
                                context = context,
                                result = res,
                                frame = frozenBitmap ?: studioFallbackBitmap,
                                mask = frozenMask,
                                logoStyle = logoStyle
                            )
                        }
                    )
                } else if (phase == ScanPhase.AIMING || phase == ScanPhase.ACQUIRED) {
                    if (isLandscape) {
                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(end = 22.dp),
                            contentAlignment = Alignment.CenterEnd
                        ) {
                            ScannerTriggerControls(
                                phase = phase,
                                isPressing = isPressingScan,
                                hasTarget = (liveMask != null),
                                isChinese = isChinese,
                                isLandscape = true,
                                errorBanner = errorBanner,
                                onPressStart = { beginHoldToScan() },
                                onPressEnd = { endHoldToScan() }
                            )
                        }
                    } else {
                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(bottom = 18.dp),
                            contentAlignment = Alignment.BottomCenter
                        ) {
                            ScannerTriggerControls(
                                phase = phase,
                                isPressing = isPressingScan,
                                hasTarget = (liveMask != null),
                                isChinese = isChinese,
                                isLandscape = false,
                                errorBanner = errorBanner,
                                onPressStart = { beginHoldToScan() },
                                onPressEnd = { endHoldToScan() }
                            )
                        }
                    }
                }
            }
        }
    }

    if (showHistorySheet) {
        ScannerHistorySheet(
            isChinese = isChinese,
            history = historyList,
            historyStore = historyStore,
            onDismiss = { showHistorySheet = false },
            onClear = {
                historyStore.clearAll()
                historyList = emptyList()
            },
            onSelect = { item ->
                showHistorySheet = false
                val fullBmp = historyStore.loadBitmap(item.imageFilename) ?: studioFallbackBitmap
                val mskBmp = historyStore.loadBitmap(item.maskFilename)
                frozenBitmap = fullBmp
                frozenMask = mskBmp
                frozenBox = item.normalizedBox
                activeResult = item
                phase = ScanPhase.COMPLETED
                scanProgress = 1.0f
            }
        )
    }

    if (showSettingsSheet) {
        ScannerSettingsSheet(
            isChinese = isChinese,
            settings = settings,
            segmenterUi = segmenterUi,
            initialEndpoint = settings.customEndpoint,
            initialSfx = sfxEnabled,
            initialCurrency = currency,
            initialLogoStyle = logoStyle,
            onDownload640 = { url ->
                if (url != settings.bundledModelManifestUrl) {
                    settings.modelManifestUrl = url
                }
                scope.launch {
                    OnnxVehicleSegmenter.downloadHd640Model(
                        context = context,
                        manifestOrBaseUrl = url,
                        isChinese = isChinese
                    )
                }
            },
            onRemove640 = {
                OnnxVehicleSegmenter.removeHd640Model(context, isChinese)
            },
            onSave = { mode, endpoint, workerToken, visionEndpoint, visionKey, visionModel, visionPrompt, sfx, cur, style ->
                settings.backendMode = mode
                settings.customEndpoint = endpoint
                settings.workerAuthToken = workerToken
                settings.visionApiEndpoint = visionEndpoint
                settings.visionApiKey = visionKey
                settings.visionModelName = visionModel
                settings.visionCustomPrompt = visionPrompt
                settings.soundEffectsEnabled = sfx
                settings.currency = cur
                settings.logoStyle = style
                sfxEnabled = sfx
                currency = cur
                logoStyle = style
                showSettingsSheet = false
                if (mode == ScannerBackendMode.WORKER) {
                    scope.launch { VehicleIdentifierService.prewarmConnection(settings.effectiveWorkerEndpoint) }
                }
            },
            onDismiss = { showSettingsSheet = false }
        )
    }
}

private fun launchIdentification(
    context: android.content.Context,
    frame: Bitmap,
    precomputedContour: ExtractedVehicleContour?,
    isChinese: Boolean,
    settings: ScannerSettingsStore,
    currency: ScannerCurrency,
    sfxEnabled: Boolean,
    soundEngine: ScannerSoundEngine,
    historyStore: VehicleScanHistoryStore,
    scope: kotlinx.coroutines.CoroutineScope,
    onPhase: (ScanPhase) -> Unit,
    onProgress: (Float) -> Unit,
    onLockFlash: (Float) -> Unit,
    onFrozen: (Bitmap?, Bitmap?, NormalizedBox?) -> Unit,
    onResult: (VehicleScanResult) -> Unit,
    onError: (String) -> Unit,
    onIdentifyJob: (Job) -> Unit
) {
    onPhase(ScanPhase.IDENTIFYING)
    var currentProgress = if (precomputedContour != null) 0.82f else 0.08f
    onProgress(currentProgress)
    onFrozen(frame, precomputedContour?.maskBitmap, precomputedContour?.normalizedBox)
    if (!soundEngine.isLoopPlaying()) {
        soundEngine.startScanningLoop(sfxEnabled)
    }

    val job = scope.launch {
        val contour = precomputedContour ?: withContext(Dispatchers.Default) {
            VehicleContourExtractor.extractContourWithSegmenter(context, frame)
        }
        onFrozen(frame, contour.maskBitmap, contour.normalizedBox)

        val creepJob = launch {
            while (currentProgress < 0.94f) {
                delay(40L)
                currentProgress = min(0.94f, currentProgress + 0.025f)
                onProgress(currentProgress)
            }
        }

        val outcome = VehicleIdentifierService.identifyVehicle(
            jpegBytes = contour.uploadJpegBytes,
            settings = settings,
            isChinese = isChinese,
            currency = currency
        )
        creepJob.cancel()

        when (outcome) {
            is VehicleIdentificationOutcome.Identified -> {
                val savedDeferred = withContext(Dispatchers.IO) {
                    historyStore.saveResult(
                        result = outcome.result,
                        fullFrameBitmap = frame,
                        maskBitmap = contour.maskBitmap,
                        normalizedBox = contour.normalizedBox
                    )
                }
                // Guarantee the radial vehicle fill reaches 100% cleanly before card reveal
                val finishSteps = 8
                val startFill = currentProgress.coerceIn(0.35f, 0.96f)
                for (s in 1..finishSteps) {
                    onProgress(startFill + (1.0f - startFill) * (s.toFloat() / finishSteps.toFloat()))
                    delay(30L)
                }
                soundEngine.playLockConfirm(sfxEnabled)
                onResult(savedDeferred)
                onPhase(ScanPhase.COMPLETED)
                onProgress(1.0f)
                onLockFlash(1.0f)
                delay(420L)
                onLockFlash(0f)
            }
            is VehicleIdentificationOutcome.NotAVehicle -> {
                soundEngine.playScanError(sfxEnabled)
                onFrozen(null, null, null)
                onPhase(ScanPhase.AIMING)
                onProgress(0f)
                onError(outcome.reason)
            }
            VehicleIdentificationOutcome.NeedsBackendConfiguration -> {
                soundEngine.playScanError(sfxEnabled)
                onFrozen(null, null, null)
                onPhase(ScanPhase.AIMING)
                onProgress(0f)
                onError(if (isChinese) "请先配置识车服务地址" else "Please configure scanner backend")
            }
            is VehicleIdentificationOutcome.Failed -> {
                soundEngine.playScanError(sfxEnabled)
                onFrozen(null, null, null)
                onPhase(ScanPhase.AIMING)
                onProgress(0f)
                if (outcome.message.isNotBlank()) onError(outcome.message)
            }
        }
    }
    onIdentifyJob(job)
}

@Composable
private fun CameraXPreviewSurface(
    lifecycleOwner: androidx.lifecycle.LifecycleOwner,
    isLiveAnalysisActive: Boolean,
    onLiveFrame: (Bitmap) -> Unit,
    onPreviewCreated: (PreviewView, ImageCapture, Camera) -> Unit,
    onCameraError: () -> Unit
) {
    val context = LocalContext.current
    val previewView = remember {
        PreviewView(context).apply {
            scaleType = PreviewView.ScaleType.FILL_CENTER
            implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        }
    }
    val analysisExecutor = remember { Executors.newSingleThreadExecutor() }
    val activeState = androidx.compose.runtime.rememberUpdatedState(isLiveAnalysisActive)
    val callbackState = androidx.compose.runtime.rememberUpdatedState(onLiveFrame)
    val lastAnalyzedAt = remember { java.util.concurrent.atomic.AtomicLong(0L) }

    DisposableEffect(lifecycleOwner) {
        val future = ProcessCameraProvider.getInstance(context)
        future.addListener({
            runCatching {
                val provider = future.get()
                val preview = Preview.Builder().build().also {
                    it.setSurfaceProvider(previewView.surfaceProvider)
                }
                val capture = ImageCapture.Builder()
                    .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
                    .build()
                val analysis = ImageAnalysis.Builder()
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .build()
                    .also { imgAnalysis ->
                        imgAnalysis.setAnalyzer(analysisExecutor) { imageProxy ->
                            try {
                                val now = android.os.SystemClock.elapsedRealtime()
                                if (!activeState.value || now - lastAnalyzedAt.get() < 140L) {
                                    return@setAnalyzer
                                }
                                lastAnalyzedAt.set(now)
                                val raw = imageProxy.toBitmap()
                                val upright = VehicleContourExtractor.rotateBitmap(raw, imageProxy.imageInfo.rotationDegrees)
                                if (upright !== raw) raw.recycle()
                                callbackState.value(upright)
                            } catch (_: Throwable) {
                            } finally {
                                imageProxy.close()
                            }
                        }
                    }
                provider.unbindAll()
                val cam = provider.bindToLifecycle(
                    lifecycleOwner,
                    CameraSelector.DEFAULT_BACK_CAMERA,
                    preview,
                    capture,
                    analysis
                )
                onPreviewCreated(previewView, capture, cam)
            }.onFailure {
                onCameraError()
            }
        }, ContextCompat.getMainExecutor(context))

        onDispose {
            runCatching {
                ProcessCameraProvider.getInstance(context).get().unbindAll()
            }
            analysisExecutor.shutdown()
        }
    }

    AndroidView(factory = { previewView }, modifier = Modifier.fillMaxSize())
}

@Composable
private fun VehicleGlassSilhouetteOverlay(
    maskBitmap: Bitmap,
    imageWidth: Int,
    imageHeight: Int,
    normalizedBox: NormalizedBox,
    viewportWidthPx: Float,
    viewportHeightPx: Float,
    fillFraction: Float,
    isScanning: Boolean,
    lockFlash: Float
) {
    val maskImg = remember(maskBitmap) { maskBitmap.asImageBitmap() }
    val clamped = fillFraction.coerceIn(0f, 1f)
    val scale = max(viewportWidthPx / max(1, imageWidth), viewportHeightPx / max(1, imageHeight))
    val drawnW = imageWidth * scale
    val drawnH = imageHeight * scale
    val originX = (viewportWidthPx - drawnW) * 0.5f
    val originY = (viewportHeightPx - drawnH) * 0.5f

    val boxMinX = originX + normalizedBox.minX * drawnW
    val boxMaxX = originX + normalizedBox.maxX * drawnW
    val boxMinY = originY + normalizedBox.minY * drawnH
    val boxMaxY = originY + normalizedBox.maxY * drawnH
    val reticleX = (viewportWidthPx * 0.5f).coerceIn(boxMinX, boxMaxX)
    val reticleY = (viewportHeightPx * 0.5f).coerceIn(boxMinY, boxMaxY)
    val maxRadius = max(
        80f,
        hypot(max(kotlin.math.abs(reticleX - boxMinX), kotlin.math.abs(boxMaxX - reticleX)),
              max(kotlin.math.abs(reticleY - boxMinY), kotlin.math.abs(boxMaxY - reticleY))) + 36f
    )

    val colors = if (isScanning) {
        listOf(Color(0xFF00DCFF), Color(0xFF1CC8FF), Color(0xFF5882FF), Color(0xFF9560F8))
    } else {
        listOf(Color(0xFF00C8F0), Color(0xFF18B4EA), Color(0xFF4C6EF5), Color(0xFF8A50EB))
    }

    val grad = Brush.linearGradient(colors, start = Offset.Zero, end = Offset(viewportWidthPx, viewportHeightPx))

    Canvas(
        modifier = Modifier
            .fillMaxSize()
            .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
    ) {
        val dstOffset = androidx.compose.ui.unit.IntOffset(originX.toInt(), originY.toInt())
        val dstSize = androidx.compose.ui.unit.IntSize(drawnW.toInt().coerceAtLeast(1), drawnH.toInt().coerceAtLeast(1))

        // 1. Alpha mask silhouette aligned with ContentScale.Crop
        drawImage(image = maskImg, dstOffset = dstOffset, dstSize = dstSize)

        // 2. Radial bloom reveal outward from the reticle during scanning (smooth feather, zero hard ring)
        if (clamped <= 0.001f && isScanning) {
            return@Canvas
        }
        val r = max(12f, clamped * maxRadius)
        val feather = max(36f, maxRadius * 0.32f)
        if (clamped < 0.99f && isScanning) {
            val outer = max(1f, r + feather * 0.45f)
            val innerStop = (max(0f, r - feather) / outer).coerceIn(0f, 0.95f)
            val midStop = ((r / outer).coerceIn(innerStop, 0.98f))
            drawRect(
                brush = Brush.radialGradient(
                    0.0f to Color.White,
                    innerStop to Color.White,
                    midStop to Color.White.copy(alpha = 0.72f),
                    1.0f to Color.Transparent,
                    center = Offset(reticleX, reticleY),
                    radius = outer
                ),
                blendMode = BlendMode.DstIn
            )
        }

        // Layer 1: Translucent chromatic glass fill strictly clipped inside vehicle mask (zero outer spill)
        drawRect(
            brush = grad,
            alpha = if (isScanning) 0.56f else 0.48f,
            blendMode = BlendMode.SrcIn
        )

        // Layer 2: Subtle holographic scan & lock-in sheen strictly atop the masked silhouette
        drawRect(
            brush = grad,
            alpha = (if (isScanning) 0.16f else 0.08f) + lockFlash * 0.24f,
            blendMode = BlendMode.SrcAtop
        )
    }
}

@Composable
private fun FocusBracketReticleOverlay(
    phase: ScanPhase,
    hasTarget: Boolean,
    modifier: Modifier = Modifier
) {
    val isScanning = phase == ScanPhase.ACQUIRED || phase == ScanPhase.IDENTIFYING
    val isCompleted = phase == ScanPhase.COMPLETED
    val inf = rememberInfiniteTransition(label = "petalSpin")
    val spin by inf.animateFloat(
        initialValue = 0f,
        targetValue = 360f,
        animationSpec = infiniteRepeatable(tween(950, easing = LinearEasing), RepeatMode.Restart),
        label = "deg"
    )
    val breathAlpha by inf.animateFloat(
        initialValue = 0.44f,
        targetValue = 0.68f,
        animationSpec = infiniteRepeatable(tween(1550), RepeatMode.Reverse),
        label = "breath"
    )
    val bracketAlpha = when {
        isScanning -> 0.96f
        isCompleted -> 0.45f
        hasTarget -> 0.86f
        else -> breathAlpha
    }

    Box(modifier = modifier.size(width = 76.dp, height = 64.dp), contentAlignment = Alignment.Center) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val w = size.width
            val h = size.height
            val arm = 16.dp.toPx()
            val strokeW = (if (isScanning) 2.5.dp else if (isCompleted) 1.8.dp else 2.1.dp).toPx()
            val color = Color.White.copy(alpha = bracketAlpha)
            val corners = listOf(
                Path().apply { moveTo(0f, arm); lineTo(0f, 0f); lineTo(arm, 0f) },
                Path().apply { moveTo(w - arm, 0f); lineTo(w, 0f); lineTo(w, arm) },
                Path().apply { moveTo(w, h - arm); lineTo(w, h); lineTo(w - arm, h) },
                Path().apply { moveTo(arm, h); lineTo(0f, h); lineTo(0f, h - arm) }
            )
            corners.forEach { p ->
                drawPath(p, color = color, style = Stroke(width = strokeW, cap = StrokeCap.Round, join = StrokeJoin.Round))
            }
        }
        if (isScanning) {
            WAiNKPetalCanvas(
                color = Color.White.copy(alpha = 0.96f),
                rotationDeg = spin,
                modifier = Modifier.size(28.dp)
            )
        }
    }
}

@Composable
private fun ScannerTopToolbar(
    isChinese: Boolean,
    isLandscape: Boolean,
    hasTorch: Boolean,
    isTorchOn: Boolean,
    sfxEnabled: Boolean,
    backendReady: Boolean,
    onToggleTorch: () -> Unit,
    onClose: () -> Unit,
    onPickPhoto: () -> Unit,
    onOpenHistory: () -> Unit,
    onOpenSettings: () -> Unit,
    onToggleSfx: () -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = if (isLandscape) 22.dp else 14.dp, vertical = if (isLandscape) 6.dp else 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        if (hasTorch) {
            ToolbarIconCircle(
                label = if (isTorchOn) "⚡" else "✕⚡",
                tint = if (isTorchOn) Color(0xFFFFE592) else Color.White,
                onClick = onToggleTorch
            )
        }
        ToolbarIconCircle(label = "✕", tint = Color.White, onClick = onClose)
        ToolbarIconCircle(
            label = if (isChinese) "图" else "PIC",
            tint = Color.White,
            fontSizeSp = 11f,
            onClick = onPickPhoto
        )
        Spacer(Modifier.weight(1f))
        ToolbarIconCircle(
            label = if (isChinese) "历史" else "LOG",
            tint = Color.White,
            fontSizeSp = 10.5f,
            onClick = onOpenHistory
        )
        Box(
            modifier = Modifier
                .size(34.dp)
                .clip(CircleShape)
                .background(Color.Black.copy(alpha = 0.36f))
                .clickable(onClick = onOpenSettings),
            contentAlignment = Alignment.Center
        ) {
            SettingsSlidersIcon(color = if (backendReady) LeonidaTheme.aquaTeal else Color.White)
        }
        ToolbarIconCircle(
            label = if (sfxEnabled) (if (isChinese) "音" else "SFX") else (if (isChinese) "静" else "MUTE"),
            tint = if (sfxEnabled) Color.White else LeonidaTheme.mutedIvory,
            fontSizeSp = 10.5f,
            onClick = onToggleSfx
        )
    }
}

@Composable
private fun ToolbarIconCircle(
    label: String,
    tint: Color,
    fontSizeSp: Float = 13f,
    onClick: () -> Unit
) {
    Box(
        modifier = Modifier
            .size(34.dp)
            .clip(CircleShape)
            .background(Color.Black.copy(alpha = 0.36f))
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Text(label, color = tint, fontSize = fontSizeSp.sp, fontWeight = FontWeight.Bold)
    }
}

@Composable
private fun ScannerTriggerControls(
    phase: ScanPhase,
    isPressing: Boolean,
    hasTarget: Boolean,
    isChinese: Boolean,
    isLandscape: Boolean,
    errorBanner: String?,
    onPressStart: () -> Unit,
    onPressEnd: () -> Unit
) {
    val isHolding = isPressing && phase == ScanPhase.ACQUIRED
    val prompt = when {
        isHolding -> if (isChinese) "正在扫描..." else "Scanning..."
        hasTarget -> if (isChinese) "已对焦车辆 · 按住扫描" else "Focused · Hold"
        else -> if (isChinese) "瞄准车辆 · 按住扫描" else "Aim · Hold to Scan"
    }
    val promptColor = if (hasTarget && !isHolding) Color(0xFF6CE4FF) else Color.White.copy(alpha = 0.94f)
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(if (isLandscape) 8.dp else 10.dp)
    ) {
        if (!errorBanner.isNullOrBlank()) {
            Text(
                text = errorBanner,
                color = Color.White,
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier
                    .clip(RoundedCornerShape(10.dp))
                    .background(Color(0xCC9E1D34))
                    .padding(horizontal = 12.dp, vertical = 6.dp)
            )
        }
        if (!isLandscape) {
            Text(prompt, color = promptColor, fontSize = 13.5.sp, fontWeight = FontWeight.Bold)
        }
        Box(
            modifier = Modifier
                .size(76.dp)
                .clip(CircleShape)
                .alpha(if (isHolding) 1.0f else 0.92f)
                .pointerInput(Unit) {
                    detectTapGestures(
                        onPress = {
                            onPressStart()
                            tryAwaitRelease()
                            onPressEnd()
                        }
                    )
                },
            contentAlignment = Alignment.Center
        ) {
            WAiNKGradientBadge(
                size = if (isLandscape) 62.dp else 68.dp,
                petalScale = if (isHolding) 0.92f else 1.0f
            )
        }
        if (isLandscape) {
            Text(
                text = prompt,
                color = promptColor,
                fontSize = 11.5.sp,
                fontWeight = FontWeight.Bold,
                textAlign = TextAlign.Center,
                modifier = Modifier.widthIn(max = 96.dp)
            )
        }
    }
}

@Composable
private fun CompletedDossierContent(
    result: VehicleScanResult,
    logoStyle: ScannerLogoStyle,
    isChinese: Boolean,
    isLandscape: Boolean,
    onShare: () -> Unit
) {
    if (isLandscape) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 22.dp, vertical = 10.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth().align(Alignment.BottomCenter),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.Bottom
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    ShareCircleButton(onClick = onShare)
                    Text(
                        text = if (isChinese) "点击空白位置继续" else "Tap blank area to continue",
                        color = Color.White.copy(alpha = 0.94f),
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.Bold
                    )
                    Text(
                        text = "FANMADE PARODY • VICE RADIO SCANNER",
                        color = Color.White.copy(alpha = 0.68f),
                        fontSize = 9.sp,
                        fontFamily = FontFamily.Monospace
                    )
                }
                ScannerDossierCard(result = result, logoStyle = logoStyle, isChinese = isChinese, compact = true)
            }
        }
    } else {
        Column(
            modifier = Modifier.fillMaxSize().padding(horizontal = 12.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.SpaceBetween
        ) {
            Box(modifier = Modifier.padding(top = 18.dp)) {
                ScannerDossierCard(result = result, logoStyle = logoStyle, isChinese = isChinese, compact = false)
            }
            Column(
                modifier = Modifier.fillMaxWidth(),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                ShareCircleButton(onClick = onShare)
                Text(
                    text = if (isChinese) "点击空白位置继续" else "Tap empty area to continue",
                    color = Color.White.copy(alpha = 0.94f),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold
                )
                Text(
                    text = "FANMADE PARODY • VICE RADIO SCANNER",
                    color = Color.White.copy(alpha = 0.70f),
                    fontSize = 9.5.sp,
                    fontFamily = FontFamily.Monospace
                )
            }
        }
    }
}

@Composable
private fun ShareCircleButton(onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .size(46.dp)
            .clip(CircleShape)
            .background(Color.Black.copy(alpha = 0.45f))
            .border(1.4.dp, Color.White.copy(alpha = 0.65f), CircleShape)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Canvas(modifier = Modifier.size(18.dp)) {
            val stroke = 2.dp.toPx()
            val w = size.width
            val h = size.height
            drawLine(Color.White, Offset(w * 0.5f, h * 0.1f), Offset(w * 0.5f, h * 0.62f), stroke, StrokeCap.Round)
            drawLine(Color.White, Offset(w * 0.28f, h * 0.30f), Offset(w * 0.5f, h * 0.1f), stroke, StrokeCap.Round)
            drawLine(Color.White, Offset(w * 0.72f, h * 0.30f), Offset(w * 0.5f, h * 0.1f), stroke, StrokeCap.Round)
            val tray = Path().apply {
                moveTo(w * 0.16f, h * 0.48f)
                lineTo(w * 0.16f, h * 0.88f)
                lineTo(w * 0.84f, h * 0.88f)
                lineTo(w * 0.84f, h * 0.48f)
            }
            drawPath(tray, Color.White, style = Stroke(width = stroke, cap = StrokeCap.Round, join = StrokeJoin.Round))
        }
    }
}

@Composable
private fun ScannerDossierCard(
    result: VehicleScanResult,
    logoStyle: ScannerLogoStyle,
    isChinese: Boolean,
    compact: Boolean
) {
    val brand = VehicleBrandCatalog.resolve(result.make)
    val displayedMake = brand.displayMake(logoStyle)

    Column(
        modifier = Modifier
            .widthIn(max = if (compact) 264.dp else 284.dp)
            .clip(RoundedCornerShape(4.dp))
            .background(Color(0xC8141A24))
            .border(1.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(4.dp))
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().background(Color.Black.copy(alpha = 0.35f)).padding(horizontal = 12.dp, vertical = if (compact) 7.dp else 9.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(displayedMake, color = Color.White.copy(alpha = 0.84f), fontSize = if (compact) 11.sp else 12.sp, fontWeight = FontWeight.SemiBold)
                Text(result.model, color = Color.White, fontSize = if (compact) 16.sp else 18.sp, fontWeight = FontWeight.Black, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            Spacer(Modifier.width(6.dp))
            VehicleBrandLogoView(make = result.make, style = logoStyle, size = if (compact) 30.dp else 36.dp)
        }
        HorizontalDivider(color = Color.White.copy(alpha = 0.14f))
        DossierRow(if (isChinese) "型号" else "Model", result.chassisCode, compact)
        DossierRow(if (isChinese) "年份" else "Years", result.years, compact)
        DossierBadgeRow(
            label = if (isChinese) "权限" else "Access",
            value = result.accessStatus,
            badgeColor = if (result.isLockedStatus) Color(0xFFF25C78) else Color(0xFF3EE6A8),
            symbol = if (result.isLockedStatus) "🔒" else "🔓",
            compact = compact
        )
        DossierBadgeRow(if (isChinese) "保全" else "Security", result.securityLevel, Color(0xFFF25C78), "🛡", compact)
        DossierBadgeRow(if (isChinese) "追踪器" else "Tracker", result.trackerLevel, Color(0xFFF25C78), "⌖", compact)
        DossierRow(if (isChinese) "价格" else "Price", result.estimatedPrice, compact)
        DossierRow(if (isChinese) "特征" else "Highlights", result.distinctiveFeature, compact, isLast = true)
    }
}

@Composable
private fun DossierRow(label: String, value: String, compact: Boolean, isLast: Boolean = false) {
    Column {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = if (compact) 4.dp else 5.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(label, color = Color.White.copy(alpha = 0.84f), fontSize = if (compact) 11.5.sp else 12.5.sp)
            Spacer(Modifier.width(8.dp))
            Text(
                text = value,
                color = Color.White,
                fontSize = if (compact) 12.sp else 13.sp,
                fontWeight = FontWeight.Bold,
                textAlign = TextAlign.End,
                maxLines = 2
            )
        }
        if (!isLast) HorizontalDivider(color = Color.White.copy(alpha = 0.11f))
    }
}

@Composable
private fun DossierBadgeRow(label: String, value: String, badgeColor: Color, symbol: String, compact: Boolean) {
    Column {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = if (compact) 4.dp else 5.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(label, color = Color.White.copy(alpha = 0.84f), fontSize = if (compact) 11.5.sp else 12.5.sp)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(value, color = Color.White, fontSize = if (compact) 12.sp else 13.sp, fontWeight = FontWeight.Bold)
                Box(
                    modifier = Modifier
                        .size(if (compact) 17.dp else 19.dp)
                        .clip(CircleShape)
                        .background(badgeColor.copy(alpha = 0.24f))
                        .border(1.dp, badgeColor.copy(alpha = 0.70f), CircleShape),
                    contentAlignment = Alignment.Center
                ) {
                    Text(symbol, fontSize = 9.sp, color = badgeColor)
                }
            }
        }
        HorizontalDivider(color = Color.White.copy(alpha = 0.11f))
    }
}

private fun shareCompositePhoto(
    context: android.content.Context,
    result: VehicleScanResult,
    frame: Bitmap,
    mask: Bitmap?,
    logoStyle: ScannerLogoStyle
) {
    val targetW = 1080
    val targetH = max(720, (targetW.toFloat() * frame.height / max(1, frame.width)).toInt())
    val out = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
    val c = android.graphics.Canvas(out)
    val scaled = Bitmap.createScaledBitmap(frame, targetW, targetH, true)
    c.drawBitmap(scaled, 0f, 0f, null)

    if (mask != null) {
        val layer = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
        val lc = android.graphics.Canvas(layer)
        val scaledMask = Bitmap.createScaledBitmap(mask, targetW, targetH, true)
        val washPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = android.graphics.LinearGradient(
                0f, 0f, targetW.toFloat(), targetH.toFloat(),
                intArrayOf(0x8800C8F0.toInt(), 0x884C6EF5.toInt(), 0x888A50EB.toInt()),
                null,
                android.graphics.Shader.TileMode.CLAMP
            )
        }
        lc.drawRect(0f, 0f, targetW.toFloat(), targetH.toFloat(), washPaint)
        val maskPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN)
        }
        lc.drawBitmap(scaledMask, 0f, 0f, maskPaint)
        c.drawBitmap(layer, 0f, 0f, null)
    }

    // Dossier card top-left
    val cardRect = RectF(32f, 44f, 490f, 396f)
    val cardBg = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xD2141A24.toInt() }
    val cardBorder = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = 0x55FFFFFF
        style = Paint.Style.STROKE
        strokeWidth = 2f
    }
    c.drawRoundRect(cardRect, 10f, 10f, cardBg)
    c.drawRoundRect(cardRect, 10f, 10f, cardBorder)

    val brand = VehicleBrandCatalog.resolve(result.make)
    val titlePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFDCE4F0.toInt(); textSize = 20f }
    val modelPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFFFFFFF.toInt(); textSize = 30f; isFakeBoldText = true }
    val rowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFEAEFF6.toInt(); textSize = 21f }
    c.drawText(brand.displayMake(logoStyle), 52f, 82f, titlePaint)
    c.drawText(result.model, 52f, 118f, modelPaint)
    val rows = listOf(
        result.chassisCode,
        result.years,
        "${result.accessStatus} • ${result.securityLevel}",
        result.trackerLevel,
        result.estimatedPrice,
        result.distinctiveFeature
    )
    rows.forEachIndexed { idx, line ->
        c.drawText(line, 52f, 164f + idx * 38f, rowPaint)
    }

    val dir = File(context.cacheDir, "shared_scans").apply { mkdirs() }
    val file = File(dir, "waiscan_${System.currentTimeMillis()}.jpg")
    FileOutputStream(file).use { outStream -> out.compress(Bitmap.CompressFormat.JPEG, 92, outStream) }

    val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
    val send = Intent(Intent.ACTION_SEND).apply {
        type = "image/jpeg"
        putExtra(Intent.EXTRA_STREAM, uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    context.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ScannerHistorySheet(
    isChinese: Boolean,
    history: List<VehicleScanResult>,
    historyStore: VehicleScanHistoryStore,
    onDismiss: () -> Unit,
    onClear: () -> Unit,
    onSelect: (VehicleScanResult) -> Unit
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = sheetState, containerColor = Color(0xFF140F1F)) {
        Column(modifier = Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Text(if (isChinese) "扫描历史 (${history.size})" else "Scan History (${history.size})", color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.Black)
                if (history.isNotEmpty()) {
                    Text(
                        text = if (isChinese) "清空" else "Clear",
                        color = LeonidaTheme.coralPink,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.clickable(onClick = onClear)
                    )
                }
            }
            if (history.isEmpty()) {
                Text(if (isChinese) "暂无扫描记录" else "No scan records yet", color = LeonidaTheme.mutedIvory, fontSize = 13.sp, modifier = Modifier.padding(vertical = 24.dp))
            } else {
                LazyColumn(modifier = Modifier.fillMaxWidth().height(340.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    items(history, key = { it.id }) { item ->
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(10.dp))
                                .background(Color.White.copy(alpha = 0.08f))
                                .clickable { onSelect(item) }
                                .padding(10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            val thumb = remember(item.imageFilename) { historyStore.loadBitmap(item.imageFilename) }
                            if (thumb != null) {
                                Image(bitmap = thumb.asImageBitmap(), contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.size(48.dp).clip(RoundedCornerShape(6.dp)))
                            }
                            Column(modifier = Modifier.weight(1f)) {
                                Text("${item.make} ${item.model}", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 13.5.sp)
                                Text("${item.accessStatus} • ${item.estimatedPrice}", color = LeonidaTheme.mutedIvory, fontSize = 11.5.sp)
                            }
                        }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ScannerSettingsSheet(
    isChinese: Boolean,
    settings: ScannerSettingsStore,
    segmenterUi: SegmenterUiState,
    initialEndpoint: String,
    initialSfx: Boolean,
    initialCurrency: ScannerCurrency,
    initialLogoStyle: ScannerLogoStyle,
    onDownload640: (String) -> Unit,
    onRemove640: () -> Unit,
    onSave: (
        ScannerBackendMode,
        String,
        String,
        String,
        String,
        String,
        String,
        Boolean,
        ScannerCurrency,
        ScannerLogoStyle
    ) -> Unit,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    var mode by remember { mutableStateOf(settings.backendMode) }
    var endpoint by remember { mutableStateOf(initialEndpoint) }
    var workerToken by remember { mutableStateOf(settings.workerAuthToken) }
    var visionEndpoint by remember { mutableStateOf(settings.visionApiEndpoint) }
    var visionKey by remember { mutableStateOf(settings.visionApiKey) }
    var visionModel by remember { mutableStateOf(settings.visionModelName) }
    var visionPrompt by remember { mutableStateOf(settings.visionCustomPrompt) }
    var modelManifest by remember { mutableStateOf(settings.modelManifestUrl) }
    var sfx by remember { mutableStateOf(initialSfx) }
    var cur by remember { mutableStateOf(initialCurrency) }
    var style by remember { mutableStateOf(initialLogoStyle) }
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = sheetState, containerColor = Color(0xFF140F1F)) {
        Column(
            modifier = Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(if (isChinese) "望尻相机设置" else "WAiNK Scanner Settings", color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.Black)
                Text(
                    text = if (isChinese) "查看配置说明 ↗" else "Setup Guide ↗",
                    color = LeonidaTheme.aquaTeal,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .clip(RoundedCornerShape(50))
                        .background(LeonidaTheme.aquaTeal.copy(alpha = 0.16f))
                        .clickable {
                            runCatching {
                                context.startActivity(
                                    Intent(Intent.ACTION_VIEW, Uri.parse(ScannerSettingsStore.SCANNER_GUIDE_URL))
                                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                )
                            }
                        }
                        .padding(horizontal = 10.dp, vertical = 5.dp)
                )
            }

            // Cloud recognition mode switch (Self-Hosted Worker vs Custom OpenAI-Compatible Vision API)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(Color.White.copy(alpha = 0.07f))
                    .padding(12.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Text(
                    text = if (isChinese) "云端车型识别（自建 Worker / 自定义视觉模型）" else "Vehicle Recognition Backend",
                    color = LeonidaTheme.aquaTeal,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Bold
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ScannerBackendMode.entries.forEach { m ->
                        val active = mode == m
                        Text(
                            text = if (isChinese) m.labelZh else m.labelEn,
                            color = Color.White,
                            fontSize = 11.5.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(50))
                                .background(if (active) LeonidaTheme.coralPink else Color.White.copy(alpha = 0.12f))
                                .clickable { mode = m }
                                .padding(vertical = 7.dp),
                            textAlign = TextAlign.Center
                        )
                    }
                }

                if (mode == ScannerBackendMode.WORKER) {
                    OutlinedTextField(
                        value = endpoint,
                        onValueChange = { endpoint = it },
                        singleLine = true,
                        placeholder = { Text(if (isChinese) "自建 Worker 地址（如 https://scan.example.com）" else "Self-Hosted Worker URL", fontSize = 11.5.sp, color = LeonidaTheme.mutedIvory) },
                        colors = OutlinedTextFieldDefaults.colors(focusedTextColor = Color.White, unfocusedTextColor = Color.White),
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = workerToken,
                        onValueChange = { workerToken = it },
                        singleLine = true,
                        placeholder = { Text(if (isChinese) "可选访问口令（SCANNER_TOKEN）" else "Optional Bearer Token", fontSize = 11.5.sp, color = LeonidaTheme.mutedIvory) },
                        colors = OutlinedTextFieldDefaults.colors(focusedTextColor = Color.White, unfocusedTextColor = Color.White),
                        modifier = Modifier.fillMaxWidth()
                    )
                } else {
                    OutlinedTextField(
                        value = visionEndpoint,
                        onValueChange = { visionEndpoint = it },
                        singleLine = true,
                        placeholder = { Text(if (isChinese) "API 地址（兼容 OpenAI /v1/chat/completions）" else "Vision API URL (/v1/chat/completions)", fontSize = 11.5.sp, color = LeonidaTheme.mutedIvory) },
                        colors = OutlinedTextFieldDefaults.colors(focusedTextColor = Color.White, unfocusedTextColor = Color.White),
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = visionKey,
                        onValueChange = { visionKey = it },
                        singleLine = true,
                        placeholder = { Text(if (isChinese) "API Key（仅保存在本机）" else "API Key (stored locally)", fontSize = 11.5.sp, color = LeonidaTheme.mutedIvory) },
                        colors = OutlinedTextFieldDefaults.colors(focusedTextColor = Color.White, unfocusedTextColor = Color.White),
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = visionModel,
                        onValueChange = { visionModel = it },
                        singleLine = true,
                        placeholder = { Text(if (isChinese) "视觉模型名（如 gpt-4o-mini / gemini-2.5-flash / qwen-vl-plus）" else "Model Name (e.g. gpt-4o-mini)", fontSize = 11.5.sp, color = LeonidaTheme.mutedIvory) },
                        colors = OutlinedTextFieldDefaults.colors(focusedTextColor = Color.White, unfocusedTextColor = Color.White),
                        modifier = Modifier.fillMaxWidth()
                    )
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = if (isChinese) "前置提示词（留空自动使用内置标准提示词）" else "System Prompt (blank = built-in)",
                            color = LeonidaTheme.mutedIvory,
                            fontSize = 11.sp
                        )
                        Text(
                            text = if (visionPrompt.isBlank()) {
                                if (isChinese) "载入模板" else "Load Template"
                            } else {
                                if (isChinese) "恢复默认" else "Reset"
                            },
                            color = LeonidaTheme.aquaTeal,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier.clickable {
                                visionPrompt = if (visionPrompt.isBlank()) {
                                    ScannerSettingsStore.defaultVisionPrompt(isChinese, cur)
                                } else {
                                    ""
                                }
                            }
                        )
                    }
                    OutlinedTextField(
                        value = visionPrompt,
                        onValueChange = { visionPrompt = it },
                        minLines = 3,
                        maxLines = 5,
                        placeholder = { Text(if (isChinese) "已内置完整望尻相机 JSON 前置提示词；如需微调可点右上「载入模板」" else "Built-in WAiNK JSON prompt active by default", fontSize = 11.sp, color = LeonidaTheme.mutedIvory) },
                        colors = OutlinedTextFieldDefaults.colors(focusedTextColor = Color.White, unfocusedTextColor = Color.White),
                        modifier = Modifier.fillMaxWidth()
                    )
                }
                Text(
                    text = if (isChinese) {
                        "开源版本不包含公共识车额度；请部署自建 Cloudflare Worker，或直接填入支持视觉输入的 OpenAI 兼容模型接口。"
                    } else {
                        "Public builds do not bundle shared cloud quota. Deploy your own Cloudflare Worker or connect any OpenAI-compatible Vision API."
                    },
                    color = LeonidaTheme.mutedIvory,
                    fontSize = 10.5.sp,
                    lineHeight = 14.sp
                )
            }

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .background(Color.White.copy(alpha = 0.08f))
                    .padding(10.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text(
                    text = if (isChinese) "本地分割引擎：YOLO11n-seg-384 (ONNX) 已内置就绪" else "On-Device Segmentation: YOLO11n-seg-384 (ONNX) Ready",
                    color = LeonidaTheme.aquaTeal,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold
                )
                if (!segmenterUi.statusMessage.isNullOrBlank()) {
                    Text(segmenterUi.statusMessage, color = LeonidaTheme.mutedIvory, fontSize = 11.sp)
                }
                OutlinedTextField(
                    value = modelManifest,
                    onValueChange = { modelManifest = it },
                    singleLine = true,
                    placeholder = { Text(if (isChinese) "可选：填写 640 模型清单 URL" else "Optional: 640 model manifest URL", fontSize = 11.sp, color = LeonidaTheme.mutedIvory) },
                    colors = OutlinedTextFieldDefaults.colors(focusedTextColor = Color.White, unfocusedTextColor = Color.White),
                    modifier = Modifier.fillMaxWidth()
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    val resolvedManifest = modelManifest.trim().ifEmpty { settings.effectiveModelManifestUrl }
                    val canDownload = !segmenterUi.isDownloading && resolvedManifest.isNotEmpty()
                    Text(
                        text = if (segmenterUi.isDownloading) {
                            if (isChinese) "下载中 ${(segmenterUi.downloadProgress * 100).toInt()}%..." else "Downloading..."
                        } else if (segmenterUi.isHd640Installed) {
                            if (isChinese) "已安装 YOLO-640 高清包（点击更新）" else "YOLO-640 HD Installed (Update)"
                        } else {
                            if (isChinese) "下载可选 YOLO-640 高清包" else "Download Optional YOLO-640 HD"
                        },
                        color = if (canDownload) Color.White else LeonidaTheme.mutedIvory,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier
                            .clip(RoundedCornerShape(50))
                            .background(Color.White.copy(alpha = if (canDownload) 0.14f else 0.06f))
                            .clickable(enabled = canDownload) { onDownload640(resolvedManifest) }
                            .padding(horizontal = 10.dp, vertical = 6.dp)
                    )
                    if (segmenterUi.isHd640Installed && !segmenterUi.isDownloading) {
                        Text(
                            text = if (isChinese) "移除 640" else "Remove 640",
                            color = LeonidaTheme.coralPink,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.SemiBold,
                            modifier = Modifier
                                .clip(RoundedCornerShape(50))
                                .background(LeonidaTheme.coralPink.copy(alpha = 0.16f))
                                .clickable(onClick = onRemove640)
                                .padding(horizontal = 10.dp, vertical = 6.dp)
                        )
                    }
                }
            }
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Text(if (isChinese) "扫描与解锁音效" else "Scanner SFX", color = LeonidaTheme.warmIvory, fontSize = 13.5.sp)
                Switch(checked = sfx, onCheckedChange = { sfx = it }, colors = SwitchDefaults.colors(checkedTrackColor = LeonidaTheme.coralPink))
            }
            Text(if (isChinese) "估价货币" else "Currency", color = LeonidaTheme.aquaTeal, fontSize = 11.sp, fontWeight = FontWeight.Bold)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                ScannerCurrency.entries.forEach { c ->
                    val active = cur == c
                    Text(
                        text = if (isChinese) c.labelZh else c.labelEn,
                        color = Color.White,
                        fontSize = 11.sp,
                        modifier = Modifier
                            .clip(RoundedCornerShape(50))
                            .background(if (active) LeonidaTheme.coralPink else Color.White.copy(alpha = 0.14f))
                            .clickable { cur = c }
                            .padding(horizontal = 10.dp, vertical = 6.dp)
                    )
                }
            }
            Text(if (isChinese) "品牌标识风格" else "Brand Style", color = LeonidaTheme.aquaTeal, fontSize = 11.sp, fontWeight = FontWeight.Bold)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                ScannerLogoStyle.entries.forEach { st ->
                    val active = style == st
                    Text(
                        text = if (isChinese) st.labelZh else st.labelEn,
                        color = Color.White,
                        fontSize = 11.sp,
                        modifier = Modifier
                            .clip(RoundedCornerShape(50))
                            .background(if (active) LeonidaTheme.aquaTeal.copy(alpha = 0.55f) else Color.White.copy(alpha = 0.14f))
                            .clickable { style = st }
                            .padding(horizontal = 10.dp, vertical = 6.dp)
                    )
                }
            }
            Text(
                text = if (isChinese) "保存设置" else "Save Settings",
                color = Color.White,
                fontWeight = FontWeight.Bold,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(50))
                    .background(LeonidaTheme.coralPink)
                    .clickable {
                        onSave(mode, endpoint, workerToken, visionEndpoint, visionKey, visionModel, visionPrompt, sfx, cur, style)
                    }
                    .padding(vertical = 10.dp)
            )
            Spacer(Modifier.height(14.dp))
        }
    }
}
