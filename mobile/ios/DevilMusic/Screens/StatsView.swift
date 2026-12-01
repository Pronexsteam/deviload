import Charts
import SwiftUI

/// Your listening on this iPhone: a week (the last seven days), a month or a year, with the minutes, the plays,
/// the listening per day (per month for a year), the top songs and artists, and Wrapped, the period as a short
/// story. Everything comes from what the core notes on the phone; nothing is sent anywhere.
struct StatsView: View {
    @EnvironmentObject private var player: PlayerModel
    @State private var period: StatsPeriod = .week
    @State private var stats: ListeningStats?
    @State private var showWrapped = false

    var body: some View {
        List {
            Section {
                Picker("Period", selection: $period) {
                    Text("Week").tag(StatsPeriod.week)
                    Text("Month").tag(StatsPeriod.month)
                    Text("Year").tag(StatsPeriod.year)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if let stats, stats.plays > 0 {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 18) {
                        figure(Int(stats.minutes), "minutes")
                        figure(Int(stats.plays), "plays")
                        figure(Int(stats.distinctArtists), "artists")
                    }
                    .padding(.vertical, 6)
                    chart(stats)
                        .frame(height: 160)
                        .padding(.vertical, 8)
                    Button { showWrapped = true } label: {
                        Label("Watch Wrapped", systemImage: "sparkles")
                    }
                    .disabled(stats.minutes < 10)
                }
                Section {
                    ForEach(Array(stats.songs.enumerated()), id: \.offset) { position, entry in
                        Button { player.play(stats.songs.map(\.item), startAt: entry.item) } label: {
                            HStack(spacing: 12) {
                                Text(verbatim: "\(position + 1)").font(.headline.monospacedDigit()).foregroundStyle(.secondary).frame(width: 24)
                                ArtworkView(url: entry.item.artworkUrl, size: 44, cornerRadius: 6)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: entry.item.title).font(.body).lineLimit(1)
                                    Text(verbatim: entry.item.artistLine).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text("\(Int(entry.seconds / 60)) min").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                } header: {
                    Text("Top Songs")
                }
                Section {
                    ForEach(Array(stats.artists.enumerated()), id: \.offset) { position, artist in
                        HStack(spacing: 12) {
                            Text(verbatim: "\(position + 1)").font(.headline.monospacedDigit()).foregroundStyle(.secondary).frame(width: 24)
                            Text(verbatim: artist.name).lineLimit(1)
                            Spacer()
                            Text("\(Int(artist.seconds / 60)) min").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Top Artists")
                }
            } else if stats != nil {
                Section {
                    Text("Listen for a while and your week, month and year appear here.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
        .miniPlayerInset()
        .navigationTitle(Text("Your Stats"))
        .task(id: period) { load() }
        .fullScreenCover(isPresented: $showWrapped) {
            if let stats { WrappedView(stats: stats) }
        }
        .onAppear { if ScreenshotMode.scene == "stats" { ScreenshotMode.readyLater("stats", after: 2) } }
    }

    private func load() {
        let offset = TimeZone.current.secondsFromGMT() / 60
        stats = try? listeningStats(period: period, back: 0, utcOffsetMinutes: Int32(offset))
    }

    private func figure(_ value: Int, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value.formatted()).font(.title.weight(.bold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func chart(_ stats: ListeningStats) -> some View {
        Chart {
            ForEach(Array(stats.days.enumerated()), id: \.offset) { _, day in
                BarMark(x: .value("Day", StatsLabels.short(day.label, period: stats.period)), y: .value("Minutes", day.seconds / 60))
                    .foregroundStyle(Color.devil.gradient)
                    .cornerRadius(3)
            }
        }
        .chartXAxis {
            AxisMarks { _ in AxisValueLabel().font(.caption2) }
        }
    }
}

/// Short names for the chart's bars: a weekday for a week, the day for a month, the month for a year.
enum StatsLabels {
    private static let input: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func date(_ label: String) -> Date? { input.date(from: label.count == 7 ? label + "-01" : label) }

    static func short(_ label: String, period: StatsPeriod) -> String {
        guard let date = date(label) else { return label }
        switch period {
        case .week: return date.formatted(.dateTime.weekday(.narrow))
        case .month: return date.formatted(.dateTime.day())
        case .year: return date.formatted(.dateTime.month(.narrow))
        }
    }

    static func long(_ label: String) -> String {
        guard let date = date(label) else { return label }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

/// Wrapped: the period as a few slides (desktop `music-wrapped-model.js`): the minutes, the top artist, the top
/// songs, the top artists, the best day, a summary. Each lasts a few seconds; a tap moves on, a tap at the left
/// goes back, the cross closes it.
struct WrappedView: View {
    let stats: ListeningStats
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var progress: Double = 0

    private static let slideSeconds = 4.6

    private enum Slide { case intro, minutes, artist, songs, artists, day, summary }

    private var slides: [Slide] {
        var list: [Slide] = [.intro, .minutes]
        if !stats.artists.isEmpty { list.append(.artist) }
        if !stats.songs.isEmpty { list.append(.songs) }
        if stats.artists.count > 1 { list.append(.artists) }
        if stats.period != .year, stats.days.filter({ $0.seconds > 0 }).count > 1 { list.append(.day) }
        list.append(.summary)
        return list
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color.devil, Color(red: 0.35, green: 0.05, blue: 0.2), .black], startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    ForEach(slides.indices, id: \.self) { position in
                        GeometryReader { box in
                            Capsule().fill(.white.opacity(0.3))
                            Capsule().fill(.white).frame(width: box.size.width * (position < index ? 1 : position == index ? progress : 0))
                        }
                        .frame(height: 3)
                    }
                }
                .padding(.top, 12)
                HStack {
                    Text("Devil Wrapped").font(.footnote.weight(.bold)).opacity(0.8)
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 40, height: 40) }
                        .accessibilityLabel(Text("Close"))
                }
                Spacer()
                slide(slides[min(index, slides.count - 1)])
                    .id(index)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                Spacer()
            }
            .padding(.horizontal, 24)
            .foregroundStyle(.white)
        }
        .contentShape(Rectangle())
        .onTapGesture { location in
            if location.x < 90 { step(-1) } else { step(1) }
        }
        .task(id: index) { await play() }
        .environment(\.colorScheme, .dark)
    }

    private func step(_ direction: Int) {
        let next = index + direction
        guard next >= 0 else { progress = 0; return }
        guard next < slides.count else { dismiss(); return }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { index = next }
    }

    private func play() async {
        progress = 0
        let steps = 46
        for _ in 0..<steps {
            try? await Task.sleep(nanoseconds: UInt64(Self.slideSeconds / Double(steps) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            progress += 1 / Double(steps)
        }
        if index + 1 < slides.count { withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { index += 1 } }
    }

    private var periodName: LocalizedStringKey {
        switch stats.period {
        case .week: return "Your week"
        case .month: return "Your month"
        case .year: return "Your year"
        }
    }

    @ViewBuilder
    private func slide(_ slide: Slide) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            switch slide {
            case .intro:
                Text(periodName).font(.system(size: 44, weight: .heavy))
                Text("in Devil Music").font(.title2.weight(.semibold)).opacity(0.8)
            case .minutes:
                Text("You listened for").font(.title2.weight(.semibold)).opacity(0.8)
                Text(verbatim: Int(stats.minutes).formatted()).font(.system(size: 72, weight: .heavy)).monospacedDigit()
                Text("minutes, \(Int(stats.plays)) plays").font(.title3.weight(.semibold)).opacity(0.8)
            case .artist:
                if let top = stats.artists.first {
                    Text("Your top artist").font(.title2.weight(.semibold)).opacity(0.8)
                    Text(verbatim: top.name).font(.system(size: 44, weight: .heavy)).lineLimit(3).minimumScaleFactor(0.5)
                    Text("\(Int(top.seconds / 60)) minutes together").font(.title3.weight(.semibold)).opacity(0.8)
                }
            case .songs:
                Text("Your top songs").font(.title2.weight(.semibold)).opacity(0.8)
                ForEach(Array(stats.songs.prefix(5).enumerated()), id: \.offset) { position, entry in
                    HStack(spacing: 12) {
                        Text(verbatim: "\(position + 1)").font(.title2.weight(.heavy)).frame(width: 28)
                        ArtworkView(url: entry.item.artworkUrl, size: 52, cornerRadius: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: entry.item.title).font(.headline).lineLimit(1)
                            Text(verbatim: entry.item.artistLine).font(.subheadline).opacity(0.75).lineLimit(1)
                        }
                    }
                }
            case .artists:
                Text("Your top artists").font(.title2.weight(.semibold)).opacity(0.8)
                ForEach(Array(stats.artists.prefix(5).enumerated()), id: \.offset) { position, artist in
                    HStack(spacing: 12) {
                        Text(verbatim: "\(position + 1)").font(.title2.weight(.heavy)).frame(width: 28)
                        Text(verbatim: artist.name).font(.title3.weight(.bold)).lineLimit(1)
                    }
                }
            case .day:
                if let best = stats.days.max(by: { $0.seconds < $1.seconds }) {
                    Text("Your biggest day").font(.title2.weight(.semibold)).opacity(0.8)
                    Text(verbatim: StatsLabels.long(best.label)).font(.system(size: 36, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.6)
                    Text("\(Int(best.seconds / 60)) minutes of music").font(.title3.weight(.semibold)).opacity(0.8)
                }
            case .summary:
                Text(periodName).font(.system(size: 36, weight: .heavy))
                Text("\(Int(stats.minutes)) minutes").font(.title2.weight(.bold))
                if let top = stats.artists.first { Text("Top artist: \(top.name)").font(.title3.weight(.semibold)) }
                ForEach(Array(stats.songs.prefix(3).enumerated()), id: \.offset) { position, entry in
                    Text(verbatim: "\(position + 1). \(entry.item.title)").font(.headline).lineLimit(1)
                }
            }
        }
    }
}
