pragma Singleton
import QtQuick
import "latin.mjs" as Latin
import "titles.mjs" as Titles
// The words of the song that is playing.
Item {
    id: root
    property string songId: ""
    property var lines: []
    property string plain: ""
    property string source: ""
    property string status: "loading"  // loading, ready, none, instrumental
    property int turn: 0
    // The same lines in Russian, asked for by the listener.
    property bool wish: Store.get("translate") === true
    property var russian: ({})
    property bool translating: false
    onWishChanged: { Store.set("translate", wish); translate() }
    onLinesChanged: { Qt.callLater(translate); Qt.callLater(spell) }
    // The same lines in latin letters, for a script the listener cannot read.
    property bool letters: Store.get("letters") !== false
    onLettersChanged: { Store.set("letters", letters); spell() }
    readonly property var extras: lines.length ? Latin.lyricsExtrasFor(lines, Ui.language) : ({ source: "", romanize: false })
    property var latin: ({})
    function spell() {
        if (!letters || !extras.romanize || latin.id === songId) return
        const mine = songId, put = readings => { const map = { id: mine }; for (const line of lines) { const text = line.text.trim(); if (text && map[text] === undefined) map[text] = Latin.romanize(text, readings) } latin = map }
        if (extras.source !== "zh") return put(null)
        Core.call("pinyin", { text: lines.map(line => line.text).join("").slice(0, 20000) }, data => { if (mine === songId && data) put(new Map(Array.from(data).map(pair => [pair[0], pair[1]]))) })
    }
    readonly property string tongue: {
        const text = lines.map(line => line.text).join(" ").toLowerCase() || plain.toLowerCase(), count = /[а-яё]/g, all = text.length || 1
        if (!text || (text.match(count) ?? []).length > all * 0.3) return ""
        if (/[\u3040-\u30ff]/.test(text)) return "ja"
        if (/[\uac00-\ud7af]/.test(text)) return "ko"
        if (/[\u4e00-\u9fff]/.test(text)) return "zh"
        const words = text.split(/[^a-zà-ÿğışćęłńśźż]+/), marks = { en: ["the", "you", "and", "i", "my", "me", "it"], es: ["que", "el", "los", "y", "por", "tu", "yo"], pt: ["não", "você", "uma", "eu", "meu", "e", "que"], fr: ["je", "les", "et", "pas", "mon", "est", "tu"], de: ["ich", "und", "nicht", "du", "die", "der", "ist"], it: ["che", "non", "di", "il", "mi", "sei", "io"], tr: ["bir", "ben", "bu", "ve", "sen", "beni", "için"], pl: ["nie", "się", "to", "jest", "ja", "na", "mnie"] }
        let best = "en", most = 0
        for (const name in marks) { const n = words.filter(word => marks[name].includes(word)).length; if (n > most) { most = n; best = name } }
        return best
    }
    function translate() {
        if (!wish || !tongue || !lines.length || russian.id === songId) return
        const mine = songId, texts = [...new Set(lines.map(line => line.text.trim()).filter(text => text && text.length < 180))].slice(0, 400)
        translating = true
        Ui.ask("translate", { lines: texts, source: tongue, target: Ui.language }, (data, error) => {
            translating = false
            if (mine !== songId) return
            if (!data) { Music.said(error === "limit" ? qsTr("Бесплатный лимит перевода на сегодня закончился. Завтра он обновится") : qsTr("Перевод не получился")); return }
            const map = { id: mine }; texts.forEach((text, n) => map[text] = data[n]); russian = map
        })
    }
    // Set by the listener: how large the words are, and for one song how much later they come (seconds) or which text it has.
    property real size: Store.get("wordSize") ?? 1
    onSizeChanged: Store.set("wordSize", size)
    property var shifts: Store.get("shifts") ?? {}
    readonly property real shift: shifts[songId] ?? 0
    function move(by) { const all = Object.assign({}, shifts), next = by ? Math.max(-20, Math.min(20, Math.round((shift + by) * 10) / 10)) : 0; if (next) all[songId] = next; else delete all[songId]; const names = Object.keys(all); if (names.length > 500) delete all[names[0]]; shifts = all; Store.set("shifts", all) }
    property var picks: Store.get("texts") ?? {}
    readonly property var picked: picks[songId] ?? null
    property var others: null          // texts to choose from: null while they are being looked for
    function browse(query) { others = null; const mine = songId; Ui.ask("lyricsFind", { query: query || (Music.song ? (Music.song.artists[0] ?? "") + " " + Music.song.title.replace(/\s*[([].*$/, "") : "") }, data => { if (mine === songId) others = Array.from(data ?? []) }) }
    function pick(one) {
        const all = Object.assign({}, picks); if (one) all[songId] = one.id; else delete all[songId]
        const names = Object.keys(all); if (names.length > 500) delete all[names[0]]
        picks = all; Store.set("texts", all); const list = others; songId = ""; russian = {}; latin = {}; read(); others = list
    }
    property int readers: 0            // who is showing them; nobody: nothing is asked for
    onReadersChanged: Qt.callLater(read)       // later: whoever counts itself in is often in the middle of asking for the lines
    Connections { target: Music; function onSongChanged() { root.read() }
        // Read before the length was known: now the right recording can be asked for.
        function onDurationChanged() { if (root.guessed && Music.duration > 0 && Music.song?.id === root.songId) { root.songId = ""; root.read() } } }
    property bool guessed: false
    property string last_: ""
    function read() {
        const song = Music.song
        if (!readers || song?.id === songId) return
        if (last_ !== (song?.id ?? "")) { calls = 0; last_ = song?.id ?? "" }
        songId = song?.id ?? ""; lines = []; plain = ""; source = ""; status = "loading"; others = null
        if (!song) return
        const mine = ++turn, length = song.duration || Math.round(Music.duration)
        guessed = false
        const title = song.title.replace(/\s*[([](feat|ft)\.?[^)\]]*[)\]]/i, ""), artist = song.artists[0] ?? ""
        let base = null, wide = null, left = 2
        const done = () => {
            if (mine !== turn || --left > 0) return
            settle(base, wide, song, length, mine)
        }
        if (picks[songId]) return Ui.ask("lyricsOne", { id: picks[songId] }, data => { if (mine !== turn) return; if (data?.synced || data?.plain) { show(data, null); source = qsTr("LRCLIB, ваш выбор") } else find() })
        // Words kept with the file come before anybody else's.
        if (Files.own(song)) return Core.call("localLyrics", { id: song.id }, data => { if (mine !== turn) return; if (data?.synced || data?.plain) { show({ synced: data.synced ?? "", plain: data.plain ?? "" }, null); source = qsTr("ваш файл"); return } find() })
        find()
        function find() {
        // A song from the last visit has no length until it plays; the texts are filed by length, so the name has to do.
        if (!length) {
            guessed = true
            const same = text => text.toLowerCase().replace(/\s*[([].*$/, "").trim()
            return Ui.ask("lyricsFind", { query: artist + " " + title }, found => {
                if (mine !== turn) return
                const fit = Array.from(found ?? []).filter(one => same(one.title ?? "") === same(title) && (!artist || same(one.artist ?? "") === same(artist))), best = fit.find(one => one.words) ?? fit.find(one => one.synced) ?? fit[0]
                if (!best) return status = "none"
                Ui.ask("lyricsOne", { id: best.id }, data => { if (mine === turn) show(data, null) })
            })
        }
        // First under every singer's name, then under the first one, then by the title alone.
        const names = Array.from(song.artists ?? []), all = names.join(", ") || artist, tries = [...new Set([all, artist])]
        const album = song.album || (String(song.subtitle ?? "").split(" • ")[1] ?? "").replace(/^\d+:.*$/, "")
        failed = false
        const got = data => { base = data; if (mine === turn && data) show(data, null); done() }
        const ask = (n, again) => Ui.ask("lyrics", { title: title, artist: tries[n], duration: length }, (data, error) => {
            if (mine !== turn) return
            if (data) return got(data)
            // The service is often busy for a moment: silence is not the same as having no words.
            if (error && again < 2) return later(1500 + again * 2500, mine, () => ask(n, again + 1))
            if (n + 1 < tries.length) return ask(n + 1, error ? 1 : 0)
            named(title, artist, length, mine, (found, trouble) => { failed = !found && !!(error || trouble); got(found) })
        })
        ask(0, 0)
        Ui.ask("words", { title: title, artist: all, album: album, duration: length }, data => { wide = data; done() })
        }
    }
    property bool failed: false        // the service did not answer: nothing is known about the words
    property int calls: 0
    Component { id: wait; Timer { property int mine; property var what; running: true; onTriggered: { if (mine === root.turn) what(); destroy() } } }
    function later(ms, mine, what) { wait.createObject(root, { interval: ms, mine: mine, what: what }) }
    Timer { interval: 20000; running: root.failed && root.status === "failed" && root.readers > 0 && root.calls < 3; onTriggered: root.again() }
    function again() { calls++; songId = ""; read() }
    /// By the name alone, for a recording filed under another length. Its times hold only when the lengths agree.
    function named(title, artist, length, mine, reply) {
        const all = Titles.readings(title, artist)
        const step = n => {
            const [song, singer] = all[n], next = trouble => n + 1 < all.length ? step(n + 1) : reply(null, trouble)
            Ui.ask("lyricsFind", { query: singer + " " + song }, (found, error) => {
                if (mine !== turn) return
                const one = Titles.best(found, song, singer, length); if (!one) return next(error)
                Ui.ask("lyricsOne", { id: one.id }, (data, wrong) => { if (mine === turn) data && (one.timed || data.plain) ? reply(one.timed ? data : { plain: data.plain }, "") : next(wrong) })
            })
        }
        step(0)
    }
    function show(data, words) {
        lines = words ?? (data?.lines?.length ? Words.ready(data.lines) : data?.synced ? Words.lrc(data.synced) : [])
        plain = data?.plain ?? ""
        source = words ? source : "LRCLIB"
        status = data?.instrumental ? "instrumental" : lines.length || plain ? "ready" : "none"
    }
    function settle(base, wide, song, length, mine) {
        const had = lines.some(line => line.words.length)
        if (base?.instrumental || had) return
        const text = base?.plain || lines.map(line => line.text).join(" ")
        const rich = wide?.ttml ? Words.ttml(wide.ttml, length, wide.duration ?? 0) : []
        if (rich.length && Words.fits(rich, text)) { source = wide.source ?? "Better Lyrics"; return show(base, rich) }
        Ui.ask("words", { provider: "unison", videoId: song.id, duration: length }, data => {
            if (mine !== turn) return
            const more = data?.ttml ? Words.ttml(data.ttml, length, data.duration ?? 0) : []
            if (more.length && Words.fits(more, text)) { source = data.source ?? "Unison"; show(base, more) }
            else if (status === "loading") status = failed ? "failed" : "none"
        })
    }
    /// The line sung at this second of the song, or -1.
    function lineAt(t, from) {
        t -= shift
        let n = from >= 0 && from < lines.length && lines[from].at <= t ? from : -1
        while (n + 1 < lines.length && lines[n + 1].at <= t) n++
        return n
    }
}
