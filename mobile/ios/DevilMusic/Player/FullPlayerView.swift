import AVKit
import SwiftUI

/// The full player: a sheet (swipe down to close) tinted by the cover's average colour, with the big cover or the
/// synced lyrics, a scrubbable progress bar and the transport controls.
struct FullPlayerView: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadCenter
    @EnvironmentObject private var router: Router
    /// The full player is a sheet, so its song menu opens the playlist picker from here.
    @State private var addToPlaylist: SongBatch?
    /// A lyric line the listener long-pressed, for its card.
    @State private var sharedLine: SharedLine?
    @State private var showLooks = false
    @ObservedObject private var looks = LookStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geometry in
            let full = max(120, min(geometry.size.width - 56, geometry.size.height * 0.44))
            let side = looks.current.layout == .compact ? full * 0.62 : full
            // A tall screen gives the keys more air; a short one keeps them together.
            let air = max(0, min(1, (geometry.size.height - 600) / 180))
            VStack(spacing: 0) {
                if player.showLyrics {
                    // Full-screen lyrics: the header, the lines, a grabber back to the player.
                    LyricsHeader()
                    LyricsPanel(clock: player.clock) { line in sharedLine = SharedLine(line: line) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    lyricsGrabber
                } else {
                    topBar
                    Spacer(minLength: 12)
                    ClipArea(clip: player.clip, side: side) { cover(side: side) }
                    Spacer(minLength: 12)
                    titleRow
                    if looks.current.layout == .compact {
                        LyricPreview(clock: player.clock).padding(.top, 14)
                    } else {
                        LyricChip(clock: player.clock).padding(.top, 12)
                    }
                    PlayerProgress(clock: player.clock).padding(.top, 4 + 6 * air)
                    controls.padding(.top, 8 + 10 * air)
                    bottomRow.padding(.top, 14 + 14 * air)
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 14)
        }
        .foregroundStyle(.white)
        .lookFont(looks.current)
        .background(LookBackground(look: looks.current, canvas: player.canvas, palette: player.palette, artwork: player.artwork, dim: player.showLyrics ? 0.38 : 0.22))
        .onChange(of: looks.current) { look in player.canvas.update(for: player.current, look: look) }
        .environment(\.colorScheme, .dark)
        .presentationDragIndicator(.hidden)
        .environment(\.pickPlaylist, { addToPlaylist = SongBatch(items: $0) })
        .background {
            // Separate hosts, so two kinds of sheet never compete for the same view.
            Color.clear.sheet(isPresented: $player.showQueue) {
                QueueView()
                    .environmentObject(player)
                    .environmentObject(library)
                    .environmentObject(downloads)
                    .environmentObject(router)
            }
            Color.clear.sheet(item: $addToPlaylist) { batch in
                AddToPlaylistSheet(items: batch.items)
                    .environmentObject(library)
            }
            Color.clear.sheet(isPresented: $player.showSound) {
                SoundSheet().environmentObject(player)
            }
            Color.clear.sheet(isPresented: $showLooks) { LooksSheet() }
            Color.clear.sheet(item: $sharedLine) { shared in
                if let song = player.current {
                    LyricCardSheet(line: shared.line, song: song, artwork: player.artwork, palette: player.palette)
                }
            }
        }
        // The video stops while nobody can see it; the audio goes on.
        .onAppear {
            player.clip.setVisible(scenePhase == .active)
            player.canvas.setVisible(scenePhase == .active)
        }
        .onDisappear {
            player.clip.setVisible(false)
            player.canvas.setVisible(false)
        }
        .onChange(of: scenePhase) { phase in
            player.clip.setVisible(phase == .active)
            player.canvas.setVisible(phase == .active)
        }
    }

    /// As YouTube Music: close at the left, the Song | Video switch in the middle, the song menu at the right.
    /// Dragging the bar down closes the player too.
    private var topBar: some View {
        ZStack {
            PlayerModeSwitch(clip: player.clip)
            HStack {
                Button { player.showFullPlayer = false } label: {
                    Image(systemName: "chevron.down")
                        .font(.title3.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Close"))
                Spacer()
                if let song = player.current {
                    Menu {
                        Button { showLooks = true } label: { Label("Looks", systemImage: "paintpalette") }
                        Divider()
                        SongMenu(item: song)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.title3.weight(.bold))
                            .rotationEffect(.degrees(90))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(Text("More"))
                }
            }
        }
        .padding(.top, 8)
        .padding(.horizontal, -8)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 8).onEnded { drag in
            if drag.translation.height > 50 { player.showFullPlayer = false }
        })
    }

    /// Back from the lyrics to the player.
    private var lyricsGrabber: some View {
        Capsule()
            .fill(.white.opacity(0.45))
            .frame(width: 40, height: 5)
            .frame(maxWidth: .infinity, minHeight: 34)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.easeInOut(duration: 0.35)) { player.showLyrics = false } }
            .gesture(DragGesture(minimumDistance: 8).onEnded { drag in
                if abs(drag.translation.height) > 30 { withAnimation(.easeInOut(duration: 0.35)) { player.showLyrics = false } }
            })
            .accessibilityLabel(Text("Back to the Player"))
            .accessibilityAddTraits(.isButton)
    }

    private func cover(side: CGFloat) -> some View {
        let shrink = player.isPlaying || player.isStarting ? 1.0 : 0.82
        return Group {
            if let artwork = player.artwork {
                Image(uiImage: artwork).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.white.opacity(0.08)
                    Image(systemName: "music.note").font(.system(size: side * 0.3)).foregroundStyle(.white.opacity(0.4))
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
        .scaleEffect(shrink)
        .animation(.easeOut(duration: 0.3), value: shrink)
        .frame(maxWidth: .infinity)
    }

    private var titleRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                MarqueeText(text: player.current?.title ?? "", font: .title3.weight(.bold))
                MarqueeText(text: player.current?.artistLine ?? "", font: .title3)
                    .foregroundStyle(.white.opacity(0.7))
                if player.playingOffline {
                    Label("Playing from this iPhone", systemImage: "arrow.down.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                }
                if case .failed(let message) = player.phase {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(2)
                        .padding(.top, 2)
                    if let notice = player.notice {
                        Text(notice).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                    }
                }
            }
            Spacer(minLength: 0)
            if let song = player.current {
                if song.isStreamable {
                    Button { library.toggleLike(song) } label: {
                        Image(systemName: library.isLiked(song) ? "heart.fill" : "heart")
                            .font(.title3)
                            .foregroundStyle(library.isLiked(song) ? Color.devil : Color.white.opacity(0.85))
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(library.isLiked(song) ? Text("Remove from Liked") : Text("Like"))
                }
            }
        }
    }

    private var controls: some View {
        HStack {
            Button { player.toggleShuffle() } label: {
                Image(systemName: player.shuffleMode == .smart ? "sparkles" : "shuffle")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(player.shuffle ? Color.white : Color.white.opacity(0.55))
            }
            .accessibilityLabel(player.shuffleMode == .smart ? Text("Smart Shuffle") : Text("Shuffle"))
            Spacer()
            Button { Haptics.tap(); player.previous() } label: {
                Image(systemName: "backward.fill").font(.system(size: 30))
            }
            .buttonStyle(PressScale())
            .accessibilityLabel(Text("Previous"))
            Spacer()
            Button { Haptics.tap(); player.togglePlay() } label: {
                ZStack {
                    if player.isStarting {
                        ProgressView().tint(.black).scaleEffect(1.3)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30, weight: .bold))
                            .contentTransitionSymbol()
                    }
                }
                // The one solid thing on the song's colours: a circle in the colour of the words.
                .foregroundStyle(Color.black.opacity(0.88))
                .frame(width: 76, height: 76)
                .background(Color(red: 0.965, green: 0.961, blue: 0.953), in: Circle())
                .contentShape(Circle())
            }
            .buttonStyle(PressScale())
            .accessibilityLabel(player.isPlaying || player.isStarting ? Text("Pause") : Text("Play"))
            Spacer()
            Button { Haptics.tap(); player.next() } label: {
                Image(systemName: "forward.fill").font(.system(size: 30))
            }
            .buttonStyle(PressScale())
            .disabled(!player.hasNext)
            .accessibilityLabel(Text("Next"))
            Spacer()
            Button { player.cycleRepeat() } label: {
                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(player.repeatMode == .off ? Color.white.opacity(0.55) : Color.white)
            }
            .accessibilityLabel(Text("Repeat"))
        }
        .buttonStyle(.plain)
    }

    private var bottomRow: some View {
        HStack {
            Button {
                withAnimation(.easeInOut(duration: 0.3)) { player.showLyrics.toggle() }
                if player.showLyrics { player.loadLyrics() }
            } label: {
                Image(systemName: player.showLyrics ? "quote.bubble.fill" : "quote.bubble")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("Lyrics"))
            Spacer()
            RouteButton()
                .frame(width: 44, height: 44)
            Spacer()
            Button { player.showSound = true } label: {
                Image(systemName: player.sleep != .off ? "moon.zzz.fill" : "slider.horizontal.3")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("Sound"))
            Spacer()
            if let song = player.current, song.isStreamable {
                DownloadButton(items: [song], size: 20)
                Spacer()
            }
            Button { player.showQueue = true } label: {
                Image(systemName: "list.bullet")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("Queue"))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.8))
    }
}

