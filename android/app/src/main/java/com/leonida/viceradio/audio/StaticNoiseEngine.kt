package com.leonida.viceradio.audio

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import kotlin.concurrent.thread
import kotlin.math.PI
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin

/**
 * Band-pass analog FM static burst & mechanical detent click ported 1:1 from iOS StaticNoiseGenerator.swift.
 */
class StaticNoiseEngine {
    companion object {
        const val SAMPLE_RATE = 44_100
        private const val TWO_PI_F = (2.0 * PI).toFloat()

        /**
         * Renders an offline mono PCM-16 float buffer [-1, 1] using xorshift32 noise,
         * sparse 1/650 FM crackles, ~2.4kHz band-pass filter, 0.45Hz RF drift, and click transient.
         */
        fun renderBurstSamples(
            durationMs: Long,
            includeClick: Boolean = true,
            sampleRate: Int = SAMPLE_RATE
        ): FloatArray {
            val totalSamples = maxOf(1, ((durationMs / 1000.0) * sampleRate).toInt())
            val out = FloatArray(totalSamples)
            var lfsr = 0xACE1_1337.toInt()
            var lpState = 0f
            var hpState = 0f
            var hpPrevIn = 0f
            var clickRem = if (includeClick) maxOf(1, (0.012 * sampleRate).toInt()) else 0
            val clickTot = maxOf(1, (0.012 * sampleRate).toInt())

            for (i in 0 until totalSamples) {
                lfsr = lfsr xor (lfsr shl 13)
                lfsr = lfsr xor (lfsr ushr 17)
                lfsr = lfsr xor (lfsr shl 5)
                val norm = lfsr.toFloat() / Int.MAX_VALUE.toFloat()
                val mod650 = (lfsr.toLong() and 0xFFFF_FFFFL) % 650L
                val crackle = if (mod650 == 0L) norm * 2.4f else 0f
                val raw = norm * 0.55f + crackle

                hpState = 0.78f * (hpState + raw - hpPrevIn)
                hpPrevIn = raw
                lpState += 0.35f * (hpState - lpState)

                val progress = 1.0f - ((totalSamples - i).toFloat() / totalSamples.toFloat())
                val attack = min(1.0f, progress / 0.08f)
                val decay = maxOf(0f, 1.0f - progress).pow(1.4f)
                var sample = lpState * attack * decay * 0.24f

                if (clickRem > 0) {
                    val clickEnv = clickRem.toFloat() / clickTot.toFloat()
                    sample += sin(clickRem * 0.28f) * clickEnv * 0.18f
                    clickRem--
                }
                out[i] = (sample * 0.85f).coerceIn(-0.95f, 0.95f)
            }
            return out
        }
    }

    private val lock = Any()
    @Volatile
    private var running = false
    private var workerThread: Thread? = null

    private var remainingSamples = 0
    private var totalSamples = 1
    private var clickSamples = 0
    private var isContinuousTuning = false
    private var fadeOutRemaining = 0
    private var fadeOutTotal = 1

    fun playTuningBurst(durationMs: Long = 240L, includeClick: Boolean = true) {
        synchronized(lock) {
            totalSamples = maxOf(1, ((durationMs / 1000.0) * SAMPLE_RATE).toInt())
            remainingSamples = totalSamples
            isContinuousTuning = false
            fadeOutRemaining = 0
            if (includeClick) {
                clickSamples = maxOf(1, (0.012 * SAMPLE_RATE).toInt())
            }
        }
        ensureEngineRunning()
    }

    fun triggerDetentClick() {
        val clickLen = maxOf(1, (0.010 * SAMPLE_RATE).toInt())
        synchronized(lock) {
            clickSamples = clickLen
            if (remainingSamples <= 0 && !isContinuousTuning) {
                totalSamples = clickLen
                remainingSamples = clickLen
            }
        }
        ensureEngineRunning()
    }

    fun startContinuousStatic(includeClick: Boolean = true) {
        val clickLen = if (includeClick) maxOf(1, (0.012 * SAMPLE_RATE).toInt()) else 0
        synchronized(lock) {
            isContinuousTuning = true
            fadeOutRemaining = 0
            remainingSamples = 0
            if (clickLen > 0) clickSamples = clickLen
        }
        ensureEngineRunning()
    }

    fun stopWithFade(fadeOutMs: Long = 280L) {
        synchronized(lock) {
            if (isContinuousTuning) {
                isContinuousTuning = false
                fadeOutTotal = maxOf(1, ((fadeOutMs / 1000.0) * SAMPLE_RATE).toInt())
                fadeOutRemaining = fadeOutTotal
            } else if (!running && remainingSamples <= 0 && clickSamples <= 0) {
                return
            }
        }
    }

