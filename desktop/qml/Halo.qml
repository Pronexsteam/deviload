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
    Image { id: rays; source: root.name === "live" && !root.small && root.theme.live && Music.song?.image ? Music.picture(Music.song.image, 240) : ({ eclipse: "corona.jpg", hole: "hole.png", vinyl: "record.jpg", noon: "sun.png" })[root.name] ?? ""; visible: false; mipmap: true; asynchronous: true; retainWhileLoading: true; sourceSize.width: root.name === "live" ? 12 : root.small && root.name !== "hole" ? root.name === "eclipse" ? 256 : 512 : 0 }
    // The liquid is heavy: it rises and falls after the bass, never in one frame.
    property real pull: 0
    property real last_: 0
    onTimeChanged: {
        if (name !== "magnet") return
        const dt = Math.max(0, Math.min(0.05, time - last_)), to = small ? beat * 0.85 : Math.max(stage.bands.x, beat * 0.85); last_ = time
        pull += (to - pull) * (1 - Math.exp(-dt * (to > pull ? 9 : 2.6)))
    }
    ShaderEffect {
        anchors.centerIn: parent; width: root.width * reach / 2.3; height: width; visible: root.name !== "plain" || root.square; opacity: rays.status !== Image.Loading ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 260 } }
        property var shape: rays
        property real corner: (root.theme.plain ?? 0) / 170
        property real time: root.time
        property real beat: root.name === "magnet" ? root.pull : root.beat
        property vector3d bands: root.small ? Qt.vector3d(root.beat, root.beat, 0) : root.stage.bands
        // How far the light goes, in the planet's own radii. Who places the halo gives it 2.3 of them; a corona runs on beyond.
        readonly property real reach: root.name === "eclipse" ? 2.9 : 2.3
        property real hole: 1 / reach
        property color accent: root.tone ?? (root.dyes ? root.dyes[0] : root.name === root.theme.id && root.theme.ring ? root.theme.ring : root.small && root.theme !== Ui.theme ? root.theme.accent : root.name === "live" ? Ui.a : Ui.red)
        property color a: root.tone ?? (root.small && root.theme !== Ui.theme ? root.theme.a : Ui.a)
        property color b: root.dyes ? root.dyes[1] : root.small && root.theme !== Ui.theme ? root.theme.b : Ui.b
        // Every song has its streamers at its own slant; the corona swings over to the next one's.
        property real swing: root.small || !Music.song ? 0 : (Array.from(String(Music.song.id)).reduce((sum, sign) => (sum * 31 + sign.charCodeAt(0)) % 997, 7) / 997 - 0.5) * 1.1
        Behavior on swing { NumberAnimation { duration: 1600; easing.type: Easing.InOutCubic } }
        fragmentShader: "/shaders/halo-" + root.name + ".frag.qsb"
    }
}
