package com.leonida.viceradio.scanner

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class VehicleGameValuesTest {
    @Test fun sameScaleAndRoundingAsIOS() {
        listOf("¥140,000", "￥14万元", "NT$600,000", "TWD 600000", "USD 20000.00", "14萬", "$20,000").forEach {
            assertEquals(it, VehicleGameValues(1200, 4000), VehicleGameValues.from(it))
        }
        assertEquals(VehicleGameValues(7500, 32500), VehicleGameValues.from("¥1,400,000"))
        assertEquals(VehicleGameValues(25000, 100000), VehicleGameValues.from("$10,000,000"))
        assertEquals("$32,500", VehicleGameValues.display(32500))
    }

    @Test fun missingEstimatesAndPriceRangesNeverProduceFakeAmounts() {
        listOf("", "—", "$0", "2005", "¥-22", "¥12-15万", "$10,000–$12,000", "$1,2", "EUR 20000").forEach {
            assertNull(it, VehicleGameValues.from(it))
        }
        val missing = VehicleIdentifierService.decodeScanOutcome("""{"mk":"FORD"}""") as VehicleDecodeOutcome.Vehicle
        assertEquals("—", missing.result.estimatedPrice)
        val numeric = VehicleIdentifierService.decodeScanOutcome("""{"mk":"BMW","pr":20000}""",
            currency = ScannerCurrency.USD) as VehicleDecodeOutcome.Vehicle
        assertEquals("$20000", numeric.result.estimatedPrice)
    }
}
