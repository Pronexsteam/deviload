import QtQuick
// A door tilts toward the pointer for real, and what is drawn on it stands off the glass.
Item {
    id: root
    required property string name
    required property string note
    property string drawing
    property bool on: false
    property var fan: []           // a few covers, for a wide door
    // The doors stay in the family of the theme's colour, each a hair warmer or colder than its neighbour.
    property real shift: 0
    readonly property color tone: { const c = Ui.redGoal, h = Math.max(0, c.hslHue), by = shift * 0.22; return shift ? Qt.hsla((h + by + 1) % 1, c.hslSaturation * 0.86, c.hslLightness, 1) : c }
    default property alias art: stand.data
    signal clicked()
    property real tx: hover.hovered ? hover.point.position.x / width - 0.5 : 0
    property real ty: hover.hovered ? hover.point.position.y / height - 0.5 : 0
    Behavior on tx { SmoothedAnimation { velocity: -1; duration: 320; easing.type: Easing.OutQuad } }
    Behavior on ty { SmoothedAnimation { velocity: -1; duration: 320; easing.type: Easing.OutQuad } }
    height: 176
    Accessible.role: Accessible.Button; Accessible.name: name; Accessible.onPressAction: clicked()
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; onTapped: root.clicked() }
    scale: tap.pressed ? 0.975 : 1; Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Item {
        anchors.fill: parent
        transform: [
            Rotation { origin.x: root.width / 2; origin.y: root.height / 2; axis { x: 0; y: 1; z: 0 } angle: root.tx * 9 },
            Rotation { origin.x: root.width / 2; origin.y: root.height / 2; axis { x: 1; y: 0; z: 0 } angle: -root.ty * 7 }
        ]
        Gem { anchors.fill: parent; radius: 20; accent: root.tone; chosen: root.on; hand: hover; press: tap }
        Rectangle { anchors.fill: parent; anchors.margins: 1; radius: 19; opacity: hover.hovered ? 1 : 0.7; Behavior on opacity { NumberAnimation { duration: 220 } }
            gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Qt.alpha(root.tone, 0.01) } GradientStop { position: 1; color: Qt.alpha(root.tone, 0.08) } } }
        Repeater {
            model: root.fan
            Cover { required property var modelData; required property int index
                x: 18 + index * (hover.hovered ? 46 : 38) + root.tx * (6 + index * 4); y: 20 + index % 2 * 6 + root.ty * 8; z: 3 - index; width: 66; height: 66; radius: 12; rotation: (index - 1) * 6; picture: Music.picture(modelData.image, 160)
                Behavior on x { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } } }
        }
        Item {
            id: stand
            x: parent.width - 134 + root.tx * 16; y: 10 + root.ty * 14
            width: 120; height: 104
            Image { visible: !!root.drawing; source: root.drawing ? "image://icon/door-" + root.drawing + "-0/" + String(Ui.soft).slice(-6) : ""; sourceSize: Qt.size(240, 208); width: 120; height: 104 }
            Image { visible: !!root.drawing; source: root.drawing ? "image://icon/door-" + root.drawing + "-1/" + String(root.tone).slice(-6) : ""; sourceSize: Qt.size(240, 208); width: 120; height: 104; x: root.tx * 9; y: root.ty * 8 }
        }
        Column {
            x: 14; width: parent.width - 24
            y: parent.height - 62      // the names of a shelf stand on one line, however long the notes are
            Text { text: root.name; color: Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold; width: parent.width; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12; elide: Text.ElideRight }
            Text { text: root.note; wrapMode: Text.WordWrap; maximumLineCount: 2; color: root.on ? root.tone : Ui.soft; font.pixelSize: 12; width: parent.width; elide: Text.ElideRight }
        }
    }
}
