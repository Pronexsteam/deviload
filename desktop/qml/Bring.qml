pragma Singleton
import QtQuick
import "bring.mjs" as Sums
import "fast.mjs" as Fast
// The listener's own YouTube and Spotify: signing in on the site's page in a window of its own, reading what is kept
// there, and carrying it here. Nothing changes in those accounts, and no password passes through the player.
Item {
    id: root
    readonly property var names: ({ youtube: "YouTube", spotify: "Spotify" })
    property var own: ({ youtube: "", spotify: "" })     // "own": signed in here, "deviload": the sign-in Deviload keeps
    readonly property bool both: !!own.youtube && !!own.spotify
    property string opening: ""                          // whose window is open now
    property string reading: ""                          // whose library is being read
    property string trouble: ""
    property var shelf: null                             // { service, lists: [{ key, name, songs, image }], warnings }
    property var picks: ({})
    readonly property int picked: { let n = 0; for (const list of shelf?.lists ?? []) if (picks[list.key]) n += list.songs.length; return n }
    Component.onCompleted: Core.call("accountStatus", {}, data => { if (data) root.know(data) })
    function know(data) { own = { youtube: String(data.youtube ?? ""), spotify: String(data.spotify ?? "") } }

    // ---- Signing in and out
    function enter(service) {
        Ui.open("bring"); trouble = ""
        if (own[service]) return read(service)
        if (opening === service) return
        opening = service
        Core.call("accountOpen", { service: service }, (data, error) => {
            if (opening === service) opening = ""
            if (!data) { trouble = qsTr("Не удалось открыть окно входа. Попробуйте ещё раз"); return }
            const before = own[service]; know(data)
            if (own[service] && !before) { Music.said(names[service] + qsTr(" подключён")); read(service) }
        })
    }
    /// Signs in without leaving what is on the screen, and goes on with it.
    function admit(service, then) {
        if (opening === service) return
        opening = service
        Core.call("accountOpen", { service: service }, (data, error) => {
            if (opening === service) opening = ""
            if (!data) return Music.said(qsTr("Не удалось открыть окно входа. Попробуйте ещё раз"))
            const before = own[service]; know(data)
            if (own[service]) { if (!before) Music.said(names[service] + qsTr(" подключён")); then() }
        })
    }
    function cancel() { opening = ""; Core.call("accountClose", {}, data => { if (data) root.know(data) }) }
    function leave(service) {
        Core.call("accountLeave", { service: service }, (data, error) => {
            if (!data) return Music.said(qsTr("Не получилось выйти. Закройте окно входа и попробуйте снова"))
            know(data); if (shelf?.service === service && !running) shelf = null
            Music.said(own[service] ? qsTr("Вы вышли здесь. Вход самого Deviload остался") : qsTr("Вы вышли из ") + names[service])
        })
    }

    // ---- What is kept there
    function read(service) {
        if (reading || running) return
        reading = service; trouble = ""; shelf = null
        Core.call("accountLibrary", { service: service }, (data, error) => {
            reading = ""
            if (!data) { trouble = /Sign in|sign in/.test(error) ? qsTr("Вход устарел. Выйдите и войдите ещё раз") : /limit|429/i.test(error) ? names[service] + qsTr(" просит подождать. Попробуйте через несколько минут") : qsTr("Не получилось прочитать библиотеку. Попробуйте ещё раз"); Core.call("accountStatus", {}, now => { if (now) root.know(now) }); return }
            unpack(service, data)
        })
    }
    function unpack(service, data) {
        const all = Array.from(data.entries ?? []), by = new Fast.Map(all.map(one => [one.key, one])), lists = []
        const liked = all.filter(one => one.liked)
        if (liked.length) lists.push({ key: service + ":liked", name: qsTr("Любимые песни"), songs: liked, liked: true })
        Array.from(data.playlists ?? []).forEach(list => { const songs = Array.from(list.keys ?? []).map(key => by.get(key)).filter(Boolean); if (songs.length) lists.push({ key: service + ":" + list.name, name: list.name, songs: songs }) })
        for (const list of lists) list.image = list.songs.find(one => one.image)?.image ?? ""
        shelf = { service: service, lists: lists, warnings: Array.from(data.warnings ?? []) }
        // Spotify's songs have to be found one by one, so a very large library is not taken whole by itself.
        const many = new Fast.Set(); for (const list of lists) for (const one of list.songs) many.add(one.key)
        const next = {}; for (const list of lists) next[list.key] = service === "youtube" || many.size <= 1500 || !!list.liked || !!memory[list.key]; picks = next
        if (!lists.length) trouble = qsTr("В этой библиотеке пока нет песен")
    }
    function pick(key) { const next = Object.assign({}, picks); next[key] = !next[key]; picks = next }
    function pickAll(on) { const next = {}; for (const list of shelf?.lists ?? []) next[list.key] = on; picks = next }

    // ---- Carrying
    property var memory: Store.get("brought") ?? ({})    // what was carried before: { list, by: { their song: ours } }
    property var refused: Store.get("broughtNo") ?? []   // songs the listener said to leave
    property bool running: false
    property bool over: false                            // the last one is finished and its summary stands
    property int done: 0
    property int total: 0
    property int taken: 0
    property var current: null                           // the song just found
    property var doubts: []                              // [{ want, guess }]
    property var losses: []                              // [want]
    property bool slow: false                            // YouTube asked to wait
    property real began: 0
    readonly property string remains: { const spent = (Date.now() - began) / 1000 + done * 0; if (!running || done < 12 || done === total) return ""; const s = spent / done * (total - done); return s < 60 ? qsTr("меньше минуты") : qsTr("около ") + Math.round(s / 60) + qsTr(" мин") }
    property var job: null
    function start() {
        const lists = (shelf?.lists ?? []).filter(list => picks[list.key]); if (lists.length && !running) carry(lists)
    }
    function carry(lists) {
        const wants = new Fast.Map(), places = new Fast.Map()
        lists.forEach((list, n) => { for (const one of list.songs) { wants.set(one.key, one); if (!places.has(one.key)) places.set(one.key, new Fast.Set()); places.get(one.key).add(n) } })
        job = { lists: lists, places: places, got: new Fast.Map(), left: lists.map(list => new Fast.Set(list.songs.map(one => one.key)).size), queue: Array.from(wants.values()), at: 0, first: "", put: 0, left_out: [] }
        doubts = []; losses = []; current = null; done = 0; taken = 0; total = job.queue.length; running = true; over = false; slow = false; began = Date.now()
        const here = Sums.shelf(Music.liked.concat(Music.history, ...Music.lists.map(list => list.songs)))
        const mine = job, open = [], songs = new Fast.Map(), past = new Fast.Map(), no = new Fast.Set(refused)
        for (const song of Music.liked.concat(...Music.lists.map(list => list.songs))) songs.set(song.id, song)
        for (const list of lists) { const by = memory[list.key]?.by ?? {}; for (const key in by) past.set(key, by[key]) }
        for (const want of job.queue) {
            const direct = /^[\w-]{11}$/.test(want.videoId ?? "") ? { id: want.videoId, kind: "song", title: want.title, artists: Array.from(want.artists ?? []), image: want.image ?? "", duration: Math.round((want.durationMs ?? 0) / 1000) } : songs.get(past.get(want.key)) ?? here(want)
            if (direct) mine.got.set(want.key, direct); else if (no.has(want.key)) mine.left_out.push(want.key); else open.push(want)
        }
        mine.queue = open
        // Those already known are told at once, the others are looked for four at a time.
        const known = Array.from(mine.got.keys()); done = taken = known.length; total -= mine.left_out.length; if (known.length) current = mine.got.get(known[0])
        for (const key of known.concat(mine.left_out)) count(mine, key)
        if (!open.length) return finish(mine)
        for (let n = 0; n < Math.min(4, open.length); n++) next(mine)
    }
    function stop() { if (!job) return; const mine = job; mine.stopped = true; mine.lists.forEach((list, n) => { if (mine.left[n] > 0) put(mine, n) }); finish(mine) }
    function count(mine, key) { for (const n of mine.places.get(key)) if (--mine.left[n] === 0) put(mine, n) }
    function next(mine) {
        if (mine.stopped || mine !== job) return
        const want = mine.queue[mine.at++]; if (want) look(mine, want, "songs", 0)
    }
    function look(mine, want, kind, tries) {
        Core.call("catalog", { kind: "search", value: Sums.query(want), filter: kind, language: Ui.language }, data => {
            if (mine.stopped || mine !== job) return
            if (!data) {
                if (tries < 4) { slow = tries > 0; return void wait(2500 * Math.pow(2.4, tries), () => root.look(mine, want, kind, tries + 1)) }
                losses = losses.concat([want]); return step(mine, want)
            }
            slow = false
            const items = Music.songsOf([].concat(...Array.from(data.sections ?? []).map(section => Array.from(section.items ?? [])))).slice(0, 12), found = Sums.pick(want, items)
            if (found.sure) { mine.got.set(want.key, found.item); taken++; current = found.item; return step(mine, want) }
            if (found.item && (!want.guess || Sums.weigh(want, found.item).score > Sums.weigh(want, want.guess).score)) want.guess = found.item
            // Some songs live only among the videos.
            if (kind === "songs") return look(mine, want, "videos", 0)
            if (want.guess) doubts = doubts.concat([{ want: want, guess: want.guess }]); else losses = losses.concat([want])
            step(mine, want)
        })
    }
    Component { id: pause; Timer { property var run; running: true; onTriggered: { run(); destroy() } } }
    function wait(ms, run) { pause.createObject(root, { interval: ms, run: run }) }
    function step(mine, want) { done++; count(mine, want.key); if (done >= total) finish(mine); else next(mine) }
    /// Writes a list, or renews the one carried before: songs added here by hand stay in it.
    function put(mine, n) {
        const list = mine.lists[n], seen = new Fast.Set(), before = memory[list.key], came = Object.values(before?.by ?? {})
        const songs = list.songs.map(one => mine.got.get(one.key)).filter(song => song && !seen.has(song.id) && seen.add(song.id)).map(Music.plain)
        if (!songs.length) return
        let id = before?.list ?? ""
        if (list.liked) {
            // A song taken out of the favourites here does not come back.
            const past = new Fast.Set(came), fresh = songs.filter(song => !past.has(song.id) && !Music.likedIds.has(song.id)); if (fresh.length) Music.addLiked(fresh)
        } else if (id && Music.lists.some(one => one.id === id)) { Music.lists = Music.lists.map(one => one.id === id ? Object.assign({}, one, { songs: Sums.renew(one.songs, songs, came) }) : one); Store.set("lists", Music.lists) }
        else id = Music.newList(list.name, songs) 
        const by = list.liked ? Object.assign({}, before?.by) : {}; for (const one of list.songs) { const song = mine.got.get(one.key); if (song) by[one.key] = song.id }
        const next = Object.assign({}, memory); next[list.key] = { list: id, by: by }
        memory = next; Store.set("brought", next); mine.put++; if (!mine.first) mine.first = list.liked ? "liked" : id
    }
    function finish(mine) {
        if (mine !== job || !running) return
        running = false; slow = false; over = true
        if (renewing) return renewed(renewing)
        if (Ui.page.name !== "bring") Music.said(qsTr("Перенесено песен: ") + taken + (doubts.length + losses.length ? qsTr(". Не всё нашлось, посмотрите в «Переносе»") : ""))
    }
    /// The listener's word on a song in doubt; no song means leave it.
    function settle(want, song) {
        doubts = doubts.filter(one => one.want !== want); losses = losses.filter(one => one !== want)
        if (!song) { refused = refused.concat([want.key]).slice(-3000); Store.set("broughtNo", refused) }
        if (!song || !job) return
        job.got.set(want.key, song); taken++; for (const n of job.places.get(want.key)) if (job.left[n] === 0 || !running) put(job, n)
    }
    function settleAll() { const all = doubts, mine = job; doubts = []; if (!mine) return; const touched = new Fast.Set(); for (const one of all) { mine.got.set(one.want.key, one.guess); taken++; for (const n of mine.places.get(one.want.key)) touched.add(n) } touched.forEach(n => { if (mine.left[n] === 0 || !root.running) root.put(mine, n) }) }
    function other(want, at) {
        Core.call("catalog", { kind: "search", value: Sums.query(want), filter: "all", language: Ui.language }, data => {
            const seen = new Fast.Set(), items = Music.songsOf([].concat(...Array.from(data?.sections ?? []).map(section => Array.from(section.items ?? [])))).filter(one => !seen.has(one.id) && seen.add(one.id)).slice(0, 8)
            if (!items.length) return Music.said(qsTr("Похожих песен не нашлось"))
            Ui.menu(null, { choices: () => items.map(one => ["note", one.title + " · " + Music.byline(one) + (one.duration ? " · " + Music.clock(one.duration) : ""), () => root.settle(want, one)]) }, at)
        })
    }

    // ---- A playlist here and the one it came from
    readonly property var sources: { const out = {}; for (const key in memory) { const url = memory[key].list ? Sums.address(key) : ""; if (url) out[memory[key].list] = { key: key, url: url } } return out }
    property string renewing: ""                         // the playlist that is being renewed, away from the page of carrying
    property var before: ({})                            // what it was like: { ids, kept }
    onTroubleChanged: if (trouble && renewing) { renewing = ""; Music.said(trouble) }
    function remember(next) { memory = next; Store.set("brought", next) }
    /// Songs that stand here already under their own names: an album or a playlist put into the library from its page.
    function adopt(id, key, songs) { if (memory[key] && Music.lists.some(one => one.id === memory[key].list)) return; const by = {}; for (const song of songs) by[song.id] = song.id; const next = Object.assign({}, memory); next[key] = { list: id, by: by }; remember(next) }
    function untie(id) { const next = Object.assign({}, memory); for (const key in next) if (next[key].list === id && Sums.address(key)) delete next[key]; remember(next) }
    function tie(id, text) {
        const what = Sums.link(text)
        if (!what) { Music.said(qsTr("Нужна ссылка на плейлист YouTube или Spotify")); return false }
        if (running || reading) { Music.said(qsTr("Сначала закончу начатое")); return false }
        untie(id); const next = Object.assign({}, memory); next[what.list ? "list:" + what.list : what.link] = { list: id, by: {} }; remember(next)
        renew(id); return true
    }
    function renew(id) {
        const what = Sums.link(sources[id]?.url), list = Music.lists.find(one => one.id === id)
        if (!what || !list) return
        if (running || reading) return Music.said(qsTr("Сначала закончу начатое"))
        trouble = ""; shelf = null; over = false; renewing = id
        before = { ids: new Fast.Set(list.songs.map(one => one.id)), kept: list.songs.length > 0 && list.songs.every(one => Files.has(one)) }
        fetch(what)
    }
    function renewed(id) {
        renewing = ""; const fresh = (Music.lists.find(one => one.id === id)?.songs ?? []).filter(one => !before.ids.has(one.id)), whole = !doubts.length && !losses.length
        if (whole) { shelf = null; over = false }
        Music.said((fresh.length ? qsTr("Новых песен: ") + fresh.length : qsTr("Всё на месте")) + (whole ? "" : qsTr(". Не всё нашлось, посмотрите в «Переносе»")))
        // A playlist kept for listening without the internet stays whole.
        if (before.kept && fresh.length) Perks.saveAll(fresh)
    }

    // ---- By a link, without signing in
    function link(text) {
        const what = Sums.link(text)
        if (!what) return Music.said(qsTr("Нужна ссылка на плейлист YouTube или Spotify"))
        if (running || reading) return Music.said(qsTr("Сначала закончу начатое"))
        Ui.open("bring"); trouble = ""; shelf = null; over = false; fetch(what)
    }
    function fetch(what) {
        reading = "link"
        if (what.list) return gather(what.list, "", [], "")
        Core.call("playlist", { link: what.link }, (data, error) => {
            reading = ""; const songs = Array.from(data?.entries ?? [])
            if (!songs.length) { trouble = qsTr("Не удалось прочитать этот плейлист. Он открыт для всех, у кого есть ссылка?"); return }
            one(what.link, data.name || qsTr("Плейлист Spotify"), songs, "spotify")
        })
    }
    function one(key, name, songs, service) { shelf = { service: service, single: true, lists: [{ key: key, name: name, songs: songs, image: songs.find(song => song.image)?.image ?? "" }], warnings: [] }; const next = {}; next[key] = true; picks = next; carry(shelf.lists) }
    function gather(id, next, songs, title) {
        Core.call("catalog", { kind: "browse", value: "VL" + id, params: "", filter: "all", language: Ui.language, continuation: next }, data => {
            title = title || data?.title || data?.artwork?.title || qsTr("Плейлист YouTube")
            for (const section of Array.from(data?.sections ?? [])) for (const song of Music.songsOf(section.items)) songs.push({ key: song.id, videoId: song.id, title: song.title, artists: Array.from(song.artists ?? []), image: song.image, durationMs: (song.duration || 0) * 1000 })
            if (data?.continuation && data.continuation !== next && songs.length < 5000) return gather(id, data.continuation, songs, title)
            reading = ""; if (!songs.length) { trouble = qsTr("Не удалось прочитать этот плейлист. Он открыт для всех, у кого есть ссылка?"); return }
            one("list:" + id, title, songs, "youtube")
        })
    }
}