/// The cover, or the song's music video in its place when the video is on (tap it for full screen).
private struct ClipArea<Cover: View>: View {
    @ObservedObject var clip: ClipPlayer
    let side: CGFloat
    @ViewBuilder let cover: () -> Cover

    var body: some View {
        if clip.isOn {
            ZStack {
                // The layer is attached as soon as there is an item, and shows once its first picture is ready.
                if clip.state != .playing || !clip.ready {
                    cover().opacity(0.55)
                    status
                }
                if clip.state == .playing {
                    VideoLayerView(player: clip.video)
                        .frame(width: side, height: side)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
                        .opacity(clip.ready ? 1 : 0)
                        .onTapGesture { clip.fullScreen = true }
                        .accessibilityLabel(Text("Video"))
                        .accessibilityAddTraits(.isButton)
                }
            }
            .frame(maxWidth: .infinity)
            .animation(.easeInOut(duration: 0.3), value: clip.state)
            .animation(.easeInOut(duration: 0.35), value: clip.ready)
            .fullScreenCover(isPresented: $clip.fullScreen) { ClipFullScreen(clip: clip) }
        } else {
            cover()
        }
    }

    @ViewBuilder
    private var status: some View {
        switch clip.state {
        case .finding, .loading, .playing:
            ProgressView().tint(.white).scaleEffect(1.3)
        case .none:
            Label("No video for this song", systemImage: "film")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16).padding(.vertical, 10)
                .floatingSurface(cornerRadius: 18)
        case .failed(let message):
            Text(message)
                .font(.footnote.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .floatingSurface(cornerRadius: 18)
                .padding(.horizontal, 24)
        default:
            EmptyView()
        }
    }
}

