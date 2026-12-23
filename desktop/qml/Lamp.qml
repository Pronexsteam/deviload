import QtQuick
// One light for a whole row of keys. It comes up under the pointer, flows with it from key to key and goes out behind it.
// It stands before the row in the same parent; the row tells its keys about it: `property Item lamp: …`.
Rectangle {
    id: root
    property Item over: null
    property color ink: Ui.ink
    property real power: Ui.light && Qt.colorEqual(ink, Ui.ink) ? 0.07 : 0.085
    property real round: -1          // a key's own corners, or half its height
    property bool flows: false
    property bool on: false
    function go(key, here) {
        if (here) {
            gone.stop()
            const at = key.mapToItem(parent, 0, 0), gap = Math.max(at.x - x - width, x - at.x - key.width, at.y - y - height, y - at.y - key.height)
            flows = on && opacity > 0.1 && gap < 24; over = key
            if (on && !flows) { fade.duration = grow.duration = 1; on = false }
            x = at.x; y = at.y; width = key.width; height = key.height
            fade.duration = 110; grow.duration = flows ? 1 : 200; on = true
        } else if (over === key) gone.restart()
    }
    // Between two keys there is a gap: the light does not go out for it.
    Timer { id: gone; interval: 50; onTriggered: { fade.duration = 260; grow.duration = 260; root.on = false; root.over = null } }
    radius: round >= 0 ? round : height / 2; antialiasing: true
    color: Qt.rgba(ink.r, ink.g, ink.b, power)
    opacity: on ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { id: fade; easing.type: Easing.OutQuad } }
    scale: on ? 1 : 0.78; Behavior on scale { NumberAnimation { id: grow; easing.type: Easing.OutCubic } }
    Behavior on x { enabled: root.flows; NumberAnimation { duration: 210; easing.type: Easing.OutCubic } }
    Behavior on y { enabled: root.flows; NumberAnimation { duration: 210; easing.type: Easing.OutCubic } }
    Behavior on width { enabled: root.flows; NumberAnimation { duration: 210; easing.type: Easing.OutCubic } }
    Behavior on height { enabled: root.flows; NumberAnimation { duration: 210; easing.type: Easing.OutCubic } }
}
