package com.leonida.viceradio

import android.content.Context
import android.graphics.BitmapFactory
import android.net.Uri
import android.test.InstrumentationTestCase
import android.util.Log
import com.leonida.viceradio.scanner.VehicleContourExtractor
import com.leonida.viceradio.scanner.VehicleIdentificationOutcome
import com.leonida.viceradio.scanner.VehicleModel
import com.leonida.viceradio.scanner.vehicleSegmenter
import kotlinx.coroutines.runBlocking
import java.io.File

/**
 * The device fixture directory is targetContext.filesDir/regression-models.
 * Put the four release model files and the supplied vehicle photo, named scene.png, there.
 * Run each method separately around an APK replacement to check installed-model preservation.
 */
@Suppress("DEPRECATION")
class OfflineModelIntegrationTest : InstrumentationTestCase() {
    fun testImportAllModelsAndIdentifyScene() {
        val context = instrumentation.targetContext
        val fixtures = fixtureDirectory(context)
        val uris = VehicleModel.entries.map { model ->
            val source = File(fixtures, model.filename)
            assertTrue("Missing model fixture ${source.absolutePath}", source.isFile && source.length() > 0)
            Uri.fromFile(source)
        }

        runBlocking {
            vehicleSegmenter.refreshState(context)
            vehicleSegmenter.importModels(context, uris, false)
        }
        assertInstalledModels(context)
        assertSceneIdentifies(context)
        // Keep installed models so a subsequent APK replacement can verify persistence.
    }

    fun testIdentifySceneWithExistingModels() {
        val context = instrumentation.targetContext
        // This method intentionally never imports from the fixture model files.
        runBlocking { vehicleSegmenter.refreshState(context) }
        assertInstalledModels(context)
        assertSceneIdentifies(context)
    }

    private fun assertInstalledModels(context: Context) {
        val state = vehicleSegmenter.uiState.value
        assertFalse("Model import must have finished", state.busy)
        assertEquals("All four models must remain installed. ${state.statusMessage}", VehicleModel.entries.toSet(), state.installed)
        assertTrue("Installed classifiers must enable offline identification", state.offlineReady)
        for (model in VehicleModel.entries) {
            val installed = File(context.noBackupFilesDir, "vehicle-seg-v1/${model.filename}")
            assertTrue("Missing installed model ${installed.absolutePath}", installed.isFile && installed.length() > 0)
        }
        Log.i(TAG, "All four release models installed and offline identification ready")
    }

    private fun assertSceneIdentifies(context: Context) {
        val scene = File(fixtureDirectory(context), "scene.png")
        assertTrue("Missing vehicle photo ${scene.absolutePath}", scene.isFile && scene.length() > 0)
        val decoded = BitmapFactory.decodeFile(scene.absolutePath)
        assertNotNull("Vehicle photo must decode successfully", decoded)
        val bitmap = requireNotNull(decoded)
        try {
            // Exercise the separate live model as well as the still-image extraction path.
            val live = vehicleSegmenter.segmentLive384(context, bitmap)
            assertNotNull("Live YOLO must detect the vehicle in scene.png", live)
            requireNotNull(live).maskBitmap.recycle()

            val contour = VehicleContourExtractor.extractContourWithSegmenter(context, bitmap)
            try {
                assertTrue("Still-image YOLO must detect the vehicle in scene.png", contour.vehicleDetected)
                assertTrue("Extracted vehicle must provide an inference image", contour.uploadJpegBytes.isNotEmpty())
                val outcome = runBlocking { vehicleSegmenter.identify(context, contour, false) }
                assertTrue("Expected an offline vehicle result, received $outcome", outcome is VehicleIdentificationOutcome.Identified)
                val vehicle = (outcome as VehicleIdentificationOutcome.Identified).result
                assertTrue("Result must be marked offline", vehicle.offline)
                assertTrue("Result must include a make", vehicle.make.isNotBlank())
                assertFalse("Result must resolve a make", vehicle.make.equals("UNKNOWN", ignoreCase = true))
                assertTrue("Result must include a model", vehicle.model.isNotBlank())
                Log.i(TAG, "Offline scene result: ${vehicle.make} ${vehicle.model}, ${vehicle.years}")
            } finally {
                contour.maskBitmap.recycle()
            }
        } finally {
            bitmap.recycle()
        }
    }

    private fun fixtureDirectory(context: Context): File =
        File(context.filesDir, "regression-models")

    private companion object {
        const val TAG = "OfflineModelRegression"
    }
}
