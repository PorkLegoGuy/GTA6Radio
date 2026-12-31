package com.leonida.viceradio.scanner

import org.junit.Assert.*
import org.junit.Test
import java.io.File

class VehicleLookupTest {
    @Test fun onlyAllowlistedRealLogosCanLoad() {
        val file = File("../../GTA6Radio/Resources/VehicleLogos/vehicle-makes.txt")
        val makes = file.useLines { VehicleRemoteLogo.catalog(it) }
        assertEquals("li-auto", VehicleRemoteLogo.slug("理想", ScannerLogoStyle.REAL, makes))
        assertEquals("mercedes-benz", VehicleRemoteLogo.slug("Benz", ScannerLogoStyle.REAL, makes))
        assertNull(VehicleRemoteLogo.slug("BMW", ScannerLogoStyle.GTA_PARODY, makes))
        assertNull(VehicleRemoteLogo.slug("unknown.example/test", ScannerLogoStyle.REAL, makes))
    }
    @Test fun onlineLogoDecodeAlwaysUsesPositiveSampling() {
        for ((width, height) in listOf(1 to 1, 256 to 256, 384 to 1, 512 to 512, 1920 to 1080, 4096 to 4096)) {
            val sample = VehicleRemoteLogo.sampleSize(width, height)
            assertTrue("BitmapFactory sampling must be positive", sample >= 1)
            assertEquals("Sampling must be a power of two", 0, sample and (sample - 1))
            assertTrue("Decoded logo must stay bounded", maxOf(width, height) / sample <= 384)
        }
        assertEquals(1, VehicleRemoteLogo.sampleSize(256, 256))
        assertEquals(2, VehicleRemoteLogo.sampleSize(512, 512))
        assertEquals(16, VehicleRemoteLogo.sampleSize(4096, 4096))
    }

    @Test fun flatFrameHasNoContour() {
        val (pixels, _) = VehicleContourExtractor.computeContourAlphaGrid(IntArray(160 * 120) { 0xff222222.toInt() }, 160, 120)
        assertTrue(pixels.all { it ushr 24 == 0 })
    }
}
