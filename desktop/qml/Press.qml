import QtQuick
// An icon button: a soft square that is seen only under the pointer. A heart given bursts.
Item {
    id: press
    property string name
    property string ink: "soft"
    property real side: 20
    property real pad: 14              // the room around the sign that still answers
    property string tip
    property bool on: false
    property bool warm: false          // just pressed: a sign that changes now changes because of it
    signal clicked()
    width: side + pad; height: side + pad
    property Item lamp: parent?.lamp ?? null       // the light it shares with the keys beside it
    // Down at once, back like a spring.
    readonly property bool down: tap.pressed
    onDownChanged: { spring.duration = down ? 70 : 340; spring.easing.type = down ? Easing.OutQuad : Easing.OutBack; size = down ? 0.88 : 1 }
    property real size: 1; Behavior on size { NumberAnimation { id: spring; easing.overshoot: 2.4 } }
    scale: size
    Accessible.role: Accessible.Button; Accessible.name: tip; Accessible.onPressAction: clicked()
    Gem { anchors.fill: parent; radius: height / 2; body: 0; chosen: press.on && press.name !== "loved"; hand: hover; lit: hover.hovered && !press.lamp; press: tap; scale: press.lamp || chosen ? 1 : press.near; ink: press.ink === "white" ? "#ffffff" : Ui.ink; light: press.ink === "white" ? 0 : Ui.light ? 1 : 0 }
    Icon {
        id: sign
        name: press.name; stir: hover.hovered; side: press.side
        // A quiet sign is the same sign seen weaker, so it can brighten smoothly instead of being changed for another.
        ink: press.on && press.name === "loved" ? "red" : press.ink === "soft" ? "ink" : press.ink
        opacity: press.shine
        anchors.centerIn: parent
    }
    readonly property bool bright: on || hover.hovered || ink !== "soft"
    onBrightChanged: { glow.duration = bright ? 100 : 260; shine = bright ? 1 : Ui.quiet }
    property real shine: bright ? 1 : Ui.quiet; Behavior on shine { NumberAnimation { id: glow; duration: 160; easing.type: Easing.OutQuad } }
    property real near: 0.8; Behavior on near { NumberAnimation { id: come; easing.type: Easing.OutCubic } }
    onNameChanged: if (warm) { jump.restart(); if (name === "loved") burst.active = true }
    Timer { id: cool; interval: 700; onTriggered: press.warm = false }
    NumberAnimation { id: jump; target: sign; property: "scale"; from: 0.7; to: 1; duration: 220; easing.type: Easing.OutBack; easing.overshoot: 1.8 }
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
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor; onHoveredChanged: { come.duration = hovered ? 200 : 260; press.near = hovered ? 1 : 0.8; press.lamp?.go(press, hovered); if (press.tip) Ui.hint(press, hovered) } }
    TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { press.warm = true; cool.restart(); Ui.hint(press, false); press.clicked() } }
    Component.onDestruction: Ui.hint(press, false)
}
