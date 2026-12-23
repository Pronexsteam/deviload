import QtQuick
// The mark of what is chosen. It flows from place to place: the front edge runs ahead, the back one catches up.
Gem {
    id: root
    property bool vertical: false
    property real a: 0
    property real b: 0
    property bool onward: true
    property bool placed: false
    main: false; wet: true; body: 1.4; radius: Math.min(height / 2, 16)
    function go(from, to) { onward = from >= a; a = from; b = to; if (!placed) Qt.callLater(() => { root.placed = true }) }
    Behavior on a { enabled: root.placed; NumberAnimation { duration: root.onward ? 260 : 170; easing.type: Easing.OutCubic } }
    Behavior on b { enabled: root.placed; NumberAnimation { duration: root.onward ? 170 : 260; easing.type: Easing.OutCubic } }
    x: vertical ? 0 : a; y: vertical ? a : 0
    width: vertical ? parent.width : Math.max(0, b - a); height: vertical ? Math.max(0, b - a) : parent.height
}
