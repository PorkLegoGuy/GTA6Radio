package com.leonida.viceradio.scanner

import org.json.JSONArray
import org.junit.Assert.*
import org.junit.Test

class OfflineVehicleRankingTest {
    @Test fun requiresVehicleGate() {
        fun ready(vararg models: VehicleModel) = SegmenterUiState(models.toSet()).offlineReady
        assertFalse(ready())
        assertFalse(ready(VehicleModel.LIVE, VehicleModel.STILL))
        assertFalse(ready(VehicleModel.B4))
        assertTrue(ready(VehicleModel.SIGLIP))
        assertTrue(ready(VehicleModel.B4, VehicleModel.LIVE))
        assertTrue(ready(VehicleModel.B4, VehicleModel.STILL))
        assertTrue(ready(VehicleModel.B4, VehicleModel.SIGLIP))
        assertEquals(ScannerBackendMode.OFFLINE, ScannerBackendMode.fromCode("offline"))
    }

    @Test fun backgroundIsRejectedBeforeRanking() {
        val scores = FloatArray(49)
        scores[12] = 5f
        scores[0] = 6.99f
        assertFalse(OfflineVehicleRanking.matchesVehicle(scores, 0))
        scores[11] = 7f
        assertTrue(OfflineVehicleRanking.matchesVehicle(scores, 0))
    }

    private fun labels(model: VehicleModel) = JSONArray().apply {
        repeat(model.classes) { i ->
            put(JSONArray(listOf("Test", if (i < 2) "Car" else "Model $i", (2000 + i).toString())))
        }
    }

    @Test fun aggregatesYearsAndMergesClassifiers() {
        val rank = OfflineVehicleRanking(true)
        val sig = VehicleModel.SIGLIP
        val b4 = VehicleModel.B4
        val raw = FloatArray(sig.classes + 49) { -30f }
        raw[0] = 2f; raw[1] = 2.1f; raw[2] = 2.3f; raw[sig.classes] = 50f
        assertTrue(rank.add(sig, labels(sig), raw, false))
        assertEquals("2001", rank.best().first().year)
        assertTrue(rank.add(b4, labels(b4), FloatArray(b4.classes) { if (it == 3) 1f else -30f }, true))
        assertEquals(listOf("Car", "Model 3", "Model 2"), rank.best().map { it.model })
    }

    @Test fun uncertainAndMalformedScoresCannotCreateResult() {
        val rank = OfflineVehicleRanking(false)
        val b4 = VehicleModel.B4
        val raw = FloatArray(b4.classes)
        rank.add(b4, labels(b4), raw, true)
        assertTrue(rank.best().isEmpty())
        raw[3] = Float.NaN
        assertThrows(IllegalArgumentException::class.java) { rank.add(b4, labels(b4), raw, true) }
    }
}