/// The Song | Video switch of the top bar, as YouTube Music's: two icons in a glass capsule, a lighter pill behind
/// the chosen one sliding between them. Without a video the Video icon is dimmed, and a tap on it says why.
private struct PlayerModeSwitch: View {
    @ObservedObject var clip: ClipPlayer
    @EnvironmentObject private var player: PlayerModel
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 2) {
            segment(.song, symbol: "headphones", label: "Song", dimmed: false)
            segment(.video, symbol: "play.rectangle.fill", label: "Video", dimmed: !videoPossible)
        }
        .padding(3)
        .capsuleGlass()
        .animation(.easeOut(duration: 0.2), value: clip.mode)
        .overlay(alignment: .top) {
            if let hint = clip.hint {
                Text(hint)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .capsuleGlass()
                    .offset(y: 46)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
                    .allowsHitTesting(false)
            }
        }
    }

    private var videoPossible: Bool {
        player.current?.isStreamable == true && clip.availability != .none
    }

    private func segment(_ mode: ClipPlayer.Mode, symbol: String, label: LocalizedStringKey, dimmed: Bool) -> some View {
        let selected = clip.mode == mode
        return Button {
            Haptics.tap()
            clip.select(mode, for: player)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.white.opacity(selected ? 1 : (dimmed ? 0.28 : 0.6)))
                .frame(width: 48, height: 32)
                .background {
                    if selected {
                        Capsule()
                            .fill(Color.white.opacity(0.24))
                            .matchedGeometryEffect(id: "pill", in: pill)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(dimmed ? Text("No video for this song") : Text(""))
    }
}

/// AirPlay and Bluetooth output picker.
private struct RouteButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor.white.withAlphaComponent(0.8)
        view.activeTintColor = UIColor.white
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

/// The line of the song with its times. It alone follows the clock, so the player around it (and its menus) does
/// not redraw on every tick. While a finger is on it the time is read from the finger; when it is let go, the line
/// stays there until the player has arrived, so nothing jumps back.
private struct PlayerProgress: View {
    @ObservedObject var clock: PlaybackClock
    @EnvironmentObject private var player: PlayerModel
    @State private var scrubbing = false
    /// Let go, and waiting for the player to get there.
    @State private var settling = false
    @State private var scrubValue: Double = 0
    /// Gives the line back if the player never reports the new place; a new drag calls it off.
    @State private var release: Task<Void, Never>?

    var body: some View {
        let length = max(clock.duration, 1)
        let position = scrubbing || settling ? scrubValue : min(clock.elapsed, length)
        VStack(spacing: 2) {
            TimeLine(value: position, length: length, enabled: player.phase == .ready, onDrag: { value in
                release?.cancel()
                scrubValue = value
                scrubbing = true
            }, onEnd: { value in
                release?.cancel()
                scrubValue = value
                scrubbing = false
                settling = true
                player.seek(to: value)
                release = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    if !Task.isCancelled { settling = false }
                }
            })
            HStack {
                Text(verbatim: timeText(position))
                Spacer()
                Text(verbatim: "-" + timeText(max(0, clock.duration - position)))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(scrubbing ? 0.95 : 0.65))
        }
        .onChange(of: clock.elapsed) { elapsed in
            if settling && abs(elapsed - scrubValue) < 1.5 { settling = false }
        }
    }
}

