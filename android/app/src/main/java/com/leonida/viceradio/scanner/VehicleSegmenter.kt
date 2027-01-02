package com.leonida.viceradio.scanner

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import kotlinx.coroutines.flow.StateFlow

data class VehicleSegmentation(
    val maskBitmap: Bitmap,
    val normalizedBox: NormalizedBox,
    val confidence: Float,
    val classId: Int,
    val imageWidth: Int,
    val imageHeight: Int
)

internal enum class VehicleModel(val title: String, val filename: String, val side: Int, val classes: Int = 0) {
    SIGLIP("SigLIP", "ViceRadio-Android-SigLIP-v1.onnx", 224, 2542),
    B4("EfficientNet-B4", "ViceRadio-Android-VehicleClassifier-v1.onnx", 380, 8949),
    LIVE("YOLO 384", "yolo11n_seg_384.onnx", 384),
    STILL("YOLO 640", "yolo11n_seg_640.onnx", 640);

    val classifier get() = classes > 0
}

internal data class SegmenterUiState(
    val installed: Set<VehicleModel> = emptySet(),
    val busy: Boolean = false,
    val statusMessage: String? = null,
    val download: VehicleModelDownload? = null
) {
    // B4 is a closed-set classifier. It needs a separate vehicle check to reject empty scenes.
    val offlineReady get() = VehicleModel.SIGLIP in installed ||
        (VehicleModel.B4 in installed && installed.any { !it.classifier })
}

internal interface VehicleSegmenter {
    val uiState: StateFlow<SegmenterUiState>
    fun downloadModel(context: Context, model: VehicleModel, isChinese: Boolean)
    fun cancelDownload()
    suspend fun refreshState(context: Context)
    fun segmentLive384(context: Context, bitmap: Bitmap): VehicleSegmentation?
    fun segmentStill(context: Context, bitmap: Bitmap): VehicleSegmentation?
    suspend fun identify(context: Context, contour: ExtractedVehicleContour, isChinese: Boolean): VehicleIdentificationOutcome
    suspend fun importModels(context: Context, uris: List<Uri>, isChinese: Boolean)
    suspend fun removeModel(context: Context, model: VehicleModel, isChinese: Boolean)
}