    @Synchronized
    private fun ensureEngineRunning() {
        if (running && workerThread?.isAlive == true) return
        running = true

        val minBuf = AudioTrack.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_OUT_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        ).coerceAtLeast(2048)

        val track = runCatching {
            AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(SAMPLE_RATE)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build()
                )
                .setBufferSizeInBytes(minBuf)
                .setTransferMode(AudioTrack.MODE_STREAM)
                .build()
        }.getOrNull() ?: run {
            running = false
            return
        }

        workerThread = thread(start = true, isDaemon = true, name = "ViceStaticNoise") {
            val chunk = ShortArray(1024)
            var lfsr = 0xACE1_1337.toInt()
            var lpState = 0f
            var hpState = 0f
            var hpPrevIn = 0f
            var driftPhase = 0f
            val driftStep = (2.0 * PI * 0.45 / SAMPLE_RATE.toDouble()).toFloat()
            val clickTot = maxOf(1, (0.012 * SAMPLE_RATE).toInt())
            var idleBuffers = 0

            try {
                track.play()
                while (running) {
                    var cont: Boolean
                    var fadeRem: Int
                    var fadeTot: Int
                    var rem: Int
                    var tot: Int
                    var clickRem: Int
                    synchronized(lock) {
                        cont = isContinuousTuning
                        fadeRem = fadeOutRemaining
                        fadeTot = maxOf(1, fadeOutTotal)
                        rem = remainingSamples
                        tot = maxOf(1, totalSamples)
                        clickRem = clickSamples
                    }

                    if (!cont && fadeRem <= 0 && rem <= 0 && clickRem <= 0) {
                        idleBuffers++
                        if (idleBuffers >= 8) break
                        chunk.fill(0)
                        track.write(chunk, 0, chunk.size)
                        continue
                    }
                    idleBuffers = 0

                    for (i in chunk.indices) {
                        var sample = 0f
                        if (cont || fadeRem > 0 || rem > 0) {
                            lfsr = lfsr xor (lfsr shl 13)
                            lfsr = lfsr xor (lfsr ushr 17)
                            lfsr = lfsr xor (lfsr shl 5)
                            val norm = lfsr.toFloat() / Int.MAX_VALUE.toFloat()
                            val mod650 = (lfsr.toLong() and 0xFFFF_FFFFL) % 650L
                            val crackle = if (mod650 == 0L) norm * 2.4f else 0f
                            val raw = norm * 0.55f + crackle

                            hpState = 0.78f * (hpState + raw - hpPrevIn)
                            hpPrevIn = raw
                            lpState += 0.35f * (hpState - lpState)

                            if (cont || fadeRem > 0) {
                                driftPhase += driftStep
                                if (driftPhase > TWO_PI_F) driftPhase -= TWO_PI_F
                                val drift = 0.78f + 0.22f * sin(driftPhase)
                                val fadeEnv = if (cont) 1.0f else fadeRem.toFloat() / fadeTot.toFloat()
                                sample += lpState * drift * fadeEnv * 0.14f
                                if (fadeRem > 0) fadeRem--
                            }

                            if (rem > 0) {
                                val progress = 1.0f - (rem.toFloat() / tot.toFloat())
                                val attack = min(1.0f, progress / 0.08f)
                                val decay = maxOf(0f, 1.0f - progress).pow(1.4f)
                                sample += lpState * attack * decay * 0.22f
                                rem--
                            }
                        }

                        if (clickRem > 0) {
                            val clickEnv = clickRem.toFloat() / clickTot.toFloat()
                            sample += sin(clickRem * 0.28f) * clickEnv * 0.16f
                            clickRem--
                        }

                        val scaled = (sample * 0.85f).coerceIn(-0.98f, 0.98f)
                        chunk[i] = (scaled * Short.MAX_VALUE).toInt().toShort()
                    }

                    synchronized(lock) {
                        fadeOutRemaining = fadeRem
                        remainingSamples = rem
                        clickSamples = clickRem
                    }

                    track.write(chunk, 0, chunk.size)
                }
            } catch (_: Throwable) {
            } finally {
                running = false
                runCatching {
                    track.pause()
                    track.flush()
                    track.release()
                }
            }
        }
    }

    @Synchronized
    fun stop() {
        synchronized(lock) {
            isContinuousTuning = false
            fadeOutRemaining = 0
            remainingSamples = 0
            clickSamples = 0
        }
        running = false
        val t = workerThread
        workerThread = null
        if (t != null && t !== Thread.currentThread()) {
            runCatching { t.join(90) }
        }
    }
}
