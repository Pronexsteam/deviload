pragma Singleton
import QtQuick
import "room.mjs" as Clock
// Listening together: one leads, the others hear the same second of the same song. Only the name of the song and its
// place travel; everybody's sound is their own.
Item {
    id: root
    property string mode: ""           // "", "host", "guest"
    property string link: ""
    property int listeners: 0
    property bool busy: false
    property string note: ""
    property bool helper: true         // the part that opens a way in from outside is already here
    property int turn: 0
    property var kept: null            // the guest's own queue, for afterwards
    property real lostAt: 0
    property bool asking: false
    onModeChanged: { Tone.steady = mode !== ""; Music.led = Music.visiting = mode === "guest"; if (!mode) Music.deck.bend = 1 }
    function look() { Core.call("roomReady", {}, data => helper = data === true) }
    function state_() { const song = Music.song; return { id: Files.own(song) ? "" : song?.id ?? "", title: song?.title ?? "", artists: Array.from(song?.artists ?? []), image: song?.image ?? "", position: Music.position, duration: Music.duration, playing: Music.playing } }
    // Cloudflare sometimes gives no address the first time: one more try is made before saying so.
    Timer { id: again; interval: 1500; onTriggered: { root.busy = false; root.host(true) } }
    function host(second) {
        if (mode || busy) return
        const mine = ++turn
        busy = true; note = helper ? qsTr("Открываю комнату…") : qsTr("Скачиваю модуль и открываю комнату…")
        Core.call("roomHost", state_(), (data, error) => {
            if (mine !== turn) { Core.call("roomStop", {}); return }
            // Too many rooms asked for: asking again at once would only prolong the refusal.
            const full = /^busy/.test(error ?? "")
            if (!data && !second && !full) { console.warn("Room:", error); again.restart(); return }
            busy = false
            if (!data) { console.warn("Room:", error); note = full ? qsTr("Комнаты открывались слишком часто, и Cloudflare просит подождать. Попробуйте позже.") : qsTr("Комната не открылась. Проверьте интернет и попробуйте ещё раз."); return }
            helper = true; link = data; listeners = 0; mode = "host"; note = ""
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
            link = text; mode = "guest"; note = ""; lostAt = 0; follow(data, Date.now())
        })
    }
    function leave(why) {
        const was = mode
        turn++; again.stop(); later.stop(); waiting = null; busy = false; mode = ""; link = ""; listeners = 0; note = why ?? ""
        if (was === "host") Core.call("roomStop", {})
        if (was === "guest") { Music.restore(kept); kept = null }
        if (why) Music.said(why)
    }
    property bool acting: false
    function follow(packet, came) {
        const now = packet.state, act = what => { Music.led = false; what(); Music.led = true }
        if (!now.id) { if (Music.wanted) act(() => Music.toggle()); return }
        const place = Clock.roomPosition(packet, Date.now() - came)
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
            if (root.mode === "host") Core.call("roomTell", root.state_(), data => { root.asking = false; if (mine === root.turn && data) { if (data.listeners > root.listeners) Music.said(qsTr("К вам зашли слушать")); root.listeners = data.listeners } else if (mine === root.turn) root.leave(qsTr("Комната закрылась")) })
            else Core.call("roomRead", { link: root.link }, (data, error) => {
                root.asking = false
                if (mine !== root.turn) return
                if (data) { root.lostAt = 0; root.note = ""; root.follow(data, Date.now()); return }
                if (/closed/.test(error)) return root.leave(qsTr("Хозяин закрыл комнату"))
                if (!root.lostAt) root.lostAt = Date.now()
                root.note = qsTr("Связь прервалась, пробую снова…")
                if (Date.now() - root.lostAt > 30000) root.leave(qsTr("Комната не отвечает"))
            })
        }
    }
}
