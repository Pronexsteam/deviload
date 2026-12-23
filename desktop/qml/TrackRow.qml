import QtQuick
// One song in a list.
Item {
    id: root
    required property var item
    property int number: 0
    property string fallback      // the album's own cover, for songs that come without one
    property var about: ({})      // where the song is, for its menu: { list: id } inside a playlist
    readonly property bool now: item.kind === "song" && Music.song?.id === item.id
    readonly property bool song: item.kind === "song"
    readonly property bool own: !!item.file || Files.own(item)
    readonly property bool unwanted: song && Music.hidden.has(item.id)
    readonly property bool roomy: width > 720      // room for all the keys; in a narrow row they are under the dots
    readonly property bool near: hover.hovered || !!Ui.nearby && Ui.nearby === item.id
    readonly property bool liked: song && Music.isLiked(item)
    onNearChanged: if (near) met = true
    property bool met: false                        // the keys are made when the pointer first comes
    property bool album: false     // a column with the album, where there is room for it
    readonly property string from: album && song && width > 900 ? Music.release(item) : ""
    property bool pointed: false   // the guide shows how a song is started on this one
    Component { id: mark; Spot { name: "found"; round: 12; air: 4 } }
    Component.onCompleted: if (pointed && Ui.guiding) mark.createObject(root)
    signal chosen()
    height: 56
    // The cover and the clock stand on the two lines of the page; the plate under the pointer reaches a little past them.
    Gem { anchors.fill: parent; anchors.leftMargin: -8; anchors.rightMargin: -8; radius: 12; body: 0; chosen: root.now; hand: hover; press: tap }
    Cover { y: 6; visible: root.number === 0; opacity: root.unwanted ? 0.45 : 1; width: 44; height: 44; radius: root.item.kind === "artist" ? 22 : 6; picture: root.number ? "" : Music.picture(root.item.image || root.fallback, 96)
        // Made when it is first wanted: of a page of rows one at most shows it.
        Loader { anchors.fill: parent; opacity: root.now || hover.hovered ? 1 : 0; active: opacity > 0 || root.now || hover.hovered; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 140 } }
            sourceComponent: Rectangle { radius: parent.parent.radius; color: "#a0100409"
                Icon { anchors.centerIn: parent; visible: !dance.visible; name: root.now && Music.playing ? "pause" : "play"; ink: "white"; side: 22; scale: hover.hovered ? 1 : 0.8; Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } } }
                Bars { id: dance; anchors.centerIn: parent; visible: root.now && Music.playing && !hover.hovered; side: 22 } } } }
    // In an album every song has the album's cover: the row says which song it is by its number, and shows the key under the pointer.
    Loader { active: root.number > 0; y: 6; width: 44; height: 44; sourceComponent: Item {
        Text { anchors.centerIn: parent; visible: !(root.now || hover.hovered); text: root.number; color: Ui.soft; font.pixelSize: 14; font.features: Ui.digits; opacity: root.unwanted ? 0.45 : 1 }
        Icon { anchors.centerIn: parent; visible: hover.hovered || root.now && !Music.playing; name: root.now && Music.playing ? "pause" : "play"; ink: "ink"; side: 20 }
        Bars { anchors.centerIn: parent; visible: root.now && Music.playing && !hover.hovered; side: 20 } } }
    Column {
        x: 56; opacity: root.unwanted ? 0.45 : 1
        width: root.from ? root.width * 0.44 - 76 : root.width - 56 - tools.width - 20; anchors.verticalCenter: parent.verticalCenter; spacing: 2
        Text { width: parent.width; elide: Text.ElideRight; text: root.item.title; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText }
        SaveLine { id: line; width: parent.width; item: root.song ? root.item : null }
        Text { visible: !line.on && !!text; width: parent.width; elide: Text.ElideRight; text: root.item.kind === "song" ? Music.byline(root.item) : root.item.subtitle; color: Ui.soft; font.pixelSize: 13; textFormat: Text.PlainText }
    }
    Text { visible: !!root.from; x: root.width * 0.44; width: Math.min(implicitWidth, root.width - x - tools.width - 24); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: root.from; color: to.hovered ? Ui.ink : Ui.soft; font.pixelSize: 13; textFormat: Text.PlainText; opacity: root.unwanted ? 0.45 : 1
        HoverHandler { id: to; cursorShape: Qt.PointingHandCursor }
        TapHandler { enabled: !root.own; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: Ui.open("search", { text: (root.item.artists?.[0] ?? "") + " " + root.from, filter: "albums" }) } }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: root.now ? Music.toggle() : root.chosen() }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => { if (root.item.kind === "song") Ui.menu(root.item, root.about, root.mapToItem(null, point.position)) } }
    Row {
        id: tools
        visible: root.song
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 2
        // First in the row: whatever stands to the right of the keys would push the hearts out of their column.
        Text { visible: root.item.lossless === true; anchors.verticalCenter: parent.verticalCenter; text: qsTr("Без потерь"); color: Ui.high; font.pixelSize: 12; font.weight: Font.Medium; rightPadding: 8 }
        Loader {
            visible: root.roomy; active: root.met && root.song && root.roomy; width: root.roomy ? 100 : 0; height: 32; opacity: root.near ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 140 } }
            sourceComponent: Row { spacing: 2; layoutDirection: Qt.RightToLeft
                Press { id: into; name: "plus"; side: 18; tip: qsTr("В плейлист"); onClicked: Ui.menu(root.item, { lists: true }, into.mapToItem(null, 0, into.height)) }
                Press { name: "list"; side: 18; tip: qsTr("В конец очереди"); onClicked: Music.playLast([root.item]) }
                Press { visible: !root.own; name: "hide"; side: 18; on: root.unwanted; tip: on ? qsTr("Снова предлагать") : qsTr("Не предлагать"); onClicked: Music.spurn(root.item) } }
        }
        Loader {
            readonly property bool has: Files.has(root.item)
            active: !root.own && root.song && (root.met || has); width: 32; height: 32; opacity: has && !line.on || root.near ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 140 } }
            sourceComponent: SaveKey { side: 18; item: root.item }
        }
        // The keys follow a moment after the row itself: a row met by scrolling must be there for the next picture.
        Loader { asynchronous: !root.near; width: 32; height: 32; opacity: root.liked || root.near ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 140 } }
            sourceComponent: Press { name: on ? "loved" : "heart"; on: root.liked; side: 18; tip: on ? qsTr("Убрать из избранного") : qsTr("В избранное"); onClicked: Music.like(root.item) } }
        Loader { asynchronous: !root.near; width: 32; height: 32; opacity: root.near ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 140 } }
            sourceComponent: Press { id: more; name: "dots"; side: 18; tip: qsTr("Ещё"); onClicked: Ui.menu(root.item, root.about, more.mapToItem(null, 0, more.height)) } }
        Text { width: 44; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignRight; text: root.item.duration ? Music.clock(root.item.duration) : ""; color: Ui.soft; font.pixelSize: 13; font.features: Ui.digits }
    }
}
