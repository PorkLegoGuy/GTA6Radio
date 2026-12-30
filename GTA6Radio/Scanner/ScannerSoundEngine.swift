import AVFoundation
import Foundation

@MainActor
final class ScannerSoundEngine {
    static let shared = ScannerSoundEngine()

    enum SoundID: CaseIterable, Hashable {
        case acquire
        case scanTick
        case lockConfirm
        case dismiss
        case error
    }

    private var lastAcquirePlayedAt: CFTimeInterval = 0
    private let playback = Playback()

    private init() {}

    // AVAudioPlayer can activate the audio session synchronously. Serialize all player
    // access off the UI thread so a cold start or a route change cannot stall a sweep.
    private final class Playback: @unchecked Sendable {
        private let queue = DispatchQueue(label: "com.leonida.viceradio.scanner.audio", qos: .userInitiated)
        private var players: [SoundID: AVAudioPlayer] = [:]

        private func player(for id: SoundID) -> AVAudioPlayer? {
            dispatchPrecondition(condition: .onQueue(queue))
            if let player = players[id] { return player }
            let data = ScannerSoundEngine.soundData(for: id)
            let player = try? AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue)
            players[id] = player
            return player
        }

        func preload() {
            queue.async { [self] in
                for id in SoundID.allCases where players[id] == nil {
                    player(for: id)?.prepareToPlay()
                }
            }
        }

        func play(_ id: SoundID) {
            queue.async { [self] in
                guard let player = player(for: id) else { return }
                if id == .scanTick && player.isPlaying { return }
                player.numberOfLoops = id == .scanTick ? -1 : 0
                player.currentTime = 0
                player.volume = 0.92
                player.play()
                if id == .scanTick {
                    // Keep the pulse audible but less prominent during a long wait.
                    player.setVolume(0.64, fadeDuration: 2.5)
                }
            }
        }

        func stop(_ id: SoundID? = nil) {
            queue.async { [self] in
                if let id { players[id]?.stop() }
                else { for player in players.values { player.stop() } }
            }
        }

