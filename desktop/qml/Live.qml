import QtQuick
import QtMultimedia
// A cover that moves: the picture a service publishes for the song, or a few seconds of its clip. It is one small
// film for the whole window; the planet, the words and the dive all look at it.
Item {
    id: root
    required property var stage
    readonly property bool wished: Ui.living !== "off" && Ui.ease < 2 && stage.awake && stage.gazing && Music.playing
    property string songId: ""
    property var known: ({})           // what was found for each song this evening
    property var now: null             // { url, at }: at is where the loop of a clip begins
    property bool ready: false
    property real alive: ready && known[Music.song?.id]?.url && songId === Music.song?.id && !turning ? 1 : 0
    Behavior on alive { NumberAnimation { duration: 700; easing.type: Easing.InOutQuad } }
    property bool turning: false       // the end of the loop: the still cover for a moment, and again
    readonly property alias sheet: sheet
    readonly property int fine: stage.canvas ? 640 : 480      // over a whole window it has to be sharper
    width: fine; height: fine
    onWishedChanged: if (wished) later.restart(); else film.pause()
    Connections { target: Music; function onSongChanged() { if (Music.song?.id !== root.songId) root.leave(); if (root.wished) later.restart() } }
    Connections { target: Ui; function onLivingChanged() { root.known = {}; root.leave(); if (root.wished) later.restart() } }
    // The song itself comes first.
    Timer { id: later; interval: 1400; onTriggered: root.read() }
    function leave() { ready = turning = false; film.stop(); film.source = ""; songId = ""; now = null }
    function read() {
        const song = Music.song
        if (!song || !wished) return
        if (songId === song.id && now) { film.play(); return }
        songId = song.id
        const kept = known[song.id]
        if (kept) { if (kept.url) show(kept); return }
        const mine = song.id, fresh = found => { const all = Object.assign({}, known); all[mine] = found; known = all; if (songId === mine && found.url) show(found) }
        Core.call("living", { title: song.title, artist: Music.byline(song), album: "", duration: song.duration || Music.duration }, data => {
            if (data?.path) return fresh({ url: "file:///" + String(data.path).replace(/\\/g, "/").replace(/^\/\/\?\//, ""), at: -1 })
            if (Ui.living !== "clip") return fresh({})
            Perks.film(song, id => {
                if (songId !== mine) return
                if (!id) return fresh({})
                const length = Music.duration || song.duration || 0, at = length <= 11 ? 0 : Math.max(0, Math.min(length - 10, Math.max(5, length * 0.33)))
                Core.call("clip", { id: id, height: 480, at: at, span: 12, slot: "canvas" }, clip => fresh(clip?.url ? { url: clip.url, at: at } : {}))
            })
        })
    }
    function show(found) { now = found; ready = false; film.source = found.url; if (found.at > 0) film.position = found.at * 1000; if (wished) film.play() }
    MediaPlayer {
        id: film
        videoOutput: screen; loops: root.now?.at >= 0 ? 1 : MediaPlayer.Infinite
        onPositionChanged: {
            const from = root.now?.at ?? -1, at = film.position / 1000
            if (!root.ready && film.playing && at > (from > 0 ? from + 0.1 : 0.05)) root.ready = true
            if (from < 0) return
            if (at > from + 8.2) root.turning = true
            if (at > from + 9) { film.position = from * 1000; back.restart() }
        }
        // A stream that ended or broke is simply asked for again another time.
        onErrorOccurred: { const all = Object.assign({}, root.known); all[root.songId] = {}; root.known = all; root.ready = false }
        onMediaStatusChanged: if (film.mediaStatus === MediaPlayer.LoadedMedia && root.now?.at > 0 && film.position < 1000) film.position = root.now.at * 1000
    }
    Timer { id: back; interval: 260; onTriggered: root.turning = false }
    VideoOutput { id: screen; anchors.fill: parent; fillMode: VideoOutput.PreserveAspectCrop }
    ShaderEffectSource { id: sheet; sourceItem: screen; hideSource: true; textureSize: Qt.size(root.fine, root.fine); live: root.alive > 0 || root.ready; smooth: true; visible: false }
}
