pragma Singleton
import QtQuick
import "loads.mjs" as Sums
// The downloads: Deviload's own queue in the helper, the link being looked at, and the listener's choices.
Item {
    id: root
    // ---- Choices, kept between days
    property string film: Store.get("loadsFilm") ?? "1080"
    property string song: Store.get("loadsSong") ?? "mp3"
    property bool sound: Store.get("loadsSound") === true          // only the sound
    property string container: Store.get("loadsBox") ?? "mp4"
    property bool subtitles: Store.get("loadsSubs") === true
    property bool clean: Store.get("loadsClean") === true          // without sponsors' inserts
    property int rate: Store.get("loadsRate") ?? 0
    property int together: Store.get("loadsTogether") ?? 2
    property string folder: Store.get("loadsFolder") ?? ""
    readonly property string place: startArgs.indexOf("--data") >= 0 ? System.folder() : folder || usual
    property string usual: ""
    readonly property string quality: sound ? song : film
    function choose(name, value) { root[name] = value; Store.set({ film: "loadsFilm", song: "loadsSong", sound: "loadsSound", container: "loadsBox", subtitles: "loadsSubs", clean: "loadsClean", rate: "loadsRate", together: "loadsTogether", folder: "loadsFolder" }[name], value) }

    // ---- The link
    property string text: ""
    readonly property var links: Sums.links(text)
    property var info: null            // what the one link leads to
    property bool looking: false
    property string trouble: ""
    property bool whole: false         // the whole list, not one video
    property string only: ""           // which of the list: "1-10,15"
    property string from: ""           // a piece: from and to
    property string to: ""
    property bool gif: false
    property bool chapters: false
    property real later: 0             // when to start, in seconds since 1970
    readonly property var sizes: info ? Sums.sizes(info.formats, info.duration ?? 0, container) : ({})
    property int turn: 0
    onLinksChanged: { turn++; info = null; trouble = ""; whole = false; only = from = to = ""; gif = chapters = false; later = 0; looking = links.length === 1; if (looking) soon.restart(); else soon.stop() }
    Timer { id: soon; interval: 220; onTriggered: root.look() }
    function look() {
        const mine = ++turn, url = links[0]
        if (!url) return
        const done = (data, error) => {
            if (mine !== turn) return
            looking = false; info = data; trouble = data ? "" : Sums.trouble(/sign in|login|private/i.test(error) ? "Authentication" : /unsupported url/i.test(error) ? "Unsupported" : /unavailable|removed/i.test(error) ? "Unavailable" : "", error.replace(/^Could not check the link:\s*/, ""))
            if (data) { if (data.isList) whole = true; know(url, data) }
        }
        Ui.ask("loadsLook", { text: url }, done)
    }
    // Names and pictures of the links, for the rows of the queue.
    property var names: Store.get("loadsNames") ?? {}
    function know(url, data) { const all = Object.assign({}, names); all[url] = [data.title, data.channel ?? "", data.thumbnail ?? "", data.duration ?? 0]; const keys = Object.keys(all); if (keys.length > 400) delete all[keys[0]]; names = all; Store.set("loadsNames", all) }

    /// What the piece is, or why it cannot be.
    readonly property var piece: {
        if (!from && !to) return null
        const a = from ? Sums.seconds(from) : 0, b = to ? Sums.seconds(to) : info?.duration ?? null
        if (a === null || b === null) return { error: qsTr("Время пишется так: 1:05") }
        if (b - a < 0.1) return { error: qsTr("Конец должен быть позже начала") }
        if (gif && b - a > 60) return { error: qsTr("Для GIF не больше минуты") }
        return { start: a, end: b }
    }
    function add() {
        if (!links.length) return
        if (piece?.error) return Music.said(piece.error)
        const options = { folder: place, quality: quality, container: container, subtitles: subtitles && !sound, sponsorblock: clean, rateMbps: rate, archive: false, playlist: whole && links.length === 1, playlistItems: whole ? only.replace(/\s/g, "") : "", splitChapters: chapters, nameRule: "title", folderRule: whole ? "playlist" : "manual" }
        if (piece) { options.clipStart = piece.start; options.clipEnd = piece.end; options.clipFormat = gif ? "gif" : "source"; options.quality = gif ? "480" : options.quality }
        const count = links.length, at = later
        Core.call("loadsAdd", { text: links.join("\n"), options: options, parallel: together, at: at || null }, (added, error) => {
            if (added === null) return Music.said(/Playlist items/.test(error) ? qsTr("Номера пишутся так: 1-10,15") : /folder/i.test(error) ? qsTr("Не получилось открыть папку") : qsTr("Не получилось добавить: ") + error)
            Music.said(!added ? qsTr("Это уже в очереди") : at ? qsTr("Начну в ") + Qt.formatTime(new Date(at * 1000), "HH:mm") : count > 1 ? qsTr("Добавлено: ") + added : qsTr("Скачиваю"))
            if (added) text = ""
        })
    }

    /// A link that came from elsewhere, taken with the choices made here.
    function bring(url) { open(); Core.call("loadsAdd", { text: url, options: { folder: place, quality: quality, container: container, subtitles: subtitles && !sound, sponsorblock: clean, rateMbps: rate, archive: false, playlist: false, nameRule: "title", folderRule: "manual" }, parallel: together, at: null }, (added, error) => { if (added === null) Music.said(qsTr("Ссылка с телефона не добавилась: ") + error) }) }

    // ---- The queue
    property var jobs: []
    property string tab: "all"
    onTabChanged: sync()
    readonly property int running: jobs.filter(one => one.status === "running").length
    readonly property int waiting: jobs.filter(one => Sums.group(one.status) === "now").length
    readonly property int ready: jobs.filter(one => Sums.group(one.status) === "done").length
    readonly property int broken: jobs.filter(one => Sums.group(one.status) === "bad").length
    // One number for the scene and the taskbar: how far everything is.
    readonly property real part: { const all = jobs.filter(one => one.status === "running" && !one.live); return all.length ? all.reduce((sum, one) => sum + one.percent, 0) / all.length / 100 : 0 }
    onPartChanged: System.progress(running ? Math.max(0.02, part) : -1)
    onRunningChanged: System.progress(running ? Math.max(0.02, part) : -1)
    property alias tasks: tasks
    // Rows stay the same rows while their numbers change, so everything in them can move.
    ListModel { id: tasks }
    function flat(job) {
        const known = names[job.url] ?? [], id = Sums.videoId(job.url), group = Sums.group(job.status)
        const title = group === "done" && job.name && !job.playlist ? Sums.named(job.name) : known[0] || job.name.replace(/(\.[^.]+)+$/, "") || Sums.site(job.url)
        return { task: job.id, url: job.url, title: title, by: job.channel || known[1] || Sums.site(job.url), image: known[2] || (id ? "https://i.ytimg.com/vi/" + id + "/mqdefault.jpg" : ""), status: job.status, group: group, percent: job.percent, speed: Sums.speed(job.speed), eta: job.eta,
            file: job.file, name: job.name, quality: job.quality, audio: Sums.isAudio(job.quality), box: job.container, folder: job.folder, list: job.playlist, files: job.files, bytes: job.bytes, length: job.duration || known[3] || 0, live: job.live, since: job.since, scheduled: job.scheduled ?? 0,
            wrong: job.error ? Sums.trouble(job.error.kind, job.error.line) : "", sign: job.error?.kind === "Authentication", stage: job.stage ?? "", again: job.archived > 0 }
    }
    function sync() {
        const now = jobs.filter(one => tab === "all" || Sums.group(one.status) === tab).map(flat), wanted = new Set(now.map(one => one.task))
        for (let n = tasks.count - 1; n >= 0; n--) if (!wanted.has(tasks.get(n).task)) tasks.remove(n)
        now.forEach((row, n) => {
            let at = -1
            for (let m = n; m < tasks.count; m++) if (tasks.get(m).task === row.task) { at = m; break }
            if (at < 0) return tasks.insert(n, row)
            if (at !== n) tasks.move(at, n, 1)
            const old = tasks.get(n)
            for (const key in row) if (old[key] !== row[key]) tasks.setProperty(n, key, row[key])
        })
    }
    function take(list) {
        const before = new Map(jobs.map(one => [one.id, one.status]))
        jobs = Array.from(list); sync()
        const fresh = jobs.filter(one => one.status === "done" && before.has(one.id) && before.get(one.id) !== "done")
        if (fresh.length === 1) Music.said(qsTr("Скачано: ") + flat(fresh[0]).title); else if (fresh.length) Music.said(qsTr("Скачано: ") + Ui.plural(fresh.length, qsTr("файл"), qsTr("файла"), qsTr("файлов")))
    }
    function idOf(url) { return Sums.videoId(url) }
    property bool opened: false
    function open() { if (opened) return; opened = true; Core.call("loadsOpen", {}, data => { if (!data) return opened = false; usual = data.options.folder; jobs = Array.from(data.jobs); sync() }) }
    Connections { target: Core; function onEvent(name, data) { if (name === "downloads") root.take(data) } }
    // Something was planned for later: the queue has to be awake for it.
    Component.onCompleted: if (Store.get("loadsUsed")) Qt.callLater(open)
    onWaitingChanged: Store.set("loadsUsed", waiting > 0)
    function act(id, action) { Core.call("loadsDo", { id: id, action: action }, (data, error) => { if (error) Music.said(qsTr("Сейчас это не получится")) }) }
    function move(id, to) { Core.call("loadsMove", { id: id, to: to }) }
    function drop(id, file) { Core.call("loadsDrop", { id: id, file: file }, (data, error) => { if (error) Music.said(qsTr("Не получилось убрать")); else if (file) Music.said(qsTr("Файл в корзине Windows")) }) }
    function clear() { Core.call("loadsClear", {}) }
    function pauseAll() { for (const one of jobs) if (["running", "queued"].includes(one.status) && !one.live) act(one.id, "pause") }
    function resumeAll() { for (const one of jobs) if (one.status === "paused") act(one.id, "resume"); else if (one.status === "interrupted") act(one.id, "retry") }
    /// A finished file: a song plays here, anything else in the program Windows has for it.
    function play(row) {
        const url = String(System.address(row.file))
        if (!url) return Music.said(qsTr("Файла уже нет на месте"))
        if (!row.audio || row.list) return row.list ? System.reveal(row.file) : Vault.show(row.file)
        const id = Sums.videoId(row.url) || "file:" + row.task, item = { id: id, kind: "song", title: Files.named(row.title, row.by), subtitle: row.by, artists: row.by ? [row.by] : [], album: "", image: row.image, duration: Math.round(row.length) }
        Files.keep(item, row.file); Music.play([item], 0)
    }
}
