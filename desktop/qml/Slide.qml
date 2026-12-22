import QtQuick
// A thin bar for the song's place and for the volume: click, drag or turn the wheel.
Item {
    id: root
    property real value: 0
    property bool clear: false       // over a video: white on the picture
    property bool held: touch.pressed
    property bool flowing: false     // the passed part moves like a wave: the song is playing
    property real knob: 0            // the size of the head at rest
    property real drag: 0
    property var hint: null          // what the place under the pointer means
    property var marks: []           // [from, to] in parts of the whole: what is going to be skipped
    signal moved(real value)
    signal wheel(int by)
    property real rate: 0            // how much of the whole passes in a second: between two reports it keeps moving
    // After a drag the head waits where it was let go until the player gets there.
    property bool waits: false
    readonly property real aim: held || waits ? drag : value
    property real shown: value
    onValueChanged: if (waits && Math.abs(value - drag) < 0.012) waits = false
    onVisibleChanged: shown = aim
    Timer { id: patience; interval: 1500; onTriggered: root.waits = false }
    FrameAnimation {
        running: root.visible && (root.asks || root.held || Math.abs(root.aim - root.shown) > 0.00002)
        onTriggered: {
            const dt = Math.min(0.05, frameTime), next = root.shown + (root.held || root.waits ? 0 : root.rate * dt), off = root.aim - next
            // A drag is followed closely, a jump is a quick glide, the small errors of the clock go unseen.
            const far = root.rate > 0 ? Math.abs(off) > root.rate * 0.7 : true
            root.shown = Math.abs(off) < 0.00002 ? root.aim : next + off * (1 - Math.exp(-dt * (root.held ? 34 : far ? 15 : 1.5)))
        }
    }
    readonly property bool hot: touch.containsMouse || held
    // While it is seen moving, the window's clock keeps step with the display.
    readonly property bool asks: visible && flowing && (!hot || swing > 0.02)
    property real swing: flowing && !hot ? 2.3 : 0; Behavior on swing { NumberAnimation { duration: 420; easing.type: Easing.InOutQuad } }
    property bool asked_: false
    function ask_(on) { if (on !== asked_) { asked_ = on; Ui.eager += on ? 1 : -1 } }
    onAsksChanged: ask_(asks)
    Component.onCompleted: ask_(asks)
    Component.onDestruction: ask_(false)
    height: 20
    ShaderEffect {
        x: -12; width: parent.width + 24; height: parent.height
        property real part: Math.max(0, Math.min(1, root.shown))
        property size box: Qt.size(width, height)
        property real hot: root.hot ? 1 : 0; Behavior on hot { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
        property real swing: root.swing
        property real phase: swing > 0 ? (Ui.time * 3.2) % 6.2831853 : 0
        property real knob: root.knob
        property color deep: Ui.deep
        property color red: Ui.red
        property color rest: root.clear ? "#50ffffff" : Ui.wash(0.18)
        property color head: Ui.light ? Ui.red : "#fff4f6"
        fragmentShader: "/shaders/line.frag.qsb"
    }
    Rectangle { visible: root.clear && touch.containsMouse && !root.held; anchors.verticalCenter: parent.verticalCenter; x: parent.width * Math.min(1, root.shown); width: Math.max(0, Math.min(parent.width, touch.mouseX) - x); height: 5; radius: 2.5; color: "#50ffffff" }
    Repeater { model: root.marks; Rectangle { required property var modelData; anchors.verticalCenter: parent?.verticalCenter; x: root.width * modelData[0]; width: Math.max(2, root.width * (modelData[1] - modelData[0])); height: 4; radius: 2; color: "#e0c04a"; opacity: 0.8 } }
    Rectangle {
        visible: !!root.hint && root.hot; width: note.implicitWidth + 16; height: 24; radius: 8; color: "#e0100a0c"; y: -28; x: Math.max(0, Math.min(root.width - width, touch.mouseX - width / 2))
        Text { id: note; anchors.centerIn: parent; text: root.hint ? root.hint(Math.max(0, Math.min(1, touch.mouseX / root.width))) : ""; color: "white"; font.pixelSize: 12 }
    }
    MouseArea {
        id: touch
        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; preventStealing: true
        function at(x) { return Math.max(0, Math.min(1, x / width)) }
        onPressed: mouse => { root.drag = at(mouse.x) }
        onPositionChanged: mouse => { if (pressed) root.drag = at(mouse.x) }
        onReleased: { root.waits = true; patience.restart(); root.moved(root.drag) }
        onCanceled: root.waits = false
        onWheel: event => root.wheel(event.angleDelta.y > 0 ? 1 : -1)
    }
}
