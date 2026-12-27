import QtQuick
import "hand.mjs" as Hand
// A thin bar for the song's place and for the volume: click, drag or turn the wheel. At rest a calm line; under the pointer it
// swells and its head comes out; held, both grow a little more and the head goes with the hand.
Item {
    id: root
    property real value: 0
    property bool clear: false       // over a video: white on the picture
    property bool held: touch.pressed
    property bool flowing: false     // the song is playing: the end of the line breathes with the bass
    property bool plain: false       // not the song: no colour of its own
    property real knob: 0            // the size of the head at rest
    property real drag: 0
    property var hint: null          // what the place under the pointer means
    property bool told: false        // something beside the line already says it: then the bubble comes only to say what will be skipped
    readonly property bool cut: marks.some(one => place >= one[0] && place <= one[1])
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
    // On a computer that cannot keep up a glide would ask for pictures without an end, and never arrive: there the line jumps,
    // on the slowest once a second, in the same picture as the numbers beside it.
    onAimChanged: if (Ui.ease && !held && (!(rate > 0) || (Ui.ease > 1 ? Math.floor(aim / rate) !== Math.floor(shown / rate) : !creeps))) shown = aim
    Timer { id: patience; interval: 1500; onTriggered: root.waits = false }
    // Between two reports of the player the line creeps a few pixels a second, a little in every picture the window draws anyway:
    // ten steps a second were seen as small jerks. Under the pointer and over a video it takes all the display can show.
    readonly property bool finely: hot || clear
    readonly property bool creeps: rate > 0 && !held && !waits && Math.abs(aim - shown) <= rate * 0.7
    readonly property real clock: visible && creeps && Ui.ease < 2 && (!finely || Ui.ease) ? Ui.time : 0
    property real last_: 0
    onClockChanged: { const dt = clock - last_; if (dt < 0 || dt > 0.6) last_ = clock; else if (dt > 0) { last_ = clock; creep(dt) } }
    property var way: null           // the head on its way after the hand
    property real pull: 0            // how fast it is being pulled: the drop is drawn out a little
    FrameAnimation { running: root.visible && (root.held || Math.abs(root.pull) > 0.05 || !Ui.ease && (root.creeps ? root.finely : Math.abs(root.aim - root.shown) > 0.00002))
        onTriggered: { const dt = Math.min(0.1, frameTime), was = root.shown; if (root.held) { if (!root.way) root.way = Hand.begin(root.shown * root.width, root.drag * root.width); root.shown = Hand.follow(root.way, root.drag * root.width, dt) / Math.max(1, root.width) } else { root.way = null; root.creep(dt) }
            const fast = root.held ? (root.shown - was) * root.width / Math.max(0.004, dt) / 160 : 0; root.pull += (Math.max(-5, Math.min(5, fast)) - root.pull) * (1 - Math.exp(-dt * 14)); if (!root.held && Math.abs(root.pull) < 0.06) root.pull = 0 } }
    function creep(dt) {
        const next = shown + (waits ? 0 : rate * dt), off = aim - next
        // A jump is a quick glide, the small errors of the clock go unseen.
        const far = rate > 0 ? Math.abs(off) > rate * 0.7 : true
        shown = Math.abs(off) < 0.00002 ? aim : next + off * (1 - Math.exp(-dt * (far ? 13 : 1.5)))
    }
    readonly property bool hot: near.hovered || held
    onHotChanged: { swell.duration = hot ? 170 : 360; warmth = hot ? 1 : 0 }
    onHeldChanged: { drop.duration = held ? 190 : 260; grasp = held ? 1 : 0 }
    property real warmth: 0; Behavior on warmth { NumberAnimation { id: swell; easing.type: Easing.OutCubic } }
    property real grasp: 0; Behavior on grasp { NumberAnimation { id: drop; easing.type: Easing.OutCubic } }
    readonly property real place: Math.max(0, Math.min(1, held ? drag : beside))
    property real beside: 0          // where the pointer is, or was when it left
    height: 20
    ShaderEffect {
        x: -16; y: (parent.height - height) / 2; width: parent.width + 32; height: 38
        property real part: Math.max(0, Math.min(1, root.shown))
        property size box: Qt.size(width, height)
        property real hot: root.warmth
        property real held: root.grasp
        property real knob: root.knob
        property real glow: root.flowing && !Ui.light ? 0.10 + 0.30 * Ui.beat : 0
        property real lead: root.place
        property real seen: root.warmth * (1 - root.grasp)
        property real pull: root.pull
        property color red: root.plain && Ui.theme.clean ? Ui.ink : Ui.redGoal
        property color rest: root.clear ? "#50ffffff" : Ui.wash(0.18)
        property color head: Ui.light && !root.clear ? Ui.red : "#ffffff"
        function pair(at) { const one = root.marks[at], two = root.marks[at + 1]; const from = part => !part ? 0 : part[0] < 0.002 ? -1 : part[0], to = part => !part ? 0 : part[1] > 0.998 ? 2 : part[1]; return Qt.vector4d(from(one), to(one), from(two), to(two)) }
        property vector4d cuts: pair(0)
        property vector4d more: pair(2)
        fragmentShader: "/shaders/line.frag.qsb"
    }
    // The time under the pointer: it comes up out of the line, goes with the hand and sinks back where it was left.
    Loader {
        active: !!root.hint && (!root.told || root.cut) && (root.hot || root.warmth > 0)
        sourceComponent: Rectangle {
            width: Math.ceil(note.implicitWidth) + 18; height: 24; radius: 12; color: root.clear ? "#e6161618" : Ui.sheet; border.color: root.clear ? "#22ffffff" : Ui.wash(0.10)
            x: Math.round(Math.max(-12, Math.min(root.width - width + 12, root.place * root.width - width / 2))); y: root.height / 2 - 38 + 6 * (1 - root.warmth) - 3 * root.grasp
            opacity: root.warmth; scale: 0.86 + 0.14 * root.warmth; transformOrigin: Item.Bottom
            Text { id: note; anchors.centerIn: parent; text: root.hint(root.place) + (root.cut ? qsTr(" · пропущу") : ""); color: root.clear ? "white" : Ui.ink; font.pixelSize: 12; font.weight: Font.Medium; font.features: Ui.digits; textFormat: Text.PlainText }
        }
    }
    // The same way of feeling the pointer as in the keys: a mouse area lost it now and then.
    HoverHandler { id: near; margin: 4; cursorShape: Qt.PointingHandCursor; onPointChanged: if (hovered) root.beside = point.position.x / Math.max(1, root.width) }
    MouseArea {
        id: touch
        anchors.fill: parent; anchors.topMargin: -4; anchors.bottomMargin: -4; preventStealing: true
        function at(x) { return Math.max(0, Math.min(1, x / width)) }
        onPressed: mouse => { root.way = null; root.drag = at(mouse.x) }
        onPositionChanged: mouse => { if (pressed) root.drag = at(mouse.x) }
        onReleased: { root.beside = root.drag; root.waits = true; patience.restart(); root.moved(root.drag) }
        onCanceled: root.waits = false
        onWheel: event => root.wheel(event.angleDelta.y > 0 ? 1 : -1)
    }
}
