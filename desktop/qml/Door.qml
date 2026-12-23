import QtQuick
// A thing the player can do: what it is, in a drawing and in words.
Item {
    id: root
    required property string name
    required property string note
    property string drawing
    property bool on: false
    property var fan: []           // a few covers, for a wide door
    readonly property color tone: Ui.redGoal
    default property alias art: stand.data
    signal clicked()
    height: 152
    Accessible.role: Accessible.Button; Accessible.name: name; Accessible.onPressAction: clicked()
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: root.clicked() }
    scale: tap.pressed ? 0.98 : 1; Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
    Item {
        anchors.fill: parent
        Gem { anchors.fill: parent; radius: 14; chosen: root.on; hand: hover; press: tap }
        Repeater {
            model: root.fan
            Cover { required property var modelData; required property int index
                x: 18 + index * (hover.hovered ? 46 : 38); y: 20 + index % 2 * 6; z: 3 - index; width: 66; height: 66; radius: 12; rotation: (index - 1) * 6; picture: Music.picture(modelData.image, 160)
                Behavior on x { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } } }
        }
        Item {
            id: stand
            x: parent.width - 104; y: 10
            width: 92; height: 80
            Image { visible: !!root.drawing; source: root.drawing ? "image://icon/door-" + root.drawing + "-0/" + String(Ui.soft).slice(-6) : ""; sourceSize: Qt.size(240, 208); width: 92; height: 80 }
            Image { visible: !!root.drawing; source: root.drawing ? "image://icon/door-" + root.drawing + "-1/" + String(root.tone).slice(-6) : ""; sourceSize: Qt.size(240, 208); width: 92; height: 80 }
        }
        Column {
            x: 14; width: parent.width - 24
            y: parent.height - 60      // the names of a shelf stand on one line, however long the notes are
            Text { text: root.name; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; width: parent.width; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12; elide: Text.ElideRight }
            Text { text: root.note; wrapMode: Text.WordWrap; maximumLineCount: 2; color: Ui.soft; font.pixelSize: 12; width: parent.width; elide: Text.ElideRight }
        }
    }
}
