import AVFoundation
import MediaToolbox
import os

/// The equalizer, as an audio tap on each AVPlayerItem (MTAudioProcessingTap): AVPlayer keeps playing from the
/// core's relay or the saved file, the lock screen and AirPlay work as before. The six peaking filters are the
/// desktop's (`Core.equalizerCoefficients`, computed once per change for 44.1 and 48 kHz, never on the audio
/// thread); the tap reads them under a lock it only tries, so the audio thread never waits.
final class EqualizerState: @unchecked Sendable {
    static let shared = EqualizerState()

    private let lock: UnsafeMutablePointer<os_unfair_lock> = {
        let lock = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        return lock
    }()
    private var table: [Double: [Double]] = [:]
    private var generation = 0

    /// New gains (dB per band); flat bands bypass the filters.
    func set(bands: [Double]) {
        var next: [Double: [Double]] = [:]
        for rate in [44_100.0, 48_000.0] { next[rate] = equalizerCoefficients(bands: bands, sampleRate: rate) }
        os_unfair_lock_lock(lock)
        table = next
        generation += 1
        os_unfair_lock_unlock(lock)
    }

    /// The coefficients for `rate` when they changed since `known`; nil when unchanged or the lock is busy.
    fileprivate func read(rate: Double, known: Int) -> (Int, [Double])? {
        guard os_unfair_lock_trylock(lock) else { return nil }
        defer { os_unfair_lock_unlock(lock) }
        guard generation != known else { return nil }
        let nearest = table.keys.min { abs($0 - rate) < abs($1 - rate) }
        return (generation, nearest.flatMap { table[$0] } ?? [])
    }
}

/// One tap's filter state: the coefficients it uses and two delays per band and channel.
private final class TapContext {
    let state: EqualizerState
    var rate = 44_100.0
    var usable = false
    var generation = -1
    var coefficients: [Double] = []
    var delays: [Double] = []
    var channels = 0

    init(state: EqualizerState) { self.state = state }

    func prepare(_ format: AudioStreamBasicDescription) {
        rate = format.mSampleRate
        let float = format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && format.mBitsPerChannel == 32
        let separate = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        usable = float && separate
        channels = Int(format.mChannelsPerFrame)
        generation = -1
    }

    func process(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int) {
        guard usable else { return }
        if let (next, values) = state.read(rate: rate, known: generation) {
            generation = next
            if values.count != coefficients.count { delays = [Double](repeating: 0, count: (values.count / 5) * 2 * max(buffers.count, 1)) }
            coefficients = values
        }
        let bands = coefficients.count / 5
        guard bands > 0, coefficients.count == bands * 5 + 1 else { return }
        let gain = Float(coefficients[bands * 5])
        if delays.count < bands * 2 * buffers.count { delays = [Double](repeating: 0, count: bands * 2 * buffers.count) }
        for (channel, buffer) in buffers.enumerated() {
            guard let raw = buffer.mData else { continue }
            let samples = raw.assumingMemoryBound(to: Float.self)
            let count = min(frames, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
            for band in 0..<bands {
                let c = band * 5
                let (b0, b1, b2, a1, a2) = (coefficients[c], coefficients[c + 1], coefficients[c + 2], coefficients[c + 3], coefficients[c + 4])
                let d = (channel * bands + band) * 2
                var z1 = delays[d], z2 = delays[d + 1]
                for i in 0..<count {
                    let x = Double(samples[i])
                    let y = b0 * x + z1
                    z1 = b1 * x - a1 * y + z2
                    z2 = b2 * x - a2 * y
                    samples[i] = Float(y)
                }
                delays[d] = z1.isFinite ? z1 : 0
                delays[d + 1] = z2.isFinite ? z2 : 0
            }
            for i in 0..<count { samples[i] *= gain }
        }
    }
}

enum EqualizerTap {
    /// Puts the equalizer on the item's audio track (loaded first; a failure leaves the sound as it is).
    @MainActor
    static func attach(to item: AVPlayerItem) {
        let asset = item.asset
        Task {
            guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return }
            guard let tap = makeTap() else { return }
            let parameters = AVMutableAudioMixInputParameters(track: track)
            parameters.audioTapProcessor = tap
            let mix = AVMutableAudioMix()
            mix.inputParameters = [parameters]
            await MainActor.run { item.audioMix = mix }
        }
    }

    private static func makeTap() -> MTAudioProcessingTap? {
        let context = TapContext(state: .shared)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: UnsafeMutableRawPointer(Unmanaged.passRetained(context).toOpaque()),
            init: { _, clientInfo, storage in storage.pointee = clientInfo },
            finalize: { tap in Unmanaged<TapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare: { tap, _, format in
                Unmanaged<TapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue().prepare(format.pointee)
            },
            unprepare: { _ in },
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else { return }
                let context = Unmanaged<TapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                context.process(UnsafeMutableAudioBufferListPointer(buffers), frames: Int(framesOut.pointee))
            })
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        if status != noErr {
            // The context was handed to a tap that does not exist: release it here.
            Unmanaged<TapContext>.fromOpaque(callbacks.clientInfo!).release()
            return nil
        }
        return tap
    }
}
