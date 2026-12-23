import QtQuick
import "loads.mjs" as Sums
// Under the slot: what came last, and what is worth having at hand without the internet, taken from the other sections' own
// memory. Nothing here is asked from the network.
Column {
    id: root
    spacing: 26
    signal wanted(string url)
    // What was put aside or watched in the cinema and is not here yet.
    readonly property var films: { const had = new Set(Loads.taken.split(" ")), out = []; for (const one of Kino.later.concat(Kino.past.map(one => one.item))) if (one.kind !== "channel" && one.kind !== "list" && !one.live && !had.has(one.id)) { had.add(one.id); out.push(one); if (out.length > 11) break } return out }
    readonly property var songs: { const had = Loads.taken, out = []; for (const one of Music.liked) if (one.id.length === 11 && !had.includes(one.id) && !Files.has(one)) { out.push(one); if (out.length > 15) break } return out }
    Strip { width: parent.width; title: qsTr("Скачано недавно"); items: Loads.got.slice(0, 12); more: qsTr("Все"); onAll: Loads.page = "done"; delegate: Later { id: had_; sourceComponent: LoadCard { modelData: had_.modelData; side: had_.width } } }
    Strip { width: parent.width; title: qsTr("Забрать из DevilCinema"); items: root.films
        delegate: Later { id: film_; sourceComponent: Still { readonly property var modelData: film_.modelData; side: film_.width; picture: modelData.image; title: modelData.title; note: modelData.channel; badge: modelData.seconds ? Sums.clock(modelData.seconds) : ""; deed: "load"; onChosen: root.wanted("https://www.youtube.com/watch?v=" + modelData.id) } } }
    Strip { width: parent.width; title: qsTr("Любимые песни, которых нет на диске"); items: root.songs; want: 160; tall: side + 48
        delegate: Later { id: song_; sourceComponent: LoadSong { modelData: song_.modelData; side: song_.width } } }
}
