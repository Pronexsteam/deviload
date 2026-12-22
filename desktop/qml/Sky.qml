import QtQuick
import QtMultimedia
// The world behind everything: the theme's own shader, or the listener's picture or video.
Item {
    id: root
    required property var stage
    property var theme: Ui.theme
    property real time: stage.time
    property real beat: stage.beat
    property bool small: false        // a card in the list of themes
    property bool pours: !small       // the cover's light may fill it
    readonly property color a_: small && theme !== Ui.theme ? theme.own && Ui.ownDyes ? Ui.ownDyes[0] : theme.a : Ui.a
    readonly property color b_: small && theme !== Ui.theme ? theme.own && Ui.ownDyes ? Ui.ownDyes[1] : theme.b : Ui.b
    readonly property color c_: small && theme !== Ui.theme ? theme.own && Ui.ownDyes ? Ui.ownDyes[2] : theme.c : Ui.c
    readonly property url file: theme.own ? Ui.ownFile : ""
    readonly property bool film: !!theme.own && Ui.ownFilm
    // The pictures the scene is painted with; they are made by the scripts in scenes/.
    readonly property var paints: theme.own ? [] : ({ eclipse: ["stars.jpg"], hole: ["stars.jpg"], vinyl: ["wall.jpg"], rain: ["", "city.jpg"], noon: ["leaves.jpg"], xmas: ["forest.jpg"], polar: ["", "range.jpg", "stars.jpg"], deep: ["", "jelly.jpg"] })[theme.id] ?? []
    property point sun: small ? Qt.point(width * 1.7, height * 1.7) : stage.sun
    property real eye: small ? height * 0.714 : stage.eye
    Tile { id: tile; file: root.theme.own ? "" : root.theme.id === "polar" ? "aurora.jpg" : root.theme.id === "deep" ? "water.jpg" : root.theme.id === "magnet" ? "oil.jpg" : root.theme.id === "rain" ? "drops.png" : "" }
    component Paint: Image { required property int nth; source: root.paints[nth] ?? ""; visible: false; mipmap: true; asynchronous: true; sourceSize.width: root.small ? 640 : 0 }
    Paint { id: first; nth: 0 }
    Paint { id: second_; nth: 1 }
    Paint { id: third; nth: 2 }
    readonly property bool painted: tile.ready && first.status !== Image.Loading && second_.status !== Image.Loading && third.status !== Image.Loading
    // Until the pictures are read there is still something behind the glass.
    Rectangle { anchors.fill: parent; color: root.theme.own ? "black" : Qt.darker(root.theme.panel, root.theme.light ? 1 : 1.8) }
    ShaderEffect {
        opacity: root.painted ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 260 } }
        property var shape: String(tile.file) !== "" ? tile : first
        property var more: second_
        property var stars: third
        property point sun: root.sun
        property real eye: root.eye
        // A card shows the whole scene made small, not its corner.
        readonly property real zoom: root.small ? 3.4 : 1
        width: root.width * zoom; height: root.height * zoom; scale: 1 / zoom; transformOrigin: Item.TopLeft
        visible: !root.theme.own || String(root.file) === ""
        property real time: root.time
        property real beat: root.beat
        property size box: Qt.size(width, height)
        property point lean: root.stage.lean
        property color a: root.a_
        property color b: root.b_
        property color c: root.c_
        fragmentShader: "/shaders/sky-" + (root.theme.own || root.theme.pour ? "live" : root.theme.id) + ".frag.qsb"
    }
    // The living theme: the song's own cover, moving if it can, fills the window.
    readonly property bool canvas: !!(theme.live || theme.pour) && pours && Ui.wide && !!Music.song?.image
    // Two pictures take turns, so one song's light pours over into the next one's.
    readonly property string cover: canvas ? String(Music.picture(Music.song.image, 240)) : ""
    property bool second: false
    onCoverChanged: if (cover && (second ? art2 : art).source != cover) { const next = second ? art : art2; if (next.source == cover && next.status === Image.Ready) second = !second; else next.source = cover }
    Component.onCompleted: if (cover) art.source = cover
    Image { id: art; visible: false; mipmap: true; asynchronous: true; sourceSize: Qt.size(32, 32); onStatusChanged: if (status === Image.Ready && root.second && source == root.cover) root.second = false }
    Image { id: art2; visible: false; mipmap: true; asynchronous: true; sourceSize: Qt.size(32, 32); onStatusChanged: if (status === Image.Ready && !root.second && source == root.cover) root.second = true }
    ShaderEffect {
        anchors.fill: parent; visible: opacity > 0; opacity: root.canvas && (art.status === Image.Ready || art2.status === Image.Ready) ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 600; easing.type: Easing.InOutQuad } }
        id: pour
        property var src: art
        property var other: art2
        property real swap: root.second ? 1 : 0
        Behavior on swap { NumberAnimation { duration: 1400; easing.type: Easing.InOutQuad } }
        property real bass: root.canvas ? root.stage.bands.x : 0
        property real mid: root.canvas ? root.stage.bands.y : 0
        property real air: root.canvas ? root.stage.bands.z : 0
        property var film: root.canvas && !root.small ? root.stage.live.sheet : art      // a layer lives in one window only
        property real alive: root.canvas && !root.small ? root.stage.live.alive : 0
        property real open: root.stage.gazing && !Ui.view && root.stage.scenic ? 1 : 0
        Behavior on open { NumberAnimation { duration: 500; easing.type: Easing.InOutQuad } }
        property real time: root.time
        property real beat: root.beat
        property size box: Qt.size(width, height)
        property point lean: root.stage.lean
        fragmentShader: "/shaders/sky-canvas.frag.qsb"
    }
    Image {
        visible: !!root.theme.own && !root.film; anchors.fill: parent; anchors.margins: root.small ? 0 : -30
        x: -root.stage.lean.x * 24; source: visible ? root.file : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; sourceSize.width: root.small ? 400 : 2560
        transform: Translate { x: root.small ? 0 : -root.stage.lean.x * 40; y: root.small ? 0 : -root.stage.lean.y * 26 }
    }
    Loader {
        active: !!root.theme.own && root.film; anchors.fill: parent
        sourceComponent: Item {
            id: movie
            VideoOutput { id: out; anchors.fill: parent; fillMode: VideoOutput.PreserveAspectCrop }
            // Unseen, a film stands still.
            readonly property bool wanted: root.visible && Window.visibility !== Window.Minimized
            onWantedChanged: wanted ? film.play() : film.pause()
            MediaPlayer { id: film; source: root.file; videoOutput: out; loops: MediaPlayer.Infinite; Component.onCompleted: play(); onSourceChanged: { movie.known = {}; Qt.callLater(play) } }
            // The colours follow the film. Each stretch of it is looked at once; the next rounds are known.
            property var known: ({})
            Timer {
                running: !root.small && Ui.ownFrom === "file" && film.playing && movie.wanted; interval: 700; repeat: true
                onTriggered: {
                    interval = 4000
                    const part = Math.floor(film.position / 4000), file = String(root.file)
                    const found = movie.known[part] ?? Tint.film(out.videoSink)
                    if (!found.length || file !== Ui.ownFile) return
                    movie.known[part] = found; Ui.saw(found)
                }
            }
        }
    }
    Rectangle { anchors.fill: parent; visible: !!root.theme.own && String(root.file) !== ""; color: "black"; opacity: root.small ? 0.2 : Ui.shade; Behavior on opacity { enabled: !Ui.trying; NumberAnimation { duration: 900 } } }
}
