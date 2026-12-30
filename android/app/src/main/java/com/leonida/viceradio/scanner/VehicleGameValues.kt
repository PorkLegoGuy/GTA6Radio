package com.leonida.viceradio.scanner

import java.util.Locale
import kotlin.math.roundToInt

/** Fictional HUD amounts. Keep the fixed scale and rounding in sync with iOS. */
internal data class VehicleGameValues(val resale: Int, val registration: Int) {
    companion object {
        private val units = mapOf("NT$" to 30, "TWD" to 30, "CNY" to 7, "RMB" to 7, "¥" to 7,
            "￥" to 7, "USD" to 1, "US$" to 1, "$" to 1)
        private val amount = Regex("""([0-9]+|[0-9]{1,3}(,[0-9]{3})+)(\.[0-9]+)?""")

        fun from(estimate: String): VehicleGameValues? {
            var text = estimate.uppercase().filterNot(Char::isWhitespace)
            val prefix = units.keys.firstOrNull { text.startsWith(it) }
            val unit = if (prefix != null) units.getValue(prefix)
                else if (text.lastOrNull() in listOf('元', '万', '萬')) 7 else return null
            text = text.removePrefix(prefix.orEmpty()).removeSuffix("元")
            val multiplier = if (text.endsWith('万') || text.endsWith('萬')) 10_000 else 1
            if (multiplier > 1) text = text.dropLast(1)
            if (!amount.matches(text)) return null
            val raw = text.replace(",", "").toDoubleOrNull()?.takeIf { it.isFinite() && it > 0 } ?: return null
            val value = (raw * multiplier / unit).coerceAtMost(2_000_000.0)
            val base = value.coerceAtMost(50_000.0)
            val mid = (value - 50_000).coerceIn(0.0, 150_000.0)
            val premium = (value - 200_000).coerceAtLeast(0.0)
            val sale = base * 0.06 + mid * 0.03 + premium * 0.01
            val fee = base * 0.20 + mid * 0.15 + premium * 0.06
            return VehicleGameValues(((sale / 50).roundToInt() * 50).coerceIn(50, 25_000),
                ((fee / 250).roundToInt() * 250).coerceIn(250, 100_000))
        }

        fun display(value: Int?) = value?.let { "$" + String.format(Locale.US, "%,d", it) } ?: "—"
    }
}
