package com.leonida.viceradio.scanner

import androidx.compose.ui.geometry.Size
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.hypot

class VehicleScanOverlayTest {
    @Test
    fun offCenterRevealCoversVisibleCarAfterAspectFill() {
        val scan = VehicleScanGeometry(NormalizedBox(0.55f, 0.2f, 0.4f, 0.6f), 800, 400, Size(300f, 400f))
        assertEquals(209.8f, scan.origin.x, 0.01f)
        assertEquals(228.8f, scan.origin.y, 0.01f)
        assertEquals(300f, scan.bounds.right, 0.01f)
        assertEquals(0f, scan.radius(0f), 0f)
        assertEquals(scan.reach / 2, scan.radius(0.5f), 0.01f)
        assertTrue(scan.radius(1f) > hypot(110f, 120f))
    }

    @Test
    fun galleryPhotoAndMaskFitTheSamePortraitViewport() {
        val scan = VehicleScanGeometry(NormalizedBox(0.1f, 0.2f, 0.8f, 0.6f), 800, 400, Size(300f, 600f), fit = true)
        assertEquals(225f, scan.imageRect.top, 0.01f)
        assertEquals(375f, scan.imageRect.bottom, 0.01f)
        assertEquals(30f, scan.bounds.left, 0.01f)
        assertEquals(270f, scan.bounds.right, 0.01f)
        assertEquals(255f, scan.bounds.top, 0.01f)
        assertEquals(345f, scan.bounds.bottom, 0.01f)
    }

    @Test
    fun landscapeSweepStartsOnNearFlankAndNeverReverses() {
        val scan = VehicleScanGeometry(NormalizedBox(0.1f, 0.1f, 0.8f, 0.8f), 300, 600, Size(600f, 300f))
        assertEquals(218.4f, scan.origin.x, 0.01f)
        assertEquals(186f, scan.origin.y, 0.01f)
        assertEquals(300f, scan.bounds.height, 0.01f)
        val radii = (-1..101).map { scan.radius(it / 100f) }
        assertTrue(radii.zipWithNext().all { (a, b) -> b >= a && b <= scan.reach })
        assertEquals(scan.reach, radii.last(), 0f)
    }

    @Test
    fun lateContoursAndSlowResultsKeepTheirFullDisplayWindow() {
        assertEquals(830L, VehicleScanTiming.lockAt(0, 200))
        assertEquals(1130L, VehicleScanTiming.lockAt(0, 700))
        assertEquals(2460L, VehicleScanTiming.fadeAt(0, 930))
        assertEquals(12400L, VehicleScanTiming.fadeAt(0, 12000))
    }

    @Test
    fun recordedLoopHasFourFullPeriodsAndQuietSeam() {
        val loop = ScannerSoundEngine.makeLoop(ByteArray(29415 * 2) { 42 }, recorded = true)
        assertEquals(4 * 6566 * 2, loop.size)
        assertTrue(loop.take(2).all { it.toInt() == 0 })
        assertTrue(loop.takeLast(2).all { it.toInt() == 0 })
        assertEquals(42, loop[300].toInt())
        assertEquals(4000, ScannerSoundEngine.makeLoop(ByteArray(4000), recorded = false).size)
    }
}
