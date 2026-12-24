import QtQuick
import QtMultimedia
// The song's own video. The sound stays the song's: the picture follows its clock.
// Two films take turns, so a change of quality comes in over the old picture without a gap.
Item {
    id: root
    property string slot: "clip"      // the small window has a film of its own
    property string songId: ""
    property string videoId: ""
    property string status: "loading"  // loading, ready, none
    property int turn: 0
    property var heights: []
    property int height_: 0            // what is shown
    property int wanted: Store.get("clipHeight") ?? 0   // 0: by the size of the window
    property bool filled: false
    property bool showing: false
    property bool switching: false
    readonly property bool shown: status === "ready" && front.ready
    property Film front: one
    readonly property Film spare: front === one ? two : one
    onShowingChanged: showing ? read() : stop()
    Connections { target: Music; function onSongChanged() { if (root.showing) root.read() } }

    component Film: Item {
        id: film
        required property string slot
        property alias player: player
        readonly property bool ready: player.hasVideo && screen.sourceRect.width > 0 && player.source != ""
        anchors.fill: parent
        opacity: ready && this === root.front ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        VideoOutput { id: screen; anchors.fill: parent; fillMode: root.filled ? VideoOutput.PreserveAspectCrop : VideoOutput.PreserveAspectFit }
        MediaPlayer {
            id: player
            videoOutput: screen
            onMediaStatusChanged: if (player.mediaStatus === MediaPlayer.LoadedMedia) root.keep(film, true)
            onErrorOccurred: { if (!root.showing || player.source == "") return; if (film === root.front) { root.status = "none"; player.source = "" } else root.switching = false }
        }
        onReadyChanged: if (ready && root.switching && film === root.spare) swap.restart()
    }
    Rectangle { anchors.fill: parent; color: "black" }
    Film { id: one; slot: root.slot }
    Film { id: two; slot: root.slot + "-b" }
    // The new film gets a moment to catch the song's clock before it is shown.
    Timer { id: swap; interval: 350; onTriggered: { const old = root.front; root.front = root.spare; root.switching = false; root.quiet(old) } }

    Column {
        anchors.centerIn: parent; spacing: root.height < 420 ? 12 : 22; visible: !root.shown && !root.switching
        Cover { anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(220, root.height * 0.42); height: width; radius: width * 0.12; picture: Music.picture(Music.song?.image, 440) }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: !Music.song ? qsTr("Включите песню") : root.status === "none" ? qsTr("У этой песни нет клипа") : qsTr("Ищу клип…"); color: "#c8bcc0"; font.pixelSize: root.height < 420 ? 14 : 18 }
    }
    function quiet(film) { film.player.stop(); film.player.source = ""; Core.call("clip", { slot: film.slot }) }
    function stop() { turn++; swap.stop(); switching = false; quiet(one); quiet(two); songId = videoId = "" }
    function auto() { const tall = root.height * Screen.devicePixelRatio; return tall > 1500 ? 2160 : tall > 1100 ? 1440 : tall > 740 ? 1080 : 720 }
    function read() {
        const song = Music.song
        if (!song) { status = "none"; return }
        if (song.id === songId && status !== "none") return
        stop()
        songId = song.id; status = "loading"; heights = []; height_ = 0
        const mine = turn, me = root       // an answer that comes when the view is gone finds no turn
        const start = id => { if (me?.turn !== mine) return; if (!id) { status = "none"; return } videoId = id; open(front) }
        Perks.film(song, start)
    }
    function open(film) {
        const mine = turn, me = root
        Core.call("clip", { id: videoId, height: wanted || auto(), at: Music.position, slot: film.slot }, data => {
            if (me?.turn !== mine) return
            if (!data?.url) { if (film === front) status = "none"; switching = false; return }
            heights = Array.from(data.heights ?? []); height_ = data.height
            status = "ready"; film.player.source = data.url
            Music.playing ? film.player.play() : film.player.pause()
        })
    }
    function choose(height) {
        wanted = height; Store.set("clipHeight", height)
        if (status !== "ready" || switching || (height || auto()) === height_) return
        switching = true; open(spare)
    }
    // Small gaps are made up by speed, which is not seen; big ones by a jump.
    function keep(film, jump) {
        const player = film.player
        if (status !== "ready" || !player.duration) return
        const gap = Music.deck.position - player.position, rate = Music.pace
        if (Math.abs(gap) > (jump ? 80 : 700)) { player.position = Math.min(Music.deck.position + (jump ? 0 : 120), player.duration - 200); player.playbackRate = rate }
        else player.playbackRate = rate * (Math.abs(gap) < 40 ? 1 : 1 + Math.max(-0.12, Math.min(0.12, gap / 2500)))
        if (Music.playing && player.playbackState !== MediaPlayer.PlayingState) player.play()
        if (!Music.playing && player.playbackState === MediaPlayer.PlayingState) player.pause()
    }
    function keepAll() { keep(front, false); if (switching) keep(spare, false) }
    Timer { running: root.showing && root.status === "ready"; interval: 400; repeat: true; onTriggered: root.keepAll() }
    Connections { target: Music; enabled: root.showing; function onPlayingChanged() { root.keepAll() } function onSought() { root.keepAll() } }
    readonly property real gap: front.player.position - Music.deck.position
}
