import Foundation
import SwiftUI

/// The listener's sound choices, kept on this iPhone (desktop `soundSettings`): the equalizer preset and its six
/// bands, the crossfade length, DJ mix, smart shuffle's share of recommendations and the playback speed.
@MainActor
final class SoundSettings: ObservableObject {
    static let shared = SoundSettings()

    /// "flat", "bass", "voice", "night", or "custom" for bands the listener moved.
    @Published private(set) var preset: String
    @Published private(set) var bands: [Double]
    /// Seconds two songs overlap (0: none).
    @Published var crossfade: Int { didSet { defaults.set(crossfade, forKey: Keys.crossfade) } }
    /// DJ mix: the next song comes in on the beat at the current tempo (when both beats are clear).
    @Published var dj: Bool { didSet { defaults.set(dj, forKey: Keys.dj) } }
    /// Whether the shuffle button has the smart step (shuffle, then smart shuffle).
    @Published var smartEnabled: Bool { didSet { defaults.set(smartEnabled, forKey: Keys.smart) } }
    /// Smart shuffle's share of recommendations, 0 to 0.5.
    @Published var smartShare: Double { didSet { defaults.set(smartShare, forKey: Keys.share) } }
    @Published var speed: Double { didSet { defaults.set(speed, forKey: Keys.speed) } }

    let frequencies: [Double] = equalizerFrequencies()
    let presets: [EqualizerPreset] = equalizerPresets()
    let crossfades: [Int] = crossfadeChoices().map { Int($0) }
    let speeds: [Double] = speedChoices()
    let sleepMinutes: [Int] = sleepChoices().map { Int($0) }

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let preset = "sound.preset", bands = "sound.bands", crossfade = "sound.crossfade", dj = "sound.dj"
        static let smart = "sound.smart", share = "sound.smartShare", speed = "sound.speed"
    }

    private init() {
        let stored = defaults.array(forKey: Keys.bands) as? [Double]
        preset = defaults.string(forKey: Keys.preset) ?? "flat"
        bands = (stored?.count == 6 ? stored : nil) ?? [0, 0, 0, 0, 0, 0]
        crossfade = defaults.object(forKey: Keys.crossfade) as? Int ?? 0
        dj = defaults.bool(forKey: Keys.dj)
        smartEnabled = defaults.object(forKey: Keys.smart) as? Bool ?? true
        let limits = smartShareLimits()
        smartShare = defaults.object(forKey: Keys.share) as? Double ?? (limits.first ?? 0.25)
        speed = defaults.object(forKey: Keys.speed) as? Double ?? 1
        EqualizerState.shared.set(bands: bands)
    }

    func choose(preset key: String) {
        guard let found = presets.first(where: { $0.key == key }) else { return }
        preset = key
        bands = found.bands
        save()
    }

    func setBand(_ index: Int, to gain: Double) {
        guard bands.indices.contains(index) else { return }
        bands[index] = max(-12, min(12, gain))
        preset = presets.first(where: { $0.bands == bands })?.key ?? "custom"
        save()
    }

    private func save() {
        defaults.set(preset, forKey: Keys.preset)
        defaults.set(bands, forKey: Keys.bands)
        EqualizerState.shared.set(bands: bands)
    }

    /// The preset's name in the listener's language.
    static func name(of key: String) -> LocalizedStringKey {
        switch key {
        case "flat": return "Flat"
        case "bass": return "Bass"
        case "voice": return "Voice"
        case "night": return "Night"
        default: return "Custom"
        }
    }

    /// "60 Hz", "3.5 kHz".
    static func frequencyText(_ hertz: Double) -> String {
        hertz >= 1000 ? String(format: hertz.truncatingRemainder(dividingBy: 1000) == 0 ? "%.0fk" : "%.1fk", hertz / 1000) : String(format: "%.0f", hertz)
    }

    /// "1.25×".
    static func speedText(_ rate: Double) -> String {
        let text = String(format: "%.2f", rate).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
        return text + "\u{00D7}"
    }
}
