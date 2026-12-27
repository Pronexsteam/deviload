pragma Singleton
import QtQuick
import "kino.mjs" as Sums
import "fast.mjs" as Fast
// The cinema: what is on, what comes next, and what is worth watching. What was watched stays on this computer.
Item {
    id: root
    // ---- What is kept between days
    property var past: Array.from(Store.get("kinoPast") ?? [])
    property var subs: Array.from(Store.get("kinoSubs") ?? [])
    property var later: Array.from(Store.get("kinoLater") ?? [])
    property var nope: { const kept = Store.get("kinoNope"); return { ids: Array.from(kept?.ids ?? []), channels: Array.from(kept?.channels ?? []), words: Array.from(kept?.words ?? []) } }
    property var shown: Store.get("kinoShown") ?? ({})
    property var asked: Array.from(Store.get("kinoAsked") ?? [])       // what was looked for: [{ text, when }]
    property var themes: Array.from(Store.get("kinoThemes") ?? [])     // the topics chosen by hand
    property bool auto: Store.get("kinoAuto") ?? true
    property bool skips: Store.get("kinoSkips") !== false              // advertising is skipped without asking
    property bool peeks: Store.get("kinoPeeks") ?? true                // pictures come alive under the pointer
    property bool keeps: Store.get("kinoKeeps") ?? true                // what was watched is remembered
    function choose(name, value) { root[name] = value; Store.set({ auto: "kinoAuto", skips: "kinoSkips", peeks: "kinoPeeks", keeps: "kinoKeeps", themes: "kinoThemes" }[name], value) }
    readonly property var begun: Sums.begun(past, Date.now())
    readonly property var watched: { const all = new Fast.Map(); for (const one of past) all.set(one.item.id, { part: one.seconds > 0 ? Math.min(1, one.at / one.seconds) : 0, when: one.when, at: one.at }); return all }
    readonly property var followed: new Fast.Set(subs.map(one => one.id))
    readonly property var saved: new Fast.Set(later.map(one => one.id))
    readonly property var about_: ({ now: Date.now(), watched: watched, shown: shown, nope: nope })
    property var mind: Sums.taste(past, subs, nope, Date.now(), asked)
    onPastChanged: relearn.restart()
    onSubsChanged: relearn.restart()
    onNopeChanged: relearn.restart()
    onAskedChanged: relearn.restart()
    Timer { id: relearn; interval: 60; onTriggered: root.mind = Sums.taste(root.past, root.subs, root.nope, Date.now(), root.asked) }
    function note(text) { if (!keeps) return; asked = Sums.noted(asked, text, Date.now()); Store.set("kinoAsked", asked) }
    function unask(text) {
        const had = asked, id = "q:" + text; asked = text ? asked.filter(one => one.text !== text) : []; Store.set("kinoAsked", asked)
        pool = pool.filter(one => text ? one.id !== id : one.why !== "wish")
        if (!text) Music.undo(qsTr("История поиска очищена"), () => { asked = had; Store.set("kinoAsked", had) })
    }
    /// What the row of topics begins with: the last searches and the channels watched the most.
    readonly property var leads: {
        const names = new Fast.Map(); for (const one of past) if (one.item.channelId && one.item.channel) names.set(one.item.channelId, one.item.channel)
        const best = Array.from(names.keys()).map(id => ({ id: id, text: names.get(id), worth: mind.channels.get(id) ?? 0 })).filter(one => one.worth > 0.3).sort((a, b) => b.worth - a.worth).slice(0, 3)
        return asked.slice(0, 3).map(one => ({ id: "", text: one.text })).concat(best)
    }

    function follow(channel) {
        const was = followed.has(channel.id)
        subs = was ? subs.filter(one => one.id !== channel.id) : [{ id: channel.id, title: channel.title, image: channel.image ?? "" }].concat(subs)
        Store.set("kinoSubs", subs); stale = true
        if (was) news = news.filter(one => one.channelId !== channel.id); else readNews(true)
        Music.said(was ? qsTr("Больше не слежу: ") + channel.title : qsTr("Новые видео будут на витрине: ") + channel.title)
    }
    function keepLater(item) {
        const was = saved.has(item.id)
        later = was ? later.filter(one => one.id !== item.id) : [plain(item)].concat(later).slice(0, 500)
        Store.set("kinoLater", later); Music.said(was ? qsTr("Убрано из отложенных") : qsTr("Отложено"))
        if (page.name === "later") fill(later, "")
    }
    function plain(item) { return { kind: item.kind ?? "video", id: item.id, title: item.title, channel: item.channel ?? "", channelId: item.channelId ?? "", face: item.face ?? "", seconds: item.seconds ?? 0, live: !!item.live, image: item.image || ((item.kind ?? "video") === "video" ? "https://i.ytimg.com/vi/" + item.id + "/mqdefault.jpg" : ""), views: item.views ?? "", when: "" } }
    function refuse(item, whole) {
        const next = { ids: nope.ids.concat(whole ? [] : [item.id]).slice(-800), channels: nope.channels.concat(whole && item.channelId ? [item.channelId] : []), words: nope.words }, before = nope, had = advised, had_ = items
        nope = next; Store.set("kinoNope", next)
        const stays = one => whole ? one.channelId !== item.channelId : one.id !== item.id
        advised = advised.filter(stays); if (page.name === "home") fill(rest(), "")
        Music.undo(whole ? qsTr("Канал больше не предложу: ") + item.channel : qsTr("Больше не предложу"), () => { nope = before; Store.set("kinoNope", before); advised = had; if (page.name === "home") fill(rest(), "") })
    }
    function forget(id) { const had = past; past = id ? past.filter(one => one.item.id !== id) : []; Store.set("kinoPast", past); if (page.name === "past") fill(past.map(one => one.item), ""); Music.undo(id ? qsTr("Убрано из истории") : qsTr("История просмотров очищена"), () => { past = had; Store.set("kinoPast", had); if (page.name === "past") fill(had.map(one => one.item), "") }) }
    // Begun but not wanted any more: it leaves the shelf and stays in the history.
    function leave(id) { past = past.map(one => one.item.id === id ? Object.assign({}, one, { left: true }) : one); Store.set("kinoPast", past) }

    // ---- The storefront
    property bool opened: false
    property bool stale: true
    property real readAt: Store.get("kinoReadAt") ?? 0
    property var advised: Array.from(Store.get("kinoAdvised") ?? []).filter(one => !Sums.cheap(one))
    property var news: Array.from(Store.get("kinoNews") ?? [])
    property bool reading: false
    property string failed: ""
    function open() {
        if (!opened) { opened = true; Vault.open(); fill(rest(), "") }
        settle()
        // What was watched and looked for speaks without asking anybody, so YouTube is asked anew no more than once an hour.
        if (!advised.length || stale || Date.now() - readAt > 3600000) { if (!advised.length || Date.now() > quietTill) refresh() }
    }
    /// The seven on the big screen: begun ones, new ones, then advice.
    readonly property var stars: {
        const out = [], met = new Fast.Set(), put = (item, why) => { if (item && !met.has(item.id) && out.length < 7) { met.add(item.id); out.push(Object.assign({}, item, { reason: why })) } }
        begun.slice(0, 2).forEach(one => put(one.item, qsTr("Остановились на ") + Sums.clock(one.at)))
        news.slice(0, 2).forEach(one => put(one, qsTr("Новое на вашем канале")))
        advised.slice(0, 7).forEach(one => put(one, one.reason))
        return out
    }
    function rest() { const top = new Fast.Set(stars.map(one => one.id)); return advised.filter(one => !top.has(one.id)) }
    property int turn: 0
    property var pool: []             // where the advice came from, to go on from
    property bool asked_: false       // the sources were read since the start; before it only the last storefront is known
    property bool high: true          // the wall stands at its top
    property bool waiting: false      // something new is known, and the wall does not show it yet
    /// The storefront anew from all that is known.
    function lay() {
        waiting = false
        advised = Sums.advise(pool.concat(newsSource(), asked_ ? [] : [{ items: advised, worth: 1, why: "kept", title: "", id: "kept" }]), mind, about_, 48)
        Store.set("kinoAdvised", advised)
        if (page.name === "home") fill(rest(), pool.some(one => one.more) ? "go" : "")
    }
    /// Only while nobody looks down the wall: it does not change under the eyes.
    function settle() { if (waiting && !settling.running && (page.name !== "home" || high)) settling.start() }
    Timer { id: settling; interval: 120; onTriggered: if (root.waiting) root.lay() }       // the taste is counted first
    onBigChanged: if (!big) settle()
    /// One more source, in place of what it said before.
    function learn(source) { pool = [Object.assign({ topic: false, at: Date.now() }, source)].concat(pool.filter(one => one.id !== source.id)).slice(0, 16); waiting = true }
    property var near: null           // { id, title, items, more }: what lies near the film that is on
    /// A film that was watched speaks at once: its neighbours are known, nobody has to be asked for them.
    function speak() { const one = near && past.find(one => one.item.id === near.id), worth = one ? Sums.liking(one) : 0; if (worth > 0.12) learn({ items: near.items, film: near, worth: worth, why: "like", title: near.title, id: near.id, more: near.more }) }
    /// Asks many things, a few at a time, and gathers whatever has come.
    property real quietTill: 0
    property real newsAt: 0
    function gather(asks, together, done) {
        const out = []; let next = 0, left = asks.length
        if (!left) return done(out)
        // Asked to wait, it waits: the rest is not even asked, and nothing by itself for a quarter of an hour.
        const one = () => { if (next >= asks.length) return; if (Date.now() < quietTill) { left -= asks.length - next; next = asks.length; if (left <= 0) done(out); return }
            const n = next++, ask = asks[n]; Ui.ask(ask.command, ask.args, (data, error) => { if (!data && /limiting/i.test(error ?? "")) quietTill = Date.now() + 900000; if (data) out.push({ ask: ask, data: data }); if (!--left) done(out); else one() }) }
        for (let n = 0; n < Math.min(together, asks.length); n++) one()
    }
    function refresh(whole) {
        if (!reading && Date.now() >= quietTill - 870000) quietTill = 0
        const mine = ++turn, now = Date.now()
        reading = true; failed = ""; stale = false
        readNews(false)
        const seeds = Sums.seeds(past, now, 7), wishes = Sums.wishes(asked, now, 3), wanted_ = new Fast.Set(seeds.map(one => one.id).concat(wishes.map(one => "q:" + one.text)))
        const kept = whole ? [] : pool.filter(one => !one.topic && wanted_.has(one.id) && now - one.at < 3 * 3600000), had = new Fast.Set(kept.map(one => one.id))
        const asks = seeds.filter(seed => !had.has(seed.id)).map(seed => ({ command: "cinemaAbout", args: { id: seed.id, language: Sums.tongue(seed.title) }, seed: seed }))
        for (const one of wishes) if (!had.has("q:" + one.text)) asks.push({ command: "cinemaSearch", args: { query: one.text, kind: "", language: Ui.language }, seed: { id: "q:" + one.text, title: one.text, worth: one.worth }, wish: true })
        // Without a past the topics speak; with one they only add a little of their own.
        const day = Math.floor(now / 86400000), own = themes.length ? Sums.TOPICS.filter(one => themes.includes(one[0])) : Sums.TOPICS
        const wanted = Math.max(themes.length ? 2 : 1, 6 - seeds.length - wishes.length)
        // Nobody has watched anything here yet, but the music is known: its artists on the stage come first.
        if (!themes.length) singers().slice(0, seeds.length ? 1 : 2).forEach(name => asks.push({ command: "cinemaSearch", args: { query: name + " live", kind: "", language: Ui.language }, seed: { id: "a:" + name, title: qsTr("Вы слушаете: ") + name, worth: 0.85 }, topic: true, singer: name }))
        for (let n = 0; n < Math.min(own.length, wanted); n++) { const topic = own[(day + n) % own.length], by = Sums.maker(topic[0], day); asks.push({ command: "cinemaSearch", args: { query: by || topic[1], kind: "", language: Ui.language }, by: by, seed: { id: "t:" + topic[0], title: topic[0], worth: themes.includes(topic[0]) ? 1 : 0.7 }, topic: true }) }
        gather(asks, 4, found => {
            if (mine !== turn) return
            reading = false
            if (!found.length && !kept.length) { failed = Date.now() < quietTill ? qsTr("YouTube просит подождать. Попробуйте позже") : qsTr("YouTube не отвечает. Проверьте интернет"); return }
            tire()
            pool = kept.concat(found.map(one => ({ at: now, items: one.ask.wish ? Sums.near({ title: one.ask.args.query }, Array.from(one.data.items), followed) : one.ask.topic ? Sums.near({ title: one.ask.args.query }, Sums.made(Array.from(one.data.items), one.ask.singer || one.ask.by), followed) : Sums.near(one.ask.seed, Array.from(one.data.related), followed), film: one.ask.seed, worth: one.ask.seed.worth, why: one.ask.topic ? "topic" : one.ask.wish ? "wish" : "like", title: one.ask.seed.title, id: one.ask.seed.id, more: one.data.more ?? "", topic: !!one.ask.topic })))
            asked_ = true; readAt = now; Store.set("kinoReadAt", now); waiting = true
            if (whole || !items.length || !advised.length || page.name !== "home" || high) lay()
        })
    }
    /// The artists listened to the most of late.
    function singers() {
        const count = new Fast.Map(); Music.liked.slice(0, 200).concat(Music.history.slice(0, 200)).forEach(song => { const name = Array.from(song?.artists ?? [])[0]; if (name) count.set(name, (count.get(name) ?? 0) + 1) })
        return Array.from(count).filter(one => one[1] > 2).sort((a, b) => b[1] - a[1]).map(one => one[0])
    }
    function newsSource() { return news.length ? [{ items: news, worth: 1, why: "sub", title: "", id: "subs" }] : [] }
    // What stood in front all this time and was not opened gets tired.
    function tire() { if (!advised.length || !seenHome) return; const next = Object.assign({}, shown); for (const one of advised.slice(0, 12)) if (!watched.has(one.id)) next[one.id] = (next[one.id] ?? 0) + 1; const keys = Object.keys(next); if (keys.length > 600) for (const key of keys.slice(0, 200)) delete next[key]; shown = next; seenHome = false; Store.set("kinoShown", next) }
    property bool seenHome: false
    property bool newsing: false
    function readNews(force) {
        if (newsing || !subs.length || !force && Date.now() - newsAt < 2 * 3600000) return
        newsing = true; newsAt = Date.now()
        gather(subs.slice(0, 40).map(one => ({ command: "cinemaChannel", args: { id: one.id, tab: "", language: Ui.language } })), 4, found => {
            newsing = false; if (!found.length) return
            news = Sums.fresh(found.map(one => Array.from(one.data.items)), 21, 30).filter(one => !(watched.get(one.id)?.part > 0.6)); Store.set("kinoNews", news)
        })
    }
    /// The end of the advice is near: the neighbours of the same films go on.
    function further() {
        const from = pool.filter(one => one.more).slice(0, 5)
        if (busy || !from.length) { more = ""; return }
        busy = true; const mine = turn
        gather(from.map(one => ({ command: one.topic || one.why === "wish" ? "cinemaSearch" : "cinemaAbout", args: { id: one.id, more: one.more, language: one.topic || one.why === "wish" ? Ui.language : Sums.tongue(one.title) }, source: one })), 5, found => {
            busy = false; if (mine !== turn) return
            for (const one of from) one.more = ""
            const next = found.map(one => { one.ask.source.more = one.data.more ?? ""; return Object.assign({}, one.ask.source, { items: Sums.near(one.ask.source.film ?? { title: one.ask.source.title }, Array.from(one.data.items ?? one.data.related ?? []), followed) }) })
            const known = new Fast.Set(advised.map(one => one.id)), fresh_ = Sums.advise(next, mind, about_, 40).filter(one => !known.has(one.id))
            advised = advised.concat(fresh_)
            if (page.name === "home") { append(fresh_); more = pool.some(one => one.more) ? "go" : "" }
        })
    }

    // ---- Pages: home, search, channel, list, later, past
    property var page: ({ name: "home" })
    property var trail: []
    property var items: []            // what the wall shows
    property alias rows: rows
    ListModel { id: rows }
    property string more: ""
    property bool busy: false
    property string trouble: ""
    property var head: null           // what is known about a channel or a list
    property int step: 0
    signal turned()
    /// On a channel's own page its videos come without the channel's name.
    function owned(list) { return page.name !== "channel" || !head?.id ? Array.from(list) : Array.from(list).map(one => one.kind === "channel" || one.channelId ? one : Object.assign({}, one, { channel: one.channel || head.title, channelId: head.id, face: one.face || head.face })) }
    function fill(list, token) { items = owned(list); rows.clear(); if (items.length) rows.append(items.map((one, n) => ({ n: n }))); more = token }
    function append(list) { const from = items.length, known = new Fast.Set(items.map(one => one.kind + one.id)), add = owned(list).filter(one => !known.has(one.kind + one.id)); if (!add.length) return; items = items.concat(add); rows.append(add.map((one, n) => ({ n: from + n }))) }
    function go(next, back) {
        if (next.name === "home" && waiting) { settling.stop(); lay() }
        if (!back && page.name !== next.name) trail = trail.concat([page]).slice(-20); else if (!back && page.name === next.name && JSON.stringify(page) !== JSON.stringify(next)) trail = trail.concat([page]).slice(-20)
        page = next; read(); turned()
    }
    function back() { if (!trail.length) return page.name === "home" ? undefined : go({ name: "home" }, true); const last = trail[trail.length - 1]; trail = trail.slice(0, -1); go(last, true) }
    function home() { trail = []; go({ name: "home" }, true) }
    function ask() {
        return page.name === "search" ? ["cinemaSearch", { query: page.text, kind: page.kind ?? "", language: Ui.language }] : page.name === "channel" ? ["cinemaChannel", { id: page.id, tab: page.tab ?? "", find: page.find ?? "", order: page.order ?? 0, chip: head?.orders?.[page.order ?? 0]?.more ?? "", language: Ui.language }] : page.name === "list" ? ["cinemaList", { id: page.id, language: Ui.language }] : null
    }
    /// The same channel seen another way: a part of it, an order, or what is looked for inside it.
    function within(part) { const next = Object.assign({}, page, { tab: "", order: 0, find: "" }, part); if (JSON.stringify(next) === JSON.stringify(page)) return; page = next; read() }
    function read() {
        if (!(page.name === "channel" && head?.id && head.id === page.id)) head = null
        const mine = ++step, want = ask()
        trouble = ""; busy = false
        if (!want) { head = null; fill(page.name === "later" ? later : page.name === "subs" ? news : page.name === "past" ? past.map(one => one.item) : rest(), page.name === "home" && pool.some(one => one.more) ? "go" : ""); return }
        fill([], ""); busy = true
        Ui.ask(want[0], want[1], (data, error) => {
            if (mine !== step) return
            busy = false
            if (!data) { trouble = /private|empty/i.test(error) ? qsTr("Этот плейлист закрыт или пуст") : /not found/i.test(error) ? qsTr("Такого канала нет") : /limiting/i.test(error) ? qsTr("YouTube просит подождать. Попробуйте позже") : qsTr("YouTube не отвечает. Проверьте интернет"); return }
            // Another order comes without the page around it: what is known about the channel stays.
            if (page.name !== "search" && !(page.name === "channel" && !data.id && head)) { head = page.find && head?.orders ? Object.assign({}, data, { orders: head.orders }) : data; if (page.name === "channel" && data.id) page = Object.assign({}, page, { id: data.id }) }
            fill(data.items, data.more)
            if (page.name === "search" && !page.title && !page.kind && keeps && items.length) learn({ items: Sums.near({ title: page.text }, items, followed), worth: 0.9, why: "wish", title: page.text, id: "q:" + page.text, more: data.more ?? "" })
            if (!items.length) trouble = page.name === "search" ? qsTr("Ничего не нашлось") : page.find ? qsTr("На этом канале такого нет") : qsTr("Здесь пока пусто")
        })
    }
    function next_() {
        if (!more || busy) return
        if (page.name === "home") return further()
        const mine = step, want = ask(); if (!want) return
        busy = true
        Core.call(want[0], { more: more, language: Ui.language }, data => { if (mine !== step) return; busy = false; const had = items.length; if (data) append(data.items); more = data && items.length > had ? data.more : "" })
    }
    function search(text) {
        text = String(text).trim(); if (!text) return
        if (take(text)) return
        note(text); big = false          // the film goes on in the corner while the results are looked through
        const next = { name: "search", text: text, kind: page.name === "search" ? page.kind ?? "" : "" }
        if (page.name === "search") { page = next; read(); turned() } else go(next)
    }
    signal seeking()
    /// A link leads to a film, a playlist or a channel.
    function take(text) {
        const found = Sums.link(text); if (!found) return false
        if (found.kind === "video") { play({ kind: "video", id: found.id, title: "", channel: "", image: "https://i.ytimg.com/vi/" + found.id + "/mqdefault.jpg" }, found.at ? { at: found.at } : {}); if (found.list) Ui.ask("cinemaList", { id: found.list, language: Ui.language }, data => { if (data && film?.id === found.id) line(data, found.list) }) }
        else go(found.kind === "list" ? { name: "list", id: found.id } : { name: "channel", id: found.id })
        return true
    }
    function visit(item) { if (item.kind === "channel") go({ name: "channel", id: item.id }); else if (item.kind === "list") go({ name: "list", id: item.id, title: item.title }); else play(item, page.name === "list" && head ? { list: page.id } : {}) }
    function channel(id) { if (!id) return; big = false; Ui.section !== "cinema" && Ui.go_("cinema"); go({ name: "channel", id: id }) }

    /// Channels seen here and not followed yet: of what was watched first, then of the storefront.
    readonly property var around: {
        const had = new Fast.Set(subs.map(one => one.id)), out = []
        for (const one of past.map(one => one.item).concat(advised)) if (one.channelId && one.face && !had.has(one.channelId)) { had.add(one.channelId); out.push({ id: one.channelId, title: one.channel, image: one.face }); if (out.length > 23) break }
        return out
    }

    // ---- What is on
    property var film: null
    property var info: null           // what is told about it: chapters, heat, related, description
    property bool big: false          // the hall, and not the small screen in the corner
    property bool wide: Store.get("kinoWide") === true
    property bool loose: false        // a window of its own over everything
    property real from: 0
    property int run: 0               // changes with every start
    property var soon: []             // what the viewer put next by hand
    property var list: null           // { id, title, items, at, more }
    property var beside: []           // what is near, in the order of taste
    property var ads: []
    property var deck: null           // the screen itself, when there is one
    property bool rested: false       // our own music waits
    readonly property var upnext: soon[0] ?? list?.items[list.at + 1] ?? beside[0] ?? null
    function play(item, how) {
        if (item.kind && item.kind !== "video") return visit(item)
        how = how ?? {}
        if (Room.guiding && !how.led) return Room.lead_()
        deck?.save()
        const same = film?.id === item.id
        if (how.list && page.id === how.list) line({ items: items, title: head?.title ?? "", more: more }, how.list, item.id)
        else if (!how.keep) list = null
        if (same && !how.at) { big = true; deck?.play(); return }
        film = plain(item); info = null; beside = []; ads = []; near = null
        const kept = watched.get(item.id)
        from = how.at ?? (kept && kept.at > 15 && kept.part < 0.95 ? kept.at : 0)
        if (!how.quiet) big = true
        if (Music.playing) { Music.toggle(); rested = true }
        if (Ui.section !== "cinema" && big) Ui.go_("cinema")
        run++
        const mine = run
        Ui.ask("cinemaAbout", { id: item.id, language: Ui.language }, data => {
            if (mine !== run || !data) return
            info = data
            film = Object.assign({}, film, { title: film.title || data.title, channel: film.channel || data.channel, channelId: film.channelId || data.channelId, face: film.face || data.face })
            // What is told comes in Russian, the neighbours in the film's own language: that keeps the local news out.
            const put = found => { const all = Sums.near(film, Array.from(found.related), followed); near = { id: film.id, title: film.title, items: all, more: found.more ?? "" }; beside = Sums.after(Object.assign({ seconds: film.seconds }, film), all, mind, about_) }
            if (Sums.tongue(film.title) === "ru") return put(data)
            Ui.ask("cinemaAbout", { id: item.id, language: "en" }, other => { if (mine === run) put(other ?? data) })
        })
        marks = null
        mark(item.id, mine, 2)
    }
    function mark(id, mine, tries) { Core.call("segments", { id: id }, data => { if (mine !== run) return; if (data) marks = data; else if (tries > 1) { unmarked = { id: id, run: mine, tries: tries - 1 }; remark.restart() } }) }
    property var unmarked: null
    Timer { id: remark; interval: 5000; onTriggered: root.mark(root.unmarked.id, root.unmarked.run, root.unmarked.tries) }
    property var marks: null
    function line(data, id, now) { const all = Array.from(data.items).filter(one => one.kind === "video"), at = all.findIndex(one => one.id === (now ?? film?.id)); list = { id: id, title: data.title ?? "", items: all, at: at, more: data.more ?? "" } }
    // A long playlist is read on before its known part ends.
    onListChanged: if (list?.more && list.at > list.items.length - 4) { const mine = list, token = list.more; Core.call("cinemaList", { more: token, language: Ui.language }, data => { if (list !== mine) return; const known = new Fast.Set(mine.items.map(one => one.id)); list = Object.assign({}, mine, { items: mine.items.concat(data ? Array.from(data.items).filter(one => !known.has(one.id)) : []), more: data?.items.length ? data.more : "" }) }) }
    property var walked: []           // where to go back to
    function next() {
        if (Room.guiding) return Room.lead_()
        const one = upnext; if (!one) return false
        walked = walked.concat([film]).slice(-30)
        if (soon.length) { soon = soon.slice(1); play(one, { keep: true, quiet: !big }) }
        else if (list && list.items[list.at + 1]) { list = Object.assign({}, list, { at: list.at + 1 }); play(one, { keep: true, quiet: !big }) }
        else play(one, { quiet: !big })
        return true
    }
    function before() {
        if (Room.guiding) return Room.lead_()
        if (list && list.at > 0) { list = Object.assign({}, list, { at: list.at - 1 }); return play(list.items[list.at], { keep: true, quiet: !big }) }
        const one = walked[walked.length - 1]; if (one) { walked = walked.slice(0, -1); play(one, { quiet: !big }) }
    }
    function jump(n) { if (Room.guiding) return Room.lead_(); list = Object.assign({}, list, { at: n }); play(list.items[n], { keep: true }) }
    function put(item) { soon = [plain(item)].concat(soon.filter(one => one.id !== item.id)); Music.said(qsTr("Будет следующим")) }
    function close() { deck?.save(); film = null; info = null; list = null; soon = []; walked = []; big = false; loose = false; run++; Core.call("cinemaFilm", { id: "" }); if (rested && !Music.playing) Music.toggle(); rested = false }
    function keep(spent, at, length) { if (!film || !keeps || film.live) return; past = Sums.remember(past, Object.assign({}, film, { seconds: Math.round(length) || film.seconds }), spent, at, Date.now()); Store.set("kinoPast", past); speak() }
    // Two sounds at once are never wanted.
    Connections { target: Music; function onPlayingChanged() { if (Music.playing && root.deck?.wanted) { root.rested = false; root.deck.pause() } } }

    function address(item, at) { return item.kind === "channel" ? "https://www.youtube.com/channel/" + item.id : item.kind === "list" ? "https://www.youtube.com/playlist?list=" + item.id : "https://youtu.be/" + item.id + (at > 5 ? "?t=" + Math.floor(at) : "") }
    function menu(item, at, more) {
        const url = address(item)
        Ui.menu(null, { choices: () => (item.kind === "video" ? [["after", qsTr("Смотреть следующим"), () => root.put(item)], ["s-later-0", root.saved.has(item.id) ? qsTr("Убрать из отложенных") : qsTr("Отложить"), () => root.keepLater(item)], ["load", qsTr("Скачать"), () => { Loads.bring(url); Music.said(qsTr("Скачиваю")) }]] : item.kind === "channel" ? [["bell", root.followed.has(item.id) ? qsTr("Не следить") : qsTr("Следить"), () => root.follow(item)]] : [["load", qsTr("Скачать весь"), () => { Ui.go_("loads"); Loads.text = url }]])
            .concat(more ?? [], item.kind === "video" && item.channelId ? [["person", item.channel || qsTr("Канал"), () => root.channel(item.channelId)]] : [], [["share", qsTr("Поделиться"), () => Ui.share(item, root.film?.id === item.id ? root.deck?.place ?? 0 : 0)], ["link", qsTr("Скопировать ссылку"), () => { System.copyText(url); Music.said(qsTr("Ссылка скопирована")) }], ["globe", qsTr("Открыть на YouTube"), () => { root.deck?.pause(); Qt.openUrlExternally(url) }]],
                item.kind === "video" && root.page.name === "past" && !root.big ? [["trash", qsTr("Убрать из истории"), () => root.forget(item.id)]] : [], item.kind === "video" && root.begun.some(one => one.item.id === item.id) ? [["close", qsTr("Больше не продолжать"), () => root.leave(item.id)]] : [],
                item.kind === "video" && root.page.name !== "past" ? [["hide", qsTr("Не предлагать это"), () => root.refuse(item, false)]].concat(item.channelId && !root.followed.has(item.channelId) ? [["silent", qsTr("Не предлагать канал"), () => root.refuse(item, true)]] : []) : []) }, at)
    }
}
