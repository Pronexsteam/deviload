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
    property bool around: stage.scenic       // the planet stands in it, where "sun" is
    property bool pours: !small       // the cover's light may fill it
    readonly property color a_: small && theme !== Ui.theme ? theme.own && Ui.ownDyes ? Ui.ownDyes[0] : theme.a : Ui.a
    readonly property color b_: small && theme !== Ui.theme ? theme.own && Ui.ownDyes ? Ui.ownDyes[1] : theme.b : Ui.b
    readonly property color c_: small && theme !== Ui.theme ? theme.own && Ui.ownDyes ? Ui.ownDyes[2] : theme.c : Ui.c
    readonly property url file: theme.own ? Ui.ownFile : ""
    readonly property bool film: !!theme.own && Ui.ownFilm
    // The pictures the scene is painted with; they are made by the scripts in scenes/.
    readonly property var paints: theme.own ? [] : ({ hole: ["stars.jpg"], vinyl: ["wall.jpg"], rain: ["", "city.jpg"], noon: ["leaves.jpg"], xmas: ["forest.jpg"], polar: ["aurora.jpg", "range.jpg", "stars.jpg"] })[theme.id] ?? []
    readonly property real zoom: small ? Math.max(3.4, 1300 / Math.max(1, width)) : 1
    property point sun: small ? Qt.point(width * zoom / 2, height * zoom / 2) : stage.sun
    property real eye: small ? height * zoom * (theme.plain ? 0.28 : 0.21) : stage.eye
    Tile { id: tile; file: root.theme.own ? "" : root.theme.id === "deep" ? "water.jpg" : root.theme.id === "magnet" ? "oil.jpg" : root.theme.id === "rain" ? "drops.png" : "" }
    component Paint: Image { required property int nth; source: root.paints[nth] ?? ""; visible: false; mipmap: true; asynchronous: true; sourceSize.width: root.small ? 640 : 0 }
    Paint { id: first; nth: 0 }
    Paint { id: second_; nth: 1 }
    Paint { id: third; nth: 2 }
    // The beat on its way out through the air: each place follows the one before it, so it runs from the song outward.
    property vector4d steps: Qt.vector4d(0, 0, 0, 0)
    property real last: 0
    onTimeChanged: {
        if (theme.id !== "air") return
        const part = 1 - Math.exp(-Math.max(0, Math.min(0.05, time - last)) * 11), s = steps; last = time
        const x = s.x + (beat - s.x) * part, y = s.y + (x - s.y) * part, z = s.z + (y - s.z) * part
        steps = Qt.vector4d(x, y, z, s.w + (z - s.w) * part)
    }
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
        readonly property real zoom: root.zoom
        width: root.width * zoom; height: root.height * zoom; scale: 1 / zoom; transformOrigin: Item.TopLeft
        visible: !root.theme.own || String(root.file) === ""
        property real time: root.time
        property real beat: root.beat
        property vector4d steps: root.steps
        property size box: Qt.size(width, height)
        property point lean: root.stage.lean
        property real open: root.small || root.around ? 1 : 0; Behavior on open { NumberAnimation { duration: 500; easing.type: Easing.InOutQuad } }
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
    Component.onCompleted: { if (cover) art.source = cover; claim() }
    Image { id: art; visible: false; mipmap: true; asynchronous: true; sourceSize: Qt.size(12, 12); onStatusChanged: if (status === Image.Ready && root.second && source == root.cover) root.second = false }
    Image { id: art2; visible: false; mipmap: true; asynchronous: true; sourceSize: Qt.size(12, 12); onStatusChanged: if (status === Image.Ready && !root.second && source == root.cover) root.second = true }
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
    // The listener's own film. To hold it open costs a hundred megabytes and thirty threads, so there is one player for it, in the
    // window that is looked at, and none when the window is covered or away. One picture of it stands in its place meanwhile.
    // A card in the list of themes: the picture is enough. Only when there is none yet, and the theme is not worn, the card plays
    // the film for the few seconds it takes to get one.
    property bool still: false
    readonly property bool seen: small ? visible && Window.visibility !== Window.Hidden && Window.visibility !== Window.Minimized : stage.awake
    readonly property bool plays: film && seen && (!still || Ui.stillOf !== Ui.ownFile && !Ui.theme.own)
    property bool held: false
    function claim() { if (plays) { away.stop(); held = true; Ui.filmIn = root } else away.restart() }
    onPlaysChanged: claim()
    Timer { id: away; interval: 3000; onTriggered: root.held = false }
    property real place: 0            // where it was when it was put away
    // The colours follow the film. Each stretch of it is looked at once; the next rounds are known.
    property var known: ({})
    onFileChanged: { known = {}; place = 0 }
    Image {
        visible: root.film && (reel.item?.opacity ?? 0) < 1; anchors.fill: parent; source: visible ? Ui.still : ""
        cache: false; asynchronous: true; fillMode: Image.PreserveAspectCrop; sourceSize.width: root.small ? 400 : 0
    }
    Loader {
        id: reel
        active: Ui.filmIn === root && root.film && (root.plays || root.held && !root.still); anchors.fill: parent
        sourceComponent: Item {
            id: movie
            VideoOutput { id: out; anchors.fill: parent; fillMode: VideoOutput.PreserveAspectCrop }
            property bool shown: false
            opacity: shown ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 300 } }
            // Unseen, a film stands still.
            readonly property bool wanted: root.visible && root.seen
            onWantedChanged: wanted ? film.play() : film.pause()
            Component.onDestruction: root.place = film.position
            MediaPlayer { id: film; source: root.file; videoOutput: out; loops: MediaPlayer.Infinite; Component.onCompleted: play(); onSourceChanged: Qt.callLater(play)
                onPositionChanged: if (film.position > 0 && film.position !== root.place) movie.shown = true
                onMediaStatusChanged: if (film.mediaStatus === MediaPlayer.LoadedMedia && root.place > 0) film.position = root.place }
            property string taken
            Connections { target: Tint; function onKept() { if (movie.taken) { Ui.stillOf = movie.taken; Store.set("stillOf", movie.taken) } } }
            Timer {
                readonly property bool bare: Ui.stillOf !== Ui.ownFile
                running: (root.still || !root.small) && (bare || Ui.ownFrom === "file") && film.playing && movie.wanted && movie.shown; interval: 700; repeat: true
                onTriggered: {
                    interval = 4000
                    const part = Math.floor(film.position / 4000), file = String(root.file)
                    // Not from its first moments: many a film begins black, or with somebody's screen.
                    if (bare && film.position > Math.min(3000, film.duration / 3)) { movie.taken = file; Tint.keep(out.videoSink, Store.beside("own-film.jpg")) }
                    if (root.still || Ui.ownFrom !== "file") return
                    const told = found => { if (found.length && file === Ui.ownFile) { root.known[part] = found; Ui.saw(found) } }
                    if (root.known[part]) told(root.known[part]); else out.grabToImage(shot => told(Tint.seen(shot.image)), Qt.size(240, 135))
                }
            }
        }
    }
    Rectangle { anchors.fill: parent; visible: !!root.theme.own && String(root.file) !== ""; color: "black"; opacity: root.small ? 0.2 : Ui.shade; Behavior on opacity { enabled: !Ui.trying; NumberAnimation { duration: 900 } } }
}
