import AVFoundation
import CoreAudio
import Foundation
import MediaToolbox
import os

/// Thread-safe runtime toggle synced from `RadioAudioController.autoVolumeLevelingEnabled`.
final class AudioLevelingSettings {
    static let shared = AudioLevelingSettings()
    private let lock = OSAllocatedUnfairLock(initialState: true)

    var isEnabled: Bool {
        get { lock.withLock { $0 } }
        set { lock.withLock { $0 = newValue } }
    }
}

/// Real-time stereo-linked envelope-following RMS Automatic Gain Control + soft brickwall limiter.
/// Safe for MTAudioProcessingTap render thread (no allocations, no locks inside `processSamples`).
final class AudioLevelingProcessor {
    private var currentGain: Float = 1.0
    private var smoothedRMS: Float = 0.18
    let targetRMS: Float

    private let noiseGateRMS: Float = 0.004
    private let minGain: Float = 0.35
    private let maxGain: Float = 3.20
    private let limiterThreshold: Float = 0.88

    init(targetRMS: Float = 0.21) {
        self.targetRMS = targetRMS
    }

    func reset() {
        currentGain = 1.0
        smoothedRMS = 0.18
    }

    /// Processes a single contiguous buffer (or mono array in tests).
    func processSamples(_ samples: UnsafeMutablePointer<Float>, count: Int, isEnabled: Bool) {
        guard count > 0, isEnabled else { return }
        let gain = updateEnvelopeAndGain(channelPointers: [samples], counts: [count])
        for i in 0..<count {
            samples[i] = Self.softLimit(samples[i] * gain, threshold: limiterThreshold)
        }
    }

    /// Stereo-linked multi-channel processing: computes 1 RMS & 1 gain across all channels so L/R never drift.
    func processStereoLinked(_ bufferList: UnsafeMutableAudioBufferListPointer, frames: Int, isEnabled: Bool) {
        guard frames > 0, isEnabled else { return }

        var pointers: [UnsafeMutablePointer<Float>] = []
        var counts: [Int] = []
        pointers.reserveCapacity(bufferList.count)
        counts.reserveCapacity(bufferList.count)

        for buf in bufferList {
            guard let mData = buf.mData else { continue }
            let channels = max(1, Int(buf.mNumberChannels))
            let sampleCount = min(frames * channels, Int(buf.mDataByteSize) / MemoryLayout<Float>.size)
            guard sampleCount > 0 else { continue }
            pointers.append(mData.assumingMemoryBound(to: Float.self))
            counts.append(sampleCount)
        }
        guard !pointers.isEmpty else { return }

        let gain = updateEnvelopeAndGain(channelPointers: pointers, counts: counts)
        for ch in 0..<pointers.count {
            let ptr = pointers[ch]
            let count = counts[ch]
            for i in 0..<count {
                ptr[i] = Self.softLimit(ptr[i] * gain, threshold: limiterThreshold)
            }
        }
    }

    private func updateEnvelopeAndGain(channelPointers: [UnsafeMutablePointer<Float>], counts: [Int]) -> Float {
        var sumSq: Float = 0.0
        var totalCount = 0
        for ch in 0..<channelPointers.count {
            let ptr = channelPointers[ch]
            let count = counts[ch]
            for i in 0..<count {
                let s = ptr[i]
                sumSq += s * s
            }
            totalCount += count
        }
        guard totalCount > 0 else { return currentGain }

        let blockRMS = sqrtf(sumSq / Float(totalCount))
        let alpha: Float = blockRMS > smoothedRMS ? 0.22 : 0.05
        smoothedRMS = smoothedRMS + alpha * (blockRMS - smoothedRMS)

        let desiredGain: Float
        if smoothedRMS < noiseGateRMS {
            desiredGain = 1.0
        } else {
            desiredGain = min(maxGain, max(minGain, targetRMS / max(smoothedRMS, noiseGateRMS)))
        }

        let gainStep: Float = desiredGain < currentGain ? 0.16 : 0.05
        currentGain = currentGain + gainStep * (desiredGain - currentGain)
        return currentGain
    }

