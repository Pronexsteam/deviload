pragma Singleton
import QtQuick
import "vault.mjs" as Sums
import "loads.mjs" as Links
import "fast.mjs" as Fast
// The file library: everything downloaded or added here, and Deviload's files beside it. Deviload's records are never changed.
Item {
    id: root
    property var items: []
    property var map: new Fast.Map()
    property var marks: new Fast.Map()                              // key -> { fav, group, tags }
    property var own: Store.get("vaultMarks") ?? ({})          // by the file's place
    property var theirs: ({})
    property var hidden: Array.from(Store.get("vaultHidden") ?? [])
    property var tied: Store.get("vaultLinks") ?? ({})          // collection -> { url, options }: the playlist it is filled from
    property var away: []                                       // what was taken out of sight
    property bool opened: false
    property bool loading: false
    // ---- What is asked for
    property string text: ""
    property string kind: "all"
    property string only: ""
    property string sort: Store.get("vaultSort") ?? "new"
    property string look: Store.get("vaultLook") ?? "large"     // large, small, list
    property var twins: null                                    // the search for equal files: { list, spare }
    property bool comparing: false
    onTextChanged: soon.restart()
    onKindChanged: sync()
    onOnlyChanged: sync()
    onSortChanged: { Store.set("vaultSort", sort); sync() }
    onLookChanged: Store.set("vaultLook", look)
    onTwinsChanged: sync()
    Timer { id: soon; interval: 120; onTriggered: root.sync() }

    readonly property var sums: Sums.sums(items)
    readonly property var groups: Sums.groups(items, marks)
    readonly property int loved: { let count = 0; for (const one of marks.values()) if (one.fav) count++; return count }
    readonly property int lost: items.filter(item => item.gone).length
    readonly property var names: { const all = new Fast.Set(); for (const one of marks.values()) for (const tag of one.tags) all.add(tag); return Array.from(all).sort((a, b) => a.localeCompare(b)) }
    readonly property alias rows: rows
    ListModel { id: rows }
    property var shown: []
    property var laid: []                                       // the keys in the rows, without asking the rows

    function open() { if (opened) return; opened = true; Loads.open(); Store.set("vaultUsed", true); read() }
    // Songs from here stay in the queue between days, so their files have to be known again.
    Component.onCompleted: if (Store.get("vaultUsed")) Qt.callLater(open)
    property int turn: 0
    function read() {
        const mine = ++turn
        loading = true
        Core.call("shelfList", {}, data => {
            if (mine !== turn) return
            loading = false
            if (!data) return Music.said(qsTr("Не получилось прочитать библиотеку"))
            theirs = Sums.placed(data.marks)
            // Most of them are the same as before, and what was worked out for them stays.
            const old = new Fast.Map(); for (const list of [items, away]) for (const item of list) old.set(item.key, item)
            take(Array.from(data.items).map(item => { const was = old.get(item.key); return was && was.file === item.file && was.bytes === item.bytes && was.gone === item.gone && was.duration === item.duration && was.at === item.at ? was : Sums.ready(item) }))
            if (items.some(item => !item.measured && !item.gone && item.key[0] === "o")) measure()
        })
    }
    property bool measuring: false
    function measure() { if (measuring) return; measuring = true; Core.call("shelfMeasure", {}, count => { measuring = false; if (count > 0) read() }) }
    function take(all) {
        const out = new Fast.Set(hidden)
        away = out.size ? all.filter(item => out.has(item.spot)) : []
        const seen = away.length ? all.filter(item => !out.has(item.spot)) : all
        const next = new Fast.Map(); for (const item of seen) next.set(item.key, item)
        map = next; items = seen; remark()
        // A song keeps the site's own mark, so its words are found; a second file of the same song goes by its own.
        const names = new Fast.Map(), taken = new Fast.Set()
        for (const item of seen) { const id = item.again ? Loads.idOf(item.url) : "", one = id && !taken.has(id) ? id : "file:" + item.key; taken.add(one); names.set(item.key, one) }
        ids = names
        Files.loose = new Fast.Map(seen.filter(item => item.kind === "audio" && !item.gone).map(item => [songId(item), { file: item.file }]))
        picked = picked.filter(key => next.has(key))
        sync()
        if (awaited) show(awaited)
    }
    function remark() { const next = new Fast.Map(); for (const item of items) next.set(item.key, Sums.mark(item, own, theirs)); marks = next }
    function sync() {
        if (only.startsWith("=") && !groups.some(one => one[0] === only.slice(1)) || only === "gone" && !lost) { only = ""; return }
        shown = twins ? twins.list.map(one => map.get(one.key)).filter(item => item) : Sums.chosen(items, marks, { text: text, kind: kind, only: only, sort: sort })
        const want = shown.map(item => item.key), now = laid
        laid = want.slice()
        const how = Sums.change(now, want)
        if (how === "all" || Math.abs(want.length - now.length) > 150) { rows.clear(); if (want.length) rows.append(want.map(key => ({ key: key }))); return }
        const wanted = new Fast.Set(want)
        for (let n = now.length - 1; n >= 0; n--) if (!wanted.has(now[n])) { rows.remove(n); now.splice(n, 1) }
        want.forEach((key, n) => {
            if (now[n] === key) return
            const at = how === "same" ? -1 : now.indexOf(key, n)
            if (at < 0) { rows.insert(n, { key: key }); now.splice(n, 0, key) } else { rows.move(at, n, 1); now.splice(n, 0, now.splice(at, 1)[0]) }
        })
    }

    // ---- Covers: drawn by the helper once, the ones asked for last come first
    property var faces: ({})
    property var line: []
    property int drawing: 0
    function face(item) {
        if (!item || item.gone) return ""
        if (faces[item.key] === undefined && !line.includes(item.key)) { line.push(item.key); Qt.callLater(draw) }
        return faces[item.key] ?? ""
    }
    function draw() {
        while (drawing < 2 && line.length) {
            const key = line.pop()
            drawing++
            Core.call("shelfCover", { key: key }, file => { drawing--; found[key] = file ? String(System.address(file)) : ""; settle.start(); draw() })
        }
    }
    // Several covers come at once, and everything that looks at them is asked only once for all.
    property var found: ({})
    Timer { id: settle; interval: 60; onTriggered: { root.faces = Object.assign({}, root.faces, root.found); root.found = {} } }

    // ---- Marks
    function put(keys, change) {
        const next = Object.assign({}, own)
        for (const key of keys) { const item = map.get(key); if (item) next[Sums.place(item.file)] = Object.assign({}, marks.get(key), change) }
        own = next; Store.set("vaultMarks", own); remark(); sync()
    }
    function love(key) { const on = !marks.get(key)?.fav; put([key], { fav: on }); return on }
    function moved(from, to) {
        const a = Sums.place(from), b = Sums.place(to), next = Object.assign({}, own), other = theirs[a]
        if (!next[a] && other) next[b] = Sums.mark({ file: from }, {}, theirs); else if (next[a]) { next[b] = next[a]; delete next[a] } else return
        own = next; Store.set("vaultMarks", own)
    }

    // ---- A collection and its playlist: what is missing comes with the same choices as the first time
    property string renewing: ""
    function tie(name, url, options) { const next = Object.assign({}, tied); next[name] = { url: url, options: Object.assign({}, options, { collection: name, archive: true, playlist: true }) }; tied = next; Store.set("vaultLinks", next) }
    function untie(name) { const next = Object.assign({}, tied); delete next[name]; tied = next; Store.set("vaultLinks", next) }
    function attach(name, text) {
        const url = Links.links(text)[0]
        if (!url || !Links.lasting(url)) { Music.said(qsTr("Нужна ссылка на плейлист или канал")); return false }
        const mine = items.filter(item => marks.get(item.key)?.group === name), sound = mine.filter(item => item.kind === "audio").length * 2 > mine.length
        tie(name, url, { folder: Loads.place, quality: sound ? Loads.song : Loads.film, container: Loads.container, subtitles: Loads.subtitles && !sound, sponsorblock: Loads.clean, rateMbps: Loads.rate, playlistItems: "", splitChapters: false, nameRule: "title", folderRule: "playlist" })
        renew(name); return true
    }
    function renew(name) {
        const one = tied[name]
        if (!one || renewing) return
        renewing = name
        Core.call("loadsAdd", { text: one.url, options: one.options, parallel: Loads.together, at: null, limit: null, daily: false }, (added, error) => {
            renewing = ""
            Music.said(added === null ? qsTr("Не получилось: ") + error : added ? qsTr("Смотрю, чего не хватает. Новое скачается сюда") : qsTr("Уже синхронизируется"))
        })
    }

    // ---- What can be done with files
    property var picked: []
    function pick(key) { picked = picked.includes(key) ? picked.filter(one => one !== key) : picked.concat([key]) }
    function add(paths) {
        const list = Array.from(paths, one => System.path(String(one))).filter(one => one)
        if (!list.length) return false
        Core.call("shelfAdd", { paths: list }, (done, error) => {
            if (!done) return Music.said(qsTr("Не получилось добавить: ") + error)
            // Something put here again is wanted again.
            const back = list.map(Sums.place), before = hidden.length
            hidden = hidden.filter(one => !back.some(path => one === path || one.startsWith(path.replace(/\/$/, "") + "/")))
            if (hidden.length !== before) Store.set("vaultHidden", hidden)
            Music.said(done.added ? qsTr("Добавлено: ") + Ui.plural(done.added, qsTr("файл"), qsTr("файла"), qsTr("файлов")) : before !== hidden.length ? qsTr("Возвращено") : done.found ? qsTr("Это уже здесь") : qsTr("Видео, музыки и фото там нет"))
            read()
        })
        return true
    }
    function hide(keys) {
        const before = hidden, some = keys.map(key => map.get(key)).filter(item => item)
        hidden = hidden.concat(some.map(item => Sums.place(item.file))); Store.set("vaultHidden", hidden)
        take(items.concat(away))
        Music.undo(some.length > 1 ? qsTr("Убрано: ") + Ui.plural(some.length, qsTr("файл"), qsTr("файла"), qsTr("файлов")) + qsTr(". С диска ничего не удалено") : qsTr("Убрано из раздела, файл на месте"), () => { hidden = before; Store.set("vaultHidden", hidden); take(items.concat(away)) })
    }
    function unhide() { hidden = []; Store.set("vaultHidden", hidden); take(items.concat(away)) }
    /// One after another: Windows puts files into the bin slowly, and one of them may be in use.
    function trash(keys) {
        let left = keys.slice(), failed = 0
        const next = () => {
            const key = left.shift()
            if (!key) { Music.said(failed ? failed === keys.length ? qsTr("Не получилось удалить: файл занят или его уже нет") : qsTr("Не удалось удалить: ") + failed : keys.length > 1 ? qsTr("Файлы в корзине") : qsTr("Файл в корзине")); twins = null; return read() }
            Core.call("shelfTrash", { key: key }, (data, error) => { if (error) failed++; next() })
        }
        next()
    }
    property var moving: []
    function moveTo(folder) {
        const mine = moving.filter(key => key[0] === "o"), rest = moving.length - mine.length
        if (!mine.length) return Music.said(qsTr("Эти файлы принадлежат прежней Deviload"))
        Music.said(qsTr("Переношу…"))
        Core.call("shelfMove", { keys: mine, folder: folder }, (done, error) => {
            if (!done) return Music.said(qsTr("Не получилось перенести: ") + error)
            for (const one of done.moved) moved(one.from, one.to)
            Music.said(done.failed.length ? qsTr("Не перенеслось: ") + done.failed.length : rest ? qsTr("Перенесено. Файлы Deviload остались на месте: ") + rest : qsTr("Перенесено: ") + Ui.plural(done.moved.length, qsTr("файл"), qsTr("файла"), qsTr("файлов")))
            picked = []; read()
        })
    }
    property string seeking: ""
    function locate(path) { const item = map.get(seeking); Core.call("shelfLocate", { key: seeking, path: path }, (file, error) => { if (!file) return Music.said(qsTr("Этот файл не подходит: ") + error); if (item) moved(item.file, file); Music.said(qsTr("Файл найден")); read() }) }
    function again(key) { Core.call("shelfAgain", { key: key }, (data, error) => { if (error) return Music.said(qsTr("Скачать заново не получилось: ") + error); Loads.open(); Music.said(qsTr("Скачиваю заново, смотрите в разделе Deviload")); read() }) }
    function compare() {
        if (comparing) return
        comparing = true; Music.said(qsTr("Сравниваю файлы…"))
        Core.call("shelfTwins", {}, (found, error) => { comparing = false; if (!found) return Music.said(qsTr("Не получилось сравнить: ") + error); const all = Sums.twins(found, items); if (all.list.length) twins = all; else Music.said(qsTr("Одинаковых файлов нет")) })
    }
    // What was downloaded a moment ago is here at once.
    Connections { target: Loads; function onReadyChanged() { if (root.opened) root.read() } }

    // ---- Opening
    property string now: ""                                     // what the viewer shows
    property var places: Store.get("vaultAt") ?? ({})           // where each film was left: [seconds, length]
    property var ids: new Fast.Map()
    function songId(item) { return ids.get(item.key) ?? "file:" + item.key }
    function song(item) { return { id: songId(item), kind: "song", title: Files.named(item.title, item.channel), subtitle: item.channel, artists: item.channel ? [item.channel] : [], album: "", image: faces[item.key] ?? "", duration: Math.round(item.duration) } }
    function start(key) {
        const item = map.get(key)
        if (!item) return
        if (item.gone) return Music.said(qsTr("Этого файла нет на месте"))
        if (item.kind !== "audio") { now = key; Ui.view = "film"; return }
        const list = shown.filter(one => one.kind === "audio" && !one.gone)
        Music.play(list.map(song), list.indexOf(item))
    }
    readonly property var film: map.get(now) ?? null
    /// A file by its path, from another section: the list may not have heard of it yet.
    property string awaited: ""
    function show(file) { const item = items.find(one => Sums.place(one.file) === Sums.place(file)); if (item) { awaited = ""; start(item.key) } else if (awaited === file) { awaited = ""; Qt.openUrlExternally(System.address(file)) } else { awaited = file; opened = true; read() } }
    /// The next thing to look at in the order it is shown here.
    function near(step) { const list = shown.filter(one => one.kind !== "audio" && !one.gone), at = list.findIndex(one => one.key === now); return at < 0 ? null : list[at + step] ?? null }
    function leftAt(key, at, length) {
        const item = map.get(key)
        if (!item) return
        const next = Object.assign({}, places), name = Sums.place(item.file)
        delete next[name]
        if (Sums.resume(at, length)) next[name] = [Math.round(at), Math.round(length)]
        const all = Object.keys(next); if (all.length > 500) delete next[all[0]]
        places = next; Store.set("vaultAt", places)
    }
    // Begun and not finished, the last first: the places are kept in the order they were left.
    readonly property var begun: {
        const by = new Fast.Map(); for (const item of items) if (item.kind === "video" && !item.gone) by.set(item.spot, item)
        return Object.keys(places).reverse().map(spot => by.get(spot)).filter(item => item && leftOf(item) > 0).slice(0, 12)
    }
    function leftOf(item) { const one = item ? places[Sums.place(item.file)] : null; return one ? Sums.resume(one[0], one[1]) : 0 }

    // ---- To the phone
    property string link: ""
    property var phone: null
    property bool linked: false
    function toPhone(keys) {
        if (!Loads.place) { Loads.open(); return Music.said(qsTr("Ещё секунду, готовлю папку…")) }
        const some = keys.filter(key => !map.get(key)?.gone)
        if (!some.length) return
        Core.call("shelfPhone", { keys: some, folder: Loads.place + (Loads.place.includes("\\") ? "\\" : "/") + qsTr("С телефона"), page: { lang: Ui.language, strings: { heading: qsTr("Связь с телефоном"), fromComputer: qsTr("С компьютера"), nothingYet: qsTr("Пока пусто. На компьютере выберите у файла «На телефон»."), download: qsTr("Сохранить на телефон"), open: qsTr("Открыть"), toComputer: qsTr("На компьютер"), sendFiles: qsTr("Отправить файлы"), waiting: qsTr("Компьютер должен разрешить"), accepted: qsTr("Начинаю…"), declined: qsTr("Компьютер отказался"), sending: qsTr("Отправляю"), sent: qsTr("Отправлено"), failed: qsTr("Не получилось"), linkTitle: qsTr("Скачать по ссылке"), linkPlaceholder: qsTr("Вставьте ссылку на видео"), linkButton: qsTr("Скачать на компьютер"), linkAdded: qsTr("Компьютер скачает это в Deviload"), homeHint: qsTr("Добавьте эту страницу на главный экран, чтобы открывать её одним касанием."), kilobytes: qsTr("{size} КБ"), megabytes: qsTr("{size} МБ"), offline: qsTr("Компьютер не отвечает. Плеер должен быть открыт, а связь включена.") } } }, (data, error) => {
            if (!data) return Music.said(/No local network/.test(error) ? qsTr("Компьютер не в сети. Подключите его к тому же Wi-Fi, что и телефон") : /50 pending/.test(error) ? qsTr("В списке уже 50 файлов. Сначала сохраните их на телефоне") : qsTr("Связь с телефоном не включилась"))
            link = data.url; linked = true; watch()
        })
    }
    function watch() { Core.call("shelfPhoneStatus", {}, data => { phone = data; if (!data) link = "" }) }
    Timer { running: root.linked && !!root.link; interval: 1000; repeat: true; onTriggered: root.watch() }
    function answer(id, yes) { Core.call("shelfPhoneAnswer", { id: id, accept: yes }, () => watch()) }
    function hang() { Core.call("shelfPhoneStop", {}); link = ""; phone = null; linked = false }
    Connections { target: Core
        function onEvent(name, data) {
            if (name === "phone-offer") { root.linked = true; root.watch() }
            else if (name === "phone-received") { Music.said(qsTr("С телефона: ") + data.name); if (root.opened) root.read() }
            else if (name === "phone-link") { Loads.bring(data.url); Music.said(qsTr("Телефон прислал ссылку, скачиваю")) }
            else if (name === "phone-stopped") { root.link = ""; root.phone = null; root.linked = false }
        } }
}
