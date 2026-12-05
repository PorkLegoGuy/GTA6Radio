package com.leonida.viceradio.audio

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import com.leonida.viceradio.model.SynthGenre
import kotlin.concurrent.thread
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.sin
import kotlin.random.Random

class ProceduralDemoSynth {
    @Volatile
    private var playing = false
    private var workerThread: Thread? = null

    @Synchronized
    fun start(genre: SynthGenre) {
        stop()
        playing = true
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
            playing = false
            return
        }

        val rootHz = when (genre) {
            SynthGenre.SYNTH_POP -> 110.0
            SynthGenre.HIP_HOP -> 73.42
            SynthGenre.LATIN -> 98.0
            SynthGenre.ROCK_METAL -> 82.41
            SynthGenre.COUNTRY -> 98.0
            SynthGenre.HOUSE_TECHNO -> 123.47
            SynthGenre.JAZZ_BLUES -> 130.81
            SynthGenre.CLASSICAL -> 146.83
            SynthGenre.TALK_AMBIENT -> 196.0
        }
        val bpm = when (genre) {
            SynthGenre.HOUSE_TECHNO -> 126.0
            SynthGenre.SYNTH_POP -> 118.0
            SynthGenre.ROCK_METAL -> 132.0
            SynthGenre.HIP_HOP -> 88.0
            SynthGenre.LATIN -> 104.0
            else -> 96.0
        }
        val intervals = when (genre) {
            SynthGenre.ROCK_METAL -> doubleArrayOf(1.0, 1.5, 2.0, 2.378)
            SynthGenre.JAZZ_BLUES -> doubleArrayOf(1.0, 1.189, 1.498, 1.782)
            SynthGenre.CLASSICAL -> doubleArrayOf(1.0, 1.25, 1.5, 2.0)
            SynthGenre.TALK_AMBIENT -> doubleArrayOf(1.0, 1.5, 2.0, 1.5)
            else -> doubleArrayOf(1.0, 1.189, 1.498, 2.0)
        }

        workerThread = thread(start = true, isDaemon = true, name = "ViceDemoSynth") {
            val chunk = ShortArray(1024)
            var sampleCursor = 0L
            val stepSec = 60.0 / bpm / 2.0
            val rnd = Random(42)
            try {
                track.play()
                while (playing) {
                    for (i in chunk.indices) {
                        val t = sampleCursor.toDouble() / sampleRate
                        sampleCursor++
                        val beatPos = t / stepSec
                        val stepIdx = beatPos.toInt()
                        val inStep = beatPos - stepIdx
                        val bassHz = rootHz * intervals[(stepIdx / 4) % intervals.size]
                        val arpHz = rootHz * 2.0 * intervals[stepIdx % intervals.size]

                        val env = exp(-inStep * if (genre == SynthGenre.TALK_AMBIENT) 2.5 else 5.2)
                        val bass = sin(2.0 * PI * bassHz * t) * 0.28
                        val pad = sin(2.0 * PI * (arpHz) * t) * env *
                            if (genre == SynthGenre.TALK_AMBIENT) 0.14 else 0.24
                        val kick = if (genre != SynthGenre.CLASSICAL && genre != SynthGenre.TALK_AMBIENT && stepIdx % 2 == 0) {
                            sin(2.0 * PI * (55.0 + 90.0 * exp(-inStep * 18.0)) * inStep * stepSec) * exp(-inStep * 9.0) * 0.30
                        } else 0.0
                        val noise = if (genre == SynthGenre.TALK_AMBIENT) (rnd.nextDouble() * 2.0 - 1.0) * 0.025 else 0.0

                        val mix = ((bass + pad + kick + noise) * 0.42).coerceIn(-0.92, 0.92)
                        chunk[i] = (mix * Short.MAX_VALUE).toInt().toShort()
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
        playing = false
        val t = workerThread
        workerThread = null
        if (t != null && t !== Thread.currentThread()) {
            runCatching { t.join(80) }
        }
    }
}
