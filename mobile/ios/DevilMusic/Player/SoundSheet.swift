import SwiftUI

/// Sound settings from the full player: the equalizer (the desktop's presets and six bands), crossfade, DJ mix,
/// speed, the sleep timer and smart shuffle's share of recommendations.
struct SoundSheet: View {
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var settings = SoundSettings.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                // The rows of a grouped list are our plates, not the system's grey.
                Group {
                    equalizer
                    Section {
                        Picker(selection: $settings.crossfade) {
                            ForEach(settings.crossfades, id: \.self) { seconds in
                                if seconds == 0 { Text("Off").tag(0) } else { Text("\(seconds) s").tag(seconds) }
                            }
                        } label: { Label("Crossfade", systemImage: "arrow.left.and.right") }
                        Toggle(isOn: $settings.dj) { Label("DJ Mix", systemImage: "dial.medium") }
                    } header: {
                        Text("Between Songs")
                    } footer: {
                        Text("DJ Mix brings the next song in on the beat at the current tempo when both beats are clear; otherwise the songs crossfade.")
                    }
                    Section {
                        speedRow
                        sleepRow
                    } header: {
                        Text("Playback")
                    }
                    Section {
                        Toggle(isOn: $settings.smartEnabled) { Label("Smart Shuffle", systemImage: "shuffle") }
                        if settings.smartEnabled {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("Familiar")
                                    Spacer()
                                    Text("New")
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                Slider(value: $settings.smartShare, in: 0...0.5, step: 0.05)
                            }
                        }
                    } footer: {
                        Text("Tap Shuffle twice for smart shuffle: songs heard lately come later, and recommendations in the spirit of the queue join it.")
                    }
                }
                .listRowBackground(Color.plate)
            }
            .devilPage()
            .navigationTitle(Text("Sound"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private var equalizer: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(settings.presets, id: \.key) { preset in
                        Button { settings.choose(preset: preset.key) } label: {
                            Text(SoundSettings.name(of: preset.key))
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(settings.preset == preset.key ? Color.ink : Color.plate, in: Capsule())
                                .foregroundStyle(settings.preset == preset.key ? Color.page : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                    if settings.preset == "custom" {
                        Text("Custom")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.ink, in: Capsule())
                            .foregroundStyle(Color.page)
                    }
                }
            }
            ForEach(Array(settings.frequencies.enumerated()), id: \.offset) { position, hertz in
                HStack(spacing: 10) {
                    Text(verbatim: SoundSettings.frequencyText(hertz))
                        .font(.caption.monospacedDigit())
                        .frame(width: 38, alignment: .leading)
                        .foregroundStyle(.secondary)
                    Slider(value: Binding(get: { settings.bands[position] }, set: { settings.setBand(position, to: ($0 * 2).rounded() / 2) }), in: -12...12)
                        .tint(Color.ink)
                    Text(verbatim: String(format: "%+.1f", settings.bands[position]))
                        .font(.caption.monospacedDigit())
                        .frame(width: 40, alignment: .trailing)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Equalizer")
        }
    }

    /// Quick speeds as chips and a fine slider; the change glides and the pitch stays the same.
    private var speedRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Speed", systemImage: "gauge.with.dots.needle.67percent")
                Spacer()
                Text(verbatim: SoundSettings.speedText(player.speed)).font(.body.monospacedDigit().weight(.semibold)).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                ForEach(settings.speeds, id: \.self) { rate in
                    let chosen = abs(player.speed - rate) < 0.001
                    Button { Haptics.tap(); player.setSpeed(rate) } label: {
                        Text(verbatim: SoundSettings.speedText(rate))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(chosen ? Color.ink : Color.plate, in: Capsule())
                            .foregroundStyle(chosen ? Color.page : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            Slider(value: Binding(get: { player.speed }, set: { player.setSpeed($0) }), in: 0.5...2, step: 0.05) {
                Text("Speed")
            } minimumValueLabel: {
                Image(systemName: "tortoise.fill").foregroundStyle(.secondary)
            } maximumValueLabel: {
                Image(systemName: "hare.fill").foregroundStyle(.secondary)
            }
            .tint(Color.ink)
            Text("The pitch stays the same at every speed.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var sleepRow: some View {
        Menu {
            ForEach(settings.sleepMinutes, id: \.self) { minutes in
                Button { player.setSleep(minutes: minutes) } label: { Text("\(minutes) min") }
            }
            Button { player.setSleep(minutes: 0, endOfSong: true) } label: { Text("End of Song") }
            if player.sleep != .off {
                Button(role: .destructive) { player.setSleep(minutes: 0) } label: { Text("Turn Off") }
            }
        } label: {
            HStack {
                Label("Sleep Timer", systemImage: "moon.zzz")
                    .foregroundStyle(Color.primary)
                Spacer()
                sleepState.foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var sleepState: some View {
        switch player.sleep {
        case .off:
            Text("Off")
        case .endOfSong:
            Text("End of Song")
        case .at(let date):
            Text(timerInterval: Date()...max(Date(), date), countsDown: true)
                .monospacedDigit()
        }
    }
}
