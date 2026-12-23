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
    property string bunch: ""          // the collection in Files the whole list goes to, with its link kept for later
    property string from: ""           // a piece: from and to
    property string to: ""
    property bool gif: false
    property bool chapters: false
    property bool again: false         // a list brings also what is here already
    property int limit: 0              // a broadcast: how many minutes of it, 0 until it is stopped
    property bool daily: false         // and the same tomorrow
    property real later: 0             // when to start, in seconds since 1970
    readonly property var sizes: info ? Sums.sizes(info.formats, info.duration ?? 0, container) : ({})
    property int turn: 0
    onLinksChanged: { turn++; info = null; trouble = ""; whole = false; only = from = to = bunch = ""; gif = chapters = again = daily = false; later = limit = 0; looking = links.length === 1; if (looking) soon.restart(); else soon.stop(); grant() }
    Timer { id: soon; interval: 220; onTriggered: root.look() }
    function look() {
        const mine = ++turn, url = links[0]
        if (!url) return
        const done = (data, error) => {
            if (mine !== turn) return
            looking = false; info = data; trouble = data ? "" : Sums.trouble(/sign in|logged|login|private/i.test(error) ? "Authentication" : /unsupported url/i.test(error) ? "Unsupported" : /unavailable|removed/i.test(error) ? "Unavailable" : "", error.replace(/^Could not check the link:\s*/, ""))
            if (data) { if (data.isList) { whole = true; bunch = Sums.bunch(data.title) } know(url, data) }
            // How many chapters there are is said a little later than the rest.
            if (data && !data.isList && Sums.videoId(url)) Ui.ask("loadsChapters", { text: url }, count => { if (mine === turn && info && count > 0) info = Object.assign({}, info, { chapterCount: count }) })
        }
        Ui.ask("loadsLook", { text: url }, done)
        // YouTube answers at once. Of other sites some give the name and the picture long before the rest.
        if (!Sums.videoId(url) && !names[url]) Ui.ask("loadsName", { text: url }, data => { if (data && mine === turn && looking) know(url, data) })
    }

    // ---- Words instead of a link: what YouTube finds by them
    readonly property string words: links.length || /^\s*(https?:|www\.)/i.test(text) ? "" : text.trim().replace(/\s+/g, " ").slice(0, 200)
    property var found: []             // films, lists and channels
    property string further: ""        // the next page of them
    property bool searching: false
    property string lost: ""           // why nothing was found
    onWordsChanged: { further = lost = ""; if (words.length > 1) { searching = true; pause.restart() } else { pause.stop(); searching = false; found = [] } }
    Timer { id: pause; interval: 320; onTriggered: root.search() }
    function search(more) {
        const mine = words, token = more ? further : ""
        if (mine.length < 2 || more && !token) return
        pause.stop(); searching = true
        Ui.ask("cinemaSearch", token ? { more: token, language: Ui.language } : { query: mine, kind: "", language: Ui.language }, (data, error) => {
            if (mine !== words) return
            searching = false; further = data?.more ?? ""
            const all = more ? found : [], had = new Set(all.map(one => one.id))
            found = all.concat(Array.from(data?.items ?? []).filter(one => !had.has(one.id)))
            lost = !data ? qsTr("YouTube не ответил. Проверьте интернет") : found.length ? "" : qsTr("Ничего не нашлось")
        })
    }
    function address(one) { return "https://www.youtube.com/" + (one.kind === "list" ? "playlist?list=" : one.kind === "channel" ? "channel/" : "watch?v=") + one.id }
    /// A press on what was found puts its link into the slot; what is known of it already is shown at once.
    function pick(one) { const url = address(one); if (!names[url]) know(url, { title: one.title, channel: one.channel ?? "", thumbnail: one.image ?? "", duration: one.seconds ?? 0 }); before = words; text = url }
    property string before: ""         // the words that led to the link in the slot: the cross brings them back
    function wipe() { const back = before; before = ""; text = links.length ? back : "" }
    // Names and pictures of the links, for the rows of the queue.
    property var names: Store.get("loadsNames") ?? {}
    function know(url, data) { const all = Object.assign({}, names); all[url] = [data.title, data.channel ?? "", data.thumbnail ?? "", data.duration ?? 0]; const keys = Object.keys(all); if (keys.length > 400) delete all[keys[0]]; names = all; Store.set("loadsNames", all) }

    // ---- A ready way of downloading, chosen before there is a link: the slot then says what to bring, and the link gets it at once.
    readonly property var wishes: [
        { id: "song", sign: "note", name: qsTr("Музыка из видео"), note: qsTr("Только звук, с обложкой и именем"), hint: qsTr("Ссылка на клип, концерт или подкаст") },
        { id: "best", sign: "film", name: qsTr("Видео как есть"), note: qsTr("Самое высокое качество, что есть"), hint: qsTr("Ссылка на видео") },
        { id: "piece", sign: "cut", name: qsTr("Кусок видео"), note: qsTr("С какой по какую минуту"), hint: qsTr("Ссылка на видео, из которого нужен кусок") },
        { id: "gif", sign: "photo", name: qsTr("GIF из видео"), note: qsTr("До минуты, для чата"), hint: qsTr("Ссылка на видео, из которого будет GIF") },
        { id: "list", sign: "list", name: qsTr("Плейлист целиком"), note: qsTr("Из списка берётся только новое"), hint: qsTr("Ссылка на плейлист, альбом или канал") },
        { id: "follow", sign: "bell", name: qsTr("Следить за каналом"), note: qsTr("Новое скачается само"), hint: qsTr("Ссылка на канал или плейлист") }]
    property string wish: ""
    readonly property int wished: wishes.findIndex(one => one.id === wish)
    function want(id) { wish = wish === id ? "" : id; grant() }
    function grant() {
        if (!links.length || !wish) return
        if (wish === "song") choose("sound", true)
        else if (wish === "best") { choose("sound", false); choose("film", "best") }
        else if (wish === "gif") { choose("sound", false); gif = true }
        else if (wish === "list" && links.length === 1) whole = true
    }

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
        page = "new"
        if (!links.length) return
        if (piece?.error) return Music.said(piece.error)
        if (gif && !piece) return Music.said(qsTr("Для GIF нужно начало и конец, не больше минуты"))
        const options = { folder: place, quality: quality, container: container, subtitles: subtitles && !sound, sponsorblock: clean, rateMbps: rate, archive: whole && !again, playlist: whole && links.length === 1, playlistItems: whole ? only.replace(/\s/g, "") : "", splitChapters: chapters, nameRule: "title", folderRule: whole ? "playlist" : "manual" }
        if (piece) { options.clipStart = piece.start; options.clipEnd = piece.end; options.clipFormat = gif ? "gif" : "source"; options.quality = gif ? "480" : options.quality }
        const count = links.length, at = later, group = options.playlist ? Sums.bunch(bunch) : "", url = links[0]
        if (group) options.collection = group
        Core.call("loadsAdd", { text: links.join("\n"), options: options, parallel: together, at: at || null, limit: limit ? limit * 60 : null, daily: daily && limit > 0 }, (added, error) => {
            if (added === null) return Music.said(/Playlist items/.test(error) ? qsTr("Номера пишутся так: 1-10,15") : /folder/i.test(error) ? qsTr("Не получилось открыть папку") : qsTr("Не получилось добавить: ") + error)
            Music.said(!added ? qsTr("Это уже в очереди") : at ? qsTr("Начну в ") + Qt.formatTime(new Date(at * 1000), "HH:mm") : count > 1 ? qsTr("Добавлено: ") + added : qsTr("Скачиваю"))
            if (group) Vault.tie(group, url, options)
            if (added) { text = ""; wish = "" }
        })
    }

    /// A link that came from elsewhere, taken with the choices made here.
    function bring(url) { open(); Core.call("loadsAdd", { text: url, options: { folder: place, quality: quality, container: container, subtitles: subtitles && !sound, sponsorblock: clean, rateMbps: rate, archive: false, playlist: false, nameRule: "title", folderRule: "manual" }, parallel: together, at: null }, (added, error) => { if (added === null) Music.said(qsTr("Ссылка с телефона не добавилась: ") + error) }) }

    /// A song of the player's, for the listening without the internet: its sound, in the format chosen for music.
    function bringSong(song) {
        const url = "https://music.youtube.com/watch?v=" + song.id
        know(url, { title: song.title, channel: Music.byline(song), thumbnail: song.image, duration: song.duration })
        open(); Core.call("loadsAdd", { text: url, options: { folder: place, quality: root.song, container: container, subtitles: false, sponsorblock: false, rateMbps: rate, archive: false, playlist: false, nameRule: "title", folderRule: "manual" }, parallel: together, at: null }, (added, error) => Music.said(added === null ? qsTr("Не получилось добавить: ") + error : qsTr("Скачиваю: ") + song.title))
    }

    // ---- The queue
    property var jobs: []
    property string page: "new"        // "new", "now", "done", "bad" or "follow": what the menu shows
    readonly property string tab: page === "new" ? "all" : page
    onBrokenChanged: if (!broken && page === "bad") page = "done"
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
    // What has come: the last ones for the first page, all of them by days. The lists change only when something came or went,
    // not with every number of the queue.
    property var got: []
    readonly property string taken: jobs.map(one => Sums.videoId(one.url)).join(" ")      // changes only when a link came or went
    property string gotKey: ""
    function gather() {
        const all = jobs.filter(one => Sums.group(one.status) === "done"), key = all.map(one => one.id + one.status).join(" ")
        if (key !== gotKey) { gotKey = key; got = all.map(one => Object.assign(flat(one), { at: one.at || 0 })).sort((a, b) => b.at - a.at) }
    }
    function sync() {
        gather()
        const now = tab === "done" ? [] : jobs.filter(one => { const group = Sums.group(one.status); return tab === "all" ? group !== "done" : group === tab }).map(flat), wanted = new Set(now.map(one => one.task))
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
        const failed = jobs.filter(one => one.status === "error" && before.has(one.id) && before.get(one.id) !== "error")
        if (fresh.length === 1) Ui.remark(qsTr("Скачано: ") + flat(fresh[0]).title); else if (failed.length) Ui.remark(qsTr("Не скачалось: ") + flat(failed[0]).title)
        if (fresh.length === 1) Music.said(qsTr("Скачано: ") + flat(fresh[0]).title); else if (fresh.length) Music.said(qsTr("Скачано: ") + Ui.plural(fresh.length, qsTr("файл"), qsTr("файла"), qsTr("файлов")))
    }
    function idOf(url) { return Sums.videoId(url) }
    property bool opened: false
    function open() { if (opened) return; opened = true; Core.call("loadsOpen", {}, data => { if (!data) return opened = false; usual = data.options.folder; first(data); jobs = Array.from(data.jobs); sync(); Core.call("watchList", {}, list => { if (list) watched = Array.from(list) }) }) }
    Connections { target: Core; function onEvent(name, data) { if (name === "downloads") root.take(data); else if (name === "found") { const text = data.title + qsTr(": новых ") + data.count + qsTr(". Скачиваю"); Music.said(text); Ui.remark(text) } } }
    // Something may be planned for later, or a channel followed: the queue wakes by itself, after the window has settled.
    Timer { interval: 5000; running: !Files.moving && !root.opened; onTriggered: root.open() }
    /// The choices made in Deviload stand until the listener makes some here.
    function first(data) {
        if (Store.get("loadsFilm") !== null || Store.get("loadsBox") !== null || Store.get("loadsSound") !== null) return
        const old = data.options, sound = ["mp3", "opus", "flac", "wav"].includes(old.quality)
        if (sound) song = old.quality; else if (["best", "1080", "720", "480"].includes(old.quality)) film = old.quality
        root.sound = sound; if (["mp4", "mkv", "webm"].includes(old.container)) container = old.container
        subtitles = old.subtitles === true; clean = old.sponsorblock === true; rate = old.rateMbps ?? 0; together = Math.max(1, Math.min(8, data.parallel ?? 2))
    }

    // ---- Channels, playlists and artists whose new things come by themselves
    property var watched: []           // { id, url, title, quality, checkedAt, queued, error, kind }
    property bool watching: false
    /// A list, a channel's page or an artist's: something that can have new things.
    readonly property bool lasting: links.length === 1 && (info?.isList === true || /youtube\.com\/(@|channel\/|c\/|user\/)|[?&]list=/.test(links[0]))
    function watch() {
        if (watching || !links.length) return
        watching = true
        const artist = sound && /youtube\.com\/(@|channel\/|c\/|user\/)/.test(links[0])
        Core.call("watchAdd", { url: links[0], artist: artist, options: { folder: place, quality: quality, container: container, subtitles: subtitles && !sound, sponsorblock: clean, rateMbps: rate, archive: true, playlist: false, nameRule: "title", folderRule: "playlist" } }, (list, error) => {
            watching = false
            if (!list) return Music.said(/already/.test(error) ? qsTr("За этим вы уже следите") : /no list|no releases/.test(error) ? qsTr("По этой ссылке нет списка, за которым можно следить") : qsTr("Не получилось: ") + error)
            watched = Array.from(list); text = ""; wish = ""; Music.said(qsTr("Слежу. Новое скачается само"))
        })
    }
    function unwatch(id) { Core.call("watchDrop", { id: id }, list => { if (list) watched = Array.from(list) }) }
    property int checking: 0
    function check(id) { if (checking) return; checking = id ?? -1; Core.call("watchCheck", { id: id }, (count, error) => { checking = 0; Core.call("watchList", {}, list => { if (list) watched = Array.from(list) }); Music.said(error ? qsTr("Не получилось проверить. Попробуйте позже") : count ? qsTr("Новых: ") + count + qsTr(". Скачиваю") : qsTr("Ничего нового")) }) }

    // ---- yt-dlp ages quickly: sites change, and it is renewed once a day while nothing is coming down
    property bool renewing: false
    property string engine: ""         // its version, once it is known
    property bool fresh: Store.get("loadsFresh") !== false
    onFreshChanged: Store.set("loadsFresh", fresh)
    function renew(loud) {
        if (renewing) return
        renewing = true
        Core.call("engineUpdate", {}, (done, error) => {
            renewing = false
            if (done) { engine = done.after; Store.set("loadsRenewed", Date.now()) }
            if (loud) Music.said(done ? done.before === done.after ? qsTr("Загрузчик и так свежий") : qsTr("Загрузчик обновлён: ") + done.after : /running/.test(error) ? qsTr("Сначала дождитесь загрузок") : qsTr("Не получилось обновить. Попробуйте позже"))
        })
    }
    Timer { interval: 90000; repeat: true; running: root.fresh && startArgs.indexOf("--data") < 0; onTriggered: { interval = 3600000; if (!root.running && Date.now() - (Store.get("loadsRenewed") ?? 0) > 86400000) root.renew(false) } }

    // ---- Signing in where a site asks for it
    function siteOf(url) { const host = Sums.site(url); return /(^|\.)(youtube\.com|youtu\.be)$/.test(host) ? "youtube" : /(^|\.)instagram\.com$/.test(host) ? "instagram" : /(^|\.)tiktok\.com$/.test(host) ? "tiktok" : /(^|\.)(x|twitter)\.com$/.test(host) ? "x" : "" }
    function enter(id, url) {
        const site = siteOf(url)
        const go = data => { if (data?.[site]) Core.call("loadsDo", { id: id, action: "use-account" }, () => act(id, "retry")) }
        Core.call("accountStatus", {}, data => { if (data?.[site] === "own") return go(data); Core.call("accountOpen", { service: site }, (after, error) => { if (after) go(after); else Music.said(qsTr("Не удалось открыть окно входа. Попробуйте ещё раз")) }) })
    }
    function act(id, action) { Core.call("loadsDo", { id: id, action: action }, (data, error) => { if (error) Music.said(qsTr("Сейчас это не получится")) }) }
    function move(id, to) { Core.call("loadsMove", { id: id, to: to }) }
    function drop(id, file) { Core.call("loadsDrop", { id: id, file: file }, (data, error) => { if (error) Music.said(qsTr("Не получилось убрать")); else if (file) Music.said(qsTr("Файл в корзине")) }) }
    function clear() { Core.call("loadsClear", {}, (data, error) => { if (!error) Music.said(qsTr("Список очищен, файлы на месте")) }) }
    function pauseAll() { for (const one of jobs) if (["running", "queued"].includes(one.status) && !one.live) act(one.id, "pause") }
    function resumeAll() { for (const one of jobs) if (one.status === "paused") act(one.id, "resume"); else if (one.status === "interrupted") act(one.id, "retry") }
    /// What can be done with one of them.
    function ask(row, at) {
        const waits = row.status === "queued" || row.status === "paused", done = row.group === "done", bad = row.group === "bad"
        Ui.menu(null, { choices: () => (row.url ? [["link", qsTr("Скопировать ссылку"), () => { System.copyText(row.url); Music.said(qsTr("Ссылка скопирована")) }], ["globe", qsTr("Открыть страницу"), () => Qt.openUrlExternally(row.url)]] : [])
            .concat(done && row.file ? [["folder", qsTr("Показать в папке"), () => System.reveal(row.file)]] : [], waits ? [["after", qsTr("Раньше в очереди"), () => move(row.task, "up")], ["list", qsTr("Позже в очереди"), () => move(row.task, "down")]] : [],
                done && row.again ? [["loop", qsTr("Скачать ещё раз"), () => act(row.task, "again")]] : [], [["words", qsTr("Журнал"), () => Core.call("loadsLog", { id: row.task }, log => { System.copyText(Array.from(log ?? []).join("\n")); Music.said(qsTr("Журнал скопирован в буфер")) })]],
                done || bad ? [["close", qsTr("Убрать из списка"), () => drop(row.task, false)]] : [], done && row.file ? [["trash", qsTr("Удалить файл"), () => drop(row.task, true)]] : []) }, at)
    }
    /// One line about a finished one: whose it is, what kind of file and how large.
    function about(row) { return row.status === "skipped" ? qsTr("Уже было скачано") : [row.by, row.list ? Ui.plural(row.files, qsTr("файл"), qsTr("файла"), qsTr("файлов")) : row.audio ? row.quality.toUpperCase() : (/\.([^.]+)$/.exec(row.name)?.[1] ?? "").toUpperCase(), row.list ? "" : Sums.bytes(row.bytes)].filter(one => one).join(" · ") }
    /// A finished file: a song plays here, anything else in the program Windows has for it.
    function play(row) {
        const url = String(System.address(row.file))
        if (!url) return Music.said(qsTr("Файла уже нет на месте"))
        if (!row.audio || row.list) return row.list ? System.reveal(row.file) : Vault.show(row.file)
        const id = Sums.videoId(row.url) || "file:" + row.task, item = { id: id, kind: "song", title: Files.named(row.title, row.by), subtitle: row.by, artists: row.by ? [row.by] : [], album: "", image: row.image, duration: Math.round(row.length) }
        Files.keep(item, row.file); Music.play([item], 0)
    }
}
