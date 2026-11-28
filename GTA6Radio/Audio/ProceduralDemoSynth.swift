import AVFoundation
import Foundation

/// Procedural multi-genre fallback audio synth so every station plays audible music
/// immediately before the user imports their own .m4a / .ogg station pack.
final class ProceduralDemoSynth {
    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var isConfigured = false

    private let lock = NSLock()
    private var isActive = false
    private var currentGenre: SynthGenre = .synthPop
    private var sampleRate: Double = 44100
    private var sampleIndex: UInt64 = 0
    private var phaseA: Double = 0
    private var phaseB: Double = 0
    private var phaseBass: Double = 0
    private var lfsr: UInt32 = 0x51A7_9001

    func start(genre: SynthGenre) {
        configureIfNeeded()
        guard isConfigured else { return }
        lock.lock()
        currentGenre = genre
        isActive = true
        lock.unlock()

        if !engine.isRunning {
            try? engine.start()
        }
    }

    func stop() {
        lock.lock()
        isActive = false
        lock.unlock()
        if engine.isRunning {
            engine.pause()
        }
    }

    private func configureIfNeeded() {
        guard !isConfigured else { return }
        let format = engine.outputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }
        sampleRate = format.sampleRate

        let node = AVAudioSourceNode { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)

            self.lock.lock()
            let active = self.isActive
            let genre = self.currentGenre
            self.lock.unlock()

            guard active else {
                for buffer in abl {
                    if let ptr = buffer.mData {
                        memset(ptr, 0, Int(buffer.mDataByteSize))
                    }
                }
                return noErr
            }

            let frames = Int(frameCount)
            let sr = self.sampleRate
            let bpm = Self.bpm(for: genre)
            let stepSec = 60.0 / bpm / 2.0 // 8th-note grid

            for i in 0..<frames {
                let t = Double(self.sampleIndex) / sr
                self.sampleIndex &+= 1

                let step = Int(t / stepSec)
                let stepPos = t.truncatingRemainder(dividingBy: stepSec) / stepSec
                let notes = Self.scale(for: genre)
                let chordRoot = notes[(step / 4) % notes.count]
                let melodyFreq = notes[(step * 3 + 1) % notes.count] * 2.0
                let bassFreq = chordRoot * 0.5

                self.phaseA += (2.0 * .pi * melodyFreq) / sr
                self.phaseB += (2.0 * .pi * (chordRoot * 1.5)) / sr
                self.phaseBass += (2.0 * .pi * bassFreq) / sr
                if self.phaseA > 2.0 * .pi { self.phaseA -= 2.0 * .pi }
                if self.phaseB > 2.0 * .pi { self.phaseB -= 2.0 * .pi }
                if self.phaseBass > 2.0 * .pi { self.phaseBass -= 2.0 * .pi }

                let env = exp(-stepPos * (genre == .classical ? 1.8 : 4.2))
                var mix: Double = 0

                switch genre {
                case .synthPop, .houseTechno:
                    let lead = (sin(self.phaseA) + 0.35 * sin(self.phaseA * 2.0)) * env * 0.16
                    let pad = sin(self.phaseB) * 0.08
                    let kick = (step % 2 == 0) ? sin(2.0 * .pi * (55.0 + 70.0 * exp(-stepPos * 18.0)) * t) * exp(-stepPos * 9.0) * 0.24 : 0
                    let bass = tanh(sin(self.phaseBass) * 1.6) * 0.14
                    mix = lead + pad + kick + bass

                case .latin, .hipHop:
                    let sub = sin(self.phaseBass) * exp(-stepPos * 3.0) * 0.25
                    let pluck = sin(self.phaseA) * env * 0.14
                    let groove = ((step % 8 == 0) || (step % 8 == 3) || (step % 8 == 6)) ? exp(-stepPos * 12.0) * 0.18 : 0
                    mix = sub + pluck + groove

                case .rockMetal:
                    let grit = tanh((sin(self.phaseA * 0.5) + sin(self.phaseB)) * 3.0) * env * 0.16
                    let chug = sin(self.phaseBass) * exp(-stepPos * 6.0) * 0.20
                    mix = grit + chug

                case .jazzBlues, .country:
                    let chord = (sin(self.phaseA) + sin(self.phaseB) * 0.7) * env * 0.14
                    let walking = sin(self.phaseBass) * 0.15
                    mix = chord + walking

                case .classical:
                    let strings = (sin(self.phaseA * 0.5) * 0.5 + sin(self.phaseB) * 0.5) * (0.5 + 0.5 * env) * 0.18
                    let cello = sin(self.phaseBass) * 0.14
                    mix = strings + cello

                case .talkAmbient:
                    self.lfsr ^= self.lfsr << 13
                    self.lfsr ^= self.lfsr >> 17
                    self.lfsr ^= self.lfsr << 5
                    let noise = (Double(Int32(bitPattern: self.lfsr)) / Double(Int32.max)) * 0.015
                    let tone = sin(self.phaseB * 0.5) * 0.04 + sin(self.phaseBass) * 0.05
                    mix = tone + noise
                }

                let clamped = Float(max(-0.45, min(0.45, mix)))
                for buffer in abl {
                    if let data = buffer.mData?.assumingMemoryBound(to: Float.self) {
                        data[i] = clamped
                    }
                }
            }
            return noErr
        }

        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.65
        sourceNode = node
        isConfigured = true
    }

    private static func bpm(for genre: SynthGenre) -> Double {
        switch genre {
        case .houseTechno: return 126
        case .synthPop: return 118
        case .latin: return 102
        case .hipHop: return 92
        case .rockMetal: return 134
        case .jazzBlues: return 86
        case .country: return 96
        case .classical: return 72
        case .talkAmbient: return 68
        }
    }

    private static func scale(for genre: SynthGenre) -> [Double] {
        switch genre {
        case .synthPop, .houseTechno:
            return [220.0, 261.63, 293.66, 329.63, 392.0] // A minor pentatonic
        case .latin, .hipHop:
            return [196.0, 233.08, 261.63, 293.66, 349.23]
        case .rockMetal:
            return [164.81, 196.0, 220.0, 246.94, 293.66]
        case .jazzBlues:
            return [174.61, 207.65, 233.08, 261.63, 311.13]
        case .country:
            return [196.0, 220.0, 246.94, 293.66, 329.63]
        case .classical:
            return [261.63, 293.66, 329.63, 392.0, 440.0]
        case .talkAmbient:
            return [146.83, 174.61, 220.0, 261.63]
        }
    }
}
