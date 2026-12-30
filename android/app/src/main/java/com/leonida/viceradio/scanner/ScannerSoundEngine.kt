package com.leonida.viceradio.scanner

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import com.leonida.viceradio.R
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ConcurrentHashMap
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

    private var lastAcquireAtMs = 0L
    private val active = mutableMapOf<SoundID, AudioTrack>()
    private val buffers = ConcurrentHashMap<SoundID, ByteArray>()
    @Volatile private var preloading = false

    @Synchronized
    fun preload() {
        if (preloading || buffers.size == SoundID.entries.size) return
        preloading = true
        Thread({
            try { SoundID.entries.forEach { soundData(it) } } finally { preloading = false }
        }, "ViceScannerSoundPreload").apply { isDaemon = true; start() }
    }

    private fun soundData(id: SoundID): ByteArray = buffers.computeIfAbsent(id) {
        val name = when (id) {
            SoundID.ACQUIRE -> "focus"
            SoundID.SCAN_TICK -> "scan"
            SoundID.LOCK_CONFIRM -> "lock"
            SoundID.DISMISS -> "dismiss"
            SoundID.ERROR -> null
        }
        val custom = name?.let {
            runCatching { context.assets.open("ScannerCues/$it.wav").use { f -> parseWavDataChunk(f.readBytes()) } }.getOrNull()
        }
        if (id != SoundID.SCAN_TICK) return@computeIfAbsent custom ?: synthesizePcmBytes(id)
        if (custom != null && custom.size >= 4) makeLoop(custom, recorded = true)
        else loadBundledLoopPcm()?.let { makeLoop(it, recorded = false) } ?: synthesizePcmBytes(id)
    }

    private var foreground = false

    @Synchronized
    fun setForeground(value: Boolean) {
        foreground = value
        if (!value) stopAll()
    }

    fun playTargetAcquire(enabled: Boolean) {
        if (!enabled) return
        val now = System.currentTimeMillis()
        if (now - lastAcquireAtMs < 620L) return
        lastAcquireAtMs = now
        play(SoundID.ACQUIRE)
    }

    fun startScanningLoop(enabled: Boolean) {
        stopScanningLoop()
        if (enabled) play(SoundID.SCAN_TICK)
    }

    @Synchronized
    fun stopScanningLoop() {
        active.remove(SoundID.SCAN_TICK)?.release()
    }

    @Synchronized
    fun stopAll() {
        active.values.forEach { it.release() }
        active.clear()
    }

    fun playLockConfirm(enabled: Boolean) {
        stopScanningLoop()
        if (enabled) play(SoundID.LOCK_CONFIRM)
    }

    fun playDismiss(enabled: Boolean) {
        stopScanningLoop()
        if (enabled) play(SoundID.DISMISS)
    }

    fun playScanError(enabled: Boolean) {
        stopScanningLoop()
        if (enabled) play(SoundID.ERROR)
    }

    private fun buildStaticTrack(bufferSizeBytes: Int): AudioTrack? = runCatching {
        AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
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
            .setBufferSizeInBytes(bufferSizeBytes)
            .setTransferMode(AudioTrack.MODE_STATIC)
            .build()
    }.getOrNull()

    private fun loadBundledLoopPcm(): ByteArray? = runCatching {
        context.resources.openRawResource(R.raw.scanner_scan_loop).use { input ->
            parseWavDataChunk(input.readBytes())
        }
    }.getOrNull()

    @Synchronized
    private fun play(id: SoundID) {
        if (!foreground) return
        val loop = id == SoundID.SCAN_TICK
        val pcm = soundData(id)
        val track = buildStaticTrack(pcm.size) ?: return
        try {
            if (track.write(pcm, 0, pcm.size) != pcm.size) {
                track.release()
                return
            }
            if (loop && track.setLoopPoints(0, pcm.size / 2, -1) != AudioTrack.SUCCESS) {
                track.release()
                return
            }
            track.setVolume(0.92f)
            active.remove(id)?.release()
            track.play()
            active[id] = track
        } catch (_: IllegalStateException) {
            track.release()
            return
        }
        // The scan track lives until completion, cancellation, mute or pause.
        if (loop) return
        android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
            synchronized(this) {
                if (active[id] === track) active.remove(id)?.release()
            }
        }, pcm.size * 500L / SAMPLE_RATE + 100L)
    }

    companion object {
        const val SAMPLE_RATE = 44_100

        internal fun makeLoop(pcm: ByteArray, recorded: Boolean): ByteArray {
            val source = ByteBuffer.wrap(pcm).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
            // The 667 ms cue ends mid-tick. Match the four full periods used by iOS.
            val count = if (recorded && source.limit() in 29414..29416) 4 * 6566 else source.limit()
            val ramp = min(132, count / 2)
            val lead = min(1764, count)
            val output = ByteBuffer.allocate(count * 2).order(ByteOrder.LITTLE_ENDIAN)
            repeat(count) { i ->
                val sample = if (recorded) {
                    val gain = minOf(i, count - 1 - i, ramp).toFloat() / ramp.coerceAtLeast(1)
                    source[i] * gain
                } else {
                    source[(i + count - lead) % count] * 0.16f
                }
                output.putShort(sample.toInt().toShort())
            }
            return output.array()
        }

        fun synthesizePcmBytes(id: SoundID): ByteArray {
            val shorts = synthesizeShortArray(id)
            val buf = ByteBuffer.allocate(shorts.size * 2).order(ByteOrder.LITTLE_ENDIAN)
            shorts.forEach { buf.putShort(it) }
            return buf.array()
        }

        /**
         * Scans RIFF/WAVE chunks cleanly so extra INFO/LIST/JUNK subchunks never corrupt playback.
         */
        fun parseWavDataChunk(raw: ByteArray): ByteArray? {
            if (raw.size < 12) return null
            if (raw[0] != 'R'.code.toByte() || raw[1] != 'I'.code.toByte() ||
                raw[2] != 'F'.code.toByte() || raw[3] != 'F'.code.toByte() ||
                raw[8] != 'W'.code.toByte() || raw[9] != 'A'.code.toByte() ||
                raw[10] != 'V'.code.toByte() || raw[11] != 'E'.code.toByte()
            ) {
                return null
            }

            var pos = 12
            val order = ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN)
            while (pos + 8 <= raw.size) {
                val id = String(raw, pos, 4, Charsets.US_ASCII)
                val size = order.getInt(pos + 4)
                val dataStart = pos + 8
                if (size < 0) return null
                val available = raw.size - dataStart
                val clampedSize = minOf(size, available)
                if (id == "data" && clampedSize > 0) {
                    return raw.copyOfRange(dataStart, dataStart + clampedSize)
                }
                val paddedAdvance = if (size % 2 == 1) size + 1 else size
                pos = dataStart + paddedAdvance
            }
            return null
        }

        fun synthesizeShortArray(id: SoundID): ShortArray {
            val notes = when (id) {
                SoundID.ACQUIRE -> listOf(1f, 0.56f, 0.23f, 0.09f).flatMapIndexed { i, gain ->
                    val delay = i * 0.1588
                    listOf(
                        NoteSpec(1981f, 1981f, 0f, delay + 0.008, 0.023, gain * 0.35f, 0.003),
                        NoteSpec(1260f, 1260f, 0f, delay + 0.011, 0.019, gain * 0.078f, 0.003),
                        NoteSpec(1981f, 1981f, 0f, delay + 0.042, 0.019, gain * 0.086f, 0.003),
                        NoteSpec(1981f, 1981f, 0f, delay + 0.079, 0.012, gain * 0.026f, 0.003)
                    )
                }
                SoundID.SCAN_TICK -> listOf(
                    NoteSpec(1206f, 1163f, 1507f, 0.008, 0.024, 0.25f, 0.002),
                    NoteSpec(1206f, 1185f, 0f, 0.052, 0.018, 0.105f, 0.002)
                )
                SoundID.LOCK_CONFIRM -> listOf(
                    NoteSpec(2500f, 2515f, 0f, 0.008, 0.014, 0.19f, 0.001),
                    NoteSpec(2584f, 2540f, 0f, 0.025, 0.016, 0.13f, 0.001),
                    NoteSpec(4050f, 4700f, 0f, 0.047, 0.182, 0.082f, 0.006),
                    NoteSpec(4090f, 4150f, 0f, 0.24, 0.014, 0.033f, 0.002),
                    NoteSpec(4560f, 4330f, 0f, 0.283, 0.027, 0.068f, 0.003)
                )
                SoundID.DISMISS -> listOf(
                    NoteSpec(1570f, 1570f, 0f, 0.009, 0.022, 0.2f, 0.001),
                    NoteSpec(1570f, 1350f, 0f, 0.025, 0.018, 0.135f, 0.001),
                    NoteSpec(640f, 605f, 0f, 0.052, 0.058, 0.08f, 0.003),
                    NoteSpec(590f, 590f, 0f, 0.102, 0.044, 0.055f, 0.003),
                    NoteSpec(840f, 815f, 0f, 0.145, 0.049, 0.065f, 0.003),
                    NoteSpec(1580f, 1550f, 0f, 0.188, 0.038, 0.073f, 0.003),
                    NoteSpec(1570f, 1510f, 0f, 0.224, 0.062, 0.095f, 0.003)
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

            if (id == SoundID.LOCK_CONFIRM || id == SoundID.DISMISS) {
                var seed = 23
                for (start in listOf(0.008, 0.025)) {
                    val offset = (start * SAMPLE_RATE).toInt()
                    var previous = 0f
                    for (i in 0 until 660) {
                        seed = 1664525 * seed + 1013904223
                        val noise = (seed ushr 16) / 32768f - 1f
                        samples[offset + i] += (noise - previous) * 0.32f * exp(-i / 186f)
                        previous = noise
                    }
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
