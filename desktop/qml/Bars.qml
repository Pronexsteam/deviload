import QtQuick
// Four bars that dance to the song. They step with the scene's own clock.
Item {
    id: root
    property real side: 20
    property color color: Ui.red
    property bool moving: true
    property bool heard: true         // to the bass, or by itself while something loads
    width: side; height: side
    // While it is seen moving, the window's clock keeps step with the display.
    readonly property bool asks: visible && moving
    property bool asked_: false
    function ask_(on) { if (on !== asked_) { asked_ = on; Ui.eager += on ? 1 : -1 } }
    onAsksChanged: ask_(asks)
    Component.onCompleted: ask_(asks)
    Component.onDestruction: ask_(false)
    Repeater {
        model: root.visible ? 4 : 0      // every row and card has its bars; those nobody sees must cost nothing
        Rectangle {
            required property int index
            readonly property real part: !root.moving ? 0.22 : root.heard
                ? Math.min(1, 0.22 + 0.34 * Math.abs(Math.sin(Ui.time * (3.1 + index * 0.7) + index * 1.9)) + Ui.beat * [0.44, 0.30, 0.40, 0.22][index])
                : 0.25 + 0.75 * Math.pow(0.5 + 0.5 * Math.sin(Ui.time * 5.2 - index * 0.85), 2)
            width: root.side * 0.15; radius: width / 2; color: root.color; antialiasing: true
            height: Math.max(width, root.side * 0.82 * part); x: root.side * (0.08 + index * 0.23); y: (root.side - height) / 2
        }
    }
}
