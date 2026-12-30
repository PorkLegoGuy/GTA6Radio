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

data class SegmenterUiState(
    val installed: Set<Int> = emptySet(),
    val busy: Boolean = false,
    val statusMessage: String? = null
)

internal interface VehicleSegmenter {
    val uiState: StateFlow<SegmenterUiState>
    suspend fun refreshState(context: Context)
    fun segmentLive384(context: Context, bitmap: Bitmap): VehicleSegmentation?
    fun segmentStill(context: Context, bitmap: Bitmap): VehicleSegmentation?
    suspend fun importModels(context: Context, uris: List<Uri>, isChinese: Boolean)
    suspend fun removeModel(context: Context, size: Int, isChinese: Boolean)
}