        var isScanning: Bool { queue.sync { players[.scanTick]?.isPlaying == true } }
    }

    func preload() { playback.preload() }

    func playTargetAcquire() {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastAcquirePlayedAt >= 0.62 else { return }
        lastAcquirePlayedAt = now
        playSound(.acquire)
    }

    var isScanningLoopPlaying: Bool { playback.isScanning }

    func startScanningLoop() { playSound(.scanTick) }
    func stopScanningLoop() { playback.stop(.scanTick) }
    func stopAll() { playback.stop() }

    func playLockConfirm() {
        stopScanningLoop()
        playSound(.lockConfirm)
    }

    func playDismiss() {
        stopScanningLoop()
        playSound(.dismiss)
    }

    func playScanError() {
        stopScanningLoop()
        playSound(.error)
    }

    private func playSound(_ id: SoundID) {
        guard ScannerSettingsStore.shared.soundEffectsEnabled else { return }
        playback.play(id)
    }

    nonisolated static func soundData(for id: SoundID) -> Data {
        let filenames: [SoundID: String] = [.acquire: "focus", .scanTick: "scan", .lockConfirm: "lock", .dismiss: "dismiss"]
        if let name = filenames[id],
           let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "ScannerCues") {
            if id == .scanTick, let samples = readScanSamples(url) {
                return makeRecordedLoop(samples)
            }
            if let data = try? Data(contentsOf: url), data.count > 44 { return data }
        }
        if id == .scanTick, let url = Bundle.main.url(forResource: "scanner_scan_loop", withExtension: "wav"),
           let samples = readScanSamples(url) {
            return makeTickLoop(samples)
        }
        return synthesizeWAV(for: id)
    }

    nonisolated private static func readScanSamples(_ url: URL) -> [Float]? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0,
              file.processingFormat.sampleRate == 44_100, file.processingFormat.channelCount == 1,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil, let samples = buffer.floatChannelData?[0], buffer.frameLength > 0
        else { return nil }
        return Array(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
    }

    // The optional 667 ms clip cuts off halfway through its fifth tick. Loop the first
    // four full periods so the join has exactly the same cadence as the 149 ms ticks.
    nonisolated static func makeRecordedLoop(_ samples: [Float]) -> Data {
        let period = 6_566
        var loop = abs(samples.count - 29_415) <= 1 ? Array(samples.prefix(4 * period)) : samples
        let ramp = min(132, loop.count / 2)
        for i in 0..<ramp {
            let gain = Float(i) / Float(ramp)
            loop[i] *= gain
            loop[loop.count - 1 - i] *= gain
        }
        return makeWAVData(samples: loop)
    }

    // Rotate the quiet tail into the 40 ms lead-in without adding silence per repeat.
    nonisolated static func makeTickLoop(_ tick: [Float]) -> Data {
        let lead = min(1_764, tick.count)
        let loop = tick.suffix(lead) + tick.dropLast(lead)
        return makeWAVData(samples: loop.map { $0 * 0.16 })
    }

    nonisolated static func synthesizeWAV(for id: SoundID) -> Data {
        typealias Note = (freq: Float, endFreq: Float, harmonic: Float, subFreq: Float, start: Double, dur: Double, gain: Float, attackSec: Double)
        let notes: [Note]
        switch id {
        case .acquire:
            // The focus cue has three reflections, about 159 ms apart.
            let gains: [Float] = [1, 0.56, 0.23, 0.09]
            notes = gains.enumerated().flatMap { i, gain -> [Note] in
                let delay = Double(i) * 0.1588
                return [
                    (1981, 1981, 0, 0, delay + 0.008, 0.023, gain * 0.35, 0.003),
                    (1260, 1260, 0, 0, delay + 0.011, 0.019, gain * 0.078, 0.003),
                    (1981, 1981, 0, 0, delay + 0.042, 0.019, gain * 0.086, 0.003),
                    (1981, 1981, 0, 0, delay + 0.079, 0.012, gain * 0.026, 0.003)
                ]
            }
        case .scanTick:
            notes = [
                (1206, 1163, 1507, 0, 0.008, 0.024, 0.25, 0.002),
                (1206, 1185, 0, 0, 0.052, 0.018, 0.105, 0.002)
            ]
        case .lockConfirm:
            notes = [
                (2500, 2515, 0, 0, 0.008, 0.014, 0.19, 0.001),
                (2584, 2540, 0, 0, 0.025, 0.016, 0.13, 0.001),
                (4050, 4700, 0, 0, 0.047, 0.182, 0.082, 0.006),
                (4090, 4150, 0, 0, 0.24, 0.014, 0.033, 0.002),
                (4560, 4330, 0, 0, 0.283, 0.027, 0.068, 0.003)
            ]
        case .dismiss:
            notes = [
                (1570, 1570, 0, 0, 0.009, 0.022, 0.2, 0.001),
                (1570, 1350, 0, 0, 0.025, 0.018, 0.135, 0.001),
                (640, 605, 0, 0, 0.052, 0.058, 0.08, 0.003),
                (590, 590, 0, 0, 0.102, 0.044, 0.055, 0.003),
                (840, 815, 0, 0, 0.145, 0.049, 0.065, 0.003),
                (1580, 1550, 0, 0, 0.188, 0.038, 0.073, 0.003),
                (1570, 1510, 0, 0, 0.224, 0.062, 0.095, 0.003)
            ]
        case .error:
            notes = [
                (freq: 440, endFreq: 415, harmonic: 880, subFreq: 0, start: 0.0, dur: 0.065, gain: 0.55, attackSec: 0.004),
                (freq: 294, endFreq: 262, harmonic: 588, subFreq: 0, start: 0.075, dur: 0.090, gain: 0.52, attackSec: 0.004)
            ]
        }

        let sampleRate = 44_100
        let totalDur = id == .scanTick ? 0.14889 : (notes.map { $0.start + $0.dur }.max() ?? 0.12) + 0.020
        let totalSamples = max(1, Int(totalDur * Double(sampleRate)))
        var samples = [Float](repeating: 0, count: totalSamples)
        let dt = 1.0 / Float(sampleRate)

        for note in notes {
            let startIdx = Int(note.start * Double(sampleRate))
            let len = max(1, Int(note.dur * Double(sampleRate)))
            let attackSamples = max(1, Int(note.attackSec * Double(sampleRate)))
            let tau = max(0.010, Float(note.dur) * 0.45)
            var phase: Float = 0
            var harmPhase: Float = 0
            var subPhase: Float = 0

            for i in 0..<len {
                let idx = startIdx + i
                guard idx < totalSamples else { break }
                let progress = Float(i) / Float(max(1, len - 1))
                let instFreq = note.freq + (note.endFreq - note.freq) * progress
                phase += 2.0 * .pi * instFreq * dt

                let t = Float(i) * dt
                let attack = min(1.0, Float(i) / Float(attackSamples))
                let decay = expf(-t / tau)
                var sig = sinf(phase)
                if note.harmonic > 0 {
                    harmPhase += 2.0 * .pi * note.harmonic * dt
                    sig += 0.14 * sinf(harmPhase)
                }
                if note.subFreq > 0 {
                    subPhase += 2.0 * .pi * note.subFreq * dt
                    sig += 0.35 * sinf(subPhase)
                }
                samples[idx] += sig * note.gain * attack * decay
            }
        }

        // Two broadband transients precede the tonal part of each confirmation.
        if id == .lockConfirm || id == .dismiss {
            var seed: UInt32 = 23
            for start in [0.008, 0.025] {
                let offset = Int(start * Double(sampleRate))
                var previous: Float = 0
                for i in 0..<660 {
                    seed = 1664525 &* seed &+ 1013904223
                    let noise = Float(seed >> 16) / 32768 - 1
                    samples[offset + i] += (noise - previous) * 0.32 * expf(-Float(i) / 186)
                    previous = noise
                }
            }
        }
        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        if peak > 0.85 {
            let norm = 0.82 / peak
            for i in samples.indices { samples[i] *= norm }
        }

        if id == .scanTick { return makeTickLoop(samples) }
        return makeWAVData(samples: samples, sampleRate: sampleRate)
    }

    nonisolated static func makeWAVData(samples: [Float], sampleRate: Int = 44_100) -> Data {
        let numChannels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate = UInt32(sampleRate) * UInt32(numChannels) * UInt32(bitsPerSample / 8)
        let blockAlign = numChannels * (bitsPerSample / 8)
        let dataSize = UInt32(samples.count * Int(blockAlign))
        let riffSize = UInt32(36) + dataSize

        var data = Data(capacity: 44 + Int(dataSize))

        func appendUInt32(_ value: UInt32) {
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        func appendUInt16(_ value: UInt16) {
            var le = value.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        appendUInt32(riffSize)
        data.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"
        data.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        appendUInt32(16)
        appendUInt16(1) // PCM
        appendUInt16(numChannels)
        appendUInt32(UInt32(sampleRate))
        appendUInt32(byteRate)
        appendUInt16(blockAlign)
        appendUInt16(bitsPerSample)
        data.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        appendUInt32(dataSize)

        for sample in samples {
            let clamped = max(-1.0, min(1.0, sample))
            var pcm = Int16(clamped * Float(Int16.max)).littleEndian
            withUnsafeBytes(of: &pcm) { data.append(contentsOf: $0) }
        }
        return data
    }
}
