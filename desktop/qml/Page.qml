import QtQuick
import QtQuick.Controls.Basic
// A page that is a list: a heading, then songs, shelves and headings in any order.
ListView {
    id: root
    property string title
    property string note
    property string image
    property bool round: false
    property var pictures: image ? [image] : []      // the face of the page: its cover, or the covers of what is in it
    property string badge
    property var entries: []
    property var songs: []        // what "Play" plays
    property bool busy: false
    property string empty
    property string hollow         // the heading of an empty page, over those words
    property Component deed: null  // and one more way out of it
    property string sign: "note"   // what stands over the words of an empty page
    property bool offers: false    // and a way out of it
    property var about: ({})
    property Component extra: null
    property bool albums: true         // the rows say from which album a song is
    property bool numbered: false      // the rows of one album: a number stands where the cover would say the same again
    signal ending()
    // A list whose order is the listener's own: its rows are carried with the mouse.
    property bool sortable: false
    property bool pointed: false       // the guide may point at the first song of the page
    property int held: -1
    property int aim: -1
    property real heldAt: 0
    signal moved(int from, int to)
    // Said by the list and not by the row: the row is gone as soon as the order changes.
    function put(from, to) {
        const row = entries[from].item, goal = entries[to].item, at = contentY
        moved(songs.findIndex(one => one.id === row.id), songs.findIndex(one => one.id === goal.id)); fresh = false; settled.stop(); forceLayout(); contentY = at
    }
    acceptedButtons: sortable ? Qt.NoButton : Qt.LeftButton
    // The name, while it is being changed.
    property bool naming: false
    signal named(string text)
    function locate() {
        const n = entries.findIndex(one => one.type === "row" && one.item.id === Music.song?.id)
        if (n < 0) return false
        glide.from = contentY; positionViewAtIndex(n, ListView.Center); glide.to = contentY; glide.restart(); return true
    }
    NumberAnimation { id: glide; target: root; property: "contentY"; duration: 300; easing.type: Easing.OutCubic }
    // Carried to an edge, the list goes on under the song.
    property real push: 0
    Timer { interval: 16; repeat: true; running: root.held >= 0 && root.push !== 0; onTriggered: root.contentY = Math.max(-root.topMargin, Math.min(root.contentHeight + root.bottomMargin - root.height, root.contentY + root.push)) }
    signal retry()
    property bool broken: false

    model: entries
    boundsBehavior: Flickable.StopAtBounds
    topMargin: Ui.head; bottomMargin: 126; spacing: 2; cacheBuffer: held >= 0 ? 60000 : 600; reuseItems: false
    ScrollBar.vertical: Scroll { topPadding: Ui.head - 4; bottomPadding: 116 }
    // The first rows of a new page come one after another; rows met by scrolling are simply there.
    property bool fresh: true
    onFreshChanged: pace.fresh = fresh
    // Each row asks this once, when it is made. What is read here is plain data, so no row asks again when something changes.
    readonly property var pace: ({ fresh: true, begun: 0, last: 0 })
    function late() { const now = Date.now(); if (now - pace.last > 3) pace.begun = now; pace.last = now; return pace.fresh || now - pace.begun > 4 }
    onEntriesChanged: if (contentY < 40) { fresh = true; settled.restart() }
    Timer { id: settled; interval: 420; onTriggered: root.fresh = false }
    onMovementStarted: atHead = false
    onContentYChanged: if (contentY < originY - topMargin + 2) atHead = true; else { if (contentY > originY - topMargin + 60) atHead = false; if (contentHeight > 0 && contentY + height > contentHeight - 900) ending() }

    // A heading that grows by a line keeps the page at its top.
    property bool atHead: true
    header: Item {
        onHeightChanged: if (root.atHead) Qt.callLater(() => { if (root?.atHead) root.contentY = root.originY - root.topMargin })
        width: root.width - 24; height: heading.visible ? heading.height + 22 : 0
        // The heading stands in the light of its own cover.
        Image { id: speck; visible: false; asynchronous: true; sourceSize: Qt.size(8, 8); source: Ui.coverlight && root.pictures.length ? Music.picture(root.pictures[0], 96) : "" }
        ShaderEffect { visible: opacity > 0; opacity: speck.status === Image.Ready ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 300 } }
            // It runs on under the menu and under a panel, to both edges of the window: cut at the menu, it was a seam.
            x: -Ui.margin - Ui.rail; y: -root.topMargin; width: root.width + Ui.margin + Ui.rail + Ui.frame + Ui.plate; height: 470; property var source: speck; property real power: Ui.light ? 0.34 : 0.42; fragmentShader: "/shaders/tint.frag.qsb" }
        Row {
            id: heading
            visible: !!root.title; spacing: 24
            Mosaic { visible: root.pictures.length > 0; width: 176; height: 176; round: root.round; pictures: root.pictures; sign: root.badge }
            Column {
                width: root.width - 24 - (root.pictures.length ? 200 : 0); spacing: 8
                anchors.verticalCenter: root.pictures.length ? parent.verticalCenter : undefined
                Row { visible: root.naming; spacing: 10
                    Entry { id: name; width: 340; limit: 80; onAccepted: done.clicked(); Connections { target: root; function onNamingChanged() { if (root.naming) { name.text = root.title; name.focus_() } } } }
                    Pill { id: done; name: "check"; label: qsTr("Готово"); main: true; onClicked: { if (name.text.trim()) root.named(name.text.trim()); root.naming = false } } }
                Text { visible: !root.naming; width: parent.width; text: root.title; color: Ui.ink; font.pixelSize: root.title.length > 34 ? 24 : 32; font.weight: Font.DemiBold; font.letterSpacing: -0.7; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; textFormat: Text.PlainText }
                Text { width: parent.width; visible: !!text; text: root.note; color: Ui.soft; font.pixelSize: 14; elide: Text.ElideRight; textFormat: Text.PlainText }
                Row {
                    spacing: 10; topPadding: 6; visible: root.songs.length > 0 || !!root.extra
                    Pill { visible: root.songs.length > 0; name: "play"; label: qsTr("Слушать"); main: true; onClicked: { if (Music.shuffled) Music.shuffled = false; Music.play(root.songs, 0) } }
                    Pill { visible: root.songs.length > 1; name: "shuffle"; label: qsTr("Вперемешку"); onClicked: { Music.shuffled = true; Music.play(root.songs, Math.floor(Math.random() * root.songs.length)) } }
                    Loader { sourceComponent: root.extra }
                }
            }
        }
    }
    delegate: Loader {
        id: place
        required property var modelData
        required property int index
        width: root.width - 24
        // The first rows are built one by one between two pictures, each comes in when it is whole and the page is seen. A row met by
        // scrolling is there at once, but a leap over many of them builds only as many as one picture has time for.
        readonly property bool song: modelData.type === "row"
        asynchronous: song && root.late(); height: song ? 56 : undefined
        property bool awaited: false
        readonly property bool due: status === Loader.Ready && root.enabled
        onDueChanged: if (due && awaited) { awaited = false; come.start() }
        readonly property bool mine: root.held === index
        z: mine ? 5 : 1; scale: mine ? 0.985 : 1; Behavior on scale { NumberAnimation { duration: 160 } }
        transform: [Translate { id: lift }, Translate {
            y: place.mine ? carry.activeTranslation.y + root.contentY - root.heldAt : root.held < 0 ? 0 : root.held < place.index && place.index <= root.aim ? -58 : root.aim <= place.index && place.index < root.held ? 58 : 0
            Behavior on y { enabled: root.held >= 0 && !place.mine; NumberAnimation { duration: 190; easing.type: Easing.OutCubic } } }]
        Rectangle { visible: place.mine; anchors.fill: parent; radius: 12; color: Ui.sheet; border.color: Ui.edge; z: -1 }
        DragHandler {
            id: carry
            enabled: root.sortable && place.modelData.type === "row"; target: null; xAxis.enabled: false; cursorShape: active ? Qt.ClosedHandCursor : Qt.PointingHandCursor
            grabPermissions: PointerHandler.CanTakeOverFromAnything | PointerHandler.ApprovesTakeOverByAnything
            function feel() {
                root.aim = Math.max(0, Math.min(root.count - 1, place.index + Math.round((activeTranslation.y + root.contentY - root.heldAt) / 58)))
                const y = place.mapToItem(root, 0, 0).y; root.push = y < 130 ? -9 : y > root.height - 190 ? 9 : 0
            }
            onActiveChanged: {
                if (active) { root.heldAt = root.contentY; root.aim = place.index; root.held = place.index; return }
                const from = root.held, to = root.aim; root.held = -1; root.push = 0
                if (from >= 0 && from !== to) Qt.callLater(root.put, from, to)
            }
            onActiveTranslationChanged: if (active) feel()
        }
        Component.onCompleted: if (root.fresh && index < 14) { opacity = 0; lift.y = 10; if (due) come.start(); else awaited = true }
        SequentialAnimation { id: come; PauseAnimation { duration: place.index * 12 } ParallelAnimation { NumberAnimation { target: place; property: "opacity"; to: 1; duration: 160 } NumberAnimation { target: lift; property: "y"; to: 0; duration: 220; easing.type: Easing.OutCubic } } }
        sourceComponent: modelData.type === "head" ? head : modelData.type === "shelf" ? shelf : modelData.type === "grid" ? grid : row
        Component {
            id: grid
            Flow {
                id: wall
                readonly property var fit: Ui.fit(width)
                width: place.width; spacing: place.modelData.items[0]?.kind === "category" ? 10 : fit.gap
                Repeater {
                    model: place.modelData.items
                    Loader {
                        id: cell
                        required property var modelData
                        sourceComponent: modelData.kind === "category" ? mood : card
                        Component { id: mood; Pill { label: cell.modelData.title; onClicked: Ui.go(cell.modelData) } }
                        Component { id: card; Card { side: wall.fit.side; item: cell.modelData; onChosen: Ui.go(item) } }
                    }
                }
            }
        }
        Component { id: head; Item { height: place.modelData.title ? 58 : 6; Text { y: 22; text: place.modelData.title; color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold; textFormat: Text.PlainText } } }
        Component { id: shelf; Shelf { section: place.modelData.section; topPadding: 22 } }
        Component { id: row; TrackRow { pointed: root.pointed && place.index === root.entries.findIndex(one => one.type === "row"); item: place.modelData.item; fallback: root.image; about: root.about; album: root.albums; number: root.numbered ? root.songs.findIndex(one => one.id === place.modelData.item.id) + 1 : 0
            onChosen: { if (item.kind !== "song") return Ui.go(item); const from = root.songs.findIndex(one => one.id === item.id); Music.play(from < 0 ? [item] : root.songs, Math.max(0, from)) } } }
    }
    footer: Item {
        width: root.width - 24; height: root.busy || !root.entries.length ? Math.max(260, root.height - 380) : 10
        Bars { anchors.centerIn: parent; visible: root.busy; heard: false; side: 44 }
        Column {
            anchors.centerIn: parent; spacing: 14; visible: !root.busy && !root.entries.length
            Blank { name: root.broken ? "globe" : root.sign; title: root.broken ? "" : root.hollow; note: root.broken ? qsTr("Не удалось загрузить. Проверьте интернет.") : root.empty; Pill { visible: root.broken; label: qsTr("Повторить"); onClicked: root.retry() } Loader { active: !root.broken && !!root.deed; visible: active; sourceComponent: root.deed } Pill { visible: !root.broken && root.offers; name: "search"; label: qsTr("Найти музыку"); onClicked: Ui.search() } }
        }
    }
}
