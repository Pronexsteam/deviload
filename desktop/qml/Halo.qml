import QtQuick
// What stands round the song: a corona, a burning disc, a neon ring, a bubble, a record…
Item {
    id: root
    required property var stage
    property var theme: Ui.theme
    property real time: stage.time
    property real beat: stage.beat
    property bool small: false
    property bool square: false       // it stands round a square cover: the plain themes have a light only for that
    property var tone: null           // a colour of one's own, for a picture
    readonly property var dyes: small && theme !== Ui.theme && theme.own ? Ui.ownDyes : null
    readonly property string name: theme.own ? Ui.ownHalo : theme.halo ?? theme.id
    Image { id: rays; source: ({ eclipse: "corona.jpg", hole: "hole.png", vinyl: "record.jpg", noon: "sun.png", xmas: "wreath.png" })[root.name] ?? ""; visible: false; mipmap: true; asynchronous: true; sourceSize.width: root.small && root.name !== "hole" ? 512 : 0 }
    Image { id: lamps; source: root.name === "xmas" ? "lamps.jpg" : ""; visible: false; mipmap: true; asynchronous: true; sourceSize.width: root.small ? 512 : 0 }
    // The liquid is heavy: it rises and falls after the bass, never in one frame.
    property real pull: 0
    property real last_: 0
    onTimeChanged: {
        if (name !== "magnet") return
        const dt = Math.max(0, Math.min(0.05, time - last_)), to = small ? beat * 0.85 : Math.max(stage.bands.x, beat * 0.85); last_ = time
        pull += (to - pull) * (1 - Math.exp(-dt * (to > pull ? 9 : 2.6)))
    }
    Tile { id: tile; file: root.name === "deep" ? "water.jpg" : "" }
    ShaderEffect {
        anchors.fill: parent; visible: root.name !== "plain" || root.square; opacity: tile.ready && rays.status !== Image.Loading ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 260 } }
        property var shape: String(tile.file) !== "" ? tile : rays
        property var more: lamps
        property real corner: (root.theme.plain ?? 0) / 170
        property real time: root.time
        property real beat: root.name === "magnet" ? root.pull : root.beat
        property vector3d bands: root.small ? Qt.vector3d(root.beat, root.beat, 0) : root.stage.bands
        property real hole: 1 / 2.3
        property color accent: root.tone ?? (root.dyes ? root.dyes[0] : root.name === root.theme.id && root.theme.ring ? root.theme.ring : root.small && root.theme !== Ui.theme ? root.theme.accent : root.name === "live" ? Ui.a : Ui.red)
        property color b: root.dyes ? root.dyes[1] : root.small && root.theme !== Ui.theme ? root.theme.b : Ui.b
        fragmentShader: "/shaders/halo-" + root.name + ".frag.qsb"
    }
}
