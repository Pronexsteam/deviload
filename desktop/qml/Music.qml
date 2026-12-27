pragma Singleton
import QtQuick
import QtMultimedia
import DevilMusic.Drawn
import "smart.mjs" as Smart
import "mix.mjs" as Mix
import "stats.mjs" as Stats
import "fast.mjs" as Fast

// Everything that is not a picture: the queue, the sound, what is liked and what was heard.
Item {
    id: music

    // ---- The queue
    property var queue: []
    property int index: -1
    readonly property var song: queue[index] ?? null
    property bool shuffled: false
    property bool smart: false     // mixed with a plan, and new songs among the known
    property real share: Store.get("share") ?? 0.25
    onShareChanged: Store.set("share", share)
    property string repeat: "off" // off, all, one
    property bool wanted: false   // the listener wants sound, even while it is still loading
    property bool loading: false
    property string trouble: ""
    property bool endless: true   // when the queue runs out, songs like the last one follow
    signal said(string text)
    signal sought()
    signal started()              // a song begins from its beginning
    property bool led: false       // somebody else in a room chooses the songs
    property bool visiting: false  // and nothing of theirs is kept as ours
    function lead_() { said(qsTr("Музыку ведёт хозяин комнаты")) }
    property real rate: 1
    property real lentRate: 0      // the speed of the room's leader while one is a guest there
    readonly property real speed: lentRate || rate
    readonly property real pace: (Tone.steady ? 1 : speed) * Tone.shift
    function hurry(value) { if (lentRate) return lead_(); rate = value }
    readonly property bool hurried: Tone.quick && !Tone.together && Beat.hush && playing && !fading
    property var skips: []         // parts of the song that are not music, as shares of its length
    function louder(by) { muted = false; volume = Math.max(0, Math.min(1, volume + by)) }

    // ---- The sound: two decks of our own (src/player.h), so that the next song is ready before this one ends
    property Deck deck: one
    readonly property Deck spare: deck === one ? two : one
    property string deckId: ""
    property string spareId: ""
    property int turn: 0
    property int tries: 0
    property real resumeAt: 0
    readonly property bool playing: deck.playbackState === MediaPlayer.PlayingState
    readonly property real duration: deck.duration > 0 && deckId ? deck.duration / 1000 : (song?.duration ?? 0)
    property real position: 0
    property real volume: Store.get("volume") ?? 0.8
    // What turns the sound down for a while: the voice between songs, falling asleep, a TV that plays instead.
    property real duck: 1
    property real dim: 1
    property bool away: false
    property bool stopAfter: false
    property bool fromToday: false
    property real stayed: 100        // how long the song before was listened to
    Behavior on duck { NumberAnimation { duration: 420; easing.type: Easing.InOutQuad } }
    property bool muted: startArgs.indexOf("--mute") >= 0
    onVolumeChanged: Store.set("volume", volume)

    // Where it plays and what it listens with; "" is whatever Windows uses, and so is a device that has been unplugged.
    MediaDevices { id: devices }
    property string speaker: Store.get("speaker") ?? ""
    property string mic: Store.get("mic") ?? ""
    onSpeakerChanged: Store.set("speaker", speaker)
    onMicChanged: Store.set("mic", mic)
    readonly property var speakers: Array.from(devices.audioOutputs).map(one => ({ id: String(one.id), name: one.description, usual: one.isDefault }))
    readonly property var mics: Array.from(devices.audioInputs).map(one => ({ id: String(one.id), name: one.description, usual: one.isDefault }))
    readonly property var outlet: Array.from(devices.audioOutputs).find(one => String(one.id) === speaker) ?? devices.defaultAudioOutput
    onOutletChanged: Sound.output(outlet)
    // Past the mixer of Windows. The voice of the DJ comes another way, and that would be shut meanwhile.
    property bool direct: Store.get("direct") === true
    onDirectChanged: Store.set("direct", direct)
    Binding { target: Sound; property: "straight"; value: music.direct && !Dj.on && !music.away }
    Binding { target: Sound; property: "blends"; value: music.cross > 0 || music.mixing }
    readonly property string speakerName: speakers.find(one => one.id === speaker)?.name ?? ""
    readonly property string micName: mics.find(one => one.id === mic)?.name ?? ""
    component Deck: Player {
        id: player
        loud: music.muted || music.away ? 0 : music.volume * music.volume * player.level * music.duck * music.dim * Math.sin(player.part * Math.PI / 2)
        property real part: 1          // 0..1 while one song flows into another
        property real level: 1
        property real bend: 1          // a mix or a room pulls the tempo a little
        playbackRate: music.hurried && this === music.deck ? 4 : music.pace * bend
        pitchCompensation: Tone.shift === 1
        onPositionChanged: if (this === music.deck && music.deckId) { music.position = player.now(); music.follow() }
        onMediaStatusChanged: if (this === music.deck && player.mediaStatus === MediaPlayer.EndOfMedia) music.ended()
        onErrorOccurred: (error, text) => { if (this === music.deck && music.deckId) music.failed(text); else if (this !== music.deck) music.spareId = "" }
    }
    Deck { id: one }
    Deck { id: two }
    // An empty source lets go of the network at once.
    function hush(player) { player.stop(); player.source = "" }
    /// The file is wanted by somebody else: it is let go, the song keeps its place and goes on from there when asked. True when it was playing.
    function letGo(address) {
        // One address may be written in two ways; the path it leads to is one.
        const same = player => String(player.source) !== "" && System.path(String(player.source)) === System.path(address)
        if (same(spare)) { unsew(); settle(); hush(spare); spareId = "" }
        if (!same(deck)) return false
        const at = position, going = wanted
        unsew(); settle(); turn++; deckId = ""; wanted = loading = false; hush(deck); position = mark = resumeAt = at
        return going
    }

    // ---- No silence between two songs: for its last seconds the next one stands right behind this one, and the thread of the
    // sound itself goes over with the last sample, however busy the window is. It only says when that has happened.
    property bool seamless: Store.get("seamless") !== false
    onSeamlessChanged: Store.set("seamless", seamless)
    property bool seamed: false
    property bool joining: false
    readonly property int after: index + 1 < queue.length ? index + 1 : repeat === "all" ? 0 : -1
    function seamable() { return seamless && wanted && !fading && !stopAfter && !led && !Dj.on && cross === 0 && !mixing && repeat !== "one" && !!spareId && spare.duration > 0 && duration > 5 && after >= 0 && queue[after].id === spareId && spare.tempo === deck.tempo }
    function sew() {
        const near = (duration - position) / Math.max(0.1, deck.playbackRate) < 5 && seamable()
        if (near && !seamed) { seamed = true; Sound.join(deck.seat, spare.seat) } else if (!near) unsew()
    }
    function unsew() { if (seamed) { seamed = false; Sound.part() } }
    Connections {
        target: Sound
        function onPassed(seat) {
            if (seat !== music.spare.seat) return      // a mix: the new song has long been the one that is shown
            if (!music.seamed || !music.seamable()) { music.seamed = false; music.spare.pause(); music.spare.position = 0; return music.ended() }
            music.seamed = false; music.joining = true; music.index = music.after; music.open(true); music.joining = false
        }
    }

    // ---- One song flowing into the next
    property real cross: Store.get("cross") ?? 0
    onCrossChanged: { Store.set("cross", cross); unsew() }
    property Deck fading: null
    property bool blending: false
    // A mix like a DJ's: the next song comes in on the beat, at the tempo of this one.
    property bool mixing: Store.get("mix") === true
    onMixingChanged: { Store.set("mix", mixing); plan = null; planned = ""; unsew() }
    property var plan: null
    property string planned: ""
    property var grids: ({})
    property var tempos: Store.get("tempos") ?? {}
    property bool beating: false       // two songs on one beat right now
    SequentialAnimation { id: outward; PauseAnimation { id: lull; duration: 0 } NumberAnimation { id: sink; property: "part"; to: 0 } onFinished: music.settle() }
    NumberAnimation { id: inward; property: "part"; from: 0; to: 1 }
    NumberAnimation { id: ease; property: "bend"; to: 1; duration: 9000 }
    function grid(id, url, from, length, then) {
        const key = id + (from ? "+" : "")
        if (grids[key] !== undefined) return then(grids[key])
        Core.call("beats", { url: String(url), from: Math.max(0, from), length: length }, found => {
            grids[key] = found ?? null
            if (found?.confidence >= Mix.DJ.confidence) { const all = Object.assign({}, tempos); all[id] = Math.round(found.bpm * 10) / 10; const names = Object.keys(all); if (names.length > 3000) delete all[names[0]]; tempos = all; Store.set("tempos", all) }
            then(found ?? null)
        })
    }
    /// Where the two songs meet, thought out while there is still time.
    function think() {
        if (!mixing || !spareId || planned === deckId + spareId || duration < 60 || !deck.source || !spare.source) return
        const mine = planned = deckId + spareId, length = duration, a = deckId, b = spareId, next = spare
        grid(a, deck.source, length - Mix.DJ.tail, Mix.DJ.tail - 0.5, out => grid(b, next.source, 0, Mix.DJ.head, into => {
            if (mine !== planned || a !== deckId || b !== spareId || next !== spare) return
            const found = Mix.mixPlan({ outGrid: out, inGrid: into, duration: length })
            plan = found ? Object.assign(found, { out: out, into: into }) : { startAt: length - Math.max(cross, 5), inStart: 0, length: Math.max(cross, 5), plain: true }
            if (plan.startAt <= position + 1) { plan = null; return }
            if (plan.inStart > 0.05) next.position = plan.inStart * 1000
        }))
    }
    function exact(player) { return player.now() }
    // While both play, the new song is held on the beat of the old one.
    Timer {
        running: music.beating && music.playing; interval: 400; repeat: true
        onTriggered: {
            const two = music.plan
            if (!two || !music.fading) return
            const off = Mix.beatOffset({ outTime: music.exact(music.fading), outGrid: two.out, outPeriod: two.outPeriod, inTime: music.exact(music.deck), inGrid: two.into, inPeriod: two.inPeriod })
            music.offbeat = off
            const quiet = music.deck.part < 0.5, most = quiet ? 0.07 : 0.02, pull = Math.abs(off) < 0.012 ? 0 : Math.max(-most, Math.min(most, off / (quiet ? 1.2 : 3)))
            const bend = two.ratio * (1 - pull)
            if (Math.abs(bend - music.deck.bend) > 0.002) music.deck.bend = bend
        }
    }
    property real offbeat: 0
    function settle() {
        outward.stop(); inward.stop(); Sound.part()
        const old = fading
        fading = null
        if (old) hush(old)
        one.part = two.part = 1
        if (beating) { ease.target = deck; ease.restart() }
        beating = false; plan = null
    }
    function blend() {
        const to = index + 1 < queue.length ? index + 1 : repeat === "all" ? 0 : -1
        if (to < 0 || queue[to].id !== spareId || spare.duration <= (plan?.length ?? cross) * 2000) return
        blending = true; index = to; open(true); blending = false
    }

    function clock(s) {
        s = Math.max(0, Math.floor(s || 0))
        const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60
        return (h ? h + ":" + String(m).padStart(2, "0") : m) + ":" + String(s % 60).padStart(2, "0")
    }
    readonly property real density: Qt.application.screens[0]?.devicePixelRatio ?? 1
    /// The address of a cover for a place where it is shown half as large as "side": the services keep every size of a picture.
    /// On an ordinary screen two of its dots make one, and the marks of a strong packing vanish in that; a dense screen shows
    /// them all, so it gets a finer one. What is wide is cut to a square there, round what matters in it.
    function picture(url, side) {
        url = String(url ?? "")
        if (/googleusercontent\.com|ggpht\.com/.test(url)) return url.replace(/=(w\d+-h\d+|s\d+)[^=]*$/, `=w${Math.round(side)}-h${Math.round(side)}-p-l${density > 1.3 ? 90 : 78}-rj`)
        return url
    }
    /// The first few covers of a list: one of them is its face.
    function faces(songs) { const all = []; for (const song of songs) { if (song.image && !all.includes(song.image)) all.push(song.image); if (all.length > 4) break } return all }
    // Who sings; without names, the service's own line less its kind, length and number of plays.
    function byline(item) {
        if (item?.artists?.length) return item.artists.join(", ")
        return (item?.subtitle ?? "").split(/\s*[•·]\s*/).filter(part => part && !/^(композиция|песня|трек|видео|song|video|canción|vídeo)$|^[\d:]+$|прослушиван|просмотр|plays|views|reproducc|visualiz/i.test(part)).join(" · ")
    }
    // From which album the song is and of what year: what is left of the service's line when the singer is taken out of it.
    function release(item) {
        if (item?.album) return item.album
        // "Singer • Album • 2019", sometimes with the kind in front: the singer is always first.
        const left = (item?.subtitle ?? "").split(/\s*[•·]\s*/).filter(part => part && !/^(композиция|песня|трек|видео|song|video|canción|vídeo)$|^[\d:]+$|прослушиван|просмотр|plays|views|reproducc|visualiz/i.test(part))
        return item?.artists?.length && left.length === 2 ? left[1] : ""
    }
    function plain(item) {
        return { id: item.id, kind: item.kind ?? "song", title: item.title, subtitle: item.subtitle ?? "", artists: Array.from(item.artists ?? []), image: item.image ?? "", duration: item.duration ?? 0, video: item.video ?? "", fresh: item.fresh === true }
    }
    function songsOf(items) { return Array.from(items ?? []).filter(item => item.kind === "song") }

    // ---- Starting songs
    /// Plays these songs from this one; `list` becomes the queue.
    function play(list, from) {
        if (led) return lead_(); 
        const songs = songsOf(list).map(plain)
        if (!songs.length) return
        const start = Math.max(0, Math.min(from ?? 0, songs.length - 1))
        missed = 0
        if (shuffled) { const first = songs.splice(start, 1)[0]; queue = [first].concat(mixed(songs)); index = 0 }
        else { queue = songs; index = start }
        open(true)
        if (smart) enrich()
    }
    /// One song and, after it, songs like it.
    function playAlone(item) { if (led) return lead_(); queue = [plain(item)]; index = 0; open(true); more() }
    function mix(list) { for (let n = list.length - 1; n > 0; n--) { const k = Math.floor(Math.random() * (n + 1)); [list[n], list[k]] = [list[k], list[n]] } }
    function open(start, again) {
        const now = song
        if (!now) return
        const mine = ++turn
        wanted = start; trouble = ""; tries = 0
        if (!again) resumeAt = 0
        position = mark = resumeAt
        stayed = heard; heard = 0
        const before_ = queue[index - 1]
        if (smart && before_?.fresh) { missed = stayed < 30 ? missed + 1 : 0; if (missed === 2) { missed = 0; let k = 0; renew(queue.filter((item, n) => n <= index || !item.fresh || k++ % 2)); said(qsTr("Новых песен будет меньше")) } }
        if (!joining) unsew()
        const flow = (blending || joining) && spareId === now.id, waits = plan
        if (!flow) { settle(); hush(deck); plan = null } else plan = waits
        planned = ""
        Beat.forget()
        if (spareId === now.id) {
            const before = deck
            deck = spare; deckId = now.id; spareId = ""
            if (flow && joining) {
                // The song before has given its last sample already.
                hush(before); before.part = deck.part = 1; ease.stop(); deck.bend = before.bend = 1
            } else if (flow) {
                const two = plan, long_ = (two?.length ?? cross) * 1000 / pace, met = !!two && !two.plain
                fading = before; sink.target = before; lull.duration = met ? long_ * 0.45 : 0; sink.duration = met ? long_ * 0.55 : long_; outward.start()
                deck.part = 0; inward.target = deck; inward.duration = met ? long_ * 0.55 : long_; inward.start()
                ease.stop(); beating = met; deck.bend = met ? two.ratio : 1
                if (two) Sound.meet(before.seat, deck.seat, two.startAt)
            }
            else { before.source = ""; ease.stop(); deck.bend = before.bend = 1; if (resumeAt > 0 || deck.position > 0) deck.position = resumeAt * 1000; resumeAt = 0 }
            loading = false
            Beat.listen(deck)
            if (start) deck.play()
            homely = /^file:/.test(String(deck.source))
            if (!homely) Core.call("stream", { id: now.id }, (data, error) => { if (mine === turn && !data?.url) console.warn("Promoted song:", error) })
        } else { deckId = ""; ease.stop(); one.bend = two.bend = 1; load(now, mine, false) }
        noted = false
        if (start && !again) started()
        remember()
        upkeep.restart()
    }
    property bool homely: false        // playing from a file on this computer
    function load(now, mine, refresh) {
        const file = refresh && !Files.own(now) ? "" : Files.address(now)
        homely = !!file
        if (file) { loading = false; deckId = now.id; deck.level = 1; put(file); return }
        if (Files.own(now) || !System.online) { tries = 9; return failed("") }
        loading = true
        Core.call("stream", { id: now.id, refresh: refresh }, (data, error) => {
            if (mine !== turn) return
            if (!data?.url) return failed(error)
            loading = false
            deckId = now.id
            put(data.url)
            Core.call("loudness", { id: now.id }, level => { if (mine === turn) deck.level = quieten(level) })
        })
    }
    function put(url) { Beat.listen(deck); deck.source = url; if (resumeAt > 0) { deck.position = resumeAt * 1000; resumeAt = 0 } if (wanted) deck.play() }
    // Loud songs are turned down to the others; quiet ones are never pushed up.
    function quieten(db) { const over = Number(db?.loudness ?? db); return over > 0 ? Math.max(0.25, Math.pow(10, -over / 20)) : 1 }
    function failed(text) {
        const now = song, mine = turn
        if (!now) return
        if (tries < 1) { tries++; resumeAt = position; deckId = ""; hush(deck); return load(now, mine, true) }
        loading = false; deckId = ""
        trouble = Files.own(now) && !Files.address(now) ? qsTr("Файла «") + now.title + qsTr("» больше нет на месте") : qsTr("Не удалось включить «") + now.title + "»"
        // A guest was refused: a sign-in opens the song, and it goes on from there.
        if (!Bring.own.youtube && /limiting|guest playback|denied access/i.test(text ?? "")) offer(qsTr("YouTube просит войти, чтобы включить песню"), qsTr("Войти"), () => Bring.admit("youtube", () => { const at = queue.findIndex(one => one.id === now.id); if (at < 0) return; index = at; skipped = 0; open(true) }))
        else said(trouble)
        // Two failures in a row look like no internet: on to the next song that is on this computer.
        const near = skipped >= 1 || !System.online ? queue.findIndex((item, n) => n > index && Files.has(item)) : -1
        if (wanted && near > 0) { said(qsTr("Похоже, нет интернета. Играю скачанное")); index = near; return open(true) }
        if (wanted && !System.online) { const rest = Files.all.filter(item => item.id !== now.id).map(plain); if (rest.length && !Files.own(now)) { mix(rest); said(qsTr("Нет интернета. Играю скачанное")); renew(queue.slice(0, index + 1).concat(rest), index + 1); return open(true) } wanted = false; said(qsTr("Нет интернета")); return }
        if (wanted && index + 1 < queue.length && ++skipped <= 3) next(); else wanted = false
    }
    property int skipped: 0
    function toggle() {
        if (led) return lead_(); 
        if (!song) return
        if (loading) { wanted = !wanted; return }
        settle()
        if (!deckId) return open(true, true)
        wanted = !playing
        if (playing) deck.pause(); else deck.play()
    }
    function seek(seconds) {
        if (led) return lead_(); 
        if (!deckId) { resumeAt = seconds; position = seconds; return }
        Beat.forget(); unsew()
        position = seconds
        deck.position = Math.max(0, Math.min(seconds, duration - 0.5)) * 1000
        sought()
    }
    function next() {
        if (led) return lead_(); 
        if (index + 1 < queue.length) { index++; open(true) }
        else if (repeat === "all" && queue.length) { index = 0; open(true) }
        else more(() => { if (index + 1 < queue.length) { index++; open(true) } })
    }
    function back() { if (led) return lead_(); if (position > 4 || index <= 0) seek(0); else { index--; open(true) } }
    function jump(n) { if (led) return lead_(); if (n >= 0 && n < queue.length) { index = n; open(true) } }
    function ended() {
        if (led) { wanted = false; return }
        if (stopAfter) { stopAfter = false; wanted = false; said(qsTr("Спокойной ночи")); return }
        if (repeat === "one") { heard = mark = 0; noted = false; deck.play(); started(); return }
        if (index + 1 >= queue.length && repeat === "off" && !endless) { wanted = false; return }
        next()
    }

    // ---- Getting the next song ready, and noting what was heard
    property bool noted: false
    property real heard: 0
    property real mark: 0
    function follow() {
        const step = position - mark
        mark = position
        if (step > 0 && step < 2) heard += step
        if (!noted && heard > Math.min(30, duration / 2)) { noted = true; skipped = 0; note() }
        if (!spareId && duration && duration - position < (mixing ? 80 : 45) && Date.now() > readyAt) ready()
        if (mixing && spareId && wanted && !fading && repeat !== "one" && spare.duration > 0) think()
        if (mixing && plan && wanted && !fading && !stopAfter && repeat !== "one") { if (position >= plan.startAt - 0.12) blend(); return keepPlace() }
        if (mixing && planned) return keepPlace()
        if (cross > 0 && wanted && !fading && !stopAfter && spareId && repeat !== "one" && duration > cross * 4 && duration - position < cross) blend()
        sew()
        keepPlace()
    }
    function keepPlace() {
        if (!visiting && Math.abs(position - place) > 15) { place = position; Store.set("place", { id: deckId, at: position }) }
    }
    property real readyAt: 0
    property real place: 0
    function ready() {
        if (!spareId && !fading) suit()
        const after = repeat === "one" ? null : queue[index + 1] ?? (repeat === "all" ? queue[0] : null)
        if (!after || after.id === deckId || spareId || fading) return
        const mine = turn, player = spare
        plan = null; planned = ""; player.bend = 1
        spareId = after.id
        const file = Files.address(after)
        if (file) { player.level = 1; player.source = file; return }
        Core.call("stream", { id: after.id, preload: true }, data => {
            if (mine !== turn || player !== spare) return
            if (!data?.url || spareId !== after.id) { spareId = ""; readyAt = Date.now() + 5000; return }
            player.level = 1
            player.source = data.url
            Core.call("loudness", { id: after.id }, level => { if (spareId === after.id || deckId === after.id) player.level = quieten(level) })
        })
    }
    property bool asking: false
    function more(then) {
        const last = queue[queue.length - 1]
        if (!last || asking || led) return
        // After a file, or without the internet, more of the listener's own music follows.
        const mine = () => { const known = new Fast.Set(queue.map(item => item.id)), rest = Files.all.filter(item => !known.has(item.id)).map(plain); mix(rest); return rest.slice(0, 20) }
        if (Files.own(last)) { const rest = mine(); if (rest.length) queue = queue.concat(rest); if (then) { if (rest.length) then(); else wanted = false } return }
        asking = true
        Core.call("catalog", { kind: "radio", value: last.id, language: Ui.language }, data => {
            asking = false
            if (queue[queue.length - 1]?.id !== last.id) return
            const known = new Fast.Set(queue.map(item => item.id))
            const fresh = data ? songsOf(data.sections?.[0]?.items).filter(item => !known.has(item.id) && welcome(item)).map(plain) : mine()
            if (fresh.length) queue = queue.concat(fresh)
            if (then) { if (fresh.length) then(); else { wanted = false; said(qsTr("Похожих песен не нашлось")) } }
        })
    }
    Timer { id: upkeep; interval: 1500; onTriggered: if (music.endless && music.index >= music.queue.length - 2) music.more() }

    // ---- Changing the queue
    function renew(list, at) { unsew(); queue = list; if (at !== undefined) index = at; spareId = ""; if (!fading) spare.source = ""; remember() }
    function playNext(items) { if (led) return lead_(); const add = songsOf(items).map(plain); if (!song) return play(add, 0); renew(queue.slice(0, index + 1).concat(add, queue.slice(index + 1))); said(qsTr("Сыграет следующей")) }
    function playLast(items) { if (led) return lead_(); const add = songsOf(items).map(plain); if (!song) return play(add, 0); renew(queue.concat(add)); said(qsTr("Добавлено в очередь")) }
    function drop(n) {
        if (n === index) return
        renew(queue.filter((_, k) => k !== n), n < index ? index - 1 : index)
    }
    /// Puts a song of the queue in another place; the one playing goes on.
    function move(from, to) {
        if (from === to || !queue[from] || to < 0 || to >= queue.length) return
        const list = queue.slice(), [item] = list.splice(from, 1); list.splice(to, 0, item)
        renew(list, from === index ? to : from < index && to >= index ? index - 1 : from > index && to <= index ? index + 1 : index)
    }
    /// Off, mixed, mixed with thought.
    function shuffle() {
        if (led) return lead_(); 
        if (!shuffled) shuffled = true
        else if (!smart) smart = true
        else { smart = shuffled = false; renew(queue.slice(0, index + 1).concat(queue.slice(index + 1).filter(item => !item.fresh))); said(qsTr("Дальше по порядку")); return }
        if (queue.length) renew(queue.slice(0, index + 1).concat(mixed(queue.slice(index + 1))))
        if (smart) { said(qsTr("Умное перемешивание: новое среди любимого")); enrich() } else said(qsTr("Вперемешку"))
    }
    // Songs heard lately or often skipped come later; two of one artist do not stand together.
    function mixed(list) {
        if (!smart) { mix(list); return list }
        const known = Stats.profile(history), rest = list.slice(), out = []
        while (rest.length) {
            const last = out[out.length - 1]?.artists[0] ?? song?.artists?.[0] ?? ""
            const n = Smart.weightedIndex(rest.map(item => Smart.repeatWeight(known[item.id]) * (last && item.artists[0] === last ? 0.12 : 1)))
            out.push(rest.splice(n, 1)[0])
        }
        return out
    }
    property int missed: 0             // new songs skipped one after another
    /// Puts new songs in the spirit of the list between its own.
    function enrich() {
        const own = queue.filter(item => !item.fresh), gap = Smart.recommendationGap(share, missed)
        if (!isFinite(gap) || own.length < 5) return
        const seeds = own.slice(); mix(seeds); let left = Math.min(3, seeds.length); const found = []
        for (const seed of seeds.slice(0, left)) Core.call("catalog", { kind: "radio", value: seed.id, language: Ui.language }, data => {
            found.push(songsOf(data?.sections?.[0]?.items).slice(1, 24))
            if (--left || !smart) return
            const seen = new Fast.Set(queue.concat(history.slice(0, 300)).map(item => item.id)), fresh = []
            for (let n = 0; n < 24; n++) for (const list of found) { const item = list[n]; if (item && !seen.has(item.id) && welcome(item)) { seen.add(item.id); fresh.push(Object.assign(plain(item), { fresh: true })) } }
            const out = queue.slice(0, index + 1)
            let since = 0
            for (const item of queue.slice(index + 1)) { if (item.fresh) continue; out.push(item); if (++since >= gap && fresh.length) { out.push(fresh.shift()); since = 0 } }
            renew(out)
        })
    }
    // In a mix the next song is the one whose tempo can meet this one's.
    function suit() {
        const now = tempos[deckId]
        if (!smart || !mixing || !now || index + 2 >= queue.length) return
        const near = queue.slice(index + 1, index + 6), n = Smart.weightedIndex(near.map(item => Smart.tempoWeight(now, tempos[item.id]) ** 3))
        if (n > 0) move(index + 1 + n, index + 1)
    }

    // ---- Favourites, history, playlists
    property var liked: Array.from(Store.get("liked") ?? [])
    property var history: Array.from(Store.get("history") ?? [])
    property var lists: Array.from(Store.get("lists") ?? [])
    readonly property var likedIds: new Fast.Set(liked.map(item => item.id))
    function isLiked(item) { return !!item && likedIds.has(item.id) }
    function like(item) {
        if (!item) return
        const was = isLiked(item)
        liked = was ? liked.filter(other => other.id !== item.id) : [plain(item)].concat(liked)
        Store.set("liked", liked)
        said(was ? qsTr("Убрано из избранного") : qsTr("Теперь в избранном"))
    }
    /// Songs liked somewhere else, newest first.
    function addLiked(list) { liked = list.map(plain).concat(liked); Store.set("liked", liked) }
    function turnRepeat() { repeat = repeat === "off" ? "all" : repeat === "all" ? "one" : "off" }
    /// Back to the own queue after a room, silent and at its place.
    function restore(kept) {
        settle(); turn++; hush(deck); hush(spare); deckId = spareId = ""; wanted = loading = false; trouble = ""
        queue = kept?.queue ?? []; index = kept?.index ?? -1; position = mark = resumeAt = kept?.at ?? 0; remember()
    }
    property bool secret: false        // a private session: nothing heard is remembered or told
    function note() {
        const now = song
        if (!now || secret) return
        history = [Object.assign(plain(now), { when: Date.now() })].concat(history).slice(0, 1000)
        Store.set("history", history)
    }
    // ---- What the listener never wants to be offered. It still plays when chosen by hand.
    property var hidden: new Fast.Set(Store.get("hidden") ?? [])
    property var blocked: new Fast.Set(Store.get("blocked") ?? [])      // names of artists, in small letters
    function welcome(item) { return !Follow.byMachine(item) && !hidden.has(item.id) && !Array.from(item.artists ?? []).some(name => blocked.has(name.toLowerCase())) }
    property var hiddenNames: Store.get("hiddenNames") ?? {}         // what the hidden songs are called
    function shun(ids, names, item) {
        if (item) { const all = Object.assign({}, hiddenNames); all[item.id] = [item.title, item.artists?.[0] ?? "", item.image ?? ""]; hiddenNames = all; Store.set("hiddenNames", all) }
        hidden = new Fast.Set(Array.from(hidden).concat(Array.from(ids ?? []))); blocked = new Fast.Set(Array.from(blocked).concat(Array.from(names ?? []).map(name => String(name).toLowerCase())))
        Store.set("hidden", Array.from(hidden)); Store.set("blocked", Array.from(blocked))
        const left = queue.filter((item, n) => n <= index || !shunned(item, ids, names))
        if (left.length < queue.length) renew(left)
    }
    function shunned(item, ids, names) { return Array.from(ids ?? []).includes(item.id) || Array.from(item.artists ?? []).some(name => Array.from(names ?? []).some(one => one.toLowerCase() === name.toLowerCase())) }
    /// One press: this song is not offered any more, or it is again.
    function spurn(item) {
        if (hidden.has(item.id)) { forgive(item.id); return said(qsTr("Снова буду предлагать эту песню")) }
        shun([item.id], [], item); undo(qsTr("Эту песню больше не предложу"), () => forgive(item.id))
    }
    function forgive(what) { hidden = new Fast.Set(Array.from(hidden).filter(one => one !== what)); blocked = new Fast.Set(Array.from(blocked).filter(one => one !== what)); Store.set("hidden", Array.from(hidden)); Store.set("blocked", Array.from(blocked)) }
    /// The hidden songs with their names; an old one is looked for among the songs known here.
    function hiddenList() {
        const known = new Fast.Map()
        for (const list of [history, liked, ...lists.map(one => one.songs)]) for (const item of list) if (hidden.has(item.id)) known.set(item.id, item)
        return Array.from(hidden).reverse().map(id => { const named = hiddenNames[id], item = known.get(id); return { id: id, title: named?.[0] ?? item?.title ?? qsTr("Песня без названия"), artist: named?.[1] ?? item?.artists?.[0] ?? "", image: named?.[2] ?? item?.image ?? "" } })
    }
    function forgetHistory() { history = []; Store.set("history", history) }
    function newList(name, songs) { lists = [{ id: "own-" + Date.now().toString(36), title: name, songs: songs ?? [] }].concat(lists); Store.set("lists", lists); return lists[0].id }
    function rename(id, name) { lists = lists.map(list => list.id === id ? Object.assign({}, list, { title: name }) : list); Store.set("lists", lists) }
    /// Puts a song of a playlist, or of the favourites, in another place.
    function arrange(id, from, to) {
        const turn = songs => { const out = songs.slice(), [item] = out.splice(from, 1); out.splice(to, 0, item); return out }
        if (id === "liked") { liked = turn(liked); Store.set("liked", liked) } else { lists = lists.map(list => list.id === id ? Object.assign({}, list, { songs: turn(list.songs) }) : list); Store.set("lists", lists) }
    }
    /// Something done that can be taken back for a few seconds.
    signal undo(string text, var back)
    signal offer(string text, string word, var act)      // the same, with another word on the button
    function putList(list) { lists = lists.concat([list]); Store.set("lists", lists) }
    function dropList(id) { lists = lists.filter(list => list.id !== id); Store.set("lists", lists) }
    function addTo(id, item) {
        lists = lists.map(list => list.id !== id || list.songs.some(song => song.id === item.id) ? list : Object.assign({}, list, { songs: list.songs.concat([plain(item)]) }))
        Store.set("lists", lists); said(qsTr("Добавлено в «") + (lists.find(list => list.id === id)?.title ?? "") + "»")
    }
    function takeFrom(id, item) {
        lists = lists.map(list => list.id !== id ? list : Object.assign({}, list, { songs: list.songs.filter(song => song.id !== item.id) }))
        Store.set("lists", lists)
    }

    // ---- What was playing comes back after a restart, silent and at its place
    function remember() { if (visiting) return; Store.set("last", { queue: queue.slice(Math.max(0, index - 50), index + 150), index: Math.min(index, 50), at: 0 }) }
    function leave() { const at = position, last = Store.get("last"); hush(one); hush(two); if (last && song && !visiting) Store.set("last", { queue: last.queue, index: last.index, at: at }) }
    Component.onCompleted: {
        Beat.listen(two); Beat.listen(one)
        Core.call("prepare", {})
        wake(Store.get("last"))
    }
    function wake(last) {
        if (last?.queue?.length) { queue = Array.from(last.queue); index = Math.max(0, Math.min(last.index, queue.length - 1)); const kept = Store.get("place"); position = resumeAt = last.at || (kept?.id === queue[index].id ? kept.at : 0) }
    }
}
