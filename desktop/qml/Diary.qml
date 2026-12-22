pragma Singleton
import QtQuick
// What was heard goes to the listener's own ListenBrainz or Last.fm page, when they asked for it; and what they
// liked in YouTube Music comes here.
Item {
    id: root
    property var status: ({ listenbrainz: null, lastfm: null, lastfmAvailable: false, lastfmWaiting: false, pending: 0 })
    readonly property bool on: !!(status.listenbrainz || status.lastfm)
    property bool busy: false
    property string trouble: ""
    function take(command, args, then) {
        if (busy) return
        busy = true; trouble = ""
        Core.call(command, args, (data, error) => { busy = false; if (data?.pending !== undefined) status = data; else if (!data) trouble = /did not accept|does not look/.test(error) ? qsTr("Токен не подошёл") : /not confirmed/.test(error) ? qsTr("Last.fm ещё не подтвердил доступ") : qsTr("Не получилось связаться с сервисом"); if (then) then(data) })
    }
    function connect_(token) { take("scrobbleToken", { token: token }, data => { if (data) Music.said(qsTr("ListenBrainz подключён: ") + data.listenbrainz) }) }
    function begin() { take("scrobbleBegin", {}, url => { if (url) { Qt.openUrlExternally(url); status = Object.assign({}, status, { lastfmWaiting: true }) } }) }
    function finish() { take("scrobbleFinish", {}) }
    function drop(service) { take("scrobbleDrop", { service: service }) }
    // One play: told at its start, counted after a half or four minutes, songs under half a minute never.
    property bool told: false
    property bool counted: false
    property real began: 0
    function row(at) { const song = Music.song, out = { title: song.title, artist: song.artists[0] ?? "", duration: Music.duration, id: song.id }; if (at) out.at = at; return out }
    Connections {
        target: Music
        enabled: root.on
        function onStarted() { root.told = root.counted = false }
        function onPositionChanged() {
            if (Music.secret || !Music.playing || !Music.song?.artists?.[0]) return
            if (!root.told) { root.told = true; root.began = Math.floor(Date.now() / 1000); Core.call("scrobbleNow", root.row(0)) }
            if (!root.counted && Music.duration >= 30 && Music.heard >= Math.min(Music.duration / 2, 240)) { root.counted = true; Core.call("scrobbleAdd", root.row(root.began), data => { if (data) root.status = data }) }
        }
    }

    // ---- Likes from YouTube Music, by the sign-in made here or in Deviload. One way: nothing changes in the account.
    readonly property bool account: !!Bring.own.youtube
    property bool likes: Store.get("likes") === true
    property real likesAt: Store.get("likesAt") ?? 0
    property bool reading: false
    onLikesChanged: { Store.set("likes", likes); if (likes) bring(false) }
    function bring(quiet) {
        if (reading) return
        reading = true
        Core.call("liked", { limit: 200 }, (data, error) => {
            reading = false
            if (!data) { if (!quiet) { likes = false; Music.said(/Sign in/.test(error) ? qsTr("Сначала войдите в YouTube") : qsTr("YouTube не отдал лайки. Попробуйте позже")) } return }
            const seen = new Set(Store.get("likesSeen") ?? []), rows = Array.from(data.entries ?? [])
            // A song is brought once: one taken out of the favourites here does not come back tomorrow.
            const fresh = rows.filter(one => !seen.has(one.videoId) && !Music.likedIds.has(one.videoId)).map(one => ({ id: one.videoId, kind: "song", title: one.title, artists: Array.from(one.artists ?? []), image: one.image ?? "" }))
            Store.set("likesSeen", Array.from(seen).concat(rows.map(one => one.videoId).filter(id => !seen.has(id))).slice(-5000))
            likesAt = Date.now(); Store.set("likesAt", likesAt)
            if (fresh.length) Music.addLiked(fresh)
            if (fresh.length || !quiet) Music.said(fresh.length ? qsTr("Новых лайков из YouTube Music: ") + fresh.length : qsTr("Лайки уже все здесь"))
        })
    }
    Timer { interval: 1800000; repeat: true; running: root.likes; onTriggered: if (Date.now() - root.likesAt > 86400000) root.bring(true) }
    Component.onCompleted: { Core.call("scrobbleStatus", {}, data => { if (data) status = data }); if (likes && Date.now() - likesAt > 86400000) Qt.callLater(() => root.bring(true)) }
}
