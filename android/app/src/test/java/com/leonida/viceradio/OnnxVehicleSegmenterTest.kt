package com.leonida.viceradio.scanner

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OnnxVehicleSegmenterTest {

    @Test
    fun `letterbox math preserves aspect ratio and unmaps back cleanly`() {
        val info = OnnxVehicleSegmenter.makeLetterboxInfo(origWidth = 1080, origHeight = 1920, inputSize = 384)
        assertEquals(384f / 1920f, info.scale, 1e-4f)
        assertEquals(216f, info.scaledWidth, 0.5f)
        assertEquals(384f, info.scaledHeight, 0.5f)
        assertEquals(84f, info.padX, 0.5f)
        assertEquals(0f, info.padY, 0.5f)

        val (cx, cy) = OnnxVehicleSegmenter.unmapNormalizedPoint(192f, 192f, info)
        assertEquals(0.5f, cx, 1e-3f)
        assertEquals(0.5f, cy, 1e-3f)
    }

    @Test
    fun `coco vehicle filter accepts only car motorcycle bus truck`() {
        assertTrue(OnnxVehicleSegmenter.isCocoVehicleClass(2))
        assertTrue(OnnxVehicleSegmenter.isCocoVehicleClass(3))
        assertTrue(OnnxVehicleSegmenter.isCocoVehicleClass(5))
        assertTrue(OnnxVehicleSegmenter.isCocoVehicleClass(7))
        assertFalse(OnnxVehicleSegmenter.isCocoVehicleClass(0)) // person
        assertFalse(OnnxVehicleSegmenter.isCocoVehicleClass(66)) // keyboard
    }

    @Test
    fun `candidate ranking prioritizes vehicle inside center reticle`() {
        val centerCar = NormalizedBox(0.30f, 0.35f, 0.40f, 0.30f)
        val cornerCar = NormalizedBox(0.02f, 0.05f, 0.35f, 0.25f)
        val centerRank = OnnxVehicleSegmenter.rankVehicleCandidate(centerCar, 0.72f)
        val cornerRank = OnnxVehicleSegmenter.rankVehicleCandidate(cornerCar, 0.90f)
        assertTrue(centerRank > cornerRank)
    }
}
