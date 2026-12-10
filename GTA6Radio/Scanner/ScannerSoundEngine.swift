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

    private var scanLoopTask: Task<Void, Never>?
    private var scanLoopPlayer: AVAudioPlayer?
    private var lastAcquirePlayedAt: CFTimeInterval = 0
    private var cachedWAVs: [SoundID: Data] = [:]
    private var playerPools: [SoundID: [AVAudioPlayer]] = [:]
    private var isPreloading = false

    var isScanningLoopActive: Bool {
        (scanLoopPlayer?.isPlaying ?? false) || scanLoopTask != nil
    }

    private init() {}

    /// Pre-synthesizes and prepares all WAV buffers (and loads extracted game scan loop WAV) off the main thread.
    func preload() {
        guard !isPreloading, playerPools.count < SoundID.allCases.count else { return }
        isPreloading = true
        Task.detached(priority: .utility) {
            var wavs: [SoundID: Data] = [:]
            for id in SoundID.allCases {
                wavs[id] = Self.synthesizeWAV(for: id)
            }
            let finalWavs = wavs
            let bundledLoopData: Data? = {
                guard let url = Bundle.main.url(forResource: "scanner_scan_loop", withExtension: "wav") else {
                    return nil
                }
                return try? Data(contentsOf: url)
            }()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.cachedWAVs = finalWavs
                for (id, data) in finalWavs {
                    let count = (id == .scanTick) ? 2 : 1
                    var pool: [AVAudioPlayer] = []
                    for _ in 0..<count {
                        if let p = try? AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue) {
                            p.prepareToPlay()
                            pool.append(p)
                        }
                    }
                    self.playerPools[id] = pool
                }
                if let bundledLoopData,
                   let loopPlayer = try? AVAudioPlayer(data: bundledLoopData, fileTypeHint: AVFileType.wav.rawValue) {
                    loopPlayer.numberOfLoops = -1
                    loopPlayer.volume = 0.88
                    loopPlayer.prepareToPlay()
                    self.scanLoopPlayer = loopPlayer
                }
                self.isPreloading = false
            }
        }
    }

    /// 1:1 with reference video focus chirp: crisp 1981Hz primary pulse + fading echoes at 156/312ms.
    func playTargetAcquire() {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastAcquirePlayedAt >= 1.5 else { return }
        lastAcquirePlayedAt = now
        playSound(.acquire)
    }

    /// 1:1 with reference video "哒哒哒" scanning loop: plays extracted 148.89ms double-tap loop WAV seamlessly.
    func startScanningFill() {
        stopScanningLoop()
        guard ScannerSettingsStore.shared.soundEffectsEnabled else { return }

        if let loopPlayer = scanLoopPlayer {
            loopPlayer.currentTime = 0
            loopPlayer.volume = 0.88
            if loopPlayer.play() {
                return
            }
        }
        if let url = Bundle.main.url(forResource: "scanner_scan_loop", withExtension: "wav"),
           let lp = try? AVAudioPlayer(contentsOf: url) {
            lp.numberOfLoops = -1
            lp.volume = 0.88
            lp.prepareToPlay()
            scanLoopPlayer = lp
            if lp.play() {
                return
            }
        }

        playSound(.scanTick, volume: 0.88)

        scanLoopTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 149_000_000)
                guard let self, !Task.isCancelled, ScannerSettingsStore.shared.soundEffectsEnabled else { break }
                self.playSound(.scanTick, volume: 0.86)
            }
        }
    }

    func stopScanningLoop() {
        scanLoopTask?.cancel()
        scanLoopTask = nil
        if let loopPlayer = scanLoopPlayer, loopPlayer.isPlaying {
            loopPlayer.stop()
            loopPlayer.currentTime = 0
        }
    }

    /// 1:1 with reference video completion chime: crisp 2500Hz snap + rising 4090->4700Hz crystalline chime.
    func playLockConfirm() {
        stopScanningLoop()
        playSound(.lockConfirm)
    }

    /// 1:1 with reference video card dismiss micro-chirp (~1647Hz dual click).
    func playDismiss() {
        stopScanningLoop()
        playSound(.dismiss)
    }

    /// Short low descending double-blip on non-vehicle or error.
    func playScanError() {
        stopScanningLoop()
        playSound(.error)
    }

    private func playSound(_ id: SoundID, volume: Float = 0.92) {
        guard ScannerSettingsStore.shared.soundEffectsEnabled else { return }

        if var pool = playerPools[id], !pool.isEmpty {
            if let idle = pool.first(where: { !$0.isPlaying }) {
                idle.currentTime = 0
                idle.volume = volume
                idle.play()
                return
            }
            let reused = pool.removeFirst()
            reused.stop()
            reused.currentTime = 0
            reused.volume = volume
            reused.play()
            pool.append(reused)
            playerPools[id] = pool
            return
        }

        let wav = cachedWAVs[id] ?? Self.synthesizeWAV(for: id)
        cachedWAVs[id] = wav
        guard let player = try? AVAudioPlayer(data: wav, fileTypeHint: AVFileType.wav.rawValue) else {
            return
        }
        player.volume = volume
        player.prepareToPlay()
        player.play()
        playerPools[id] = [player]
    }

    nonisolated static func synthesizeWAV(for id: SoundID) -> Data {
        let notes: [(freq: Float, endFreq: Float, harmonic: Float, subFreq: Float, start: Double, dur: Double, gain: Float, attackSec: Double)]
        switch id {
        case .acquire:
            notes = [
                (freq: 1981, endFreq: 1981, harmonic: 3962, subFreq: 0, start: 0.0, dur: 0.026, gain: 0.56, attackSec: 0.004),
                (freq: 1981, endFreq: 1981, harmonic: 0, subFreq: 0, start: 0.156, dur: 0.022, gain: 0.34, attackSec: 0.004),
                (freq: 1981, endFreq: 1981, harmonic: 0, subFreq: 0, start: 0.312, dur: 0.020, gain: 0.16, attackSec: 0.004)
            ]
        case .scanTick:
            notes = [
                (freq: 1206, endFreq: 1163, harmonic: 1507, subFreq: 0, start: 0.0, dur: 0.024, gain: 0.54, attackSec: 0.002),
                (freq: 1206, endFreq: 1185, harmonic: 0, subFreq: 0, start: 0.044, dur: 0.018, gain: 0.22, attackSec: 0.002)
            ]
        case .lockConfirm:
            notes = [
                (freq: 2584, endFreq: 2584, harmonic: 0, subFreq: 0, start: 0.0, dur: 0.024, gain: 0.48, attackSec: 0.003),
                (freq: 4090, endFreq: 4700, harmonic: 0, subFreq: 0, start: 0.024, dur: 0.185, gain: 0.46, attackSec: 0.004)
            ]
        case .dismiss:
            notes = [
                (freq: 1647, endFreq: 1647, harmonic: 0, subFreq: 0, start: 0.0, dur: 0.018, gain: 0.42, attackSec: 0.003),
                (freq: 1647, endFreq: 1480, harmonic: 0, subFreq: 0, start: 0.030, dur: 0.020, gain: 0.34, attackSec: 0.003)
            ]
        case .error:
            notes = [
                (freq: 440, endFreq: 415, harmonic: 880, subFreq: 0, start: 0.0, dur: 0.065, gain: 0.55, attackSec: 0.004),
                (freq: 294, endFreq: 262, harmonic: 588, subFreq: 0, start: 0.075, dur: 0.090, gain: 0.52, attackSec: 0.004)
            ]
        }

        let sampleRate = 44_100
        let totalDur = (notes.map { $0.start + $0.dur }.max() ?? 0.12) + 0.020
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

        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        if peak > 0.85 {
            let norm = 0.82 / peak
            for i in samples.indices { samples[i] *= norm }
        }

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
