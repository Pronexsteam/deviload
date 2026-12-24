import QtQuick
import QtMultimedia
import "kino.mjs" as Sums
// The projector: the sound leads, the picture follows its clock. Two pictures take turns, so another quality comes in
// without a pause; when the picture falls behind the sound waits for it, and never the other way round.
Item {
    id: root
    property bool wanted: true          // the viewer wants it to go
    property bool held: true            // the sound waits for the picture
    property bool waiting: true         // nothing moves yet
    property bool over: false
    property string trouble: ""
    property string gate: ""            // "guest": YouTube wants a sign-in for this film; "again": it wants it once more
    property var facts: null             // what the engine said about the film
    readonly property bool live: !!facts?.live
    readonly property bool ready: front.ready
    readonly property var levels: Array.from(facts?.levels ?? [])
    readonly property var voices: Array.from(facts?.voices ?? [])
    readonly property var boards: Array.from(facts?.boards ?? [])
    readonly property var texts: Array.from(facts?.words ?? [])
    property int level: 0
    property int fps: 0
    property int wish: Store.get("kinoHeight") ?? 0
    property string voice: ""
    property bool even: Store.get("kinoEven") === true
    property real rate: 1
    property real place: 0              // seconds
    readonly property real duration: live ? 0 : Math.max(sound.duration / 1000, facts?.seconds ?? 0)
    readonly property bool playing: wanted && !waiting && !over
    property real ahead: 0              // seconds that are ready
    property real screenTall: height * Screen.devicePixelRatio
    property VideoOutput elsewhere: null   // the window over everything
    property bool filled: false
    readonly property bool switching: spareWanted > 0
    property int spareWanted: 0
    readonly property size frame: front.size
    signal ended()
    signal moved()

    // ---- Opening
    property int turn: 0
    readonly property var how: ({ stalls: [], held: 0, since: 0, calm: 60000, most: 0 })
    property bool sounds: false        // the film has a sound of its own
    function open(fresh) {
        const mine = ++turn, film = Kino.film, me = root       // an answer that comes when the deck is gone finds no turn
        swap.stop(); spareWanted = 0; facts = null; level = 0; trouble = gate = ""; over = false; held = true; waiting = true; ahead = 0; voice = ""; spoken = 0; cues = []; said = ""
        quiet(one); quiet(two); sound.stop(); sound.source = ""; place = Kino.from; wanted = true; cueFor = ""
        how.stalls = []; how.held = 0; how.since = Date.now(); how.calm = 60000; how.most = 0; prepared = ""; told = false
        if (!film) return
        const want = wish || Sums.level([{ level: 2160 }, { level: 1440 }, { level: 1080 }, { level: 720 }, { level: 480 }], screenTall, 0, 0, 0)
        Core.call("cinemaFilm", { id: film.id, height: want, at: place, slot: front.slot, what: "both", voice: "", even: even, fresh: !!fresh }, (got, error) => {
            if (me?.turn !== mine) return
            if (!got || got.refused) { waiting = false; if (/sign in|bot|cookies/i.test(got?.reason ?? "") || !got && /sign in|login|403|429|limit/i.test(error ?? "") || got?.refused === "LOGIN_REQUIRED" || !got?.account && /age|member/i.test(got?.reason ?? "")) gate = got?.account || !got && Bring.own.youtube ? "again" : "guest"
                trouble = gate ? gate === "again" ? qsTr("YouTube просит войти ещё раз") : /age/i.test(got?.reason ?? "") ? qsTr("Видео с ограничением по возрасту. Войдите в YouTube, чтобы посмотреть") : qsTr("YouTube просит войти, чтобы показать это видео") : got ? /country|region|blocked/i.test(got.reason) ? qsTr("Автор закрыл это видео для вашей страны") : /private/i.test(got.reason) ? qsTr("Это видео закрыто автором") : /age/i.test(got.reason) ? qsTr("Видео с ограничением по возрасту") : qsTr("YouTube не отдаёт это видео") : qsTr("Не получилось открыть. Проверьте интернет"); return }
            facts = got; Kino.film = Object.assign({}, Kino.film, { title: Kino.film.title || got.title, channel: Kino.film.channel || got.channel, channelId: Kino.film.channelId || got.channelId, seconds: got.seconds, live: got.live })
            if (got.live) { if (!got.stream) { trouble = qsTr("Эфир ещё не начался"); waiting = false; return } held = false; sounds = false; front.source = got.stream; front.player.play(); return }
            level = got.level; fps = got.fps; voice = got.voice ?? ""; sounds = !!got.sound
            front.source = got.picture; if (sounds) sound.source = got.sound
            if (wanted) front.player.play()
            const kept = Store.get("kinoWords"); if (kept?.code) speak(kept.code, kept.to ?? "", true)
        })
    }
    Connections { target: Kino; function onRunChanged() { Qt.callLater(root.open) } }
    Component.onCompleted: { Kino.deck = root; Qt.callLater(root.open) }
    Component.onDestruction: { if (Kino.deck === root) Kino.deck = null; sound.source = ""; quiet(one); quiet(two) }

    // ---- The two pictures and the sound
    property Reel front: one
    readonly property Reel spare: front === one ? two : one
    component Reel: Item {
        id: reel
        required property string slot
        property alias player: player
        property alias source: player.source
        property real start: 0
        readonly property VideoOutput screen: root.elsewhere && reel === root.front ? root.elsewhere : own
        readonly property size size: Qt.size(own.sourceRect.width, own.sourceRect.height)
        readonly property bool ready: player.source != "" && player.hasVideo && screen.sourceRect.width > 0 && player.position > 0
        anchors.fill: parent
        opacity: ready && reel === root.front ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 200 } }
        VideoOutput { id: own; anchors.fill: parent; fillMode: root.filled ? VideoOutput.PreserveAspectCrop : VideoOutput.PreserveAspectFit }
        MediaPlayer {
            id: player
            videoOutput: reel.screen; audioOutput: root.live || root.facts && !root.sounds ? ear : null
            onMediaStatusChanged: if (player.mediaStatus === MediaPlayer.LoadedMedia && !root.live && root.place > 0.5) player.position = root.place * 1000 + (reel === root.front ? 0 : 250)
            onErrorOccurred: (error, words) => { if (player.source != "" && error !== MediaPlayer.NoError) root.broke(reel, words) }
        }
        onReadyChanged: if (ready && reel === root.spare && root.spareWanted) swap.restart()
    }
    Reel { id: one; slot: "film" }
    Reel { id: two; slot: "film-b" }
    readonly property real loud: Music.volume * Music.volume * (facts && facts.loudness > 0 ? Math.pow(10, -facts.loudness / 20) : 1)
    AudioOutput { id: ear; device: Music.outlet; muted: Music.muted; volume: root.live || root.facts && !root.sounds ? root.loud : 0 }
    MediaPlayer {
        id: sound
        playbackRate: root.rate
        audioOutput: AudioOutput { device: Music.outlet; muted: Music.muted; volume: root.loud }
        onMediaStatusChanged: { if (sound.mediaStatus === MediaPlayer.LoadedMedia && root.place > 0.5 && Math.abs(sound.position - root.place * 1000) > 400) sound.position = root.place * 1000; if (sound.mediaStatus === MediaPlayer.EndOfMedia) root.finish() }
        onErrorOccurred: (error, words) => { if (sound.source != "" && error !== MediaPlayer.NoError) root.broke(null, words) }
    }
    function quiet(reel) { if (reel.source == "") return; reel.player.stop(); reel.source = "" }
    // Once more from the same place; the addresses may have grown old.
    property real brokeAt: 0
    function broke(reel, words) {
        console.warn("FILM", words)
        if (reel && reel === spare) { spareWanted = 0; quiet(reel); return }
        if (Date.now() - brokeAt < 15000) { trouble = qsTr("Показ прервался. Проверьте интернет"); waiting = false; return }
        brokeAt = Date.now(); const was = place; Kino.from = was; again.restart()
    }
    Timer { id: again; interval: 700; onTriggered: root.open(true) }

    function report() { return { trouble: trouble, playing: playing, waiting: waiting, held: held, level: level, fps: fps, place: +place.toFixed(2), gap: sound.position - front.player.position, long: +duration.toFixed(1), ahead: ahead, speed: speed, most: how.most, stalls: how.stalls.length, size: [frame.width, frame.height], slot: front.slot, switching: spareWanted, spare: spareWanted ? [spare.ready, spare.player.position - sound.position, spare.player.mediaStatus, spare.player.playbackState, +spare.player.playbackRate.toFixed(2)] : 0, rate: rate, said: said, cues: cues.length, voices: voices.length, voice: voice, live: live, ads: ads.length, prepared: prepared, status: [front.player.mediaStatus, sound.mediaStatus], loud: +loud.toFixed(2) } }

    // ---- What the viewer does
    function toggle() { if (Room.guiding && !trouble) return Room.lead_(); if (trouble) return retry(); if (over) { over = false; seek(0); return play() } wanted ? pause() : play() }
    function play() { wanted = true; over = false; if (Music.playing) { Music.toggle(); Kino.rested = true } quietSince = 0; if (live || !sounds) return front.player.play(); front.player.play(); if (!held) sound.play() }
    function pause() { wanted = false; front.player.pause(); sound.pause(); save() }
    function retry() { Kino.from = place; open() }
    function seek(to, sure) {
        if (Room.guiding && !sure) return Room.lead_()
        if (live || !facts) return
        to = Math.max(0, Math.min(Math.max(0, duration - 0.5), to)); place = to; over = false; settle = Date.now(); quietSince = 0
        if (sounds) { held = true; sound.pause(); sound.position = to * 1000 }
        front.player.position = to * 1000; if (spareWanted) spare.player.position = to * 1000
        // A still picture has to be moved too: a player at rest shows nothing new until it goes.
        front.player.play(); waiting = true; moved()
    }
    function step(by) { seek(place + by) }
    onRateChanged: { front.player.playbackRate = rate }
    function finish() { if (over || live) return; over = true; waiting = false; front.player.pause(); place = duration; save(); ended() }

    // ---- Keeping them together
    property real settle: 0            // when it was last moved to another place
    property real quietSince: 0        // since when nothing goes
    property real lastSound: 0
    property real lastFilm: 0
    property real spoken: 0            // seconds really watched since the last saving
    Timer { interval: 100; repeat: true; running: !!root.facts && !root.over && !root.trouble; onTriggered: root.keep() }
    function stalled() { const now = Date.now(); if (now - settle < 4000 || now - how.since < 4000) return; how.stalls = how.stalls.filter(at => now - at < 60000).concat([now]) }
    function keep() {
        const player = front.player, now = Date.now(), film = player.position, voice_ = sound.position
        if (live || !sounds) {
            const going = film !== lastFilm; lastFilm = film
            if (!wanted) { waiting = false; quietSince = 0; return }
            if (going) { quietSince = 0; waiting = false; spoken += 0.1; place = film / 1000 } else { if (!quietSince) quietSince = now; if (now - quietSince > 500) waiting = true }
            if (!live && player.mediaStatus === MediaPlayer.EndOfMedia) finish()
            return
        }
        const heard = voice_ !== lastSound, seen = film !== lastFilm; lastSound = voice_; lastFilm = film
        if (!wanted) {
            // Only so far as to show where one has come to.
            if (waiting && front.ready && Math.abs(film - place * 1000) < 700 && player.mediaStatus !== MediaPlayer.LoadingMedia) { player.pause(); waiting = false }
            return
        }
        const filmOver = player.mediaStatus === MediaPlayer.EndOfMedia || player.duration > 0 && film > player.duration - 120
        if (held) {
            waiting = true
            const loaded = sound.mediaStatus === MediaPlayer.BufferedMedia || sound.mediaStatus === MediaPlayer.BufferingMedia || sound.mediaStatus === MediaPlayer.LoadedMedia
            const gap = voice_ - film
            if (player.playbackState !== MediaPlayer.PlayingState && !filmOver) player.play()
            if (loaded && (front.ready && (seen && gap < 90) || filmOver)) {
                // They start from one place.
                if (gap < -120) sound.position = film
                held = false; how.held = 0; quietSince = 0; waiting = false; sound.play()
            } else if (loaded && front.ready && gap > 3500 && now - settle > 1500) { player.position = voice_; settle = now }
            else how.held += 100
            return
        }
        if (sound.playbackState !== MediaPlayer.PlayingState && sound.mediaStatus !== MediaPlayer.EndOfMedia) sound.play()
        place = voice_ / 1000
        if (heard) { quietSince = 0; waiting = false; spoken += 0.1 }
        else { if (!quietSince) quietSince = now; if (now - quietSince > 450 && !waiting) { waiting = true; stalled(); player.pause() } return }
        if (player.playbackState !== MediaPlayer.PlayingState && !filmOver) player.play()
        follow(player, voice_, filmOver)
        if (spareWanted && spare.ready) follow(spare.player, voice_, false)
        // The picture cannot keep up: the sound waits a moment.
        if (!filmOver && voice_ - film > 1100 && now - settle > 1200) { held = true; settle = now; stalled(); sound.pause() }
    }
    // Small gaps are made up by speed, which is not seen; big ones by a jump.
    function follow(player, at, done) {
        if (done || !player.duration) return
        const gap = at - player.position
        if (gap < -2500) { player.position = at; return }
        player.playbackRate = rate * (Math.abs(gap) < 35 ? 1 : 1 + Math.max(-0.35, Math.min(0.35, gap / 900)))
    }

    // ---- Quality
    /// Chosen by hand: whatever was being changed by itself gives way to it.
    function choose(height) { wish = height; Store.set("kinoHeight", height); how.most = 0; how.stalls = []; if (spareWanted) { swap.stop(); giveUp.stop(); spareWanted = 0; asks++; quiet(spare) } settleLevel() }
    property int asks: 0
    function settleLevel(speed) { const to = Sums.level(levels, screenTall, wish, speed ?? 0, wish ? 0 : how.most); if (to && to !== level) turnTo(to) }
    function turnTo(height) {
        if (spareWanted || live || !facts || over) return
        const mine = turn, ask = ++asks, me = root, film = Kino.film.id; spareWanted = height
        Core.call("cinemaFilm", { id: film, height: height, at: place + 0.5, slot: spare.slot, what: "picture" }, got => {
            if (me?.turn !== mine || ask !== asks) return
            if (!got?.picture) { spareWanted = 0; if (wish) Music.said(qsTr("Это качество сейчас не открылось")); return }
            spareLevel = got.level; spareFps = got.fps; spare.source = got.picture; spare.player.play(); giveUp.restart()
        })
    }
    property int spareLevel: 0
    property int spareFps: 0
    Timer { id: giveUp; interval: 20000; onTriggered: if (root.spareWanted) { root.spareWanted = 0; root.asks++; root.quiet(root.spare); if (root.wish) Music.said(qsTr("Это качество сейчас не открылось")) } }
    // The new picture gets a moment to catch the clock before it is shown.
    Timer { id: swap; interval: 300; onTriggered: {
        if (!root.spareWanted) return
        if (root.sounds && root.wanted && Math.abs(root.spare.player.position - sound.position) > 160) return restart()
        const old = root.front; root.front = root.spare; root.level = root.spareLevel; root.fps = root.spareFps; root.spareWanted = 0; giveUp.stop(); root.how.since = Date.now(); if (!root.wanted) root.front.player.pause(); root.quiet(old); Core.call("cinemaFilm", { id: "", slot: old.slot, what: "picture" }) } }
    // The window became larger or smaller: a better picture, or a lighter one, after it has come to rest.
    onScreenTallChanged: grown.restart()
    Timer { id: grown; interval: 1500; onTriggered: if (!root.wish && root.facts && !root.live && (root.how.stalls.length === 0) && Sums.level(root.levels, root.screenTall, 0, root.speed, root.how.most) > root.level) root.settleLevel(root.speed) }
    property real speed: 0
    property string prepared: ""
    property bool told: false
    Timer {
        interval: 2500; repeat: true; running: !!root.facts && !root.live && !root.trouble && !root.over
        onTriggered: { const me = root; Core.call("cinemaState", { slot: root.front.slot, sound: "film" }, state => {
            if (!state || !me?.facts) return
            root.ahead = Math.min(state.picture, state.sound || state.picture); root.speed = state.speed
            const now = Date.now(), to = root.wish ? "" : Sums.steer(root.how, now, state.picture, root.playing), sorted = root.levels.map(one => one.level).sort((a, b) => b - a)
            if (to === "down") { const lower = sorted.find(one => one < root.level); root.how.stalls = []; root.how.held = 0; root.how.since = now; root.how.calm = Math.min(600000, root.how.calm * 2); if (lower) { root.how.most = lower; root.turnTo(lower) } }
            else if (to === "up") { root.how.since = now; const higher = sorted.filter(one => one > root.level).pop(); root.how.most = higher ?? 0; if (higher) root.settleLevel(state.speed) }
            root.prepare()
        }) }
    }
    // The next film is opened while this one ends, so between them there is no wait.
    function prepare() { const next = Kino.upnext; if (!Kino.auto || !next || next.id === prepared || duration < 40 || duration - place > 40 || ahead < Math.min(25, duration - place - 1)) return; prepared = next.id; Core.call("cinemaFilm", { id: next.id, height: level, at: 0, slot: "next", what: "both", voice: "", even: even }, () => {}) }

    // ---- Voices, evened sound
    function speakAs(id) { voice = id; renew() }
    function level_(on) { even = on; Store.set("kinoEven", on); renew() }
    function renew() {
        const mine = turn, me = root; if (!facts || live) return
        Core.call("cinemaFilm", { id: Kino.film.id, height: level, at: place, slot: "film", what: "sound", voice: voice, even: even }, got => { if (me?.turn !== mine || !got?.sound) return; held = true; sound.stop(); sound.source = got.sound; settle = Date.now(); sound.position = place * 1000; if (!wanted) return; front.player.pause(); sounded.restart() })
    }
    Timer { id: sounded; interval: 60; onTriggered: root.seek(root.place, true) }

    // ---- Subtitles
    property var cues: []
    property string said: ""
    property string cueFor: ""         // the language that is shown, and the one it is translated to
    onPlaceChanged: said = cues.length ? Sums.said(cues, place) : ""
    function speak(code, to, quietly) {
        if (!code) { cues = []; said = ""; cueFor = ""; return Store.set("kinoWords", null) }
        const mine = turn, one = texts.find(one => one.code === code && !one.made) ?? texts.find(one => one.code === code) ?? texts.find(one => one.code.split("-")[0] === code.split("-")[0]) ?? (quietly && to ? texts[0] : null)
        if (!one) { if (!quietly) Music.said(qsTr("Таких субтитров нет")); return }
        if (!quietly) Store.set("kinoWords", { code: code, to: to }); cueFor = one.code + ">" + to
        const key = cueFor
        Ui.ask("cinemaWords", { id: Kino.film.id, code: one.code, made: one.made, to: to === one.code ? "" : to }, got => { if (mine !== turn || key !== cueFor) return; if (!got?.length && to && to !== one.code) { speak(one.code, "", true); return Music.said(qsTr("YouTube сейчас не переводит субтитры, показываю ") + Sums.language(one.code).toLowerCase()) } if (!got?.length) { cueFor = ""; if (!quietly) Music.said(qsTr("Субтитры не пришли")); return } cues = Array.from(got); said = Sums.said(cues, place) })
    }

    // ---- The place is kept while it goes
    function save() { if (!facts || live || spoken < 1 && place < 5) return; Kino.keep(spoken, over ? duration : place, duration); spoken = 0 }
    Timer { running: root.playing; interval: 15000; repeat: true; onTriggered: root.save() }

    // ---- Advertising the viewers have marked
    readonly property var ads: Sums.inserts(Kino.marks, duration, Kino.info?.chapters)
    readonly property var ad: ads.find(one => place >= one.start && place < one.end - 1) ?? null
    // Who brings one back, or goes back into the middle of it, wants to see it.
    property var passed: []
    property var wanted_: []
    readonly property bool passes: Kino.skips
    onAdChanged: Qt.callLater(pass)              // not inside the change itself: the leap changes it again
    onPassesChanged: Qt.callLater(pass)
    function pass() {
        const key = ad ? (Kino.film?.id ?? "") + "@" + Math.round(ad.start) : ""
        if (!ad || !passes || Room.guiding || wanted_.includes(key) || place > ad.start + 2 && passed.includes(key)) return
        const from = ad.start, end = ad.end, mine = Kino.film?.id
        passed = passed.concat(key); seek(end)
        if (end - from < 5) return
        missed = { film: mine, key: key, from: from }
        // A small film has no place for a key of its own: the window's message says it.
        if (Kino.big) enough_.restart(); else Music.undo(qsTr("Реклама пропущена"), bring)
    }
    /// What was just passed over. The key to bring it back stands on the picture, where the eyes are, and twice as long as other messages.
    property var missed: null
    Timer { id: enough_; interval: 12000; onTriggered: root.missed = null }
    function linger(on) { if (on) enough_.stop(); else if (missed) enough_.restart() }
    function bring() {
        const it = missed; missed = null; enough_.stop()
        if (!it || Kino.film?.id !== it.film) return
        wanted_ = wanted_.concat(it.key); seek(it.from)
        // Who brings one back for the first time learns that it can be asked about instead.
        if (Store.get("kinoTold") !== true) { Store.set("kinoTold", true); Music.offer(qsTr("Рекламу можно пропускать по кнопке"), qsTr("Включить"), () => Kino.choose("skips", false)) }
    }
}
