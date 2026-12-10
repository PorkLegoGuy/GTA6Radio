package com.leonida.viceradio.scanner

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import com.leonida.viceradio.R
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.sin

class ScannerSoundEngine(private val context: Context) {

    enum class SoundID {
        ACQUIRE,
        SCAN_TICK,
        LOCK_CONFIRM,
        DISMISS,
        ERROR
    }

    private data class NoteSpec(
        val freq: Float,
        val endFreq: Float,
        val harmonic: Float,
        val start: Double,
        val dur: Double,
        val gain: Float,
        val attackSec: Double
    )

    private var loopTrack: AudioTrack? = null
    private var lastAcquireAtMs = 0L
    @Volatile
    private var loopPlaying = false

    fun playTargetAcquire(enabled: Boolean) {
        if (!enabled) return
        val now = System.currentTimeMillis()
        if (now - lastAcquireAtMs < 1500L) return
        lastAcquireAtMs = now
        playOneShot(SoundID.ACQUIRE, 0.90f)
    }

    @Synchronized
    fun startScanningLoop(enabled: Boolean) {
        stopScanningLoop()
        if (!enabled) return

        val pcmBytes = loadBundledLoopPcm() ?: synthesizeShortArray(SoundID.SCAN_TICK).let { shorts ->
            val buf = ByteBuffer.allocate(shorts.size * 2).order(ByteOrder.LITTLE_ENDIAN)
            shorts.forEach { buf.putShort(it) }
            buf.array()
        }
        val frameCount = pcmBytes.size / 2
        if (frameCount <= 0) return

        val track = runCatching {
            AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(SAMPLE_RATE)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build()
                )
                .setBufferSizeInBytes(pcmBytes.size)
                .setTransferMode(AudioTrack.MODE_STATIC)
                .build()
        }.getOrNull() ?: return

