import QtQuick
import "cut.mjs" as Sums
// One clip in the frame of the project: its place, its colours, the camera and the effect. The editor and the saving of the
// video draw it with this same piece, so what is seen is what is saved.
Item {
    id: root
    property var look: Sums.LOOK
    property var film: null             // where the picture comes from
    property var tiny: film             // the same, very small, for the blurred edges
    property size shape: Qt.size(16, 9)
    property string fit: "fit"
    property real time: 0               // of the project
    property real inside: 0             // of this clip
    property real lasts: 1
    property var beats: []
    readonly property real fade: Math.min(0.5, lasts / 4)
    readonly property real light: Math.max(0, Math.min(1, look.fadeIn ? inside / fade : 1, look.fadeOut ? (lasts - inside) / fade : 1))
    readonly property int kind: Math.max(0, Sums.EFFECTS.findIndex(one => one[0] === look.effect))
    readonly property bool dances: Sums.PULSES.includes(look.effect) || kind > 1 && look.onBeat && !Sums.ONCE.includes(look.effect)
    readonly property real beat: dances ? Sums.drum(beats, time, inside) : 1
    readonly property var stand: Sums.camera(look, lasts > 0 ? inside / lasts : 0, beat)
    readonly property alias paper: paper
    Item {
        id: scene
        anchors.fill: parent
        ShaderEffect {
            id: bare
            anchors.fill: parent
            property var src: root.film
            property var tiny: root.tiny
            property real fit: root.fit === "fill" ? 1 : root.fit === "blur" ? 2 : 0
            property size box: Qt.size(width, height)
            property size film: root.shape
            property real turn: root.look.rotate / 90
            property real mirror: root.look.flip ? 1 : 0
            property real brightness: root.look.brightness
            property real contrast: root.look.contrast
            property real saturation: root.look.saturation
            property real warmth: root.look.warmth
            property real shade: 1 - root.light
            property real zoom: root.stand.zoom
            property point shift: Qt.point(root.stand.x, root.stand.y)
            fragmentShader: "/shaders/shot.frag.qsb"
        }
        Loader {
            anchors.fill: parent; active: root.kind > 1
            sourceComponent: Item {
                ShaderEffectSource { id: clean; sourceItem: bare; hideSource: true; visible: false; smooth: true }
                ShaderEffect {
                    anchors.fill: parent
                    property var src: clean
                    property size box: Qt.size(width, height)
                    property real force: root.look.force
                    property real time: root.time
                    property real hit: root.beat
                    property real inside: root.inside
                    fragmentShader: root.kind > 1 ? "/shaders/effect" + root.kind + ".frag.qsb" : ""
                }
            }
        }
    }
    ShaderEffectSource { id: paper; sourceItem: scene; hideSource: true; visible: false; smooth: true }
}
