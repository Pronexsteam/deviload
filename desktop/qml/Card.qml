import QtQuick
// An album, artist, playlist, mix or song in a shelf.
Item {
    id: root
    required property var item
    property var about: ({})
    readonly property bool round: item.kind === "artist"
    readonly property bool now: item.kind === "song" && Music.song?.id === item.id
    readonly property bool song: item.kind === "song"
    readonly property bool near: hover.hovered || !!Ui.nearby && Ui.nearby === item.id
    signal chosen()
    property real side: 164
    width: side; height: side + 58
    Loader { active: !root.item.images; width: root.side; height: root.side; sourceComponent: Cover { name: root.item.title ?? ""; radius: root.round ? root.side / 2 : 10; picture: Music.picture(root.item.image, 328) } }
    Loader { active: !!root.item.images; width: root.side; height: root.side; sourceComponent: Mosaic { pictures: root.item.images.slice(0, 4); sign: root.item.kind === "liked" ? "loved" : "" } }
    Rectangle { width: root.side; height: root.side; radius: root.round ? root.side / 2 : 10; color: "#000000"; opacity: tap.pressed ? 0.34 : hover.hovered ? 0.16 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 110 } } }
    PlayKey {
        readonly property bool up: root.item.kind === "song" && (root.near || root.now)
        side: 44; x: root.side - 52; y: root.side - (up ? 52 : 46); opacity: up ? 1 : 0; visible: opacity > 0; over: hover.hovered
        Behavior on opacity { NumberAnimation { duration: 110 } } Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        going: root.now && Music.playing; onClicked: root.now ? Music.toggle() : root.chosen()
    }
    Text { y: root.side + 10; width: root.side; horizontalAlignment: root.round ? Text.AlignHCenter : Text.AlignLeft; elide: Text.ElideRight; text: root.item.title; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText }
    SaveLine { id: line; y: root.side + 31; width: root.side; item: root.song ? root.item : null }
    Text { visible: !line.on; y: root.side + 31; width: root.side; horizontalAlignment: root.round ? Text.AlignHCenter : Text.AlignLeft; elide: Text.ElideRight; text: root.item.subtitle || Music.byline(root.item); color: Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText }
    // What can be done with the song, over its cover.
    Loader {
        x: 5; y: root.near ? 5 : 0; Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        opacity: root.near ? 1 : 0; visible: opacity > 0; active: root.song && visible; Behavior on opacity { NumberAnimation { duration: 110 } }
        sourceComponent: Rectangle {
            width: 154; height: 34; radius: 17; color: "#d9161618"
            component Key: Press { ink: "white"; side: 17; pad: 13 }
            TapHandler { gesturePolicy: TapHandler.WithinBounds }
            Row { x: 2; y: 2
                Key { name: Music.isLiked(root.item) ? "loved" : "heart"; on: Music.isLiked(root.item); tip: on ? qsTr("Убрать из избранного") : qsTr("В избранное"); onClicked: Music.like(root.item) }
                Key { id: into; name: "plus"; tip: qsTr("В плейлист"); onClicked: Ui.menu(root.item, { lists: true }, into.mapToItem(null, 0, into.height)) }
                Key { name: "list"; tip: qsTr("В конец очереди"); onClicked: Music.playLast([root.item]) }
                SaveKey { ink: "white"; side: 17; pad: 13; item: root.item; enabled: !root.item.file }
                Key { name: "hide"; on: Music.hidden.has(root.item.id); tip: on ? qsTr("Снова предлагать") : qsTr("Не предлагать"); onClicked: Music.spurn(root.item) }
            }
        }
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: root.now ? Music.toggle() : root.chosen() }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => { if (root.item.kind === "song") Ui.menu(root.item, root.about, root.mapToItem(null, point.position)) } }
}
