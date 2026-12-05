package com.leonida.viceradio.audio

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import kotlin.concurrent.thread
import kotlin.math.PI
import kotlin.math.sin
import kotlin.random.Random

class StaticNoiseEngine {
    @Volatile
    private var running = false
    private var workerThread: Thread? = null

    fun playTuningBurst(durationMs: Long = 260L) {
        startContinuous(maxDurationMs = durationMs)
    }

    fun startContinuousStatic() {
        startContinuous(maxDurationMs = null)
    }

    @Synchronized
    private fun startContinuous(maxDurationMs: Long?) {
        stop()
        running = true
        val sampleRate = 22050
        val minBuf = AudioTrack.getMinBufferSize(
            sampleRate,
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
                        .setSampleRate(sampleRate)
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
            var lp = 0f
            var phase = 0.0
            val startedAt = System.currentTimeMillis()
            val rnd = Random(System.nanoTime())
            try {
                track.play()
                while (running) {
                    if (maxDurationMs != null && System.currentTimeMillis() - startedAt >= maxDurationMs) {
                        break
                    }
                    val elapsedSec = (System.currentTimeMillis() - startedAt) / 1000.0
                    val mod = 0.72f + 0.28f * sin(2.0 * PI * 3.1 * elapsedSec).toFloat()
                    for (i in chunk.indices) {
                        val white = rnd.nextFloat() * 2f - 1f
                        lp = 0.72f * lp + 0.28f * white
                        val hp = white - lp
                        val crackle = if (rnd.nextFloat() < 0.015f) (rnd.nextFloat() * 0.9f - 0.45f) else 0f
                        phase += 0.03
                        val hum = 0.03f * sin(phase).toFloat()
                        val sample = ((lp * 0.48f + hp * 0.36f + crackle + hum) * mod * 0.32f)
                            .coerceIn(-0.95f, 0.95f)
                        chunk[i] = (sample * Short.MAX_VALUE).toInt().toShort()
                    }
                    track.write(chunk, 0, chunk.size)
                }
            } catch (_: Throwable) {
            } finally {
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
        running = false
        val t = workerThread
        workerThread = null
        if (t != null && t !== Thread.currentThread()) {
            runCatching { t.join(80) }
        }
    }
}
