import QtQuick
// One song in a list.
Item {
    id: root
    required property var item
    property int number: 0
    property string fallback      // the album's own cover, for songs that come without one
    property var about: ({})      // where the song is, for its menu: { list: id } inside a playlist
    readonly property bool now: item.kind === "song" && Music.song?.id === item.id
    signal chosen()
    height: 58
    Gem { anchors.fill: parent; radius: 16; body: 0; chosen: root.now; hand: hover; press: tap }
    Cover { x: 8; y: 7; width: 44; height: 44; radius: root.item.kind === "artist" ? 22 : 10; picture: Music.picture(root.item.image || root.fallback, 96)
        Rectangle { anchors.fill: parent; radius: parent.radius; color: "#a0100409"; opacity: root.now || hover.hovered ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 140 } }
            Icon { anchors.centerIn: parent; visible: !dance.visible; name: root.now && Music.playing ? "pause" : "play"; ink: root.now ? "red" : "white"; side: 22; scale: hover.hovered ? 1 : 0.8; Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } } }
            Bars { id: dance; anchors.centerIn: parent; visible: root.now && Music.playing && !hover.hovered; side: 22 } } }
    Column {
        x: 66
        width: root.width - 71 - tools.width - 20; anchors.verticalCenter: parent.verticalCenter; spacing: 2
        Text { width: parent.width; elide: Text.ElideRight; text: root.item.title; color: root.now ? Ui.red : Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold; textFormat: Text.PlainText }
        Text { width: parent.width; elide: Text.ElideRight; text: root.item.kind === "song" ? Music.byline(root.item) : root.item.subtitle; color: Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText }
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: root.now ? Music.toggle() : root.chosen() }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => { if (root.item.kind === "song") Ui.menu(root.item, root.about, root.mapToItem(null, point.position)) } }
    Row {
        id: tools
        visible: root.item.kind === "song"
        anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter; spacing: 2
        Press { name: Music.isLiked(root.item) ? "loved" : "heart"; on: Music.isLiked(root.item); side: 18; opacity: on || hover.hovered ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 140 } } tip: on ? qsTr("Убрать из избранного") : qsTr("В избранное"); onClicked: Music.like(root.item) }
        Press { id: more; name: "dots"; side: 18; opacity: hover.hovered ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 140 } } tip: qsTr("Ещё"); onClicked: Ui.menu(root.item, root.about, more.mapToItem(null, 0, more.height)) }
        Text { visible: root.item.lossless === true; anchors.verticalCenter: parent.verticalCenter; text: qsTr("Без потерь"); color: Ui.high; font.pixelSize: 11; font.weight: Font.DemiBold; rightPadding: 6 }
        Icon { visible: !root.item.file && Files.has(root.item); name: "check"; ink: "soft"; side: 15; anchors.verticalCenter: parent.verticalCenter }
        Text { width: 44; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignRight; text: root.item.duration ? Music.clock(root.item.duration) : ""; color: Ui.soft; font.pixelSize: 12 }
    }
}