    static func targetRMS(for kind: BroadcastSegmentKind) -> Float {
        switch kind {
        case .dj, .ident, .news, .talk:
            // Compensate for -17..-18 dBFS spoken DJ/station clips vs -10..-13 dBFS mastered tracks.
            return 0.27
        case .music, .ad, .demo, .off:
            return 0.21
        }
    }

    static func softLimit(_ sample: Float, threshold: Float = 0.88) -> Float {
        let absVal = abs(sample)
        guard absVal > threshold else { return sample }
        let sign: Float = sample >= 0 ? 1.0 : -1.0
        let excess = absVal - threshold
        let headroom = 1.0 - threshold
        return sign * (threshold + headroom * tanhf(excess / max(0.01, headroom)))
    }
}

enum AudioLevelingTapFactory {
    private final class TapContext {
        let processor: AudioLevelingProcessor
        var isFloatFormat = false

        init(targetRMS: Float) {
            self.processor = AudioLevelingProcessor(targetRMS: targetRMS)
        }
    }

    static func attachLevelingMix(to item: AVPlayerItem, kind: BroadcastSegmentKind = .music) {
        let targetRMS = AudioLevelingProcessor.targetRMS(for: kind)
        Task {
            guard let tracks = try? await item.asset.loadTracks(withMediaType: .audio),
                  let track = tracks.first,
                  let tap = makeTap(targetRMS: targetRMS) else {
                return
            }
            let params = AVMutableAudioMixInputParameters(track: track)
            params.audioTapProcessor = tap
            let mix = AVMutableAudioMix()
            mix.inputParameters = [params]
            await MainActor.run {
                if item.status != .failed && item.audioMix == nil {
                    item.audioMix = mix
                }
            }
        }
    }

    private static func makeTap(targetRMS: Float) -> MTAudioProcessingTap? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(TapContext(targetRMS: targetRMS)).toOpaque(),
            init: { _, clientInfo, tapStorageOut in
                tapStorageOut.pointee = clientInfo
            },
            finalize: { tap in
                let storage = MTAudioProcessingTapGetStorage(tap)
                Unmanaged<TapContext>.fromOpaque(storage).release()
            },
            prepare: { tap, _, processingFormat in
                let storage = MTAudioProcessingTapGetStorage(tap)
                let ctx = Unmanaged<TapContext>.fromOpaque(storage).takeUnretainedValue()
                ctx.processor.reset()
                let fmt = processingFormat.pointee
                ctx.isFloatFormat = (fmt.mFormatFlags & kAudioFormatFlagIsFloat) != 0
            },
            unprepare: { tap in
                let storage = MTAudioProcessingTapGetStorage(tap)
                let ctx = Unmanaged<TapContext>.fromOpaque(storage).takeUnretainedValue()
                ctx.processor.reset()
            },
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                var timeRange = CMTimeRange.zero
                let status = MTAudioProcessingTapGetSourceAudio(
                    tap,
                    numberFrames,
                    bufferListInOut,
                    flagsOut,
                    &timeRange,
                    numberFramesOut
                )
                guard status == noErr else { return }

                let storage = MTAudioProcessingTapGetStorage(tap)
                let ctx = Unmanaged<TapContext>.fromOpaque(storage).takeUnretainedValue()
                guard ctx.isFloatFormat else { return }

                let enabled = AudioLevelingSettings.shared.isEnabled
                let frames = Int(numberFramesOut.pointee)
                let abl = UnsafeMutableAudioBufferListPointer(bufferListInOut)
                ctx.processor.processStereoLinked(abl, frames: frames, isEnabled: enabled)
            }
        )

        var tapOut: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tapOut
        )
        guard status == noErr, let tapOut else {
            return nil
        }
        return tapOut
    }
}
