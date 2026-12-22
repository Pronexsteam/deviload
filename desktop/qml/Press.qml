import QtQuick
// A round icon button. Its sign leans to the pointer, changes with a small jump, and a heart given bursts.
Item {
    id: press
    property string name
    property string ink: "soft"
    property real side: 20
    property string tip
    property bool on: false
    property bool warm: false          // just pressed: a sign that changes now changes because of it
    signal clicked()
    width: side + 14; height: side + 14
    scale: tap.pressed ? 0.86 : 1
    Behavior on scale { SpringAnimation { spring: 5; damping: 0.32 } }
    Accessible.role: Accessible.Button; Accessible.name: tip; Accessible.onPressAction: clicked()
    Gem { anchors.fill: parent; body: 0; chosen: press.on; hand: hover; press: tap; ink: press.ink === "white" ? "#ffffff" : Ui.ink; scale: hover.hovered || press.on ? 1 : 0.8; Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } } }
    Icon {
        id: sign
        name: press.name; stir: hover.hovered; ink: press.on ? "red" : press.ink === "white" ? "white" : hover.hovered ? "ink" : press.ink; side: press.side
        readonly property real lx: hover.hovered ? (hover.point.position.x / press.width - 0.5) * 3 : 0
        readonly property real ly: hover.hovered ? (hover.point.position.y / press.height - 0.5) * 3 : 0
        x: (press.width - side) / 2 + lx; y: (press.height - side) / 2 + ly
        Behavior on x { SmoothedAnimation { velocity: -1; duration: 200 } }
        Behavior on y { SmoothedAnimation { velocity: -1; duration: 200 } }
    }
    onNameChanged: if (warm) { jump.restart(); if (name === "loved") burst.active = true }
    Timer { id: cool; interval: 700; onTriggered: press.warm = false }
    NumberAnimation { id: jump; target: sign; property: "scale"; from: 0.45; to: 1; duration: 420; easing.type: Easing.OutBack; easing.overshoot: 2.6 }
    Loader {
        id: burst
        active: false; anchors.centerIn: parent
        sourceComponent: Item {
            id: sparks
            property real part: 0
            NumberAnimation on part { from: 0; to: 1; duration: 620; easing.type: Easing.OutCubic; onFinished: burst.active = false }
            Repeater { model: 9; Rectangle { required property int index; readonly property real turn: index * 0.698 + 0.3; readonly property real far: 9 + sparks.part * (index % 2 ? 22 : 15)
                width: (index % 2 ? 4 : 5.5) * (1 - sparks.part); height: width; radius: width / 2; color: index % 2 ? Ui.high : Ui.red; x: Math.cos(turn) * far - width / 2; y: Math.sin(turn) * far - height / 2 } }
        }
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (press.tip) Ui.hint(press, hovered) }
    TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { press.warm = true; cool.restart(); Ui.hint(press, false); press.clicked() } }
    Component.onDestruction: Ui.hint(press, false)
}
