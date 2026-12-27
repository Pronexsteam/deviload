import QtQuick
import "cut.mjs" as Sums
// One layer over the film: words, a photo or a video. It knows only the moment, so the editor and the saving agree.
// The room it stands in is counted in its own dots: the short side of the frame is 1080 whatever the real size is.
Item {
    id: root
    property var leaf: Sums.LAYER
    property real time: 0
    property var beats: []
    property real sharp: 1
    property bool still: false          // chosen by the hand: it stands without its movements
    property var film: null             // of a video
    property size shape: Qt.size(16, 9)
    property url photo
    property bool wait: false           // a picture must be there before the frame is drawn
    property bool lost: false
    readonly property bool here: time >= leaf.at - 1e-4 && time < leaf.at + leaf.lasts - 1e-4
    readonly property var go: still ? Sums.motion(Sums.LAYER, 1.5, null) : Sums.motion(leaf, time, beats)
    readonly property bool text: leaf.kind === "text"
    readonly property size own: leaf.kind === "photo" && face.item?.picture.implicitWidth > 0 ? Qt.size(face.item.picture.implicitWidth, face.item.picture.implicitHeight) : shape
    // How large a picture is at the size of 1: it fills the frame from edge to edge the way it first meets one.
    readonly property real whole: Math.min((parent?.width ?? 1920) / Math.max(1, own.width), (parent?.height ?? 1080) / Math.max(1, own.height))
    width: text ? face.item?.implicitWidth ?? 0 : Math.max(8, own.width * whole * leaf.size); height: text ? face.item?.implicitHeight ?? 0 : Math.max(8, own.height * whole * leaf.size)
    x: ((parent?.width ?? 0) * (leaf.x + go.dx)) - width / 2; y: ((parent?.height ?? 0) * (leaf.y + go.dy)) - height / 2
    visible: here && !lost; opacity: leaf.alpha * go.alpha; scale: go.scale; rotation: leaf.turn + go.turn
    Loader { id: face; anchors.fill: parent; sourceComponent: root.text ? words : root.leaf.kind === "photo" ? photos : films }
    Component { id: words; CutLetters {
        words: root.leaf.words; rich: Sums.written(root.leaf.words, root.go.shown, root.go.whole); style: Sums.style(root.leaf.style); ink: root.leaf.ink; font: root.leaf.font; align: root.leaf.align; mist: root.go.blur
        unit: 83 * root.leaf.size; wide: (root.parent?.width ?? 1920) * 0.9; sharp: root.sharp * Math.min(1, 700 / Math.max(1, unit)) } }
    component Shown: ShaderEffect {
        property real corner: Math.min(width, height) * root.leaf.round
        property size box: Qt.size(width, height)
        property real mirror: root.leaf.flip ? 1 : 0
        property real keyed: root.leaf.keyed ? 1 : 0
        property real reach: root.leaf.reach
        property real mist: root.go.blur
        property color tone: root.leaf.tone
        property real dot_: 1.4 / Math.max(0.05, root.sharp * root.go.scale)
        blending: true; fragmentShader: "/shaders/piece.frag.qsb"
    }
    Component { id: photos; Item { readonly property alias picture: picture
        Image { id: picture; visible: false; source: root.photo; asynchronous: !root.wait; autoTransform: true; mipmap: true; fillMode: Image.PreserveAspectFit; sourceSize: Qt.size(root.wait ? 4096 : 2400, root.wait ? 4096 : 2400) }
        Shown { anchors.fill: parent; visible: picture.status === Image.Ready; property var src: picture } } }
    Component { id: films; Loader { active: !!root.film; sourceComponent: Shown { property var src: root.film } } }
}