        runCatching {
            track.write(pcmBytes, 0, pcmBytes.size)
            track.setLoopPoints(0, frameCount, -1)
            track.setVolume(0.88f)
            track.play()
            loopTrack = track
            loopPlaying = true
        }.onFailure {
            runCatching { track.release() }
        }
    }

    @Synchronized
    fun stopScanningLoop() {
        loopPlaying = false
        val t = loopTrack
        loopTrack = null
        if (t != null) {
            runCatching {
                t.pause()
                t.flush()
                t.release()
            }
        }
    }

    fun playLockConfirm(enabled: Boolean) {
        stopScanningLoop()
        if (enabled) playOneShot(SoundID.LOCK_CONFIRM, 0.92f)
    }

    fun playDismiss(enabled: Boolean) {
        stopScanningLoop()
        if (enabled) playOneShot(SoundID.DISMISS, 0.85f)
    }

    fun playScanError(enabled: Boolean) {
        stopScanningLoop()
        if (enabled) playOneShot(SoundID.ERROR, 0.85f)
    }

    private fun loadBundledLoopPcm(): ByteArray? = runCatching {
        context.resources.openRawResource(R.raw.scanner_scan_loop).use { input ->
            val all = input.readBytes()
            if (all.size > 44 && all[0] == 'R'.code.toByte() && all[8] == 'W'.code.toByte()) {
                all.copyOfRange(44, all.size)
            } else {
                null
            }
        }
    }.getOrNull()

    private fun playOneShot(id: SoundID, volume: Float) {
        val shorts = synthesizeShortArray(id)
        val bytes = ByteArray(shorts.size * 2)
        ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN).apply {
            shorts.forEach { putShort(it) }
        }
        val track = runCatching {
            AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(SAMPLE_RATE)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build()
                )
                .setBufferSizeInBytes(bytes.size)
                .setTransferMode(AudioTrack.MODE_STATIC)
                .build()
        }.getOrNull() ?: return

        Thread {
            runCatching {
                track.write(bytes, 0, bytes.size)
                track.setVolume(volume)
                track.play()
                val sleepMs = ((shorts.size.toDouble() / SAMPLE_RATE.toDouble()) * 1000.0).toLong() + 45L
                Thread.sleep(sleepMs)
            }
            runCatching {
                track.stop()
                track.release()
            }
        }.start()
    }

    companion object {
        const val SAMPLE_RATE = 44_100

        fun synthesizeShortArray(id: SoundID): ShortArray {
            val notes = when (id) {
                SoundID.ACQUIRE -> listOf(
                    NoteSpec(1981f, 1981f, 3962f, 0.0, 0.026, 0.56f, 0.004),
                    NoteSpec(1981f, 1981f, 0f, 0.156, 0.022, 0.34f, 0.004),
                    NoteSpec(1981f, 1981f, 0f, 0.312, 0.020, 0.16f, 0.004)
                )
                SoundID.SCAN_TICK -> listOf(
                    NoteSpec(1206f, 1163f, 1507f, 0.0, 0.024, 0.54f, 0.002),
                    NoteSpec(1206f, 1185f, 0f, 0.044, 0.018, 0.22f, 0.002)
                )
                SoundID.LOCK_CONFIRM -> listOf(
                    NoteSpec(2584f, 2584f, 0f, 0.0, 0.024, 0.48f, 0.003),
                    NoteSpec(4090f, 4700f, 0f, 0.024, 0.185, 0.46f, 0.004)
                )
                SoundID.DISMISS -> listOf(
                    NoteSpec(1647f, 1647f, 0f, 0.0, 0.018, 0.42f, 0.003),
                    NoteSpec(1647f, 1480f, 0f, 0.030, 0.020, 0.34f, 0.003)
                )
                SoundID.ERROR -> listOf(
                    NoteSpec(440f, 415f, 880f, 0.0, 0.065, 0.55f, 0.004),
                    NoteSpec(294f, 262f, 588f, 0.075, 0.090, 0.52f, 0.004)
                )
            }

            val totalDur = if (id == SoundID.SCAN_TICK) 0.14889 else (notes.maxOf { it.start + it.dur } + 0.020)
            val totalSamples = maxOf(1, (totalDur * SAMPLE_RATE).toInt())
            val samples = FloatArray(totalSamples)
            val dt = 1.0f / SAMPLE_RATE.toFloat()

            for (note in notes) {
                val startIdx = (note.start * SAMPLE_RATE).toInt()
                val len = maxOf(1, (note.dur * SAMPLE_RATE).toInt())
                val attackSamples = maxOf(1, (note.attackSec * SAMPLE_RATE).toInt())
                val tau = maxOf(0.010f, note.dur.toFloat() * 0.45f)
                var phase = 0f
                var harmPhase = 0f

                for (i in 0 until len) {
                    val idx = startIdx + i
                    if (idx >= totalSamples) break
                    val progress = i.toFloat() / maxOf(1, len - 1).toFloat()
                    val instFreq = note.freq + (note.endFreq - note.freq) * progress
                    phase += (2.0 * PI).toFloat() * instFreq * dt
                    val t = i * dt
                    val attack = min(1.0f, i.toFloat() / attackSamples.toFloat())
                    val decay = exp(-t / tau)
                    var sig = sin(phase)
                    if (note.harmonic > 0f) {
                        harmPhase += (2.0 * PI).toFloat() * note.harmonic * dt
                        sig += 0.14f * sin(harmPhase)
                    }
                    samples[idx] += sig * note.gain * attack * decay
                }
            }

            var peak = 0f
            for (v in samples) peak = maxOf(peak, kotlin.math.abs(v))
            val norm = if (peak > 0.85f) 0.82f / peak else 1.0f
            return ShortArray(totalSamples) { i ->
                ((samples[i] * norm).coerceIn(-1f, 1f) * Short.MAX_VALUE).toInt().toShort()
            }
        }
    }
}
