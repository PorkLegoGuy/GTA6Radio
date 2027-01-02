package com.leonida.viceradio

import android.net.Uri
import android.test.InstrumentationTestCase
import com.leonida.viceradio.scanner.VehicleModel
import com.leonida.viceradio.scanner.vehicleSegmenter
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import java.io.File

/** Explicit network regression. Existing installed model contents are restored after this test. */
@Suppress("DEPRECATION")
class ModelDownloadIntegrationTest : InstrumentationTestCase() {
    fun testCancelImmediatelyThenDownloadAndInstallLiveModel() = runBlocking {
        val context = instrumentation.targetContext
        val model = VehicleModel.LIVE
        val installed = File(context.noBackupFilesDir, "vehicle-seg-v1/" + model.filename)
        val backup = File.createTempFile("model-backup-", ".onnx", context.cacheDir)
        val hadInstalled = installed.isFile
        if (hadInstalled) installed.copyTo(backup, overwrite = true)
        try {
            vehicleSegmenter.refreshState(context)
            vehicleSegmenter.removeModel(context, model, false)
            assertFalse(model in vehicleSegmenter.uiState.value.installed)
            repeat(10) {
                vehicleSegmenter.downloadModel(context, model, false)
                vehicleSegmenter.cancelDownload()
                withTimeout(30_000) { while (vehicleSegmenter.uiState.value.download != null) delay(30) }
                assertFalse(model in vehicleSegmenter.uiState.value.installed)
                assertFalse(installed.exists())
            }
            // A second start is ignored while the first is active.
            vehicleSegmenter.downloadModel(context, model, false)
            vehicleSegmenter.downloadModel(context, model, false)
            withTimeout(180_000) { while (vehicleSegmenter.uiState.value.download != null) delay(100) }
            val state = vehicleSegmenter.uiState.value
            assertTrue("Download/install failed. " + state.statusMessage, model in state.installed)
            assertTrue(installed.isFile && installed.length() == 3_295_803L)
            assertFalse(installed.parentFile!!.listFiles().orEmpty().any { it.name.startsWith("download-") && it.name.endsWith(".part") })
        } finally {
            vehicleSegmenter.cancelDownload()
            withTimeout(30_000) { while (vehicleSegmenter.uiState.value.download != null) delay(50) }
            if (hadInstalled) vehicleSegmenter.importModels(context, listOf(Uri.fromFile(backup)), false)
            else vehicleSegmenter.removeModel(context, model, false)
            backup.delete()
        }
    }
}
