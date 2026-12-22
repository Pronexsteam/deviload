import QtQuick
// An album, artist, playlist, mix or song in a shelf.
Item {
    id: root
    required property var item
    property var about: ({})
    readonly property bool round: item.kind === "artist"
    readonly property bool now: item.kind === "song" && Music.song?.id === item.id
    signal chosen()
    width: 164; height: 222
    Item {
        width: 164; height: 164
        scale: tap.pressed ? 0.97 : hover.hovered ? 1.03 : 1
        Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Cover { anchors.fill: parent; radius: root.round ? 82 : 18; picture: Music.picture(root.item.image, 328); others: (root.item.images ?? []).slice(1).map(one => Music.picture(one, 328)) }
        Item {
            readonly property bool up: root.item.kind === "song" && (hover.hovered || root.now)
            width: 44; height: 44; x: 110; y: up ? 110 : 120; opacity: up ? 1 : 0; scale: up ? 1 : 0.6
            Behavior on opacity { NumberAnimation { duration: 160 } } Behavior on y { SpringAnimation { spring: 4; damping: 0.36 } } Behavior on scale { SpringAnimation { spring: 4; damping: 0.34 } }
            Gem { anchors.fill: parent; main: true }
            Icon { anchors.centerIn: parent; visible: !dance.visible; name: root.now && Music.playing ? "pause" : "play"; ink: "on"; side: 22 }
            Bars { id: dance; anchors.centerIn: parent; visible: root.now && Music.playing && !hover.hovered; side: 22; color: Ui.overRed }
        }
    }
    Text { y: 172; width: 164; horizontalAlignment: root.round ? Text.AlignHCenter : Text.AlignLeft; elide: Text.ElideRight; text: root.item.title; color: root.now ? Ui.red : Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold; textFormat: Text.PlainText }
    Text { y: 193; width: 164; horizontalAlignment: root.round ? Text.AlignHCenter : Text.AlignLeft; elide: Text.ElideRight; text: root.item.subtitle || Music.byline(root.item); color: Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: root.now ? Music.toggle() : root.chosen() }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => { if (root.item.kind === "song") Ui.menu(root.item, root.about, root.mapToItem(null, point.position)) } }
}
