import QtQuick
// The reactions of the room: each comes up from below, sways a little and is gone. Nothing is here while nobody reacts.
Item {
    id: root
    property rect area: Qt.rect(0, 0, width, height)      // over what they fly: the film, or the window
    ListModel { id: air }
    property int count_: 0
    Connections { target: Room; function onWaved(sign) { if (air.count > 14) return; root.count_++; air.append({ sign: sign, place: ((root.count_ * 7) % 11) / 11 }) } }
    Repeater {
        model: air
        Text {
            id: one
            required property int sign
            required property real place
            property real part: 0
            text: Room.signs[sign] ?? ""; font.pixelSize: 44
            x: root.area.x + root.area.width - 190 + place * 110 + Math.sin(part * 7 + place * 6) * 12
            y: root.area.y + root.area.height - 130 - part * Math.min(320, root.area.height * 0.6)
            opacity: part < 0.12 ? part / 0.12 : part > 0.7 ? (1 - part) / 0.3 : 1
            scale: part < 0.12 ? 0.5 + part / 0.12 * 0.5 : 1
            NumberAnimation on part { from: 0; to: 1; duration: 2600; easing.type: Easing.OutQuad; onFinished: Qt.callLater(root.sweep) }
        }
    }
    // They end in the order they came.
    function sweep() { if (air.count) air.remove(0) }
}
