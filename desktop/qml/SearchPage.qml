import QtQuick
Page {
    id: root
    property string text
    property string filter: "all"
    property int turn: 0
    empty: text ? qsTr("Ничего не нашлось") : qsTr("Введите название песни, артиста или альбома")
    Component.onCompleted: read()
    onTextChanged: read()
    onFilterChanged: read()
    onRetry: read()
    topMargin: 156
    function read() {
        if (!text) return
        const mine = ++turn
        busy = true; broken = false; entries = []; songs = []
        Ui.ask("catalog", { kind: "search", value: text, filter: filter, language: Ui.language }, data => {
            if (mine !== turn) return
            busy = false
            if (!data) { broken = true; return }
            const items = [].concat(...data.sections.map(section => section.items))
            const tracks = items.filter(item => item.kind === "song"), out = []
            // Under a found artist come the artist's own songs, without the name.
            const star = items[0]?.kind === "artist" ? items[0].title : ""
            if (star) for (const track of tracks) if (!track.artists.length) track.artists = [star]
            if (filter === "all") {
                const others = items.filter(item => item.kind !== "song")
                if (others.length) out.push({ type: "shelf", section: { title: qsTr("Артисты и альбомы"), items: others } })
                if (tracks.length) out.push({ type: "head", title: qsTr("Песни") })
                for (const item of tracks) out.push({ type: "row", item: item })
            } else for (const item of items) out.push({ type: "row", item: item })
            entries = out; songs = tracks
        })
    }
    Chips {
        readonly property var all: ["all", "songs", "albums", "artists", "videos"]
        parent: root; z: 5; y: 104; side: 40; labels: [qsTr("Всё"), qsTr("Песни"), qsTr("Альбомы"), qsTr("Артисты"), qsTr("Видео")]; at: all.indexOf(root.filter); onPicked: index => root.filter = all[index]
    }
}
