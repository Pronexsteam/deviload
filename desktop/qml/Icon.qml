import QtQuick
Image {
    id: root
    required property string name
    property string ink: "ink"      // ink, soft, red, white, or on: what is read on the accent
    property real side: 20
    source: name ? "image://icon/" + name + "/" + String(Ui.paintOf(ink)).slice(-6) : ""
    width: side; height: side
    sourceSize: Qt.size(side * 2, side * 2)
    smooth: true; mipmap: true
    // Under the pointer each sign makes its own small gesture: [turn, right, down, growth].
    property bool stir: false
    readonly property var gestures: ({
        gear: [60, 0, 0, 0], dive: [45, 0, 0, 0.06], sun: [45, 0, 0, 0], disc: [120, 0, 0, 0], loop: [180, 0, 0, 0], loop1: [0, 0, 0, 0.12], clock: [30, 0, 0, 0], globe: [18, 0, 0, 0.06], map: [35, 0, 0, 0],
        note: [-14, 0, 0, 0.04], moon: [-20, 0, 0, 0], theme: [-22, 0, 0, 0], card: [9, 0, 0, 0], phone: [-12, 0, 0, 0], ear: [-10, 0, 0, 0], link: [-16, 0, 0, 0], search: [-12, 0, 0, 0.06],
        next: [0, 2.4, 0, 0], back: [0, -2.4, 0, 0], play: [0, 1.4, 0, 0.05], right: [0, 2.4, 0, 0], left: [0, -2.4, 0, 0], skip: [0, 2.4, 0, 0], after: [0, 2, 0, 0], shuffle: [0, 2, 0, 0], film: [0, 1.6, 0, 0.04],
        home: [0, 0, -2, 0.04], load: [0, 0, 2, 0], list: [0, 0, -1.6, 0], desk: [0, 0, -2, 0], mini: [0, 1.4, 1.4, 0], tv: [0, 0, -1.6, 0.04], tone: [0, 0, -1.6, 0.06], stats: [0, 0, -1.6, 0.06],
        plus: [90, 0, 0, 0], close: [90, 0, 0, 0], heart: [0, 0, 0, 0.17], loved: [0, 0, 0, 0.17], room: [0, 0, 0, 0.12], more: [0, 0, 0, 0.12], smart: [0, 0, 0, 0.12] })
    readonly property var gesture: gestures[name] ?? [0, 0, 0, 0.09]
    property real stirred: stir ? 1 : 0
    Behavior on stirred { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
    transform: [
        Rotation { origin.x: root.width / 2; origin.y: root.height / 2; angle: root.gesture[0] * root.stirred },
        Scale { origin.x: root.width / 2; origin.y: root.height / 2; xScale: 1 + root.gesture[3] * root.stirred; yScale: xScale },
        Translate { x: root.gesture[1] * root.stirred; y: root.gesture[2] * root.stirred }
    ]
}
