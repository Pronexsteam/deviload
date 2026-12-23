import SwiftUI

/// The player's queue (the list button): the song now playing, Up Next (drag to reorder with Edit, swipe to remove,
/// tap to play) and what played before in this session.
struct QueueView: View {
    @EnvironmentObject private var player: PlayerModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                // The rows of a grouped list are our plates, not the system's grey.
                Group {
                    if let current = player.current {
                        Section {
                            SongRow(item: current, artworkSize: 52)
                        } header: {
                            Text("Now Playing")
                        }
                    }
                    Section {
                        if player.upNext.isEmpty {
                            Text("Nothing is queued. Long-press a song and choose Play Next or Add to Queue.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(Array(player.upNext.enumerated()), id: \.offset) { position, song in
                            Button { player.jump(toUpNext: position) } label: {
                                HStack {
                                    SongRow(item: song)
                                    if player.isRecommendation(song) {
                                        Image(systemName: "sparkles").font(.caption).foregroundStyle(Color.devil)
                                            .accessibilityLabel(Text("Recommended"))
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        .onMove { player.moveUpNext(from: $0, to: $1) }
                        .onDelete { player.removeUpNext(at: $0) }
                    } header: {
                        HStack {
                            Text("Up Next")
                            Spacer()
                            Button { player.toggleShuffle() } label: {
                                Image(systemName: player.shuffleMode == .smart ? "sparkles" : "shuffle").foregroundStyle(player.shuffle ? Color.devil : Color.secondary)
                            }
                            .accessibilityLabel(Text("Shuffle"))
                            Button { player.cycleRepeat() } label: {
                                Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat")
                                    .foregroundStyle(player.repeatMode == .off ? Color.secondary : Color.devil)
                            }
                            .accessibilityLabel(Text("Repeat"))
                        }
                        .textCase(nil)
                    }
                    let earlier = player.history.filter { $0.id != player.current?.id }
                    if !earlier.isEmpty {
                        Section {
                            ForEach(Array(earlier.prefix(30).enumerated()), id: \.offset) { _, song in
                                Button { player.replay(song) } label: { SongRow(item: song) }
                                    .buttonStyle(.plain)
                            }
                        } header: {
                            Text("History")
                        }
                    }
                }
                .listRowBackground(Color.plate)
            }
            .listStyle(.insetGrouped)
            .devilPage()
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { EditButton() }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { ScreenshotMode.readyLater("queue", after: 2) }
    }
}
