import QtQuick
// The only round button of the program: a circle always means "play".
Item {
    id: root
    property real side: 48
    property bool going: false
    property bool loading: false
    property bool over: hover.hovered
    signal clicked()
    width: side; height: side
    readonly property int asked: tap.pressed ? 2 : over ? 1 : 0
    onAskedChanged: { spring.duration = asked === 2 ? 70 : asked ? 300 : 260; spring.easing.type = asked === 2 ? Easing.OutQuad : asked ? Easing.OutBack : Easing.OutCubic; size = asked === 2 ? 0.92 : asked ? 1.05 : 1 }
    property real size: 1; Behavior on size { NumberAnimation { id: spring; easing.overshoot: 2 } }
    scale: size
    Accessible.role: Accessible.Button; Accessible.name: going ? qsTr("Пауза") : qsTr("Слушать"); Accessible.onPressAction: clicked()
    Gem { anchors.fill: parent; main: true; radius: root.side / 2; lit: root.over; press: tap }
    // Play and pause change places with a small turn of size, not with a jump.
    onGoingChanged: if (visible) swap.restart()
    NumberAnimation { id: swap; target: sign; property: "scale"; from: 0.6; to: 1; duration: 260; easing.type: Easing.OutBack; easing.overshoot: 1.6 }
    Icon { id: sign; anchors.centerIn: parent; anchors.horizontalCenterOffset: root.going ? 0 : root.side * 0.02; name: root.going ? "pause" : "play"; ink: "on"; side: Math.round(root.side * 0.48)
        SequentialAnimation on opacity { running: root.loading; loops: Animation.Infinite; alwaysRunToEnd: true; NumberAnimation { to: 0.25; duration: 450 } NumberAnimation { to: 1; duration: 450 } } }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.clicked() }
}
