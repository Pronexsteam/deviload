import Charts
import SwiftUI

/// Your listening on this iPhone: a week (the last seven days), a month or a year, with the minutes, the plays,
/// the listening per day (per month for a year), the top songs and artists, and Wrapped, the period as a short
/// story. Everything comes from what the core notes on the phone; nothing is sent anywhere.
struct StatsView: View {
    @EnvironmentObject private var player: PlayerModel
    @State private var period: StatsPeriod = .week
    @State private var stats: ListeningStats?
    @State private var wrapped: WrappedStory?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Picker("Period", selection: $period) {
                    Text("Week").tag(StatsPeriod.week)
                    Text("Month").tag(StatsPeriod.month)
                    Text("Year").tag(StatsPeriod.year)
                }
                .pickerStyle(.segmented)
                if let stats, stats.plays > 0 {
                    summaryCard(stats)
                    wrappedBanner(stats)
                    if !stats.songs.isEmpty { topSongs(stats) }
                    if !stats.artists.isEmpty { topArtists(stats) }
                } else if stats != nil {
                    Text("Listen for a while and your week, month and year appear here.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 40)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .miniPlayerInset()
        .devilPage()
        .navigationTitle(Text("Your Stats"))
        .task(id: period) { load() }
        .fullScreenCover(item: $wrapped) { story in WrappedView(stats: story.stats) }
        .onAppear { if ScreenshotMode.scene == "stats" { ScreenshotMode.readyLater("stats", after: 2) } }
    }

    private func load() {
        let offset = TimeZone.current.secondsFromGMT() / 60
        stats = try? listeningStats(period: period, back: 0, utcOffsetMinutes: Int32(offset))
    }

    /// The minutes large on a colourful card, the plays and artists beside them, and the listening per day.
    private func summaryCard(_ stats: ListeningStats) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(WrappedText.periodLabel(stats)).font(.caption.weight(.heavy)).textCase(.uppercase).opacity(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: Int(stats.minutes).formatted()).font(.system(size: 56, weight: .black, design: .rounded)).monospacedDigit()
                Text("minutes").font(.title3.weight(.bold)).opacity(0.85)
            }
            HStack(spacing: 22) {
                figure(Int(stats.plays), "plays")
                figure(Int(stats.distinctSongs), "songs")
                figure(Int(stats.distinctArtists), "artists")
            }
            Chart {
                ForEach(Array(stats.days.enumerated()), id: \.offset) { _, day in
                    BarMark(x: .value("Day", StatsLabels.short(day.label, period: stats.period)), y: .value("Minutes", day.seconds / 60))
                        .foregroundStyle(Color.white.opacity(0.9))
                        .cornerRadius(4)
                }
            }
            .chartYAxis(.hidden)
            .chartXAxis { AxisMarks { _ in AxisValueLabel().font(.caption2.weight(.semibold)).foregroundStyle(Color.white.opacity(0.8)) } }
            .frame(height: 120)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WrappedPalette.card(0), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func figure(_ value: Int, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: value.formatted()).font(.title2.weight(.heavy)).monospacedDigit()
            Text(label).font(.caption.weight(.semibold)).opacity(0.75)
        }
    }

    /// Desktop's Wrapped banner: a bright gradient that opens the story.
    private func wrappedBanner(_ stats: ListeningStats) -> some View {
        Button { wrapped = WrappedStory(stats: stats) } label: {
            HStack(spacing: 14) {
                Image(systemName: "sparkles").font(.title.weight(.bold))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Devil Wrapped").font(.title3.weight(.heavy))
                    Text("Watch Wrapped").font(.subheadline.weight(.semibold)).opacity(0.85)
                }
                Spacer()
                Image(systemName: "play.fill").font(.title3)
            }
            .foregroundStyle(.white)
            .padding(18)
            .background(
                LinearGradient(colors: [Color(hex: 0xE8284C), Color(hex: 0x7C3AED), Color(hex: 0x0EA5E9)], startPoint: .leading, endPoint: .trailing),
                in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(PressScale())
    }

    private func topSongs(_ stats: ListeningStats) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Top Songs").font(.title2.weight(.bold))
            ForEach(Array(stats.songs.enumerated()), id: \.offset) { position, entry in
                Button { player.play(stats.songs.map(\.item), startAt: entry.item) } label: {
                    HStack(spacing: 12) {
                        Text(verbatim: "\(position + 1)").font(.title3.weight(.heavy)).monospacedDigit().frame(width: 28)
                        ArtworkView(url: entry.item.artworkUrl, size: 54, cornerRadius: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: entry.item.title).font(.body.weight(.semibold)).lineLimit(1)
                            Text(verbatim: entry.item.artistLine).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text("\(Int(entry.seconds / 60)) min").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func topArtists(_ stats: ListeningStats) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Top Artists").font(.title2.weight(.bold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(Array(stats.artists.enumerated()), id: \.offset) { position, artist in
                        VStack(spacing: 6) {
                            ArtworkView(url: WrappedText.cover(of: artist.name, in: stats), size: 104, circle: true)
                            Text(verbatim: "\(position + 1). \(artist.name)").font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text("\(Int(artist.seconds / 60)) min").font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(width: 112)
                    }
                }
            }
        }
    }
}

