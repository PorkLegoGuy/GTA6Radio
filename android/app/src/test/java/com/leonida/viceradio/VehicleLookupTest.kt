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
    @Test fun flatFrameHasNoContour() {
        val (pixels, _) = VehicleContourExtractor.computeContourAlphaGrid(IntArray(160 * 120) { 0xff222222.toInt() }, 160, 120)
        assertTrue(pixels.all { it ushr 24 == 0 })
    }
}
