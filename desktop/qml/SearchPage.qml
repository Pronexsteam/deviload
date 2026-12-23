import QtQuick
import "near.mjs" as Near
// The search: what the listener has is on the page at once, and what the network answers joins below it without moving it.
// While it is awaited, panes of the same size stand in its place.
Page {
    id: root
    property string text
    property string filter: "all"
    property int turn: 0
    property bool whole: false         // all of one's own, not only the first ones
    // ---- One's own
    readonly property bool mine: filter === "all" || filter === "songs"
    readonly property var own: mine ? Files.near(text) : []
    readonly property var ownLists: filter === "all" ? Near.named(text, Music.lists) : []
    readonly property var first: whole ? own : own.slice(0, filter === "all" ? 4 : 8)
    readonly property bool some: own.length > 0 || ownLists.length > 0
    // ---- The network's
    topMargin: Ui.head + 52
    pointed: !first.length
    Component.onCompleted: read()
    onTextChanged: { whole = false; read() }
    onFilterChanged: { whole = false; read() }
    onRetry: read()
    function read() {
        later.stop()
        if (!text) return
        // The answer may come when the page is gone: then its number is gone with it.
        const asked = ++turn, page = root
        busy = true; broken = false; entries = []; songs = []; atHead = true; again_ = 1
        send(asked, page)
    }
    /// A refusal is mostly a passing one: it is asked once more before the page says so.
    property int again_: 0
    property bool limited: false
    Timer { id: later; interval: 1200; onTriggered: root.send(root.turn, root) }
    function send(asked, page) {
        Ui.ask("catalog", { kind: "search", value: text, filter: filter, language: Ui.language }, (data, error) => {
            if (page?.turn !== asked) return
            // YouTube asks to wait: asking again would only make it longer, and the internet is not to blame.
            limited = !data && /declined|limiting/i.test(error ?? "")
            if (!data && !limited && again_-- > 0) { later.restart(); return }
            busy = false
            if (!data) { broken = true; return }
            const all = [].concat(...data.sections.map(section => section.items)), items = Near.beyond(all, own)
            const tracks = items.filter(item => item.kind === "song"), out = []
            // Under a found artist come the artist's own songs, without the name.
            const star = all[0]?.kind === "artist" ? all[0].title : ""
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
    header: Item {
        width: root.width - 24; height: root.some ? block.height + 8 : 0
        onHeightChanged: if (root.atHead) Qt.callLater(() => { if (root.atHead) root.contentY = root.originY - root.topMargin })
        Column {
            id: block
            visible: root.some; width: parent.width; spacing: 2
            Item { width: parent.width; height: 50
                Text { y: 14; text: qsTr("У вас"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold }
                Text { visible: root.own.length > root.first.length || root.whole; anchors.right: parent.right; y: 10; height: 34; verticalAlignment: Text.AlignVCenter; text: root.whole ? qsTr("Свернуть") : qsTr("Все ") + root.own.length; color: every.hovered ? Ui.ink : Ui.soft; font.pixelSize: 13; font.features: Ui.digits
                    Accessible.role: Accessible.Button; Accessible.name: text; Accessible.onPressAction: root.whole = !root.whole
                    HoverHandler { id: every; cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: root.whole = !root.whole } } }
            Flow { visible: root.ownLists.length > 0; width: parent.width; spacing: 8; bottomPadding: 8
                Repeater { model: root.ownLists.slice(0, 8); Pill { required property var modelData; implicitHeight: 36; name: "list"; label: modelData.title; onClicked: Ui.open("own", { id: modelData.id }) } } }
            Repeater { model: root.first; TrackRow { required property var modelData; required property int index; pointed: index === 0; width: block.width; item: modelData; album: true; onChosen: Music.play(root.own, index) } }
        }
    }
    footer: Item {
        width: root.width - 24; height: root.busy ? wait.height + 20 : root.entries.length ? 10 : root.some ? 110 : Math.max(260, root.height - 380)
        SearchWait { id: wait; visible: root.busy; width: parent.width; all: root.filter === "all"; round: root.filter === "artists" }
        // Without the network the page still answers with what is here.
        Row { visible: !root.busy && root.some && !root.entries.length; y: 30; spacing: 14
            Text { anchors.verticalCenter: parent.verticalCenter; text: root.limited ? qsTr("YouTube просит подождать. Попробуйте позже") : root.broken ? qsTr("Интернет не отвечает. Выше то, что есть у вас") : qsTr("Больше ничего не нашлось"); color: Ui.soft; font.pixelSize: 14 }
            Pill { visible: root.broken; implicitHeight: 36; name: "turn"; label: qsTr("Повторить"); onClicked: root.retry() } }
        Blank { visible: !root.busy && !root.some && !root.entries.length; anchors.centerIn: parent; name: root.broken ? "globe" : "search"; note: root.limited ? qsTr("YouTube просит подождать. Попробуйте позже") : root.broken ? qsTr("Не удалось загрузить. Проверьте интернет.") : root.text ? qsTr("Ничего не нашлось") : qsTr("Введите название песни, артиста или альбома"); Pill { visible: root.broken; label: qsTr("Повторить"); onClicked: root.retry() } }
    }
    Chips {
        readonly property var all: ["all", "songs", "albums", "artists", "videos"]
        parent: root; z: 5; y: Ui.head; side: 40; labels: [qsTr("Всё"), qsTr("Песни"), qsTr("Альбомы"), qsTr("Артисты"), qsTr("Видео")]; at: all.indexOf(root.filter); onPicked: index => root.filter = all[index]
    }
}
