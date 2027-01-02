package com.leonida.viceradio.scanner

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.net.Uri
import android.os.Build
import android.os.SystemClock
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
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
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
import androidx.compose.material3.LinearProgressIndicator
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
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.leonida.viceradio.ui.LeonidaTheme
import com.leonida.viceradio.ui.SettingsSlidersIcon
import com.leonida.viceradio.ui.WAiNKGradientBadge
import com.leonida.viceradio.ui.WAiNKPetalCanvas
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import kotlin.math.max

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

    var scanId by remember { mutableIntStateOf(0) }
    var showSpecs by remember(scanId) { mutableStateOf(false) }
    var scanStartedAt by remember { mutableStateOf<Long?>(null) }
    var confirmed by remember { mutableStateOf(false) }
    var phase by remember { mutableStateOf(ScanPhase.AIMING) }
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

    val modelState = vehicleSegmenter.uiState.collectAsState().value
    val liveModelInstalled = VehicleModel.LIVE in modelState.installed
    LaunchedEffect(liveModelInstalled) {
        if (!liveModelInstalled) liveMask = null
    }

    var holdJob by remember { mutableStateOf<Job?>(null) }
    var identifyJob by remember { mutableStateOf<Job?>(null) }

    val studioFallbackBitmap = remember { VehicleContourExtractor.renderSyntheticStudioCarBitmap() }

    val permLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        hasCameraPerm = granted
        if (!granted) cameraUnavailable = true
    }

    fun checkSetup(): Boolean {
        if (settings.isBackendReady) return true
        showSettingsSheet = true
        return false
    }

    val photoPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri: Uri? ->
        if (uri == null || !checkSetup()) return@rememberLauncherForActivityResult
        scope.launch {
            val bmp = withContext(Dispatchers.IO) {
                runCatching {
                    val options = BitmapFactory.Options().apply { inJustDecodeBounds = true; inSampleSize = 1 }
                    context.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) }
                    options.inJustDecodeBounds = false
                    while (max(options.outWidth, options.outHeight) / options.inSampleSize > 2048) {
                        options.inSampleSize *= 2
                    }
                    context.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) }
                }.getOrNull()
            }
            if (bmp != null) {
                holdJob?.cancel()
                identifyJob?.cancel()
                isPressingScan = false
                scanId++
                val start = SystemClock.elapsedRealtime()
                scanStartedAt = start
                confirmed = false
                launchIdentification(
                    startedAt = start,
                    onLock = { confirmed = true },
                    context = context,
                    frame = bmp,
                    precomputedContour = null,
                    isChinese = isChinese,
                    settings = settings,
                    currency = currency,
                    soundEngine = soundEngine,
                    historyStore = historyStore,
                    scope = scope,
                    onPhase = { phase = it },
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
        vehicleSegmenter.refreshState(context.applicationContext)
        if (!hasCameraPerm) {
            permLauncher.launch(Manifest.permission.CAMERA)
        }
        if (settings.backendMode == ScannerBackendMode.WORKER) {
            VehicleIdentifierService.prewarmConnection(settings.effectiveWorkerEndpoint)
        }
    }

    var foreground by remember { mutableStateOf(false) }
    DisposableEffect(lifecycleOwner) {
        val lifecycle = lifecycleOwner.lifecycle
        val observer = LifecycleEventObserver { _, _ ->
            foreground = lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)
            soundEngine.setForeground(foreground)
        }
        lifecycle.addObserver(observer)
        onDispose {
            lifecycle.removeObserver(observer)
            soundEngine.setForeground(false)
        }
    }
    val scanning = !confirmed && (phase == ScanPhase.ACQUIRED || phase == ScanPhase.IDENTIFYING)
    LaunchedEffect(foreground, sfxEnabled, scanning, scanId) {
        when {
            !foreground || !sfxEnabled -> soundEngine.stopAll()
            scanning -> soundEngine.startScanningLoop(true)
            else -> soundEngine.stopScanningLoop()
        }
    }

    DisposableEffect(Unit) {
        onDispose {
            holdJob?.cancel()
            identifyJob?.cancel()
            soundEngine.stopAll()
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
        confirmed = false
        scanStartedAt = null
        soundEngine.playDismiss(sfxEnabled)
        isPressingScan = false
        phase = ScanPhase.AIMING
        frozenBitmap = null
        frozenMask = null
        frozenBox = null
        liveMask = null
        missedLiveFrames = 0
        activeResult = null
        errorBanner = null
    }

    fun beginHoldToScan() {
        if (phase == ScanPhase.COMPLETED || phase == ScanPhase.IDENTIFYING || isPressingScan) return
        if (!checkSetup()) return

        if (!hasCameraPerm || cameraUnavailable || previewViewRef == null) {
            showTempBanner(if (isChinese) "相机未就绪，请从相册选择照片" else "Camera unavailable. Choose a photo instead.")
            return
        }
        errorBanner = null
        scanId++
        val start = SystemClock.elapsedRealtime()
        scanStartedAt = start
        confirmed = false
        isPressingScan = true
        phase = ScanPhase.ACQUIRED
        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)

        holdJob?.cancel()
        holdJob = scope.launch {
            delay(100L)
            if (!isPressingScan || phase != ScanPhase.ACQUIRED) return@launch
            val frame = previewViewRef?.bitmap ?: run {
                isPressingScan = false
                phase = ScanPhase.AIMING
                showTempBanner(if (isChinese) "相机未就绪，请重试" else "Camera is starting. Try again.")
                return@launch
            }
            val contour = async(Dispatchers.Default) {
                VehicleContourExtractor.extractContourWithSegmenter(context, frame)
            }
            delay(350L)
            if (!isPressingScan || phase != ScanPhase.ACQUIRED) return@launch
            isPressingScan = false
            launchIdentification(
                startedAt = start,
                onLock = { confirmed = true },
                context = context,
                frame = frame,
                precomputedContour = contour,
                isChinese = isChinese,
                settings = settings,
                currency = currency,
                soundEngine = soundEngine,
                historyStore = historyStore,
                scope = scope,
                onPhase = { phase = it },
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
            soundEngine.stopScanningLoop()
            phase = ScanPhase.AIMING
        }
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
    ) {
        val isLandscape = maxWidth > maxHeight

        // 1. Live CameraX preview OR Frozen still OR studio car fallback
        val still = frozenBitmap
        if (still != null) {
            val image = still.asImageBitmap()
            // A landscape photo should keep both ends of the car in portrait orientation.
            if (Build.VERSION.SDK_INT >= 31 && (still.width > still.height) != isLandscape) {
                Image(image, contentDescription = null, contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize().alpha(.32f).blur(32.dp))
            }
            Image(
                bitmap = image,
                contentDescription = null,
                contentScale = ContentScale.Fit,
                modifier = Modifier.fillMaxSize()
            )
        } else if (hasCameraPerm && !cameraUnavailable) {
            CameraXPreviewSurface(
                lifecycleOwner = lifecycleOwner,
                isLiveAnalysisActive = liveModelInstalled && !showSettingsSheet && !showHistorySheet &&
                    (phase == ScanPhase.AIMING || phase == ScanPhase.ACQUIRED),
                onLiveFrame = { uprightBmp ->
                    val seg = vehicleSegmenter.segmentLive384(context, uprightBmp)
                    if (uprightBmp.isRecycled.not()) {
                        uprightBmp.recycle()
                    }
                    scope.launch(Dispatchers.Main.immediate) {
                        if (showSettingsSheet || showHistorySheet || (phase != ScanPhase.AIMING && phase != ScanPhase.ACQUIRED)) return@launch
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

        // Keep the animation clock across the live-to-still handoff. An imported
        // photo or history item never borrows a mask from the camera.
        if (phase != ScanPhase.AIMING) key(scanId) {
            val frame = frozenBitmap
            VehicleScanOverlay(
                maskBitmap = if (frame == null) liveMask else frozenMask,
                imageWidth = frame?.width ?: liveImgW,
                imageHeight = frame?.height ?: liveImgH,
                normalizedBox = frozenBox ?: liveBox,
                startedAt = scanStartedAt,
                completed = phase == ScanPhase.COMPLETED,
                fit = frame != null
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
            confirmed = confirmed,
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
                    if (checkSetup()) photoPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                },
                onShare = if (phase == ScanPhase.COMPLETED && activeResult != null && frozenBitmap != null) {
                    {
                        val result = activeResult
                        val frame = frozenBitmap
                        if (result != null && frame != null) {
                            shareCompositePhoto(context, frame, frozenMask, VehicleDossier(result, logoStyle, isChinese, showSpecs))
                        }
                    }
                } else null,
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
                        specs = showSpecs,
                        allowRemoteLogo = settings.backendMode != ScannerBackendMode.OFFLINE,
                        onPage = { showSpecs = it },
                        onBack = { resetToAiming() }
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
                soundEngine.stopScanningLoop()
                holdJob?.cancel()
                identifyJob?.cancel()
                isPressingScan = false
                scanId++
                confirmed = false
                scanStartedAt = null
                val fullBmp = historyStore.loadBitmap(item.imageFilename) ?: studioFallbackBitmap
                val mskBmp = historyStore.loadBitmap(item.maskFilename)
                frozenBitmap = fullBmp
                frozenMask = mskBmp
                frozenBox = item.normalizedBox
                activeResult = item
                phase = ScanPhase.COMPLETED
            }
        )
    }

    if (showSettingsSheet) {
        ScannerSettingsSheet(
            isChinese = isChinese,
            settings = settings,
            initialEndpoint = settings.customEndpoint,
            initialSfx = sfxEnabled,
            initialCurrency = currency,
            initialLogoStyle = logoStyle,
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
    startedAt: Long,
    onLock: () -> Unit,
    context: android.content.Context,
    frame: Bitmap,
    precomputedContour: Deferred<ExtractedVehicleContour>?,
    isChinese: Boolean,
    settings: ScannerSettingsStore,
    currency: ScannerCurrency,
    soundEngine: ScannerSoundEngine,
    historyStore: VehicleScanHistoryStore,
    scope: kotlinx.coroutines.CoroutineScope,
    onPhase: (ScanPhase) -> Unit,
    onFrozen: (Bitmap?, Bitmap?, NormalizedBox?) -> Unit,
    onResult: (VehicleScanResult) -> Unit,
    onError: (String) -> Unit,
    onIdentifyJob: (Job) -> Unit
) {
    val offline = settings.backendMode == ScannerBackendMode.OFFLINE
    onPhase(ScanPhase.IDENTIFYING)
    if (precomputedContour == null) onFrozen(frame, null, null)

    val job = scope.launch {
        val contour = precomputedContour?.await() ?: withContext(Dispatchers.Default) {
            VehicleContourExtractor.extractContourWithSegmenter(context, frame)
        }
        onFrozen(frame, contour.maskBitmap, contour.normalizedBox)
        val lockAt = VehicleScanTiming.lockAt(startedAt, SystemClock.elapsedRealtime())

        val outcome = if (offline) {
            vehicleSegmenter.identify(context.applicationContext, contour, isChinese)
        } else VehicleIdentifierService.identifyVehicle(
            jpegBytes = contour.uploadJpegBytes,
            settings = settings,
            isChinese = isChinese,
            currency = currency
        )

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
                delay(lockAt - SystemClock.elapsedRealtime())
                onLock()
                soundEngine.playLockConfirm(settings.soundEffectsEnabled)
                delay(VehicleScanTiming.CARD_MS)
                onResult(savedDeferred)
                onPhase(ScanPhase.COMPLETED)
            }
            is VehicleIdentificationOutcome.NotAVehicle -> {
                soundEngine.playScanError(settings.soundEffectsEnabled)
                onFrozen(null, null, null)
                onPhase(ScanPhase.AIMING)
                onError(outcome.reason)
            }
            VehicleIdentificationOutcome.NeedsBackendConfiguration -> {
                soundEngine.playScanError(settings.soundEffectsEnabled)
                onFrozen(null, null, null)
                onPhase(ScanPhase.AIMING)
                onError(when {
                    offline -> if (isChinese) "请先在设置中下载离线识车模型" else "Download an offline model in settings first."
                    else -> if (isChinese) "请先选择识车方式" else "Set up vehicle recognition first."
                })
            }
            is VehicleIdentificationOutcome.Failed -> {
                soundEngine.playScanError(settings.soundEffectsEnabled)
                onFrozen(null, null, null)
                onPhase(ScanPhase.AIMING)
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
                    *listOfNotNull(preview, capture, analysis).toTypedArray()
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
private fun FocusBracketReticleOverlay(
    phase: ScanPhase,
    hasTarget: Boolean,
    confirmed: Boolean,
    modifier: Modifier = Modifier
) {
    val isCompleted = confirmed || phase == ScanPhase.COMPLETED
    val isScanning = !isCompleted && (phase == ScanPhase.ACQUIRED || phase == ScanPhase.IDENTIFYING)
    val fade = remember { Animatable(0f) }
    LaunchedEffect(confirmed) {
        if (confirmed) {
            delay(550L)
            fade.animateTo(1f, tween(280))
        } else fade.snapTo(0f)
    }
    val bracketAlpha = when {
        isScanning -> 0.96f
        isCompleted -> 0.12f
        hasTarget -> 0.86f
        else -> rememberInfiniteTransition(label = "reticle").animateFloat(
            initialValue = 0.44f, targetValue = 0.68f,
            animationSpec = infiniteRepeatable(tween(1550), RepeatMode.Reverse), label = "breath"
        ).value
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
        if (isScanning || (confirmed && fade.value < 1f)) {
            val spin by rememberInfiniteTransition(label = "petalSpin").animateFloat(
                initialValue = 0f, targetValue = 360f,
                animationSpec = infiniteRepeatable(tween(850, easing = LinearEasing), RepeatMode.Restart), label = "deg"
            )
            WAiNKPetalCanvas(
                color = Color.White.copy(alpha = 0.96f),
                rotationDeg = spin,
                modifier = Modifier.size(28.dp).graphicsLayer {
                    alpha = 1f - fade.value
                    scaleX = if (confirmed) 1.12f + 0.18f * fade.value else 1f
                    scaleY = scaleX
                }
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
    onShare: (() -> Unit)?,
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
        if (onShare != null) ShareCircleButton(onClick = onShare)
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
private fun ShareCircleButton(onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .size(34.dp)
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

private fun shareCompositePhoto(
    context: android.content.Context,
    frame: Bitmap,
    mask: Bitmap?,
    card: VehicleDossier
) {
    val targetW = 1080
    val targetH = (targetW.toFloat() * frame.height / max(1, frame.width)).toInt().coerceIn(1, 3240)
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

    val width = minOf(targetW * (if (targetW > targetH) 0.30f else 0.68f), (targetH - 48).coerceAtLeast(0) / 0.778f)
    c.translate(targetW - width - 32f, targetH - width * 0.778f - 32f)
    card.draw(c, width)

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
                                Text(if (item.offline) (if (isChinese) "离线推测" else "Offline match") + " · " + item.years
                                    else "${item.accessStatus} • ${item.estimatedPrice}", color = LeonidaTheme.mutedIvory, fontSize = 11.5.sp)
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
    initialEndpoint: String,
    initialSfx: Boolean,
    initialCurrency: ScannerCurrency,
    initialLogoStyle: ScannerLogoStyle,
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
    val modelScope = rememberCoroutineScope()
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

            val segmenter = vehicleSegmenter
            val models = segmenter.uiState.collectAsState().value
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(Color.White.copy(alpha = 0.07f))
                    .padding(12.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Text(
                    text = if (isChinese) "车型识别" else "Vehicle recognition",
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
                } else if (mode == ScannerBackendMode.VISION_API) {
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
                val offline = mode == ScannerBackendMode.OFFLINE
                val explanation = when {
                    !offline -> if (isChinese) "压缩照片会发给你设置的服务商。" else "Compressed photos go to the service you configure."
                    models.offlineReady -> if (isChinese) "已就绪 · 照片只在本机处理。结果包含参考年份和备选车型。" else "Ready · Photos stay on this device. Results include years and alternatives."
                    VehicleModel.B4 in models.installed -> if (isChinese) "还需要 YOLO 384、640 或 SigLIP 中的一个来检测车辆。" else "Add YOLO 384, 640 or SigLIP to detect vehicles."
                    else -> if (isChinese) "只装一个选 SigLIP。也可以选 EfficientNet-B4 搭配任一 YOLO 模型。" else "Use SigLIP alone, or pair EfficientNet-B4 with either YOLO model."
                }
                Text(explanation, color = if (offline && models.offlineReady) LeonidaTheme.aquaTeal else LeonidaTheme.mutedIvory,
                    fontSize = 12.sp, lineHeight = 16.sp)
            }

            Column(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp))
                    .background(Color.White.copy(alpha = .08f)).padding(12.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text(if (isChinese) "本机模型" else "On-device models", fontSize = 13.sp,
                    fontWeight = FontWeight.Bold, color = LeonidaTheme.warmIvory)
                val state = models
                LaunchedEffect(segmenter) { segmenter.refreshState(context.applicationContext) }
                val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
                    if (uris.isNotEmpty()) modelScope.launch {
                        segmenter.importModels(context.applicationContext, uris, isChinese)
                    }
                }
                Text(if (isChinese) "点击下载，完成后自动安装。只装一款识车模型可先选 SigLIP；两款同时安装时会合并排序。" else "Tap Download to install automatically. Start with SigLIP, or install both classifiers for combined ranking.",
                    color = LeonidaTheme.mutedIvory, fontSize = 12.sp)
                for (model in VehicleModel.entries) {
                    if (model == VehicleModel.SIGLIP || model == VehicleModel.LIVE) {
                        Text(if (model.classifier) (if (isChinese) "离线识车" else "Offline recognition")
                            else (if (isChinese) "车身分割 · 384 实时对焦 / 640 照片" else "Outlines · 384 live / 640 photos"),
                            fontSize = 11.sp, fontWeight = FontWeight.Bold, color = LeonidaTheme.aquaTeal)
                    }
                    val installed = model in state.installed
                    val transfer = state.download?.takeIf { it.model == model }
                    val canChange = !state.busy && state.download == null
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                            Text(model.title, color = LeonidaTheme.warmIvory, fontSize = 13.sp)
                            Text(String.format(java.util.Locale.US, "%.1f MB", model.asset.bytes / 1_000_000.0) + " · " + when {
                                installed -> if (isChinese) "已安装" else "Installed"
                                transfer?.installing == true -> if (isChinese) "正在安装…" else "Installing…"
                                transfer != null -> if (isChinese) "正在下载" else "Downloading"
                                else -> if (isChinese) "未安装" else "Not installed"
                            }, color = if (installed) LeonidaTheme.aquaTeal else LeonidaTheme.mutedIvory, fontSize = 11.sp)
                        }
                        if (installed) Text(if (isChinese) "移除" else "Remove", color = LeonidaTheme.coralPink.copy(alpha = if (canChange) 1f else .45f),
                            modifier = Modifier.clickable(enabled = canChange) {
                                modelScope.launch { segmenter.removeModel(context.applicationContext, model, isChinese) }
                            }.padding(10.dp), fontSize = 13.sp)
                        else if (transfer != null) {
                            if (!transfer.installing) Text(if (isChinese) "取消" else "Cancel", color = LeonidaTheme.coralPink,
                                modifier = Modifier.clickable { segmenter.cancelDownload() }.padding(10.dp), fontSize = 13.sp)
                        } else Text(if (isChinese) "下载" else "Download", color = LeonidaTheme.aquaTeal.copy(alpha = if (canChange) 1f else .45f),
                            modifier = Modifier.clickable(enabled = canChange) {
                                segmenter.downloadModel(context.applicationContext, model, isChinese)
                            }.padding(10.dp), fontSize = 13.sp, fontWeight = FontWeight.Bold)
                    }
                    if (transfer != null) {
                        LinearProgressIndicator(progress = { transfer.progress }, modifier = Modifier.fillMaxWidth(),
                            color = LeonidaTheme.aquaTeal, trackColor = Color.White.copy(alpha = .1f))
                        Text(if (transfer.installing) {
                            if (isChinese) "已下载，正在校验并安装…" else "Downloaded. Verifying and installing…"
                        } else String.format(java.util.Locale.US, "%.1f / %.1f MB · %d%%", transfer.received / 1_000_000.0,
                            model.asset.bytes / 1_000_000.0, (transfer.progress * 100).toInt()),
                            color = LeonidaTheme.mutedIvory, fontSize = 11.sp)
                    }
                }
                Text(if (isChinese) "从 GitHub 仓库下载，会使用网络流量。离开设置页会继续下载，退出应用后可重试。" else "Downloads from GitHub use network data. Downloads continue after closing settings. If the app exits, tap Download again.",
                    color = LeonidaTheme.mutedIvory, fontSize = 11.sp)
                Text(when {
                    state.busy -> if (isChinese) "正在校验模型…" else "Checking models…"
                    else -> if (isChinese) "从文件导入 .onnx" else "Import .onnx files"
                }, color = LeonidaTheme.aquaTeal, fontSize = 14.sp, fontWeight = FontWeight.Bold,
                    modifier = Modifier.clickable(enabled = !state.busy && state.download == null) { picker.launch(arrayOf("*/*")) }.padding(vertical = 10.dp))
                state.statusMessage?.let { Text(it, color = LeonidaTheme.warmIvory, fontSize = 12.sp) }
                Text(if (isChinese) "模型来源与许可 ↗" else "Model sources and licenses ↗",
                    color = LeonidaTheme.aquaTeal, fontSize = 13.sp,
                    modifier = Modifier.clickable {
                        runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(VehicleModelAsset.RELEASE_URL + "MODEL-NOTICES.txt"))) }
                    }.padding(vertical = 9.dp))
                val oldFiles = remember {
                    VehicleModel.entries.filter { !it.classifier }.map { File(context.filesDir, "models/${it.filename}") }
                }
                var hasOldFiles by remember { mutableStateOf(oldFiles.any { it.isFile }) }
                if (hasOldFiles) {
                    Text(if (isChinese) "移除未使用的本机模型" else "Remove unused on-device models",
                        color = LeonidaTheme.coralPink, modifier = Modifier.clickable {
                            oldFiles.filter { it.isFile }.forEach { it.delete() }
                            hasOldFiles = oldFiles.any { it.isFile }
                        }.padding(vertical = 10.dp))
                }
            }
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Text(if (isChinese) "扫描与解锁音效" else "Scanner SFX", color = LeonidaTheme.warmIvory, fontSize = 13.5.sp)
                Switch(checked = sfx, onCheckedChange = { sfx = it }, colors = SwitchDefaults.colors(checkedTrackColor = LeonidaTheme.coralPink))
            }
            if (mode != ScannerBackendMode.OFFLINE) {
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
                Text(if (isChinese) "原厂标志按品牌从 GitHub 加载，恶搞标志在本机绘制。" else "Original logos load by make from GitHub. Parody logos are local.",
                    color = Color.White.copy(alpha = .65f), fontSize = 11.sp)
            }
            val canSave = !models.busy && (mode != ScannerBackendMode.OFFLINE || models.offlineReady)
            Text(
                text = if (isChinese) "保存设置" else "Save Settings",
                color = Color.White,
                fontWeight = FontWeight.Bold,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(50))
                    .background(LeonidaTheme.coralPink.copy(alpha = if (canSave) 1f else .38f))
                    .clickable(enabled = canSave) {
                        onSave(mode, endpoint, workerToken, visionEndpoint, visionKey, visionModel, visionPrompt, sfx, cur, style)
                    }
                    .padding(vertical = 10.dp)
            )
            Spacer(Modifier.height(14.dp))
        }
    }
}
