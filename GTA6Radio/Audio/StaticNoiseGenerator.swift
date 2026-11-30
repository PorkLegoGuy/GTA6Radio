import AVFoundation
import Foundation

/// Band-pass analog FM static burst & mechanical detent click modeled on gtamusic.fun's static.ts.
final class StaticNoiseGenerator {
    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var isEngineConfigured = false

    private let lock = NSLock()
    private var remainingSamples: Int = 0
    private var totalSamples: Int = 1
    private var clickSamples: Int = 0
    private var lpState: Float = 0
    private var hpPrevIn: Float = 0
    private var hpState: Float = 0
    private var lfsr: UInt32 = 0xACE1_1337
    private var sampleRate: Double = 44100
    private var isContinuousTuning: Bool = false
    private var fadeOutRemaining: Int = 0
    private var fadeOutTotal: Int = 1
    private var driftPhase: Float = 0
    private var idleStopWorkItem: DispatchWorkItem?

    func triggerTuningBurst(duration: TimeInterval = 0.24, includeClick: Bool = true) {
        configureIfNeeded()
        guard isEngineConfigured else { return }

        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                return
            }
        }

        let samples = max(1, Int(duration * sampleRate))
        let click = includeClick ? max(1, Int(0.012 * sampleRate)) : 0
        lock.lock()
        totalSamples = samples
        remainingSamples = samples
        clickSamples = click
        lock.unlock()
        scheduleIdlePause(after: duration + 0.18)
    }

    func triggerDetentClick() {
        configureIfNeeded()
        guard isEngineConfigured else { return }
        if !engine.isRunning {
            try? engine.start()
        }
        lock.lock()
        clickSamples = max(1, Int(0.010 * sampleRate))
        if remainingSamples <= 0 {
            totalSamples = clickSamples
            remainingSamples = clickSamples
        }
        lock.unlock()
        scheduleIdlePause(after: 0.15)
    }

    func startContinuousTuningStatic(includeClick: Bool = true) {
        configureIfNeeded()
        guard isEngineConfigured else { return }

        idleStopWorkItem?.cancel()
        idleStopWorkItem = nil

        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                return
            }
        }

        let click = includeClick ? max(1, Int(0.012 * sampleRate)) : 0
        lock.lock()
        isContinuousTuning = true
        fadeOutRemaining = 0
        remainingSamples = 0
        if click > 0 {
            clickSamples = click
        }
        lock.unlock()
    }

    func stopTuningStatic(fadeOutDuration: TimeInterval = 0.28) {
        lock.lock()
        let wasContinuous = isContinuousTuning
        isContinuousTuning = false
        if wasContinuous {
            let fadeSamples = max(1, Int(fadeOutDuration * sampleRate))
            fadeOutTotal = fadeSamples
            fadeOutRemaining = fadeSamples
        }
        lock.unlock()

        if wasContinuous {
            scheduleIdlePause(after: fadeOutDuration + 0.16)
        }
    }

    func stop() {
        idleStopWorkItem?.cancel()
        idleStopWorkItem = nil
        lock.lock()
        isContinuousTuning = false
        fadeOutRemaining = 0
        remainingSamples = 0
        clickSamples = 0
        lock.unlock()
        if engine.isRunning {
            engine.pause()
        }
    }

    private func scheduleIdlePause(after delay: TimeInterval) {
        idleStopWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let isIdle = !self.isContinuousTuning
                && self.fadeOutRemaining <= 0
                && self.remainingSamples <= 0
                && self.clickSamples <= 0
            self.lock.unlock()
            if isIdle && self.engine.isRunning {
                self.engine.pause()
            }
        }
        idleStopWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func configureIfNeeded() {
        guard !isEngineConfigured else { return }
        let format = engine.outputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }
        sampleRate = format.sampleRate

        let node = AVAudioSourceNode { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)

            self.lock.lock()
            let continuous = self.isContinuousTuning
            var fadeRem = self.fadeOutRemaining
            let fadeTot = max(1, self.fadeOutTotal)
            var rem = self.remainingSamples
            let tot = max(1, self.totalSamples)
            var clickRem = self.clickSamples
            self.lock.unlock()

            guard continuous || fadeRem > 0 || rem > 0 || clickRem > 0 else {
                for buffer in abl {
                    if let ptr = buffer.mData {
                        memset(ptr, 0, Int(buffer.mDataByteSize))
                    }
                }
                return noErr
            }

            let frames = Int(frameCount)
            let driftStep = Float(2.0 * Double.pi * 0.45 / max(1.0, self.sampleRate))
            for i in 0..<frames {
                var sample: Float = 0

                if continuous || fadeRem > 0 || rem > 0 {
                    // Fast xorshift noise + sparse FM crackle spikes (0.15% probability)
                    self.lfsr ^= self.lfsr << 13
                    self.lfsr ^= self.lfsr >> 17
                    self.lfsr ^= self.lfsr << 5
                    let norm = Float(Int32(bitPattern: self.lfsr)) / Float(Int32.max)
                    let crackle: Float = (self.lfsr % 650 == 0) ? norm * 2.4 : 0
                    let raw = norm * 0.55 + crackle

                    // Simple band-pass around ~2.4 kHz
                    self.hpState = 0.78 * (self.hpState + raw - self.hpPrevIn)
                    self.hpPrevIn = raw
                    self.lpState += 0.35 * (self.hpState - self.lpState)

                    if continuous || fadeRem > 0 {
                        self.driftPhase += driftStep
                        if self.driftPhase > Float(2.0 * Double.pi) {
                            self.driftPhase -= Float(2.0 * Double.pi)
                        }
                        let drift = 0.78 + 0.22 * sinf(self.driftPhase)
                        let fadeEnv: Float = continuous ? 1.0 : (Float(fadeRem) / Float(fadeTot))
                        sample += self.lpState * drift * fadeEnv * 0.14
                        if fadeRem > 0 {
                            fadeRem -= 1
                        }
                    }

                    if rem > 0 {
                        let progress = 1.0 - (Float(rem) / Float(tot))
                        let attack = min(1.0, progress / 0.08)
                        let decay = powf(max(0, 1.0 - progress), 1.4)
                        let env = attack * decay
                        sample += self.lpState * env * 0.22
                        rem -= 1
                    }
                }

                if clickRem > 0 {
                    let clickEnv = Float(clickRem) / Float(max(1, Int(0.012 * self.sampleRate)))
                    let phase = Float(clickRem) * 0.28
                    sample += sinf(phase) * clickEnv * 0.16
                    clickRem -= 1
                }

                for buffer in abl {
                    if let data = buffer.mData?.assumingMemoryBound(to: Float.self) {
                        data[i] = sample
                    }
                }
            }

            self.lock.lock()
            self.fadeOutRemaining = fadeRem
            self.remainingSamples = rem
            self.clickSamples = clickRem
            self.lock.unlock()
            return noErr
        }

        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.85
        sourceNode = node
        isEngineConfigured = true
    }
}
