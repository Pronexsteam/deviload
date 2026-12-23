pragma Singleton
import QtQuick
import QtMultimedia
import "djlines.mjs" as Lines
import "djmodel.mjs" as Model
import "stats.mjs" as Stats
// The voice between songs: Deviload's own recorded lines, picked to fit the hour and the song.
Item {
    id: root
    property bool on: Store.get("dj") === true
    property string often: Store.get("djOften") ?? "sometimes"
    onOnChanged: { Store.set("dj", on); if (!on) voice.stop() }
    onOftenChanged: { Store.set("djOften", often); gap = Model.nextGap(often) }
    readonly property bool speaking: voice.playbackState === MediaPlayer.PlayingState
    property string last: ""
    property var used: new Set()
    property int since: 100
    property int gap: 0
    property int streak: 0
    property real began: Date.now()
    property real heardAt: 0
    property var waiting: null
    function toggle() { on = !on; if (on) { used = new Set(); heardAt = 0; if (Music.playing) tell({ first: true }) } Music.said(on ? qsTr("Диджей в эфире") : qsTr("Диджей замолчал")) }
    /// A line for this moment, if there is one that fits.
    function tell(moment) {
        if (!on || speaking || Music.muted && !startArgs.includes("--mute") || Music.away) return
        const now = Date.now(), entries = Stats.profile(Music.history), week = Stats.recap(Music.history, 30)
        const line = Model.chooseLine(Lines.DJ_LINES, Object.assign({
            time: now, songsSince: since, gap: gap, sessionMinutes: (now - began) / 60000, skipStreak: streak,
            track: Model.trackFacts(Music.song, { entries: entries, favorites: Music.liked, topSong: week.plays > 20 ? week.songs[0]?.item.id : "", topArtist: week.plays > 20 ? week.artists[0]?.name : "" })
        }, moment), { used: used })
        if (!line) return
        used.add(line.id); since = 0; gap = Model.nextGap(often); streak = 0; last = line.id
        voice.source = appDir + "/dj/" + (Ui.language === "ru" ? "ru" : "en") + "/" + line.id + ".mp3"
        voice.play()
    }
    Connections {
        target: Music
        function onSongChanged() {
            const now = Date.now(), first = now - root.heardAt > Model.DJ_SESSION_GAP
            if (first) { root.used = new Set(); root.began = now }
            root.since++; root.streak = Music.stayed < 25 && !first ? root.streak + 1 : 0
            root.waiting = { first: first, daylist: Music.fromToday ? "start" : "" }; Music.fromToday = false
        }
        // The voice comes over the first notes, not over the silence before them.
        function onPositionChanged() { root.heardAt = Date.now(); if (root.waiting && Music.playing && Music.position > 0.6) { const moment = root.waiting; root.waiting = null; root.tell(moment) } }
    }
    MediaPlayer {
        id: voice
        audioOutput: AudioOutput { device: Music.outlet; volume: Math.min(1, Music.volume * 1.15); muted: Music.muted }
        onPlaybackStateChanged: Music.duck = playbackState === MediaPlayer.PlayingState ? Model.DJ_DUCK : 1
        onErrorOccurred: (error, text) => { Music.duck = 1; console.warn("DJ:", text) }
    }
}
