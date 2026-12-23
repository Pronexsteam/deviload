import QtQuick
// Six reactions in a row. A press throws one into the air for everybody in the room.
Row {
    id: root
    property real side: 38
    Repeater {
        model: Room.signs
        Item {
            id: one
            required property string modelData
            required property int index
            width: root.side; height: root.side
            scale: tap.pressed ? 0.82 : over.hovered ? 1.22 : 1; Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Accessible.role: Accessible.Button; Accessible.name: modelData; Accessible.onPressAction: Room.wave(index)
            Text { anchors.centerIn: parent; text: one.modelData; font.pixelSize: root.side * 0.58 }
            HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: Room.wave(one.index) }
        }
    }
}
