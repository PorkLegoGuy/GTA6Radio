package com.leonida.viceradio

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.test.InstrumentationTestCase
import com.leonida.viceradio.scanner.ScannerBackendMode
import com.leonida.viceradio.scanner.ScannerCurrency
import com.leonida.viceradio.scanner.ScannerSettingsStore
import com.leonida.viceradio.scanner.VehicleIdentificationOutcome
import com.leonida.viceradio.scanner.VehicleIdentifierService
import com.leonida.viceradio.scanner.VehicleRemoteLogo
import kotlinx.coroutines.runBlocking
import java.io.ByteArrayOutputStream

/**
 * Run with the fixture server on host port 8765 and `adb reverse tcp:8765 tcp:8765`.
 * The server handles POST /{success,no-car,unavailable}/api/v2/identify.
 */
@Suppress("DEPRECATION")
class WorkerScannerIntegrationTest : InstrumentationTestCase() {
    private lateinit var settings: ScannerSettingsStore
    private lateinit var jpegBytes: ByteArray

    override fun setUp() {
        super.setUp()
        // The test APK has its own preferences, so app settings survive the run.
        instrumentation.context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
            .edit().clear().commit()
        settings = ScannerSettingsStore(instrumentation.context).apply {
            backendMode = ScannerBackendMode.WORKER
            workerAuthToken = "worker-regression-token"
        }
        jpegBytes = bitmapBytes(4, 4, Bitmap.CompressFormat.JPEG)
    }

    override fun tearDown() {
        try {
            instrumentation.context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
                .edit().clear().commit()
        } finally {
            super.tearDown()
        }
    }

    fun testWorkerSuccessReturnsVehicleWithoutCrash() {
        val outcome = runBlocking { scan("success") }
        assertTrue("Expected a vehicle, received $outcome", outcome is VehicleIdentificationOutcome.Identified)
        val vehicle = (outcome as VehicleIdentificationOutcome.Identified).result
        assertEquals("BMW", vehicle.make)
        assertEquals("M3", vehicle.model)
        assertEquals("G80", vehicle.chassisCode)
        assertEquals("2021-2026", vehicle.years)
        assertFalse("Lit lamps should mark the vehicle unlocked", vehicle.isLockedStatus)
        assertEquals("$85,000", vehicle.estimatedPrice)
        assertTrue(vehicle.isAIIdentified)
    }

    fun testWorkerNoCarReturnsReasonWithoutCrash() {
        val outcome = runBlocking { scan("no-car") }
        assertTrue("Expected no vehicle, received $outcome", outcome is VehicleIdentificationOutcome.NotAVehicle)
        assertEquals("No vehicle detected.", (outcome as VehicleIdentificationOutcome.NotAVehicle).reason)
    }

    fun testWorkerHttp503ReturnsFailureWithoutCrash() {
        val outcome = runBlocking { scan("unavailable") }
        assertTrue("Expected a handled HTTP error, received $outcome", outcome is VehicleIdentificationOutcome.Failed)
        assertEquals(
            "Scanner temporarily unavailable.",
            (outcome as VehicleIdentificationOutcome.Failed).message
        )
    }

    fun testRemoteLogoSamplingDecodesPngWithPositiveSampleSize() {
        // Exercise Android's actual decoder defaults and the production sampling helper.
        val bytes = bitmapBytes(2048, 1024, Bitmap.CompressFormat.PNG)
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        assertEquals("image/png", options.outMimeType)
        assertEquals(2048, options.outWidth)
        assertEquals(1024, options.outHeight)
        options.inSampleSize = VehicleRemoteLogo.sampleSize(options.outWidth, options.outHeight)
        assertEquals(8, options.inSampleSize)
        options.inJustDecodeBounds = false
        val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        assertNotNull("A valid logo should decode successfully", decoded)
        val bitmap = requireNotNull(decoded)
        try {
            assertEquals(256, bitmap.width)
            assertEquals(128, bitmap.height)
            assertTrue(maxOf(bitmap.width, bitmap.height) <= 384)
        } finally {
            bitmap.recycle()
        }
        assertEquals(1, VehicleRemoteLogo.sampleSize(1, 1))
        assertEquals(1, VehicleRemoteLogo.sampleSize(384, 384))
        assertEquals(2, VehicleRemoteLogo.sampleSize(385, 128))
        assertEquals(16, VehicleRemoteLogo.sampleSize(4096, 4096))
    }

    private suspend fun scan(case: String): VehicleIdentificationOutcome {
        settings.customEndpoint = "http://127.0.0.1:8765/$case"
        assertEquals("http://127.0.0.1:8765/$case/api/v2/identify", settings.effectiveWorkerEndpoint)
        return VehicleIdentifierService.identifyVehicle(
            jpegBytes = jpegBytes,
            settings = settings,
            isChinese = false,
            currency = ScannerCurrency.USD
        )
    }

    private fun bitmapBytes(width: Int, height: Int, format: Bitmap.CompressFormat): ByteArray {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        return try {
            bitmap.eraseColor(Color.BLUE)
            ByteArrayOutputStream().use { output ->
                assertTrue(bitmap.compress(format, 90, output))
                output.toByteArray()
            }
        } finally {
            bitmap.recycle()
        }
    }

    private companion object {
        const val PREFERENCES = "vice_scanner_prefs"
    }
}
