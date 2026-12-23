pragma Singleton
import QtQuick
import "morph.mjs" as Sums
import "vault.mjs" as Vaults
// The converter: the files that were brought, what each kind of them becomes, and the work itself.
Item {
    id: root
    // ---- The files
    property var files: []                                      // { id, path, name, kind, bytes, …, state, title, own, made, size, trouble }
    property var byId: ({})
    property int serial: 0
    property int reading: 0
    property string now: ""                                     // the one that is looked at
    readonly property var file: byId[now] ?? null
    readonly property alias rows: rows
    ListModel { id: rows }
    onFilesChanged: { const all = {}; for (const one of files) all[one.id] = one; byId = all }
    property string only: ""                                    // the menu: "", or one kind of files
    readonly property int seen_: only ? counts[only] : files.length
    function look(kind) { only = kind; if (kind && file?.kind !== kind) now = files.find(one => one.kind === kind)?.id ?? "" ; else if (!file) now = files[0]?.id ?? "" }
    readonly property var counts: { const out = { video: 0, audio: 0, photo: 0 }; for (const one of files) if (one.kind in out) out[one.kind]++; return out }
    readonly property var kinds: Sums.KINDS.filter(one => counts[one[0]] > 0)
    readonly property string kind: file && file.kind in counts ? file.kind : only || (kinds.length ? kinds[0][0] : "video")
    function change(id, part) { files = files.map(one => one.id === id ? Object.assign({}, one, part) : one) }
    function invite(paths) {
        const list = Array.from(paths, one => System.path(String(one))).filter(one => one)
        if (!list.length) return false
        ask()
        reading++
        Core.call("convertLook", { paths: list }, (found, error) => {
            reading--
            if (!found) return Music.said(qsTr("Не получилось прочитать файлы"))
            const known = new Set(files.map(one => one.path.toLowerCase())), fresh = Array.from(found).filter(one => !known.has(one.path.toLowerCase())).slice(0, Math.max(0, 500 - files.length))
            if (!fresh.length) return Music.said(found.length ? qsTr("Эти файлы уже в списке") : qsTr("Здесь нет видео, музыки и фото"))
            const added = fresh.map(one => Object.assign({}, one, { id: "m" + serial++, state: one.error ? "bad" : "wait", trouble: one.error ? Sums.trouble(one.error) : "" }))
            files = files.concat(added)
            for (const one of added) rows.append({ file: one.id })
            if (only && !added.some(one => one.kind === only)) only = ""      // what was brought must be seen
            if (!file || file.state === "done") now = (added.find(one => !one.error) ?? added[0]).id
        })
        return true
    }
    function drop(id) {
        if (working[id] !== undefined) return halt(id)
        const at = files.findIndex(one => one.id === id)
        if (at < 0) return
        files = files.filter(one => one.id !== id); rows.remove(at)
        line = line.filter(one => one !== id)
        if (now === id) now = (files[at] ?? files[at - 1])?.id ?? ""
    }
    function clear(done) {
        const gone = new Set(files.filter(one => working[one.id] === undefined && (!done || one.state === "done")).map(one => one.id))
        for (let n = files.length - 1; n >= 0; n--) if (gone.has(files[n].id)) rows.remove(n)
        files = files.filter(one => !gone.has(one.id))
        if (!byId[now]) now = files[0]?.id ?? ""
    }

    // ---- Covers, one after another
    property var faces: ({})
    property var wanted: []
    property bool drawing: false
    function face(id) {
        const one = byId[id]
        if (!one || one.error) return ""
        if (faces[one.path] === undefined && !wanted.includes(one.path)) { wanted.push(one.path); Qt.callLater(draw) }
        return faces[one.path] ?? ""
    }
    function draw() {
        if (drawing || !wanted.length) return
        const path = wanted.pop()
        drawing = true
        Core.call("convertCover", { path: path }, file => { drawing = false; const next = Object.assign({}, faces); next[path] = file ? String(System.address(file)) : ""; faces = next; draw() })
    }

    // ---- What they become. Each kind has a choice of its own.
    property var choices: { const kept = Store.get("morph") ?? {}, out = {}; for (const one of Sums.KINDS) out[one[0]] = Sums.agreed(one[0], kept[one[0]] ?? {}); return out }
    readonly property var choice: choices[kind]
    property string folder: Store.get("morphFolder") ?? ""
    property var can: null                                      // which codecs the video card can do
    property bool fast: Store.get("morphFast") !== false
    onFastChanged: { Store.set("morphFast", fast); soon.restart() }
    onFolderChanged: { Store.set("morphFolder", folder); retry() }
    function ask() { if (!can) { can = {}; Core.call("convertCan", {}, data => { can = data ?? {} }) } }
    function prefer(part) {
        const next = Object.assign({}, choices); next[kind] = Sums.agreed(kind, Object.assign({}, choice, part)); choices = next; Store.set("morph", choices)
        again()
    }
    function wear(n) { prefer(Sums.ready(kind, n)) }
    /// The recipes of the empty page: a few of every kind, or all of one. Each is a ready choice of the panel with words of its own.
    function recipes(only) {
        const say = {
            video: [["film", qsTr("Видео для всего"), qsTr("MP4, играет везде")], ["speed", qsTr("Видео вдвое легче"), qsTr("H.265, на вид то же самое")], ["phone", qsTr("В чат до 10 МБ"), qsTr("Подберёт качество под размер")], ["card", qsTr("В почту до 25 МБ"), qsTr("Подберёт качество под размер")], ["cut", qsTr("Для монтажа"), qsTr("MOV, ProRes, без потерь на глаз")], ["note", qsTr("Звук из видео"), qsTr("MP3 в высоком качестве")], ["loop", qsTr("GIF из видео"), qsTr("Короткая, без звука")]],
            audio: [["note", qsTr("Музыка для всего"), qsTr("MP3, играет везде")], ["speed", qsTr("Музыка полегче"), qsTr("Opus, меньше места")], ["phone", qsTr("Для iPhone"), qsTr("M4A, родной формат")], ["disc", qsTr("Без потерь"), qsTr("FLAC, как в студии")], ["tone", qsTr("Для записи"), qsTr("WAV, без сжатия")]],
            photo: [["photo", qsTr("Фото для всего"), qsTr("JPG, откроется везде")], ["globe", qsTr("Фото для сайта"), qsTr("WebP, до 1440 точек")], ["speed", qsTr("Самое лёгкое фото"), qsTr("AVIF, меньше всех")], ["tiles", qsTr("Фото без потерь"), qsTr("PNG, точка в точку")]] }
        const row = (kind, n) => ({ kind: kind, n: n, sign: say[kind][n][0], name: say[kind][n][1], note: say[kind][n][2] })
        return only ? say[only].map((one, n) => row(only, n)) : [row("video", 2), row("video", 1), row("video", 5), row("video", 6), row("audio", 0), row("photo", 1)]
    }
    function prepare(kind, n) { const next = Object.assign({}, choices); next[kind] = Sums.ready(kind, n); choices = next; Store.set("morph", choices) }
    // What was made here last: { file, spot, name, kind, before, after, at }.
    property var made: Array.from(Store.get("morphMade") ?? [])
    function remember(one, file, bytes) {
        const spot = Vaults.place(file), row = { file: file, spot: spot, name: file.split(/[\\/]/).pop(), kind: Sums.isSound(choiceOf(one).format) ? "audio" : one.kind, before: one.bytes, after: bytes, at: Date.now() }
        made = [row].concat(made.filter(it => it.spot !== spot)).slice(0, 24); Store.set("morphMade", made)
    }
    /// What had been done or had failed can be done once more, now that the choice is another.
    function again() { if (files.some(one => one.kind === kind && (one.state === "done" || one.state === "bad" && !one.error))) files = files.map(one => one.kind === kind && !one.error && working[one.id] === undefined ? Object.assign({}, one, { state: "wait", trouble: "" }) : one) }
    function choiceOf(one) { return choices[one.kind] ?? choice }
    function wrong(one) { return one.kind in counts ? Sums.wrong(one, choiceOf(one)) : Sums.trouble(one.error) }
    function own(id, part) { change(id, { own: Object.assign({}, byId[id].own ?? {}, part) }); again() }

    // ---- The try: how it will look and what it will take
    property var tries: ({})                                    // by what was asked: { bytes, before, after, second }
    property bool trying: false
    property real second: -1                                    // the moment that is looked at
    property string tried: ""                                   // what runs now
    readonly property string mark: file && !file.error ? Sums.mark(file, choice, fast) : ""
    readonly property var probe: tries[mark] ?? null
    readonly property bool seen: Ui.section === "convert"
    onMarkChanged: { second = -1; soon.restart() }
    onSeenChanged: if (seen) soon.restart()
    Timer { id: soon; interval: 380; onTriggered: root.taste() }
    function glance(at) { second = at; soon.restart() }
    function taste() {
        if (!seen || !file || !mark || busy || choice.copy || wrong(file)) { if (trying) { Core.call("convertStop", { id: "try" }); trying = false; tried = "" } return }
        if (probe && (second < 0 || Math.abs((probe.second ?? second) - second) < 0.05)) return
        const mine = mark + "@" + second, asked = mark
        if (tried === mine) return
        tried = mine; trying = true
        const args = { job: Sums.jobOf(file, choice, folder, fast) }
        if (second >= 0) args.second = second
        if (second >= 0 && probe?.bytes) args.brief = true
        Core.call("convertTry", args, (data, error) => {
            if (tried !== mine) return
            tried = ""; trying = false
            if (!data) { if (!/stopped/.test(error)) { const next = Object.assign({}, tries); next[asked] = { bytes: 0, trouble: Sums.trouble(error) }; tries = next } return }
            const next = Object.assign({}, tries), old = Object.keys(next), bytes = args.brief ? next[asked]?.bytes ?? data.bytes : data.bytes
            // The helper keeps only the last few pictures.
            for (const name of old) if (next[name].before && old.indexOf(name) < old.length - 2) next[name] = Object.assign({}, next[name], { before: "", after: "" })
            delete next[asked]
            next[asked] = { bytes: bytes, before: data.before ? String(System.address(data.before)) : "", after: data.after ? String(System.address(data.after)) : "", second: data.second ?? -1 }
            tries = next
            learn(byId[now], asked, bytes)
        })
    }
    // What a try says about one file tells something about the others with the same choice.
    property var lessons: ({})
    function learn(one, asked, bytes) { if (!one || !bytes || asked !== mark) return; const next = Object.assign({}, lessons); next[one.kind] = { choice: JSON.stringify([choiceOf(one), fast]), known: [bytes, Sums.guess(one, choiceOf(one))] }; lessons = next }
    function expected(one) {
        if (one.error) return 0
        const exact = tries[Sums.mark(one, choiceOf(one), fast)]
        if (exact?.bytes) return exact.bytes
        const lesson = lessons[one.kind]
        return Sums.guess(one, choiceOf(one), lesson?.choice === JSON.stringify([choiceOf(one), fast]) ? lesson.known : null)
    }

    // ---- The work: one film at a time, songs and photos by three
    property var line: []
    property var working: ({})                                  // id -> how far
    readonly property bool busy: line.length > 0 || Object.keys(working).length > 0
    property int asked: 0
    property int finished: 0
    property int failed: 0
    property var born: []
    property real since: 0
    readonly property real part: { let sum = finished; for (const id in working) sum += working[id]; return asked ? Math.min(1, sum / asked) : 0 }
    readonly property var todo: files.filter(one => (!only || one.kind === only) && one.state === "wait" && !wrong(one))
    readonly property var broken: files.filter(one => (!only || one.kind === only) && one.state === "bad" && !one.error)
    function retry() { if (broken.length) files = files.map(one => one.state === "bad" && !one.error ? Object.assign({}, one, { state: "wait", trouble: "" }) : one) }
    readonly property var sums: { let before = 0, after = 0; for (const one of todo) { before += one.bytes; after += expected(one) } return { before: before, after: after } }
    onPartChanged: if (busy) System.progress(Math.max(0.02, part))
    onBusyChanged: if (!busy) { System.progress(-1); if (asked) Qt.callLater(end) }
    function start() {
        if (busy) return
        if (!todo.length) retry()
        if (!todo.length) return
        if (trying) { Core.call("convertStop", { id: "try" }); trying = false; tried = "" }
        asked = todo.length; finished = failed = 0; born = []; since = Date.now()
        const all = todo.map(one => one.id); line = all
        pump()
    }
    function pump() {
        const running = Object.keys(working), films = running.filter(id => heavy(id)).length
        let room = 3 - running.length
        for (const id of line.slice()) {
            if (room <= 0) break
            if (heavy(id) ? running.length > 0 || films > 0 : films > 0) break
            room--; running.push(id)
            // First at work, then out of the line: in between it would look as if all were done.
            go(id); line = line.filter(one => one !== id)
            if (heavy(id)) break
        }
    }
    function heavy(id) { const one = byId[id]; return !!one && one.kind === "video" && !Sums.isSound(choices.video.format) }
    function mind(id, part) { const next = Object.assign({}, working); if (part === undefined) delete next[id]; else next[id] = part; working = next }
    function go(id) {
        const one = byId[id]
        mind(id, 0); change(id, { state: "run", trouble: "" })
        Core.call("convertMake", { id: id, job: Sums.jobOf(one, choiceOf(one), folder, fast) }, (data, error) => {
            const stopped = !data && /was stopped/.test(error)
            if (data) { born = born.concat([data.file]); change(id, { state: "done", made: data.file, size: data.bytes }); remember(one, data.file, data.bytes) }
            else { if (!stopped) failed++; change(id, { state: stopped ? "wait" : "bad", trouble: stopped ? "" : Sums.trouble(error) }) }
            finished++; mind(id); pump()
        })
    }
    function halt(id) { Core.call("convertStop", { id: id }) }
    function stop() { asked -= line.length; line = []; Core.call("convertStop", { id: "" }) }
    function end() {
        if (busy) return
        const made = born.length
        asked = 0
        if (made || failed) Music.said(failed ? made ? qsTr("Готово: ") + made + qsTr(", не вышло: ") + failed : qsTr("Не получилось: ") + failed : made === 1 ? qsTr("Готово: ") + born[0].split(/[\\/]/).pop() : qsTr("Готово: ") + Ui.plural(made, qsTr("файл"), qsTr("файла"), qsTr("файлов")))
        if (made) Core.call("shelfAdd", { paths: born }, () => { if (Vault.opened) Vault.read() })
        soon.restart()
    }
    Connections { target: Core; function onEvent(name, data) { if (name === "convert-part" && root.working[data.id] !== undefined) root.mind(data.id, data.part) } }
    function open() { ask() }
}
