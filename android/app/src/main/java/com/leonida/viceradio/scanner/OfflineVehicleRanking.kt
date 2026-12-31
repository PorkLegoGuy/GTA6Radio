package com.leonida.viceradio.scanner

import org.json.JSONArray
import kotlin.math.exp

/** SigLIP exports 2,542 scaled vehicle logits followed by 12 vehicle and 37 background prompts. */
internal class OfflineVehicleRanking(private val combined: Boolean) {
    internal data class Guess(val make: String, val model: String, val year: String)
    private data class Vote(var best: Guess, var peak: Double, var total: Double = 0.0)
    private val votes = mutableMapOf<String, Vote>()

    fun add(kind: VehicleModel, labels: JSONArray, scores: FloatArray, detected: Boolean): Boolean {
        val n = kind.classes
        require(n > 0 && labels.length() == n && scores.all { it.isFinite() })
        require(scores.size == n + if (kind == VehicleModel.SIGLIP) 49 else 0)
        if (kind == VehicleModel.SIGLIP && !detected && !matchesVehicle(scores, n)) return false
        val peak = (0 until n).maxOf { scores[it] }
        val weight = if (!combined) 1.0 else if (kind == VehicleModel.SIGLIP) .70 else .30
        val weights = DoubleArray(n) { exp((scores[it] - peak).toDouble()) }
        val factor = weight / weights.sum()
        for (i in weights.indices) {
            val score = weights[i] * factor
            if (score <= 1e-6) continue
            val fields = labels.getJSONArray(i)
            val guess = Guess(fields.getString(0), fields.getString(1), fields.getString(2))
            val key = listOf(guess.make, guess.model).joinToString("/") { it.uppercase().filter(Char::isLetterOrDigit) }
            val value = votes.getOrPut(key) { Vote(guess, score) }
            if (score > value.peak) { value.peak = score; value.best = guess }
            value.total += score
        }
        return true
    }

    fun best(): List<Guess> {
        val top = votes.values.sortedByDescending { it.total }.take(3)
        return if (top.isEmpty() || top.first().total < .05) emptyList() else top.map { it.best }
    }

    companion object {
        fun matchesVehicle(scores: FloatArray, offset: Int): Boolean {
            require(scores.size == offset + 49)
            val vehicle = (offset until offset + 12).maxOf { scores[it] }
            val background = (offset + 12 until scores.size).maxOf { scores[it] }
            return vehicle - background >= 2f
        }
    }
}
