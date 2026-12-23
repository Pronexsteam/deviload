import QtQuick
import "signs.mjs" as Signs
Image {
    id: root
    required property string name
    property string ink: "ink"      // ink, soft, red, white, or on: what is read on the accent
    property real side: 20
    source: name ? "image://icon/" + name + "/" + String(Ui.paintOf(ink)).slice(-6) : ""
    width: side; height: side
    sourceSize: Qt.size(side * 2, side * 2)
    // Read twice as large and halved by the card: every point is the middle of four. Without smaller copies of its own a sign lies
    // on the sheet it shares with the others, and a page of them is drawn at one stroke.
    smooth: true
    // Under the pointer a sign comes a little nearer, quickly and with a soft spring; it goes back slowly.
    property bool stir: false
    readonly property var gesture: Signs.gesture(name, stirred > 0)
    onStirChanged: { move.duration = stir ? 240 : 300; move.easing.type = stir ? Easing.OutBack : Easing.OutCubic; stirred = stir ? 1 : 0 }
    property real stirred: 0; Behavior on stirred { NumberAnimation { id: move; easing.overshoot: 1.7 } }
    transform: [
        Rotation { origin.x: root.width / 2; origin.y: root.height / 2; angle: root.gesture[0] * root.stirred },
        Scale { origin.x: root.width / 2; origin.y: root.height / 2; xScale: 1 + root.gesture[3] * root.stirred; yScale: xScale },
        Translate { x: root.gesture[1] * root.stirred; y: root.gesture[2] * root.stirred }
    ]
}
