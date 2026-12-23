pragma Singleton
import QtQuick
import "segments.mjs" as Segments
import "stats.mjs" as Stats
import "daylist.mjs" as Day
// The small comforts: sleep timer, skipping what is not music, media keys, Discord, saving songs.
Item {
    id: root
    function setting(name, fallback) { const v = Store.get(name); return v === undefined || v === null ? fallback : v }

    // ---- Falling asleep
    property real sleepAt: 0
    property real rest: 0
    readonly property string sleeping: Music.stopAfter ? qsTr("до конца песни") : sleepAt ? Math.max(1, Math.ceil(rest / 60)) + qsTr(" мин") : ""
    function sleep(minutes) {
        fall.stop(); Music.dim = 1
        Music.stopAfter = minutes < 0; sleepAt = minutes > 0 ? Date.now() + minutes * 60000 : 0; rest = minutes * 60
        if (minutes) Dj.tell({ sleep: "on" })
        Music.said(minutes < 0 ? qsTr("Остановлюсь после этой песни") : minutes ? qsTr("Выключусь через ") + minutes + qsTr(" мин") : qsTr("Таймер сна выключен"))
    }
    Timer { interval: 1000; repeat: true; running: root.sleepAt > 0; onTriggered: { root.rest = (root.sleepAt - Date.now()) / 1000; if (root.rest <= 12 && !fall.running) fall.start() } }
    // The last seconds go quieter and quieter.
    NumberAnimation { id: fall; target: Music; property: "dim"; to: 0; duration: 12000; easing.type: Easing.InQuad; onFinished: { root.sleepAt = 0; if (Music.playing) Music.toggle(); Music.dim = 1 } }

    // ---- Parts that are not music (marked by the listeners of SponsorBlock)
    property bool skipping: setting("skipping", true)
    onSkippingChanged: { Store.set("skipping", skipping); marks() }
    property var raw: null
    property var parts: []
    property var done: new Set()
    property string marked: ""
    function marks() {
        raw = null; parts = []; Music.skips = []; done = new Set(); marked = Music.song?.id ?? ""
        const id = marked
        if (!skipping || id.length !== 11) return
        Ui.ask("segments", { id: id }, data => { if (id === root.marked) { raw = data; fit() } })
    }
    function fit() {
        if (!raw || !Music.duration || Music.deckId !== marked) return
        parts = Segments.segmentsFor(raw, Music.duration)
        Music.skips = parts.map(part => [part.start / Music.duration, Math.min(1, part.end / Music.duration)])
    }
    Connections {
        target: Music
        function onSongChanged() { if (Music.song?.id !== root.marked) root.marks(); root.card.restart(); root.wave.restart() }
        function onDurationChanged() { root.fit() }
        function onPlayingChanged() { root.card.restart(); root.wave.restart() }
        function onSought() { root.wave.restart() }
        function onPositionChanged() {
            if (!root.parts.length || !Music.playing) return
            const to = Segments.segmentJump(root.parts, Music.position, Music.duration, root.done)
            if (to === null) return
            Music.said(qsTr("Пропустил кусок без музыки"))
            if (to >= Music.duration) Music.next(); else Music.seek(to)
        }
    }

    // ---- The media keys and Windows' own card
    property Timer card: Timer { interval: 250; onTriggered: if (Music.song) System.show(Music.song.title, Music.byline(Music.song), Music.picture(Music.song.image, 480), Music.wanted); else System.silent() }
    readonly property var keyNames: [qsTr("Предыдущая песня"), qsTr("Слушать"), qsTr("Пауза"), qsTr("Следующая песня")]
    readonly property bool some: !!Music.song       // a song from the last time can be started from there too
    onKeyNamesChanged: System.keys(keyNames, some)
    onSomeChanged: System.keys(keyNames, some)
    Connections { target: System; function onPressed(what) { if (what === "next") Music.next(); else if (what === "back") Music.back(); else if ((what === "play") !== Music.wanted) Music.toggle() } }

    // ---- Discord. Off until the listener asks: friends see what is playing.
    property bool discord: setting("discord", false)
    onDiscordChanged: { Store.set("discord", discord); share() }
    property bool shared: false
    function share() {
        if (!discord && !shared) return
        shared = discord
        Core.call("presence", { enabled: discord, playing: Music.playing, privateSession: Music.secret, title: Music.song?.title ?? "", artist: Music.byline(Music.song), image: Music.picture(Music.song?.image, 512), position: Music.position, duration: Music.duration })
    }
    property Timer wave: Timer { interval: 700; onTriggered: root.share() }
    Timer { interval: 20000; repeat: true; running: root.discord && Music.playing; onTriggered: root.share() }

    // ---- Songs saved as MP3, one after another
    property bool polite: Store.get("polite") === true
    property bool gaveWay: false
    onPoliteChanged: { Store.set("polite", polite); Core.call("others", { on: polite }); if (!polite) gaveWay = false }
    Component.onCompleted: { System.keys(keyNames, some); if (polite) Core.call("others", { on: true }) }
    Connections { target: Core; enabled: root.polite; function onEvent(name, data) {
        if (name !== "others") return
        if (data && Music.playing) { Music.toggle(); root.gaveWay = true } else if (!data && root.gaveWay) { root.gaveWay = false; if (!Music.playing) Music.toggle() }
    } }
    Connections { target: Music; function onPlayingChanged() { if (Music.playing) root.gaveWay = false } }

    property var saving: []
    property real part: -1            // how far the first of them is: 1 while the file is being made, -1 before the first word
    property string calledOff: ""
    Connections { target: Core; enabled: root.saving.length > 0; function onEvent(name, data) { if (name === "save-part" && data.id === root.saving[0]?.id) root.part = data.part } }
    function stop(item) {
        if (saving[0]?.id !== item.id) saving = saving.filter(one => one.id !== item.id)
        else if (calledOff !== item.id) { calledOff = item.id; Core.call("saveStop", { id: item.id }) }
    }
    property string saved: ""
    function save(item) {
        if (saving.some(one => one.id === item.id)) return
        saving = saving.concat([item])
        Music.said(qsTr("Скачиваю «") + item.title + "»")
        if (saving.length === 1) fetch()
    }
    property bool many: false
    /// A whole list for the road; what is already on this computer is left out.
    property string kind: Store.get("saveAs") ?? "mp3"    // "m4a": the sound just as it came
    onKindChanged: Store.set("saveAs", kind)
    function saveAll(items) {
        const need = items.filter(item => !Files.has(item) && !saving.some(one => one.id === item.id))
        if (!need.length) return Music.said(qsTr("Всё уже скачано"))
        const idle = !saving.length; many = true; saving = saving.concat(need.map(Music.plain))
        Music.said(qsTr("Скачиваю ") + Ui.plural(need.length, qsTr("песню"), qsTr("песни"), qsTr("песен")))
        if (idle) fetch()
    }
    function stopSaving() { saving = saving.slice(0, 1) }
    function fetch() {
        const item = saving[0]
        part = -1; calledOff = ""
        if (!item) return
        const who = item.artists?.[0] ?? ""
        Core.call("save", { id: item.id, name: (who && !item.title.startsWith(who) ? who + " - " : "") + item.title, folder: System.folder(), kind: kind }, (file, error) => {
            if (!file && calledOff === item.id) Music.said(qsTr("Скачивание остановлено"))
            else if (file) { saved = file; Files.keep(item, file); if (saving.length < 2 || !many) Music.said(qsTr("Сохранено в папку «Музыка»: ") + item.title) } else Music.said(qsTr("Не получилось скачать «") + item.title + "»")
            saving = saving.slice(1); if (!saving.length) many = false; fetch()
        })
    }

    /// The official video of a song, by its id; "" when it has none.
    function film(song, start) {
        if (song.video) return start(song.video)
        // YouTube Music names the official video of a song next to it in the song's own radio.
        Ui.ask("catalog", { kind: "radio", value: song.id, language: Ui.language }, data => {
            const pair = Music.songsOf(data?.sections?.[0]?.items).find(item => item.id === song.id)?.video
            if (pair) return start(pair)
            // A picture from the video site means the song is itself a video.
            if (/ytimg\.com/.test(song.image)) return start(song.id)
            Ui.ask("catalog", { kind: "search", value: (song.artists[0] ?? "") + " " + song.title, filter: "videos", language: Ui.language }, found => {
                const name = song.title.toLowerCase().replace(/\s*[([].*$/, ""), who = (song.artists[0] ?? "").toLowerCase()
                const fits = item => item.title.toLowerCase().includes(name) && (item.title + " " + Music.byline(item)).toLowerCase().includes(who) && Math.abs((item.duration || 0) - song.duration) <= 6 && !/lyric|live|cover|текст|караоке/i.test(item.title)
                start(Music.songsOf(found?.sections?.[0]?.items).find(fits)?.id ?? "")
            })
        })
    }

    /// The choices of the sleep timer, for a menu.
    function naps() { return [[sleeping ? "moon" : "check", qsTr("Таймер выключен"), () => sleep(0)]].concat([15, 30, 45, 60, 90].map(one => ["moon", one + qsTr(" минут"), () => sleep(one)]), [[Music.stopAfter ? "check" : "note", qsTr("До конца песни"), () => sleep(-1)]]) }

    // ---- The playlist of this part of the day
    readonly property var today: {
        const clock = { buckets: {} }
        for (const item of Music.history.slice().reverse()) Day.recordDaylistPlay(clock, item, item.when)
        return Day.buildDaylist({ entries: Stats.profile(Music.history), favorites: Music.liked, recent: Music.history, playlists: Music.lists.map(list => ({ name: list.title, items: list.songs })), clock: clock, time: hour })
    }
    property real hour: Date.now()
    Timer { interval: 600000; repeat: true; running: true; onTriggered: if (Day.daylistSlot().key !== Day.daylistSlot(root.hour).key) root.hour = Date.now() }
    readonly property string todayName: {
        if (!today) return ""
        const day = [qsTr("воскресенья"), qsTr("понедельника"), qsTr("вторника"), qsTr("среды"), qsTr("четверга"), qsTr("пятницы"), qsTr("субботы")][today.weekday]
        const part = { morning: qsTr("Утро"), afternoon: qsTr("День"), evening: qsTr("Вечер"), night: qsTr("Ночь") }[today.slot]
        const mood = { chill: qsTr("спокойное"), upbeat: qsTr("бодрое"), energetic: qsTr("мощное"), mellow: qsTr("мягкое"), dreamy: qsTr("мечтательное"), nostalgic: qsTr("ностальгия"), fresh: qsTr("свежее"), acoustic: qsTr("акустика"), live: qsTr("живое"), danceable: qsTr("танцы"), melancholic: qsTr("грустное"), romantic: qsTr("о любви") }[today.mood] ?? ""
        return (Ui.language === "en" ? day + " " + part.toLowerCase() : Ui.language === "es" ? part + " del " + day : part + " " + day) + (mood ? ": " + mood : "") + (today.genre ? ", " + today.genre : "")
    }
}
