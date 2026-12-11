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

    private var loopTrack: AudioTrack? = null
    private var loopThread: Thread? = null
    private var lastAcquireAtMs = 0L

    @Volatile
    private var loopPlaying = false

    @Volatile
    private var preloadedLoopPcm: ByteArray? = null

    private val cachedOneShots = ConcurrentHashMap<SoundID, ByteArray>()

    @Volatile
    private var preloading = false

    fun isLoopPlaying(): Boolean = loopPlaying

    fun preload() {
        if (preloading && cachedOneShots.size >= SoundID.entries.size) return
        preloading = true
        Thread({
            if (preloadedLoopPcm == null) {
                preloadedLoopPcm = loadBundledLoopPcm() ?: synthesizePcmBytes(SoundID.SCAN_TICK)
            }
            for (id in SoundID.entries) {
                if (!cachedOneShots.containsKey(id)) {
                    cachedOneShots[id] = synthesizePcmBytes(id)
                }
            }
            preloading = false
        }, "ViceScannerSoundPreload").apply {
            isDaemon = true
            start()
        }
    }

    fun playTargetAcquire(enabled: Boolean) {
        if (!enabled) return
        val now = System.currentTimeMillis()
        if (now - lastAcquireAtMs < 1500L) return
        lastAcquireAtMs = now
        playOneShot(SoundID.ACQUIRE, 0.92f)
    }

    @Synchronized
    fun startScanningLoop(enabled: Boolean) {
        stopScanningLoop()
        if (!enabled) return

        val pcmBytes = preloadedLoopPcm
            ?: (loadBundledLoopPcm() ?: synthesizePcmBytes(SoundID.SCAN_TICK)).also {
                preloadedLoopPcm = it
            }
        if (pcmBytes.isEmpty()) return

        val minBuf = runCatching {
            AudioTrack.getMinBufferSize(
                SAMPLE_RATE,
                AudioFormat.CHANNEL_OUT_MONO,
                AudioFormat.ENCODING_PCM_16BIT
            )
        }.getOrDefault(4096).coerceAtLeast(4096)
        val bufferSize = maxOf(minBuf * 2, 8192)

        val track = buildMediaStreamTrack(bufferSize) ?: return
        loopTrack = track
        loopPlaying = true

        val worker = Thread({
            try {
                track.setVolume(0.92f)
                track.play()
                while (loopPlaying && !Thread.currentThread().isInterrupted) {
                    val written = track.write(pcmBytes, 0, pcmBytes.size, AudioTrack.WRITE_BLOCKING)
                    if (written < 0) break
                }
            } catch (_: Throwable) {
                // Stopped or interrupted intentionally
            } finally {
                runCatching {
                    track.pause()
                    track.flush()
                    track.release()
                }
            }
        }, "ViceScannerLoop").apply {
            isDaemon = true
        }
        loopThread = worker
        worker.start()
    }

    @Synchronized
    fun stopScanningLoop() {
        loopPlaying = false
        val t = loopTrack
        val worker = loopThread
        loopTrack = null
        loopThread = null
        if (t != null) {
            runCatching {
                t.pause()
                t.flush()
            }
        }
        worker?.interrupt()
    }

    fun playLockConfirm(enabled: Boolean) {
        stopScanningLoop()
        if (enabled) playOneShot(SoundID.LOCK_CONFIRM, 0.95f)
    }

    fun playDismiss(enabled: Boolean) {
        stopScanningLoop()
        if (enabled) playOneShot(SoundID.DISMISS, 0.88f)
    }

    fun playScanError(enabled: Boolean) {
        stopScanningLoop()
        if (enabled) playOneShot(SoundID.ERROR, 0.88f)
    }

    private fun buildMediaStreamTrack(bufferSizeBytes: Int): AudioTrack? = runCatching {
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
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
    }.getOrNull()

    private fun loadBundledLoopPcm(): ByteArray? = runCatching {
        context.resources.openRawResource(R.raw.scanner_scan_loop).use { input ->
            parseWavDataChunk(input.readBytes())
        }
    }.getOrNull()

    private fun playOneShot(id: SoundID, volume: Float) {
        val rawPcm = cachedOneShots[id] ?: synthesizePcmBytes(id).also { cachedOneShots[id] = it }
        // Append 30ms trailing silence so AudioTrack drains the tail cleanly without clipping.
        val tailPadBytes = ((SAMPLE_RATE * 0.030).toInt()) * 2
        val padded = ByteArray(rawPcm.size + tailPadBytes)
        System.arraycopy(rawPcm, 0, padded, 0, rawPcm.size)

        val minBuf = runCatching {
            AudioTrack.getMinBufferSize(
                SAMPLE_RATE,
                AudioFormat.CHANNEL_OUT_MONO,
                AudioFormat.ENCODING_PCM_16BIT
            )
        }.getOrDefault(4096).coerceAtLeast(4096)
        val bufferSize = maxOf(minBuf * 2, padded.size)
        val track = buildMediaStreamTrack(bufferSize) ?: return

        Thread({
            try {
                track.setVolume(volume)
                track.play()
                var offset = 0
                while (offset < padded.size) {
                    val written = track.write(padded, offset, padded.size - offset, AudioTrack.WRITE_BLOCKING)
                    if (written <= 0) break
                    offset += written
                }
                val durationMs = ((rawPcm.size / 2.0) / SAMPLE_RATE.toDouble() * 1000.0).toLong() + 70L
                Thread.sleep(durationMs)
            } catch (_: Throwable) {
                // Ignore transient interruption
            } finally {
                runCatching {
                    track.pause()
                    track.flush()
                    track.stop()
                    track.release()
                }
            }
        }, "ViceScannerOneShot-$id").apply {
            isDaemon = true
            start()
        }
    }

    companion object {
        const val SAMPLE_RATE = 44_100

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