/// The story the full-screen cover shows.
struct WrappedStory: Identifiable {
    let id = UUID()
    let stats: ListeningStats
}

/// Desktop Wrapped's colours: a bright colour fading into a dark one, a different pair for each page.
enum WrappedPalette {
    static let pairs: [(UInt32, UInt32)] = [
        (0xE8284C, 0x3B0A1F), (0x7C3AED, 0x140A2E), (0xF97316, 0x2A0E05), (0x0EA5E9, 0x04172A),
        (0xDB2777, 0x2A0718), (0x22C55E, 0x04200F), (0xE11D48, 0x1F0610), (0xA855F7, 0x12071F),
    ]

    static func card(_ index: Int) -> LinearGradient {
        let pair = pairs[index % pairs.count]
        return LinearGradient(colors: [Color(hex: pair.0), Color(hex: pair.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func page(_ index: Int) -> LinearGradient {
        let pair = pairs[index % pairs.count]
        return LinearGradient(stops: [.init(color: Color(hex: pair.0), location: 0), .init(color: Color(hex: pair.1), location: 0.55),
                                      .init(color: Color(hex: 0x05050A), location: 1)], startPoint: .topLeading, endPoint: .bottom)
    }

    static func accent(_ index: Int) -> Color { Color(hex: pairs[index % pairs.count].0) }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

enum WrappedText {
    /// "25 November – 1 December", "December 2026", "2026".
    static func periodLabel(_ stats: ListeningStats) -> String {
        guard let from = StatsLabels.date(stats.from), let to = StatsLabels.date(stats.to) else { return "" }
        switch stats.period {
        case .week: return (from..<to.addingTimeInterval(1)).formatted(.interval.day().month(.wide))
        case .month: return from.formatted(.dateTime.month(.wide).year())
        case .year: return from.formatted(.dateTime.year())
        }
    }

    /// An artist's picture for the story: the cover of their top song.
    static func cover(of artist: String, in stats: ListeningStats) -> String {
        let key = artist.lowercased()
        return stats.songs.first { $0.item.artists.first?.lowercased() == key }?.item.artworkUrl ?? ""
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
        case .week: return date.formatted(.dateTime.weekday(.abbreviated))
        case .month: return date.formatted(.dateTime.day())
        case .year: return date.formatted(.dateTime.month(.narrow))
        }
    }

    static func weekday(_ label: String) -> String {
        guard let date = date(label) else { return label }
        return date.formatted(.dateTime.weekday(.wide)).capitalized
    }
}

/// Wrapped, as desktop Devil Music draws it (`music-wrapped-model.js`, `music-wrapped.js`): story pages on
/// colourful gradients, each a few seconds long, with big numbers counting up, the top artist's picture, the top
/// songs with their covers, the artists with bars, the biggest day as a chart, and a summary card. A tap moves on,
/// a tap at the left goes back, a swipe down closes it.
struct WrappedView: View {
    let stats: ListeningStats
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    @State private var progress: Double = 0
    @State private var drag: CGFloat = 0

    private static let slideSeconds = 4.6

    private enum Slide { case intro, minutes, artist, songs, artists, day, summary }

    private var slides: [Slide] {
        var list: [Slide] = [.intro, .minutes]
        if !stats.artists.isEmpty { list.append(.artist) }
        if !stats.songs.isEmpty { list.append(.songs) }
        if stats.artists.count > 1 { list.append(.artists) }
        if stats.days.filter({ $0.seconds > 0 }).count > 1 { list.append(.day) }
        list.append(.summary)
        return list
    }

    var body: some View {
        let current = min(index, slides.count - 1)
        ZStack {
            WrappedPalette.page(current).ignoresSafeArea()
                .animation(.easeInOut(duration: 0.6), value: current)
            glows(current)
            VStack(spacing: 0) {
                bars
                    .padding(.top, 10)
                    .padding(.horizontal, 18)
                Spacer(minLength: 20)
                slide(slides[current])
                    .padding(.horizontal, 26)
                    .id(current)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                Spacer(minLength: 20)
                Text(verbatim: "Devil Wrapped").font(.footnote.weight(.heavy)).opacity(0.7).padding(.bottom, 16)
            }
            .foregroundStyle(.white)
        }
        .offset(y: max(0, drag))
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 10)
            .onChanged { value in drag = value.translation.height }
            .onEnded { value in
                if value.translation.height > 120 { dismiss() } else { withAnimation(.spring()) { drag = 0 } }
            })
        .simultaneousGesture(SpatialTapGesture().onEnded { tap in
            if tap.location.x < 100 { step(-1) } else { step(1) }
        })
        .task(id: index) { await play() }
        .statusBarHidden()
        .environment(\.colorScheme, .dark)
    }

    private var bars: some View {
        HStack(spacing: 5) {
            ForEach(slides.indices, id: \.self) { position in
                GeometryReader { box in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.28))
                        Capsule().fill(.white).frame(width: box.size.width * (position < index ? 1 : position == index ? progress : 0))
                    }
                }
                .frame(height: 4)
            }
        }
    }

    /// Soft still glows of the page's colour, as the desktop's (still: nothing moves while idle).
    private func glows(_ page: Int) -> some View {
        GeometryReader { box in
            ZStack {
                Circle().fill(WrappedPalette.accent(page).opacity(0.45)).frame(width: box.size.width * 0.9).blur(radius: 60)
                    .position(x: box.size.width * 0.15, y: box.size.height * 0.2)
                Circle().fill(Color.white.opacity(0.08)).frame(width: box.size.width * 0.8).blur(radius: 50)
                    .position(x: box.size.width * 0.9, y: box.size.height * 0.62)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func step(_ direction: Int) {
        let next = index + direction
        guard next >= 0 else { progress = 0; return }
        guard next < slides.count else { dismiss(); return }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { index = next }
    }

    private func play() async {
        progress = 0
        let steps = 92
        for _ in 0..<steps {
            try? await Task.sleep(nanoseconds: UInt64(Self.slideSeconds / Double(steps) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            progress += 1 / Double(steps)
        }
        if index + 1 < slides.count { withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { index += 1 } }
    }

    /// Desktop countUp: the number rises over the first part of the page and lands softly.
    private func counted(_ value: Double) -> Int {
        let t = min(1, max(0, progress / 0.45))
        return Int((value * (1 - pow(1 - t, 3))).rounded())
    }

    private func eyebrow(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.system(size: 15, weight: .heavy)).textCase(.uppercase).kerning(1.2).opacity(0.85)
    }

    private var periodWord: LocalizedStringKey {
        switch stats.period {
        case .week: return "Week"
        case .month: return "Month"
        case .year: return "Year"
        }
    }

    @ViewBuilder
    private func slide(_ slide: Slide) -> some View {
        switch slide {
        case .intro:
            VStack(spacing: 16) {
                eyebrow("in Devil Music")
                Text(verbatim: "Wrapped").font(.system(size: 64, weight: .black, design: .rounded))
                OutlinedText(text: periodWord, size: 78)
                Text(verbatim: WrappedText.periodLabel(stats)).font(.title3.weight(.semibold)).opacity(0.85)
            }
            .frame(maxWidth: .infinity)
        case .minutes:
            VStack(spacing: 10) {
                eyebrow("You listened for")
                Text(verbatim: counted(Double(stats.minutes)).formatted())
                    .font(.system(size: 96, weight: .black, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.4)
                Text("minutes").font(.title.weight(.bold))
                Text("\(Int(stats.plays)) listens").font(.title3.weight(.semibold)).opacity(0.8).padding(.top, 18)
                if stats.minutes >= 60 {
                    Text("That is about \(Int((Double(stats.minutes) / 60).rounded())) hours of music").font(.headline).opacity(0.7)
                }
            }
            .frame(maxWidth: .infinity)
        case .artist:
            if let top = stats.artists.first {
                VStack(spacing: 18) {
                    eyebrow("Your top artist")
                    ArtworkView(url: WrappedText.cover(of: top.name, in: stats), size: 240, circle: true)
                        .shadow(color: .black.opacity(0.45), radius: 30, y: 16)
                    Text(verbatim: top.name).font(.system(size: 44, weight: .black, design: .rounded)).multilineTextAlignment(.center)
                        .lineLimit(2).minimumScaleFactor(0.5)
                    Text("\(Int(top.seconds / 60)) minutes together").font(.title3.weight(.semibold)).opacity(0.85)
                }
                .frame(maxWidth: .infinity)
            }
        case .songs:
            VStack(alignment: .leading, spacing: 16) {
                eyebrow("Your top songs")
                ForEach(Array(stats.songs.prefix(5).enumerated()), id: \.offset) { position, entry in
                    HStack(spacing: 14) {
                        Text(verbatim: "\(position + 1)").font(.system(size: 34, weight: .black, design: .rounded)).frame(width: 34)
                        ArtworkView(url: entry.item.artworkUrl, size: 64, cornerRadius: 10)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: entry.item.title).font(.headline.weight(.heavy)).lineLimit(1)
                            Text(verbatim: entry.item.artistLine).font(.subheadline).opacity(0.75).lineLimit(1)
                        }
                    }
                    .opacity(progress > 0.05 + Double(position) * 0.07 ? 1 : 0)
                    .offset(y: progress > 0.05 + Double(position) * 0.07 ? 0 : 16)
                    .animation(.easeOut(duration: 0.4), value: progress > 0.05 + Double(position) * 0.07)
                }
            }
        case .artists:
            let most = max(1, stats.artists.prefix(5).map(\.seconds).max() ?? 1)
            VStack(alignment: .leading, spacing: 18) {
                eyebrow("Your top artists")
                ForEach(Array(stats.artists.prefix(5).enumerated()), id: \.offset) { position, artist in
                    HStack(alignment: .top, spacing: 14) {
                        Text(verbatim: "\(position + 1)").font(.system(size: 34, weight: .black, design: .rounded)).frame(width: 34)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: artist.name).font(.title3.weight(.heavy)).lineLimit(1)
                            GeometryReader { box in
                                Capsule().fill(.white.opacity(0.85))
                                    .frame(width: max(8, box.size.width * artist.seconds / most * min(1, max(0, (progress - 0.15 - Double(position) * 0.07) / 0.4))))
                            }
                            .frame(height: 8)
                            Text("\(Int(artist.seconds / 60)) min").font(.caption.weight(.semibold)).opacity(0.75)
                        }
                    }
                }
            }
        case .day:
            if let best = stats.days.enumerated().max(by: { $0.element.seconds < $1.element.seconds }) {
                let most = max(1, best.element.seconds)
                let shown = Array(stats.days.suffix(stats.period == .week ? 7 : 12).enumerated())
                VStack(spacing: 12) {
                    eyebrow("Your biggest day")
                    Text(verbatim: stats.period == .year ? StatsLabels.short(best.element.label, period: .year) : StatsLabels.weekday(best.element.label))
                        .font(.system(size: 52, weight: .black, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
                    Text("\(counted(best.element.seconds / 60)) minutes of music").font(.title3.weight(.semibold)).opacity(0.85)
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(shown, id: \.offset) { _, day in
                            VStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(day.label == best.element.label ? Color.white : Color.white.opacity(0.35))
                                    .frame(height: max(6, 200 * day.seconds / most * min(1, max(0, (progress - 0.2) / 0.35))))
                                Text(verbatim: StatsLabels.short(day.label, period: stats.period)).font(.caption2.weight(.bold)).opacity(0.75)
                            }
                        }
                    }
                    .frame(height: 230, alignment: .bottom)
                    .padding(.top, 20)
                }
                .frame(maxWidth: .infinity)
            }
        case .summary:
            VStack(alignment: .leading, spacing: 16) {
                eyebrow("Devil Wrapped")
                Text(verbatim: WrappedText.periodLabel(stats)).font(.subheadline.weight(.semibold)).opacity(0.7)
                HStack(spacing: -18) {
                    ForEach(Array(stats.songs.prefix(3).enumerated()), id: \.offset) { _, entry in
                        ArtworkView(url: entry.item.artworkUrl, size: 92, cornerRadius: 14)
                            .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: Int(stats.minutes).formatted()).font(.system(size: 52, weight: .black, design: .rounded)).monospacedDigit()
                    Text("minutes").font(.title3.weight(.bold))
                }
                if let top = stats.artists.first {
                    Text("Top artist: \(top.name)").font(.headline)
                }
                ForEach(Array(stats.songs.prefix(3).enumerated()), id: \.offset) { position, entry in
                    Text(verbatim: "\(position + 1). \(entry.item.title)").font(.headline.weight(.semibold)).lineLimit(1)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: 0x0A0A12).opacity(0.55), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1))
        }
    }
}

/// Big outlined text (the desktop's period word on the first page).
private struct OutlinedText: View {
    let text: LocalizedStringKey
    let size: CGFloat

    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { step in
                let angle = Double(step) * .pi / 4
                Text(text).font(.system(size: size, weight: .black, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                    .offset(x: cos(angle) * 1.6, y: sin(angle) * 1.6)
            }
            Text(text).font(.system(size: size, weight: .black, design: .rounded)).foregroundStyle(WrappedPalette.accent(1))
                .blendMode(.destinationOut)
        }
        .compositingGroup()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}
