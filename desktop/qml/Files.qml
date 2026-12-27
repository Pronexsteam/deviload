pragma Singleton
import QtQuick
import "near.mjs" as Near
import "moving.mjs" as Moving
import "fast.mjs" as Fast
// Songs that live on this computer: saved here, downloaded by Deviload, or found in the listener's own folders.
// They play without the internet, and a song of the catalogue plays from its file when there is one.
Item {
    id: root
    property var kept: Array.from(Store.get("kept") ?? [])     // saved by this player: { id, title, artists, image, duration, file }
    property var theirs: []                                     // downloaded by Deviload
    property var local: []                                      // from the folders
    property var loose: new Fast.Map()                               // songs of the file library, only by their own marks
    property var gone: new Fast.Set()                           // files that somebody has deleted or taken away: such a song is not on this computer
    property var roots: []
    property bool scanning: false
    property int scanned: 0
    readonly property var map: { const all = new Fast.Map(); for (const list of [local, theirs, kept]) for (const item of list) if (!gone.has(item.file)) all.set(item.id, item); return all }
    readonly property var names: { const all = new Fast.Map(); for (const item of map.values()) { const name = key(item.title, item.artists[0]); if (name) all.set(name, item) } return all }
    readonly property var all: Array.from(map.values())
    function tidy(text) { return String(text ?? "").toLowerCase().replace(/ё/g, qsTr("е")).replace(/[([].*?[)\]]/g, " ").replace(/[^a-zа-я0-9\u00c0-\u024f\u3040-\u30ff\u4e00-\u9fff\uac00-\ud7af]+/g, " ").trim() }
    function key(title, artist) { const a = tidy(artist), t = tidy(title); return a && t ? a + "|" + t + Near.kind(title) : "" }
    /// The song on this computer: the same one, or the same recording by name and length.
    function twin(item) {
        if (!item) return null
        const same = map.get(item.id)
        if (same) return same
        if (loose.has(item.id)) return loose.get(item.id)
        if (!names.size) return null
        const near = names.get(key(item.title, item.artists?.[0]))
        return near && near.duration > 0 && item.duration > 0 && Math.abs(near.duration - item.duration) <= 3 ? near : null
    }
    function has(item) { return !!twin(item) }
    /// Everything the listener has, looked through at once and without the network.
    function near(text, most) { return Near.near(text, [{ from: Music.liked, worth: 40 }, { from: kept, worth: 20 }, { from: local, worth: 20 }, { from: theirs, worth: 10 }, { from: Music.history, worth: 1 }].concat(Music.lists.map(list => ({ from: list.songs, worth: 10 }))), most) }
    /// Its address, when the file is still there.
    function address(item) { const one = twin(item); return one ? String(System.address(one.file)) : "" }
    /// Which files are still there. The songs keep their notes, so a disk that comes back brings them back.
    function check() {
        const files = []; for (const list of [local, theirs, kept]) for (const item of list) if (item.file) files.push(item.file)
        if (!files.length || checking) return
        checking = true
        Core.call("filesGone", { files: files }, list => { checking = false; if (list && (list.length !== gone.size || list.some(file => !gone.has(file)))) gone = new Fast.Set(list) })
    }
    property bool checking: false
    onKeptChanged: soon.restart()
    onTheirsChanged: soon.restart()
    onLocalChanged: soon.restart()
    Timer { id: soon; interval: 400; onTriggered: root.check() }
    Connections { target: Qt.application; function onStateChanged() { if (Qt.application.state === Qt.ApplicationActive) soon.restart() } }
    /// Takes the file of a song off this computer, into the bin. The song stays in the lists and can be downloaded again.
    function erase(item) {
        const one = twin(item); if (!one || own(one) || bin.file) return
        // The player holds the file of its song open, even on pause.
        const id = Music.song?.id, going = Music.letGo(String(System.address(one.file)))
        bin.file = one.file; bin.tries = 0; bin.then = done => {
            if (done) {
                const next = new Fast.Set(Array.from(gone.values())); next.add(one.file); gone = next
                kept = kept.filter(song => song.file !== one.file); Store.set("kept", kept)
            }
            if (going && Music.song?.id === id && !Music.wanted) Music.open(true, true)
            Music.said(done ? qsTr("Файл теперь в корзине, песню можно скачать снова") : qsTr("Не получилось удалить файл"))
        }
        bin.triggered()
    }
    // The thread that read the file closes it a moment later, so it is asked for a few times.
    Timer {
        id: bin; interval: 150
        property string file; property int tries: 0; property var then: null
        onTriggered: { const done = System.trash(file); if (!done && ++tries < 10) return restart(); file = ""; const end = then; then = null; end(done) }
    }
    /// Before 2.21 songs of one name were noted on one file. The file itself knows whose it is.
    function settle() {
        const by = new Fast.Map(); for (const one of kept) by.set(one.file, (by.get(one.file) ?? []).concat([one.id]))
        for (const file of by.keys()) { const ids = by.get(file); if (ids.length > 1) Core.call("fileOwner", { file: file, ids: ids }, id => { if (!id) return; kept = kept.filter(one => one.file !== file || one.id === id); Store.set("kept", kept) }) }
    }
    function own(item) { return String(item?.id ?? "").startsWith("local:") }

    function keep(item, file) {
        kept = [Object.assign(Music.plain(item), { file: file, when: Date.now() })].concat(kept.filter(one => one.id !== item.id))
        Store.set("kept", kept)
    }
    /// A file's name without the site's mark at its end and the artist at its beginning.
    function named(title, artist) { const text = title.replace(/\s*\[[\w-]{11}\]$/, ""); return artist && text.toLowerCase().startsWith(artist.toLowerCase() + " - ") ? text.slice(artist.length + 3).trim() || text : text }
    function row(one) { return { id: one.id, kind: "song", title: named(one.title, one.artist), subtitle: one.artist, artists: one.artist ? [one.artist] : [], album: one.album ?? "", image: one.cover ? String(System.address(one.cover)) : "", duration: Math.round(one.duration ?? 0), file: one.file, lossless: one.lossless === true } }
    function look() {
        Core.call("localList", {}, data => {
            if (!data) return
            roots = Array.from(data.roots); local = Array.from(data.items).map(row); scanning = data.scanning; scanned = data.scanned
            if (scanning) again.restart()
        })
    }
    Timer { id: again; interval: 900; onTriggered: root.look() }
    function add(paths) {
        const list = paths.map(one => System.path(one)).filter(one => one)
        if (!list.length) return
        Core.call("localAdd", { paths: list }, (done, error) => { if (error) Music.said(qsTr("Подождите, ещё читаю прошлую папку")); else { scanning = true; Music.said(qsTr("Читаю вашу музыку…")); look() } })
    }
    function drop(path) { Core.call("localDrop", { path: path }, () => look()) }
    function scan() { Core.call("localScan", {}, () => { scanning = true; look() }) }
    function shared() {
        Core.call("deviloadFiles", {}, data => {
            // The file knows only its name; the listener's lists know the song.
            const known = new Fast.Map(); for (const list of [Music.history, ...Music.lists.map(one => one.songs), Music.liked]) for (const item of list) known.set(item.id, item)
            theirs = Array.from(data ?? []).map(one => { const song = known.get(one.id); return song ? Object.assign(Music.plain(song), { file: one.file }) : Object.assign(row(one), { image: "https://i.ytimg.com/vi/" + one.id + "/hqdefault.jpg" }) })
        })
    }
    Component.onCompleted: Qt.callLater(() => {
        settle()
        if (moving) return move()
        look(); shared()
        // The first players in Deviload's place did not ask whether friends in Discord may see the song: asked once now.
        if ((System.installed || startArgs.indexOf("--move") >= 0) && Store.get("moved") && (Store.get("discord") ?? null) === null) Core.call("deviloadState", {}, (state, error) => { if (!error) Perks.discord = Moving.moved(state).discord; if (!error && !Perks.discord) Store.set("discord", false) })
        // A player with music of its own still takes the tasks and the followed channels, once.
        if (!Store.get("moved") && System.installed) Core.call("deviloadTake", {}, (done, error) => { if (!error) Store.set("moved", Date.now()) })
    })

    // ---- The first start in Deviload's place: everything it knew comes along, once, and only into an empty player.
    readonly property bool moving: !Store.get("moved") && (System.installed || startArgs.indexOf("--move") >= 0) && !Music.liked.length && !Music.lists.length && !Music.history.length
    function move() {
        let failed = false
        const end = () => { if (!failed) Store.set("moved", Date.now()); look(); shared() }
        Core.call("deviloadTake", {}, (done, error) => { failed = !!error; if (failed) console.warn("Deviload's tasks were not taken:", error); Core.call("deviloadState", {}, state => {
            const found = Moving.moved(state)
            // Its window's own memory is the newest; the weekly copy serves when that cannot be read.
            if (!found.profile) return Core.call("deviloadLibrary", {}, data => { const got = data?.profile ? adopt(data.profile) : null; if (got?.songs) Music.said(qsTr("Ваша музыка на месте: ") + Ui.plural(got.songs, qsTr("песня"), qsTr("песни"), qsTr("песен"))); end() })
            const got = adopt(found.profile)
            if (found.history.length) { Music.history = found.history.map(one => Object.assign(Music.plain(one), { when: one.when })); Store.set("history", Music.history) }
            if (found.last && !Music.queue.length) { found.last.queue = found.last.queue.map(Music.plain); Music.wake(found.last); Store.set("last", found.last) }
            if (found.volume !== null) Music.volume = found.volume
            if (Object.keys(found.shifts).length) { Verse.shifts = found.shifts; Store.set("shifts", found.shifts) }
            if (found.discord) Perks.discord = true
            if (found.dj) { Dj.often = found.dj.often; Dj.on = found.dj.on }
            if (found.theme && !Store.get("theme")) Ui.wear(found.theme)
            if (found.language && !Store.get("language") && found.language !== Ui.language) { end(); return Ui.speak(found.language) }
            if (got.songs) Music.said(qsTr("Ваша музыка на месте: ") + Ui.plural(got.songs, qsTr("песня"), qsTr("песни"), qsTr("песен")))
            end()
        }) })
    }

    // ---- The library as one file. It is Deviload's own format, so either program and the phones can read it.
    function clean(item) { const out = { id: item.id, kind: "song", title: item.title, subtitle: item.subtitle ?? "", artists: Array.from(item.artists ?? []).slice(0, 4), image: /^https:/.test(item.image ?? "") ? item.image : "" }; if (item.duration > 0) out.duration = item.duration; return out }
    function profile() {
        const seen = new Fast.Set()
        return { format: "devil-music-profile", version: 3,
            saved: { favorites: Music.liked.map(clean), recent: Music.history.filter(item => !seen.has(item.id) && seen.add(item.id)).slice(0, 80).map(clean), playlists: Music.lists.map(list => ({ id: list.id, name: list.title, items: list.songs.map(clean) })), collections: Follow.artists.map(one => ({ id: one.id, kind: "artist", title: one.title, subtitle: "", image: /^https:/.test(one.image ?? "") ? one.image : "" })).slice(0, 200), showRegional: false, publicDiscovery: true, volume: Music.volume, interestMixes: [], sourceBindings: [] },
            taste: { version: 1, entries: {}, hiddenSongs: Array.from(Music.hidden).slice(0, 2000), blockedArtists: Array.from(Music.blocked).slice(0, 1000), mode: "balanced" } }
    }
    /// What a profile would add to what is here.
    function news(found) {
        const saved = found?.saved, liked = Array.from(saved?.favorites ?? []).filter(item => item?.kind === "song" && item.id && item.title && !Music.likedIds.has(item.id))
        const lists = Array.from(saved?.playlists ?? []).map(list => {
            const songs = Array.from(list.items ?? []).filter(item => item?.kind === "song" && item.id && item.title), mine = Music.lists.find(one => one.id === list.id) ?? Music.lists.find(one => one.title === list.name)
            const known = new Fast.Set((mine?.songs ?? []).map(item => item.id))
            return { id: list.id, title: String(list.name).slice(0, 160), mine: mine, songs: songs.filter(item => !known.has(item.id)) }
        }).filter(list => list.songs.length || !list.mine)
        return { liked: liked, lists: lists, songs: liked.length + lists.reduce((sum, list) => sum + list.songs.length, 0) }
    }
    /// Adds and never takes away: likes after the ones here, playlists by name.
    function adopt(found) {
        const fresh = news(found)
        if (fresh.liked.length) { Music.liked = Music.liked.concat(fresh.liked.map(Music.plain)); Store.set("liked", Music.liked) }
        if (fresh.lists.length) {
            let lists = Music.lists.slice()
            for (const list of fresh.lists) { const songs = list.songs.map(Music.plain); if (list.mine) lists = lists.map(one => one.id === list.mine.id ? Object.assign({}, one, { songs: one.songs.concat(songs) }) : one); else lists.push({ id: list.id, title: list.title, songs: songs }) }
            Music.lists = lists; Store.set("lists", lists)
        }
        const artists = Array.from(found?.saved?.collections ?? []).filter(one => one?.kind === "artist" && one.id && one.title && !Follow.follows(one.id))
        if (artists.length) { Follow.artists = Follow.artists.concat(artists.map(one => ({ id: one.id, kind: "artist", title: one.title, image: one.image ?? "", subtitle: qsTr("Исполнитель") }))); Store.set("follows", Follow.artists) }
        Music.shun(found?.taste?.hiddenSongs, found?.taste?.blockedArtists)
        return fresh
    }
    property var there: null           // the copy Deviload keeps: { profile, at }
    readonly property var waiting: there?.profile ? news(there.profile) : null
    function ask() { Core.call("deviloadLibrary", {}, data => there = data?.profile ? data : null) }
}
