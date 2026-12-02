import AVFoundation

/// Joins a picture-only MP4 and its sound into one MP4 without converting anything (AVFoundation passthrough),
/// and takes the sound out of a video as an M4A: what ffmpeg does for Deviload on the computer.
enum MediaJoiner {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Writes `output` (an .mp4, or a .mov when the picture cannot go in an MP4; the URL actually written is
    /// returned). `durationMs`, when known, bounds the length: AVFoundation can misread fragmented files.
    static func join(video: URL, audio: URL, output: URL, durationMs: UInt64?) async throws -> URL {
        let pictureAsset = AVURLAsset(url: video)
        let soundAsset = AVURLAsset(url: audio)
        guard let picture = try await pictureAsset.loadTracks(withMediaType: .video).first else {
            throw Failure(message: String(localized: "The downloaded video has no picture."))
        }
        let sound = try await soundAsset.loadTracks(withMediaType: .audio).first
        let pictureRange = try await picture.load(.timeRange)
        var length = pictureRange.duration
        var soundRange: CMTimeRange?
        if let sound {
            let range = try await sound.load(.timeRange)
            soundRange = range
            if range.duration.isValid, range.duration.seconds > 0 { length = CMTimeMinimum(length, range.duration) }
        }
        if let durationMs, durationMs > 0 {
            length = CMTimeMinimum(length, CMTime(value: CMTimeValue(durationMs), timescale: 1000))
        }

        let composition = AVMutableComposition()
        guard let pictureTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw Failure(message: String(localized: "Could not join picture and sound."))
        }
        try pictureTrack.insertTimeRange(CMTimeRange(start: pictureRange.start, duration: length), of: picture, at: .zero)
        pictureTrack.preferredTransform = try await picture.load(.preferredTransform)
        if let sound, let soundRange, let soundTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try soundTrack.insertTimeRange(CMTimeRange(start: soundRange.start, duration: CMTimeMinimum(length, soundRange.duration)), of: sound, at: .zero)
        }
        return try await export(composition, preset: AVAssetExportPresetPassthrough, to: output, preferred: [.mp4, .mov])
    }

    /// The sound of a video as an AAC .m4a.
    static func extractSound(from video: URL, to output: URL) async throws -> URL {
        let asset = AVURLAsset(url: video)
        let sounds = try await asset.loadTracks(withMediaType: .audio)
        guard !sounds.isEmpty else {
            throw Failure(message: String(localized: "This video has no sound."))
        }
        return try await export(asset, preset: AVAssetExportPresetAppleM4A, to: output, preferred: [.m4a])
    }

    private static func export(_ asset: AVAsset, preset: String, to output: URL, preferred: [AVFileType]) async throws -> URL {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw Failure(message: String(localized: "Could not join picture and sound."))
        }
        guard let type = preferred.first(where: { session.supportedFileTypes.contains($0) }) else {
            throw Failure(message: String(localized: "This format cannot be saved on an iPhone."))
        }
        let target = type == .mov ? output.deletingPathExtension().appendingPathExtension("mov") : output
        try? FileManager.default.removeItem(at: target)
        session.outputURL = target
        session.outputFileType = type
        session.shouldOptimizeForNetworkUse = true
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously { continuation.resume() }
        }
        guard session.status == .completed else {
            try? FileManager.default.removeItem(at: target)
            throw Failure(message: session.error?.localizedDescription ?? String(localized: "Could not join picture and sound."))
        }
        return target
    }
}
