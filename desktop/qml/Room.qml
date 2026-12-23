pragma Singleton
import QtQuick
import "room.mjs" as Clock
// Listening together: one leads, the others hear the same second of the same song. Only the name of the song, its
// place and the way it is played (slowed, 8D, the speed) travel; everybody's sound is their own.
Item {
    id: root
    property string mode: ""           // "", "host", "guest"
    property string link: ""
    property int listeners: 0
    property int plain: 0              // those among them whose program does not know the word "speed" yet
    property bool busy: false
    property string note: ""
    property bool helper: true         // the part that opens a way in from outside is already here
    property int turn: 0
    property var kept: null            // the guest's own queue, for afterwards
    property real lostAt: 0
    property bool asking: false
    onModeChanged: { Tone.together = mode !== ""; Music.led = Music.visiting = mode === "guest"; plain = 0; Tone.lent = mode === "guest" ? "" : null; Music.lentRate = mode === "guest" ? 1 : 0; if (!mode) Music.deck.bend = 1 }
    Binding { target: Tone; property: "steady"; value: root.mode === "host" && root.plain > 0 }
    // How the leader hears the song: slowed, faster, round the head. The guest hears it the same way until they leave.
    function wear(now) {
        const mood = Tone.moods.some(one => one[0] === now.mood) ? now.mood : "", rate = now.rate >= 0.5 && now.rate <= 2 ? now.rate : 1, was = Tone.lent, ran = Music.lentRate
        if (mood === was && rate === ran) return
        Tone.lent = mood; Music.lentRate = rate
        Music.said(mood !== was ? mood ? qsTr("Хозяин комнаты включил ") + Tone.feel[1] : qsTr("Хозяин комнаты вернул обычный звук") : rate === 1 ? qsTr("Хозяин комнаты вернул обычную скорость") : qsTr("Хозяин комнаты поставил скорость ") + String(rate).replace(".", qsTr(",")) + "×")
    }
    onPlainChanged: if (plain && mode === "host" && Music.rate * Tone.feel[3] !== 1) Music.said(qsTr("У друга старая версия Deviload, поэтому скорость пока обычная"))
    // ---- A film in the same room: whoever leads and opens one takes the others along into the hall.
    readonly property bool filming: mode === "guest" ? led : !!Kino.film && !!Kino.deck && !Music.wanted
    property bool led: false           // the leader shows a film just now
    property real head: 0.8            // how long a film takes to come up at a new place on this computer
    property real opens: 1             // and how long it takes to open one
    property bool opened: false
    property real moved: 0
    property bool late: false
    readonly property bool guiding: mode === "guest" && led
    onGuidingChanged: if (!guiding && Kino.deck) Kino.deck.rate = 1
    function lead_() { Music.said(qsTr("Показ ведёт хозяин комнаты")) }
    // Reactions: six signs, one number each.
    readonly property var signs: ["😂", "😍", "😮", "😢", "👏", "🔥"]
    signal waved(int sign)
    property real heard: -1            // the last one shown
    property real wavedAt: 0
    function wave(sign) { if (!mode || Date.now() - wavedAt < 250) return; wavedAt = Date.now(); waved(sign); Core.call("roomWave", { sign: sign }) }
    function hear(waves) {
        const all = Array.from(waves ?? []), last = all.reduce((most, one) => Math.max(most, one.n), 0)
        if (heard >= 0) for (const one of all) if (one.n > heard) waved(one.sign)      // what was before one came in is not repeated
        heard = Math.max(heard, last, 0)
    }
    function look() { Core.call("roomReady", {}, data => helper = data === true) }
    function state_() {
        const deck = Kino.deck, film = Kino.film
        if (filming) return { film: true, id: film.id, title: film.title ?? "", artists: film.channel ? [film.channel] : [], image: "https://i.ytimg.com/vi/" + film.id + "/hqdefault.jpg", position: deck.place, duration: deck.duration, playing: deck.playing }
        const song = Music.song, usual = Tone.steady || Music.away; return { mood: usual || Tone.bypass ? "" : Tone.mood, rate: usual ? 1 : Music.rate, id: Files.own(song) ? "" : song?.id ?? "", title: song?.title ?? "", artists: Array.from(song?.artists ?? []), image: song?.image ?? "", position: Music.position, duration: Music.duration, playing: Music.playing }
    }
    // Cloudflare sometimes gives no address the first time: one more try is made before saying so.
    Timer { id: again; interval: 1500; onTriggered: { root.busy = false; root.host(true) } }
    function host(second) {
        if (mode || busy) return
        const mine = ++turn
        busy = true; note = helper ? qsTr("Открываю комнату…") : qsTr("Скачиваю модуль и открываю комнату…")
        Core.call("roomHost", state_(), (data, error) => {
            if (mine !== turn) { Core.call("roomStop", {}); return }
            // Too many rooms asked for: asking again at once would only prolong the refusal.
            const full = /^busy/.test(error ?? ""), shut = /^unpublished/.test(error ?? "")
            if (!data && !second && !full && !shut) { console.warn("Room:", error); again.restart(); return }
            busy = false
            if (!data) { console.warn("Room:", error); note = full ? qsTr("Комнаты открывались слишком часто, и Cloudflare просит подождать. Попробуйте позже.") : shut ? qsTr("Cloudflare, через который друг заходит в комнату, сейчас не открывает новые адреса. Попробуйте через несколько минут.") : qsTr("Комната не открылась. Проверьте интернет и попробуйте ещё раз."); return }
            helper = true; link = data; listeners = 0; heard = 0; mode = "host"; note = ""; if (Kino.deck) Kino.deck.rate = 1
            // A check leaves the listener's clipboard alone.
            Music.said(startArgs.indexOf("--do") < 0 && System.copyText(link) ? qsTr("Комната открыта, ссылка скопирована") : qsTr("Комната открыта"))
        })
    }
    function join(text) {
        text = String(text).trim()
        if (mode || busy) return
        if (!/^https:\/\/[a-z0-9-]+\.trycloudflare\.com\/#[0-9a-f]{64}$/i.test(text)) { note = qsTr("Нужна вся ссылка на комнату, вместе с кодом после #."); return }
        const mine = ++turn, since = Date.now()
        busy = true; note = qsTr("Захожу в комнату…")
        knock(text, mine, since)
    }
    // The address of a new room is not known everywhere at once, and "no such name" is remembered for a minute:
    // so a guest who came early knocks until it opens.
    property var waiting: null
    Timer { id: later; interval: 4000; onTriggered: if (root.waiting) root.knock(root.waiting.text, root.waiting.mine, root.waiting.since) }
    function knock(text, mine, since) {
        waiting = null
        Core.call("roomRead", { link: text }, (data, error) => {
            if (mine !== turn) return
            const gone = /closed/.test(error)
            if (!data && Date.now() - since < (gone ? 12000 : 80000)) { note = qsTr("Комната ещё открывается. Войду, как только она ответит…"); waiting = { text: text, mine: mine, since: since }; later.restart(); return }
            busy = false
            if (!data) { note = gone ? qsTr("Эта комната уже закрыта.") : qsTr("Не получилось войти. Проверьте ссылку."); return }
            kept = { queue: Music.queue, index: Music.index, at: Music.position }
            link = text; mode = "guest"; note = ""; lostAt = 0; heard = -1; hear(data.waves); follow(data, Date.now())
        })
    }
    function leave(why) {
        const was = mode
        led = false; turn++; again.stop(); later.stop(); waiting = null; busy = false; mode = ""; link = ""; listeners = 0; note = why ?? ""
        if (was === "host") Core.call("roomStop", {})
        if (was === "guest") { Music.restore(kept); kept = null }
        if (why) Music.said(why)
    }
    property bool acting: false
    /// The film of the leader, at the leader's second.
    function watch(now, packet, came) {
        const place = Clock.roomPosition(packet, Date.now() - came)
        if (Music.wanted) { Music.led = false; Music.toggle(); Music.led = true }
        if (Kino.film?.id !== now.id) {
            late = true; opened = true; moved = Date.now(); Kino.rested = false
            return Kino.play({ kind: "video", id: now.id, title: now.title, channel: now.artists[0] ?? "", image: now.image, seconds: now.duration }, { led: true, at: Math.max(0.01, place + (now.playing ? opens : 0)) })
        }
        const deck = Kino.deck
        if (!deck || !deck.facts || deck.trouble || deck.over && now.playing) return
        if (now.playing !== deck.wanted) { if (now.playing) deck.play(); else deck.pause() }
        if (deck.live) return
        if (!now.playing) { if (Math.abs(deck.place - place) > 1 && Date.now() - moved > 2500) { moved = Date.now(); deck.seek(place, true) } deck.rate = 1; return }
        if (deck.waiting || deck.held || Date.now() - moved < 700) { late = true; return }
        // The first look after a jump tells how long this computer takes for one, and the next jump aims so much further.
        const mend = Clock.filmCorrection(deck.place, place)
        if (late) { late = false; const off = place - deck.place; if (opened) opens = Math.max(0, Math.min(12, opens + off)); else head = Math.max(0, Math.min(8, head + off)); opened = false }
        if (mend.seek === null) { deck.rate = mend.rate; return }
        moved = Date.now(); late = true; opened = false; deck.rate = 1; deck.seek(mend.seek + head, true)
    }
    function follow(packet, came) {
        led = packet.state.film === true && !!packet.state.id
        if (led) return watch(packet.state, packet, came)
        if (Kino.deck?.wanted) Kino.deck.pause()
        const now = packet.state, act = what => { Music.led = false; what(); Music.led = true }
        if (!now.id) { if (Music.wanted) act(() => Music.toggle()); return }
        wear(now)
        const place = Clock.roomPosition(packet, Date.now() - came, Music.pace)
        if (Music.song?.id !== now.id) { act(() => Music.play([{ id: now.id, kind: "song", title: now.title, artists: now.artists, image: now.image, duration: now.duration }], 0)); return }
        if (Music.loading || Music.trouble) return
        if (now.playing !== Music.wanted) act(() => Music.toggle())
        if (!Music.deckId) return
        const mend = Clock.roomCorrection(Music.exact(Music.deck), place)
        if (mend.seek !== null) { Music.deck.bend = 1; act(() => Music.seek(mend.seek + (now.playing ? 0.15 : 0))) } else if (now.playing) Music.deck.bend = mend.rate
    }
    Timer {
        interval: 600; repeat: true; running: !!root.mode
        onTriggered: {
            if (root.asking) return
            root.asking = true
            const mine = root.turn
            if (root.mode === "host") Core.call("roomTell", root.state_(), data => { root.asking = false; if (mine === root.turn && data) { root.hear(data.waves); if (data.listeners > root.listeners) Music.said(root.filming ? qsTr("К вам зашли смотреть") : qsTr("К вам зашли слушать")); root.listeners = data.listeners; root.plain = data.plain ?? 0 } else if (mine === root.turn) root.leave(qsTr("Комната закрылась")) })
            else Core.call("roomRead", { link: root.link }, (data, error) => {
                root.asking = false
                if (mine !== root.turn) return
                if (data) { root.lostAt = 0; root.note = ""; root.hear(data.waves); root.follow(data, Date.now()); return }
                if (/closed/.test(error)) return root.leave(qsTr("Хозяин закрыл комнату"))
                if (!root.lostAt) root.lostAt = Date.now()
                root.note = qsTr("Связь прервалась, пробую снова…")
                if (Date.now() - root.lostAt > 30000) root.leave(qsTr("Комната не отвечает"))
            })
        }
    }
}