/// A thin line that thickens under the finger, without a ball. The whole height of 32 points answers the finger.
private struct TimeLine: View {
    let value: Double
    let length: Double
    let enabled: Bool
    let onDrag: (Double) -> Void
    let onEnd: (Double) -> Void
    @State private var held = false

    var body: some View {
        GeometryReader { box in
            let width = max(box.size.width, 1)
            let part = CGFloat(min(max(value / length, 0), 1))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.26))
                Capsule().fill(Color.white).frame(width: max(held ? 8 : 4, width * part))
            }
            .frame(height: held ? 8 : 4)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            // On its own 32 points the line comes before the swipe that closes the player.
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard enabled else { return }
                        if !held {
                            held = true
                            Haptics.soft()
                        }
                        onDrag(Double(min(max(drag.location.x / width, 0), 1)) * length)
                    }
                    .onEnded { drag in
                        guard held else { return }
                        held = false
                        onEnd(Double(min(max(drag.location.x / width, 0), 1)) * length)
                    }
            )
            .animation(Look.press, value: held)
        }
        .frame(height: 32)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityElement()
        .accessibilityLabel(Text("Position in the song"))
        .accessibilityValue(Text(verbatim: timeText(value)))
        .accessibilityAdjustableAction { direction in
            guard enabled else { return }
            switch direction {
            case .increment: onEnd(min(length, value + 10))
            case .decrement: onEnd(max(0, value - 10))
            @unknown default: break
            }
        }
    }
}

/// Shrinks a control a little while it is pressed.
struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(Look.press, value: configuration.isPressed)
    }
}

extension View {
    /// The play symbol morphs into pause (iOS 17), or simply changes before it.
    @ViewBuilder
    func contentTransitionSymbol() -> some View {
        if #available(iOS 17.0, *) {
            self.contentTransition(.symbolEffect(.replace))
        } else {
            self
        }
    }
}

/// A lyric line chosen for a card (the sheet needs an identity).
struct SharedLine: Identifiable {
    let id = UUID()
    let line: LyricLine
}
