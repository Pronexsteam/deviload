pragma Singleton
import QtQuick
import "stats.mjs" as Stats
import "fast.mjs" as Fast
// Artists the listener follows, and what they have released lately. Their pages are read twice a day at most,
// one at a time; the first reading only learns what is already there.
Item {
    id: root
    property var artists: Array.from(Store.get("follows") ?? [])       // { id, kind, title, image, subtitle }
    property var fresh: Array.from(Store.get("releases") ?? [])        // albums and singles of this year and the last
    property var seen: new Fast.Set(Store.get("releasesSeen") ?? [])
    property bool reading: false
    property bool refused: false      // the last reading did not get through
    readonly property var ids: new Fast.Set(artists.map(one => one.id))
    // Those often listened to count too, without being followed: only their new things and their neighbours are shown.
    property var near: Array.from(Store.get("artistsNear") ?? [])     // artists like them
    property var known_: Store.get("artistIds") ?? {}                  // name -> id
    function often() { const names = Stats.recap(Music.history, 90).artists.slice(0, 14).map(one => one.name), mine = new Fast.Set(artists.map(one => one.title.toLowerCase())); return names.filter(name => name && !mine.has(name.toLowerCase())).slice(0, 12) }
    function follows(id) { return ids.has(id) }
    function turn(artist) {
        const was = follows(artist.id)
        artists = was ? artists.filter(one => one.id !== artist.id) : [{ id: artist.id, kind: "artist", title: artist.title, image: artist.image ?? "", subtitle: qsTr("Исполнитель") }].concat(artists)
        Store.set("follows", artists)
        if (was) { fresh = fresh.filter(one => one.by !== artist.id); Store.set("releases", fresh) } else read(true)
        Music.said(was ? qsTr("Больше не слежу: ") + artist.title : qsTr("Скажу, когда выйдет новое: ") + artist.title)
    }
    function year(item) { const all = String(item.subtitle ?? "").match(/\b(19|20)\d{2}\b/g); return all ? Number(all[all.length - 1]) : 0 }
    function read(quiet) {
        const others = often()
        if (reading || !artists.length && !others.length) return
        reading = true
        const all = artists.slice(0, 40).concat(others.map(name => ({ id: known_[name] ?? "", title: name, often: true }))), found = [], news = [], beside = new Fast.Map(), early = !fresh.length; let failed = 0, hands = 2, told = 0
        // Two at a time, each with its own breath between the questions.
        const next = pause => {
            const one = all.shift()
            if (!one) { if (!--hands) done(); return }
            // A name out of the history first has to be found; only the very same name is taken.
            if (!one.id) return Core.call("catalog", { kind: "search", value: one.title, params: "", filter: "artists", language: Ui.language, continuation: "" }, (data, error) => {
                // Refused once, it will be refused again: the names not yet known wait for another time.
                if (!data) { failed++; if (/declined|limiting/i.test(error ?? "")) for (let n = all.length - 1; n >= 0; n--) if (!all[n].id) all.splice(n, 1) }
                const same = Array.from(data?.sections ?? []).reduce((all, section) => all.concat(Array.from(section.items)), []).find(item => item.kind === "artist" && item.title.toLowerCase() === one.title.toLowerCase())
                if (same) { known_[one.title] = same.id; all.unshift(Object.assign({}, one, { id: same.id })) }
                pause.then = () => next(pause); pause.restart()
            })
            Core.call("catalog", { kind: "browse", value: one.id, params: "", filter: "all", language: Ui.language, continuation: "" }, data => {
                if (!data) failed++
                const known = fresh.some(item => item.by === one.id) || seen.has(one.id), least = new Date().getFullYear() - 1
                for (const section of data?.sections ?? []) for (const item of section.items) if (item.kind === "artist" && item.id !== one.id) { const had = beside.get(item.id); if (had) had.hits++; else beside.set(item.id, { item: item, hits: 1 }) }
                let place = 0
                for (const section of data?.sections ?? []) for (const item of section.items) if (item.kind === "album" && year(item) >= least && !found.some(had => had.id === item.id)) {
                    const row = { id: item.id, kind: "album", title: item.title, subtitle: one.title + " · " + item.subtitle, image: item.image, year: year(item), by: one.id, artist: one.title, often: !!one.often, place: place++ }
                    found.push(row); if (known && !one.often && !seen.has(item.id)) news.push(row)
                    seen.add(item.id)
                }
                if (data) seen.add(one.id); else found.push(...fresh.filter(item => item.by === one.id))
                // The very first time there is nothing to look at meanwhile: the first finds are shown at once.
                if (early && !told && found.length > 5) { told = 1; fresh = order(found) }
                pause.then = () => next(pause); pause.restart()
            })
        }
        const done = () => {
            refused = failed > 0
            // This year first, and of each artist the latest before the second latest.
            fresh = order(found); Store.set("artistIds", known_)
            const heard = new Fast.Set(Stats.recap(Music.history, 36500).artists.map(one => one.name.toLowerCase()))
            if (beside.size) { near = Array.from(beside.values()).filter(one => !follows(one.item.id) && !heard.has(one.item.title.toLowerCase())).sort((a, b) => b.hits - a.hits).slice(0, 24).map(one => ({ id: one.item.id, kind: "artist", title: one.item.title, image: one.item.image, subtitle: qsTr("Исполнитель") })); Store.set("artistsNear", near) }
            Store.set("releases", fresh); Store.set("releasesSeen", Array.from(seen).slice(-3000))
            if (!failed) Store.set("releasesAt", Date.now())
            reading = false
            if (news.length) Music.said(news.length === 1 ? qsTr("Новый релиз: ") + news[0].artist + ", «" + news[0].title + "»" : qsTr("Новых релизов у ваших артистов: ") + news.length)
        }
        next(pause); next(rest)
    }
    function order(all) { return all.slice().sort((a, b) => b.year - a.year || a.place - b.place).slice(0, 60) }
    Timer { id: pause; property var then; interval: 250; onTriggered: then() }
    Timer { id: rest; property var then; interval: 250; onTriggered: then() }
    Timer { interval: 1800000; repeat: true; running: true; onTriggered: root.due() }
    Timer { interval: 9000; running: true; onTriggered: root.due() }
    function due() { if (Date.now() - (Store.get("releasesAt") ?? 0) > 43200000) read() }

    // ---- What the whole world knows, by genre. Each shelf grows out of one song everybody has heard, not out of a
    // country's chart.
    readonly property var hits: [[qsTr("Мировой поп"), "J7p4bzqLvCw"], [qsTr("Рок"), "BSTsnWoslP4"], [qsTr("Хип-хоп"), "zlJ0Aj9y67c"], [qsTr("Электроника"), "xAgv1mAyxr8"], [qsTr("Альтернатива"), "9RfVp-GhKfs"], [qsTr("Диско и фанк"), "4D7u5KF7SP8"], [qsTr("Метал"), "CHIWNDAwTqQ"], [qsTr("R&B и соул"), "VqQeT7wKqvs"], [qsTr("Инди"), "pqrUQrAcfo4"], ["K-pop", "HaEYUJ2aRHs"], [qsTr("Джаз"), "ryA6eHZNnXY"], [qsTr("Новая классика"), "2MHsDNV9lgY"]]
    /// Reads the first `count` of them, four at a time, and tells twice: when the first three stand, and at the end.
    function world(count, tell) {
        const out = [], left = hits.slice(0, count).map((one, n) => ({ name: one[0], id: one[1], n: n })); let open = left.length, told = false
        const next = () => { const one = left.shift(); if (!one) return
            Ui.ask("catalog", { kind: "radio", value: one.id, language: Ui.language }, data => { const items = Music.songsOf(data?.sections?.[0]?.items).filter(Music.welcome).slice(0, 24); if (items.length > 3) out[one.n] = { title: one.name, items: items }; open--; const lead = !told && out[0] && out[1] && out[2]; if (lead || !open) { told = true; tell(out.filter(each => each), !open) } next() }) }
        next(); next(); next(); next()
    }

    // ---- Artists known to publish music made by AI: left out of what is offered, never out of the search.
    property bool human: Store.get("human") === true
    property bool asking: false
    property var made: new Fast.Set(Store.get("madeByAi") ?? [])
    function filter() {
        if (human) { human = false; Store.set("human", false); return }
        human = true; Store.set("human", true); list()
    }
    function list() {
        asking = true
        Core.call("aiArtists", {}, names => {
            asking = false
            if (names) { made = new Fast.Set(Array.from(names).map(name => name.toLowerCase())); Store.set("madeByAi", Array.from(made)); Store.set("madeAt", Date.now()) }
            else if (!made.size) { human = false; Store.set("human", false); Music.said(qsTr("Список не скачался. Попробуйте позже")) }
        })
    }
    function byMachine(item) { return human && Array.from(item.artists ?? []).some(name => made.has(name.toLowerCase())) }
    Component.onCompleted: if (human && Date.now() - (Store.get("madeAt") ?? 0) > 7 * 86400000) Qt.callLater(list)
}
