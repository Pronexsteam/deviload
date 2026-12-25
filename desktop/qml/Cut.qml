pragma Singleton
import QtQuick
import "cut.mjs" as Sums
import "vault.mjs" as Vaults
// Devil Cut: the projects, the one being edited, and everything that can be done to it. The picture is played by CutStage.
// A project is never changed in place: each change makes a new one, so the past is simply the older ones.
Item {
    id: root
    // ---- Projects
    property var all: Store.get("cuts") ?? ({})
    property var old: ({})                                      // Deviload's own, only looked at
    property string now: ""
    readonly property bool editing: !!now
    property string shelf: "video"      // what lies beside the picture: "video", "audio" or "text"
    property var project: Sums.whole(null)
    readonly property var list: Object.keys(all).map(id => ({ id: id, data: all[id], theirs: false })).concat(Object.keys(old).filter(id => !all[id]).map(id => ({ id: id, data: old[id], theirs: true }))).filter(one => one.data?.clips?.length).sort((a, b) => b.data.updated - a.data.updated)
    property bool opened: false
    function open() { if (opened) return; opened = true; Vault.open(); Core.call("cutOld", {}, data => { if (data) old = Sums.fromDeviload(data) }); Core.call("cutOptions", {}, data => hevc = data?.hevc === true) }
    property bool hevc: false
    function fresh(keys) { load(Sums.id(), null); if (keys?.length) { doing = wish; put(keys, 0) } wish = "" }
    /// A line about a project: how many clips, and what else is in it.
    function about(entry) { return Ui.plural(entry.data.clips.length, qsTr("клип"), qsTr("клипа"), qsTr("клипов")) + (entry.data.music ? qsTr(" · с музыкой") : "") + (entry.theirs ? qsTr(" · из Deviload") : "") }
    // ---- Ways to begin that do the first work by themselves. The way is chosen on the first page; it is carried out as soon as
    // the video is on the line and has been listened to.
    readonly property var wishes: [
        { id: "beat", sign: "bolt", name: qsTr("В ритм песни"), note: qsTr("Склейки встанут под удары") },
        { id: "quiet", sign: "mic", name: qsTr("Убрать паузы"), note: qsTr("Вырежет тишину из рассказа") },
        { id: "tall", sign: "phone", name: qsTr("Для сторис"), note: qsTr("Вертикально, края размыты") }]
    property string wish: ""
    property string doing: ""
    onWavesChanged: carry_()
    function carry_() {
        const one = project.clips[0]
        if (!doing || !editing || !one) return
        if (doing === "tall") { doing = ""; change({ canvas: "9:16", fit: "blur" }); return Music.said(qsTr("Кадр вертикальный. Остальное видео размыто по краям")) }
        if (doing === "quiet" && waves[one.key]) { doing = ""; pick(one.id); return hush() }
        if (doing === "beat") {
            if (!project.music) { if (shelf !== "audio") { shelf = "audio"; Music.said(qsTr("Теперь выберите песню слева, и склейки встанут под неё")) } return }
            if (waves[project.music.key]) { doing = ""; dance(4) }
        }
    }
    function load(id, data) {
        end(); rest(); now = id; project = Sums.whole(data); past = []; ahead = []; before = null; none(); head = 0; made = ""; title = ""; sync()
        for (const one of project.clips.concat(project.sounds, project.layers.filter(one => one.key))) know(one.key)
        if (project.music) { know(project.music.key); hear(project.music.key) }
        fitted(); sought(true)
    }
    function edit(id) { load(id, all[id] ?? old[id]) }
    function leave() { end(); rest(); store(); full = false; now = ""; doing = "" }
    function forget(id) {
        const was = all, next = Object.assign({}, all); delete next[id]
        all = next; Store.set("cuts", all)
        Music.undo(qsTr("Проект удалён, видео на месте"), () => { all = was; Store.set("cuts", all) })
    }
    Timer { id: later; interval: 500; onTriggered: root.store() }
    function store() {
        later.stop()
        if (!now || !project.clips.length && !all[now]) return
        const next = Object.assign({}, all); next[now] = project
        all = next; Store.set("cuts", all)
    }

    // ---- What is on the line
    readonly property var laid: Sums.layout(project.clips)
    readonly property real lasts: Sums.total(laid)
    readonly property var spots: { const out = new Map(); laid.forEach((one, n) => out.set(one.id, { at: one.at, lasts: one.lasts, over: one.over, n: n, clip: project.clips[n] })); return out }
    readonly property var layers: Sums.rows(project.sounds)
    readonly property var pieces: new Map(project.sounds.map(one => [one.id, one]))
    readonly property alias rows: rows
    readonly property alias tones: tones
    // ---- Words, photos and videos over the clips
    readonly property var pile: Sums.piled(project.layers)
    readonly property var boards: new Map(project.layers.map(one => [one.id, one]))
    readonly property alias leaves: leaves
    property var laidLeaves: []
    ListModel { id: leaves }
    ListModel { id: rows }
    ListModel { id: tones }
    property var laidRows: []
    property var laidTones: []
    function settle(model, now, want) {
        const wanted = new Set(want)
        for (let n = now.length - 1; n >= 0; n--) if (!wanted.has(now[n])) { model.remove(n); now.splice(n, 1) }
        want.forEach((id, n) => {
            if (now[n] === id) return
            const at = now.indexOf(id, n)
            if (at < 0) { model.insert(n, { one: id }); now.splice(n, 0, id) } else { model.move(at, n, 1); now.splice(n, 0, now.splice(at, 1)[0]) }
        })
        return now
    }
    function sync() { laidRows = settle(rows, laidRows, project.clips.map(one => one.id)); laidTones = settle(tones, laidTones, project.sounds.map(one => one.id)); laidLeaves = settle(leaves, laidLeaves, project.layers.map(one => one.id)) }

    // ---- Changing it
    property var past: []
    property var ahead: []
    property var before: null                                   // the project before a movement that goes on now
    readonly property bool moving: before !== null
    signal sought(bool jump)                                    // the picture has to be placed anew
    function set_(change) {
        // Layers go where the clips under them go.
        if (change.clips && !change.layers && project.layers.length) { const from = before ?? project; change = Object.assign({ layers: Sums.followed(from.layers, from.clips, Sums.layout(from.clips), change.clips, Sums.layout(change.clips)) }, change) }
        project = Object.assign({}, project, change); sync()
    }
    function change(change) { past = past.concat([project]).slice(-100); ahead = []; set_(change); finish() }
    function begin() { if (!before) before = project }
    function end() { if (!before) return; if (before !== project) { past = past.concat([before]).slice(-100); ahead = [] } before = null; finish() }
    /// Typing is one change, over when the hands rest.
    function typed() { resting.restart() }
    Timer { id: resting; interval: 900; onTriggered: root.end() }
    function finish() { project.updated = Date.now(); later.restart(); made = ""; head = Math.min(head, lasts); choose_(); sought(true) }
    function choose_() { picked = picked.filter(id => spots.has(id)); if (pickedSound && !pieces.has(pickedSound)) pickedSound = ""; if (!project.music) pickedMusic = false; if (pickedLayer && !boards.has(pickedLayer)) pickedLayer = "" }
    function undo() { if (!past.length || moving) return; ahead = ahead.concat([project]); project = past[past.length - 1]; past = past.slice(0, -1); sync(); finish() }
    function redo() { if (!ahead.length || moving) return; past = past.concat([project]); project = ahead[ahead.length - 1]; ahead = ahead.slice(0, -1); sync(); finish() }

    // ---- How it is looked at
    property real desk: Store.get("cutDesk") ?? 296             // how tall the line is
    property Item scene: null           // the picture of the project, for what is carried onto it
    property bool full: false                                   // only the picture
    property int tab: 0                                         // of the clip's own panel: look, sound, words, joint
    property var carry: null                                    // a file on its way from the shelf: { key, x, y }
    signal saver()

    // ---- What is chosen
    property var picked: []
    property string pickedSound: ""
    property bool pickedMusic: false
    property string pickedLayer: ""
    readonly property var leaf: boards.get(pickedLayer) ?? null
    readonly property var clip: spots.get(picked[picked.length - 1])?.clip ?? null
    readonly property var sound: pieces.get(pickedSound) ?? null
    function pick(id, more, range) {
        pickedSound = ""; pickedMusic = false; pickedLayer = ""
        if (range && picked.length) { const a = spots.get(picked[picked.length - 1]).n, b = spots.get(id).n, some = project.clips.slice(Math.min(a, b), Math.max(a, b) + 1).map(one => one.id); picked = picked.filter(one => !some.includes(one)).concat(some.filter(one => one !== id), [id]) }
        else if (more) picked = picked.includes(id) ? picked.filter(one => one !== id) : picked.concat([id])
        else if (picked.length !== 1 || picked[0] !== id) picked = [id]
    }
    function pickSound(id) { none(); pickedSound = id }
    function pickLayer(id) { none(); pickedLayer = id }
    function pickMusic() { none(); pickedMusic = true }
    function none() { picked = []; pickedSound = ""; pickedMusic = false; pickedLayer = "" }

    // ---- Files: how long, how big, how they sound
    property var infos: ({})
    property var waves: ({})
    function item(key) { return Vault.map.get(key) ?? Vault.away.find(one => one.key === key) ?? null }
    function name(key) { return item(key)?.title ?? qsTr("Файла нет на месте") }
    function address(key) { const one = item(key); return one && !one.gone ? String(System.address(one.file)) : "" }
    readonly property bool ready: Vault.items.length > 0 || Vault.opened && !Vault.loading
    readonly property int lost: { Vault.map; return ready ? project.clips.concat(project.sounds, project.layers.filter(one => one.key), project.music ? [project.music] : []).filter(one => !address(one.key)).length : 0 }
    /// The last second of a clip's own file; what stands still has none.
    function reach(clip) { return clip.photo || clip.hold !== undefined ? Sums.ENDLESS : infos[clip.key]?.duration ?? clip.end }
    function mute(clip) { return !!clip.photo || clip.hold !== undefined || infos[clip.key]?.audio === false }
    property var asked: new Set()
    function know(key, reply) {
        if (infos[key]) return reply?.(infos[key])
        if (!reply && asked.has(key)) return
        asked.add(key)
        Core.call("cutInfo", { key: key }, (data, error) => { if (data) { const next = Object.assign({}, infos); next[key] = data; infos = next } else asked.delete(key); reply?.(data, error) })
    }
    property var listened: new Set()
    function hear(key) {
        if (listened.has(key)) return
        listened.add(key)
        Core.call("cutWave", { key: key }, data => { const next = Object.assign({}, waves); next[key] = data ?? { bins: 0, beats: [], quiet: [] }; waves = next })
    }
    // A file that was put back is asked about again.
    Connections { target: Vault; function onItemsChanged() { if (!root.editing) return; for (const one of root.project.clips.concat(root.project.layers.filter(one => one.key))) if (!root.infos[one.key] && root.address(one.key)) root.know(one.key); root.come() ; root.sought(true) } }

    // Small pictures for the line; the ones asked for last come first.
    property var shots: ({})
    property var wanted: []
    property int drawing: 0
    property var found: ({})
    function shot(key, second, rough) {
        const name = key + "@" + Math.round(second * 1000) + (rough ? "r" : "")
        const got = shots[name]
        if (got === undefined && !waiting.has(name)) { waiting.add(name); wanted.push({ name: name, key: key, second: second, rough: rough }); Qt.callLater(draw) }
        return got ?? ""
    }
    property var waiting: new Set()
    function draw() {
        // What was scrolled past long ago is no longer wanted.
        while (wanted.length > 120) waiting.delete(wanted.shift().name)
        while (drawing < 2 && wanted.length) {
            const last = wanted[wanted.length - 1], some = []
            for (let n = wanted.length - 1; n >= 0 && some.length < 6; n--) if (wanted[n].key === last.key && wanted[n].rough === last.rough) some.push(wanted.splice(n, 1)[0])
            drawing++
            Core.call("cutFrames", { key: last.key, rough: last.rough, times: some.map(one => one.second) }, files => {
                drawing--
                some.forEach((one, n) => { waiting.delete(one.name); found[one.name] = files?.[n] ? String(System.address(files[n])) : "" })
                gather.start(); draw()
            })
        }
    }
    Timer { id: gather; interval: 50; onTriggered: { root.shots = Object.assign({}, root.shots, root.found); root.found = {} } }

    // ---- Putting things in
    /// Videos after each other, from the place "at" among the clips; sounds go to the head.
    function put(keys, at) {
        let left = keys.filter(key => ["video", "photo"].includes(item(key)?.kind)), fresh = []
        const tunes = keys.filter(key => item(key)?.kind === "audio"), mine = now
        if (tunes.length && !left.length) return setMusic(tunes[0])
        if (!left.length) return Music.said(qsTr("Сюда можно положить видео, фото и музыку"))
        const room = Sums.MOST - project.clips.length
        if (left.length > room) { Music.said(qsTr("В проекте помещается 60 клипов")); left = left.slice(0, Math.max(0, room)) }
        let waits = left.length
        const done = () => {
            const good = left.map(key => !infos[key] ? null : infos[key].photo ? Object.assign(Sums.clip(key, 0, 4), { photo: true }) : Sums.clip(key, 0, infos[key].duration)).filter(one => one)
            if (!good.length || now !== mine) return good.length || Music.said(qsTr("Это видео не читается"))
            const place = Math.min(at ?? project.clips.length, project.clips.length), clips = project.clips.slice(), first = !clips.length
            clips.splice(place, 0, ...good)
            const next = { clips: clips }; if (!project.name) next.name = name(good[0].key).slice(0, 60)
            change(next); pick(good[good.length - 1].id)
            for (const one of good) if (!one.photo) hear(one.key)
            if (first) { fitted(); seek(0) } else seek(spots.get(good[0].id).at)
            if (tunes.length) setMusic(tunes[0])
            carry_()
        }
        for (const key of left) know(key, () => { if (!--waits) done() })
    }
    signal fitted()                                             // the whole project should be seen
    function setMusic(key) {
        hear(key); know(key)
        change({ music: key ? { key: key, volume: 0.6, start: 0 } : null })
        if (key) pickMusic()
        carry_()
    }
    function dropMusic() { change({ music: null }) }
    function setMusicPart(part, live) { const next = { music: Object.assign({}, project.music, part) }; if (live) { begin(); set_(next) } else change(next) }
    function putSound(key) {
        if (project.sounds.length >= Sums.SOUNDS) return Music.said(qsTr("В проекте помещается 40 отдельных звуков"))
        const item_ = item(key), lasts_ = item_?.duration > 0 ? item_.duration : waves[key]?.bins / 100
        if (!(lasts_ > 0)) return Music.said(qsTr("Ещё секунду, читаю этот файл"))
        hear(key)
        const one = { id: Sums.id(), key: key, start: 0, end: lasts_, at: head, speed: 1, volume: 1, fadeIn: false, fadeOut: false }
        change({ sounds: project.sounds.concat([one]) }); pickSound(one.id)
    }
    /// Files from outside: they join the library first, then come here.
    property var guests: null
    function invite(paths, how) {
        const list = Array.from(paths, one => System.path(String(one))).filter(one => one)
        if (!list.length) return false
        Core.call("shelfAdd", { paths: list }, (done, error) => { if (!done) return Music.said(qsTr("Не получилось добавить: ") + error); guests = { spots: list.map(Vaults.place), how: how ?? "" }; Vault.read() })
        return true
    }
    function come() {
        if (!guests) return
        const keys = guests.spots.map(spot => Vault.items.find(one => one.spot === spot || one.spot.startsWith(spot + "/"))?.key).filter(key => key), how = guests.how
        guests = null
        if (!keys.length) return Music.said(qsTr("Видео, фото и музыки там нет"))
        if (how === "music") return setMusic(keys[0])
        if (!editing) fresh(keys); else put(keys)
    }
    Connections { target: Vault; enabled: !root.editing; function onItemsChanged() { root.come() } }
    /// The song of the player as the music of the film. A song from the net is saved to this computer first.
    property bool fetching: false
    function takeSong(song) {
        if (!song || fetching) return
        const near = Files.twin(song)
        if (near && System.address(near.file)) return invite([near.file], "music")
        if (Files.own(song)) return Music.said(qsTr("Файла этой песни нет на месте"))
        fetching = true; Music.said(qsTr("Скачиваю «") + song.title + qsTr("» для проекта…"))
        const who = song.artists?.[0] ?? ""
        Core.call("save", { id: song.id, name: (who && !song.title.startsWith(who) ? who + " - " : "") + song.title, folder: System.folder(), kind: Perks.kind }, file => {
            fetching = false
            if (!file) return Music.said(qsTr("Не получилось скачать «") + song.title + "»")
            Files.keep(song, file); invite([file], "music")
        })
    }

    // ---- Layers
    /// A layer begins at the head. At the very end of the film it would not be seen, so it steps back.
    function lay(kind, part, lasts_) {
        if (!project.clips.length) return Music.said(qsTr("Сначала положите на линию видео или фото"))
        if (project.layers.length >= Sums.LAYERS) return Music.said(qsTr("В проекте помещается 40 слоёв"))
        const span = Math.max(0.3, Math.min(lasts_, Math.max(1, lasts))), at = Math.max(0, Math.min(head, lasts - Math.min(span, 1)))
        const one = Sums.layer(kind, Object.assign({ at: at, lasts: Math.min(span, Math.max(0.3, lasts - at)) }, part))
        change({ layers: project.layers.concat([one]) }); pickLayer(one.id); if (kind !== "text") know(one.key)
        // What has just come is seen at once, not in the middle of coming.
        seek(Math.min(at + 0.75, at + one.lasts * 0.5)); return one
    }
    function putText(style) { leafTab = 0; return lay("text", { words: qsTr("Ваш текст"), style: style, come: "rise", go: "fade", size: 1.2 }, 3) }
    function putSticker(sign) { return lay("text", { words: sign, style: "plain", come: "pop", go: "fade", size: 2.6 }, 3) }
    function putLayer(key, where) {
        const one = item(key)
        if (!one || !["video", "photo"].includes(one.kind)) return
        know(key, info => { if (!info) return Music.said(qsTr("Этот файл не читается")); if (editing) lay(one.kind, Object.assign({ key: key, size: 0.42, come: "grow", go: "fade" }, where ?? { x: 0.74, y: 0.28 }), one.kind === "photo" ? 4 : info.duration) })
    }
    property int leafTab: 0                                     // of the layer's own panel
    function tuneLayer(part, live) { const id = pickedLayer, next = { layers: project.layers.map(one => one.id === id ? Object.assign({}, one, part) : one) }; if (live) { begin(); set_(next) } else change(next) }
    function raise(way) {
        const list = project.layers.slice(), n = list.findIndex(one => one.id === pickedLayer), mine = list[n]
        if (n < 0) return
        // Past the next one that is seen at the same time; the others would change nothing.
        let to = n + way
        while (list[to] && !(list[to].at < mine.at + mine.lasts && mine.at < list[to].at + list[to].lasts)) to += way
        if (!list[to]) return Music.said(way > 0 ? qsTr("Этот слой уже выше всех") : qsTr("Этот слой уже ниже всех"))
        list.splice(to, 0, list.splice(n, 1)[0]); change({ layers: list })
    }
    function called(one) { return one.kind === "text" ? one.words.replace(/\s+/g, " ").trim() || qsTr("Пустой текст") : name(one.key) }
    /// The moment under the head stays on the screen for two seconds, and the film goes on after it.
    function freeze() {
        const n = Sums.under(laid, Math.min(head, lasts - 0.001)), one = project.clips[n]
        if (!one || one.photo || one.hold !== undefined) return Music.said(qsTr("Поставьте головку на видео"))
        if (project.clips.length + 2 > Sums.MOST) return Music.said(qsTr("В проекте помещается 60 клипов"))
        const second = one.start + (head - laid[n].at) * one.look.speed, got = Sums.split(project.clips, laid, Math.min(head, lasts - 0.001)), clips = (got?.clips ?? project.clips).slice()
        const still = Object.assign(Sums.clip(one.key, 0, 2, Object.assign({}, one.look, { speed: 1, volume: 0, fadeIn: false, fadeOut: false, transition: "none" })), { hold: Math.min(second, Math.max(0, reach(one) - 0.1)) })
        clips.splice(got ? n + 1 : second - one.start < one.end - second ? n : n + 1, 0, still)
        change({ clips: clips }); pick(still.id); seek(spots.get(still.id).at + 0.05); Music.said(qsTr("Стоп-кадр на две секунды. Потяните его край, если нужно дольше"))
    }

    // ---- Tools
    function split() {
        if (leaf) {
            const one = leaf, part = head - one.at
            if (part < 0.1 || one.lasts - part < 0.1) return Music.said(qsTr("Поставьте головку внутрь слоя"))
            if (project.layers.length >= Sums.LAYERS) return Music.said(qsTr("В проекте помещается 40 слоёв"))
            const next = Object.assign({}, one, { id: Sums.id(), at: head, lasts: one.lasts - part, start: one.start + (one.kind === "video" ? part : 0), come: "none" }), list = project.layers.slice(), n = list.indexOf(one)
            list.splice(n, 1, Object.assign({}, one, { lasts: part, go: "none" }), next); change({ layers: list }); return pickLayer(next.id)
        }
        if (sound) {
            const point = sound.start + (head - sound.at) * sound.speed
            if (point - sound.start < 0.1 || sound.end - point < 0.1) return Music.said(qsTr("Поставьте головку внутрь звука"))
            if (project.sounds.length >= Sums.SOUNDS) return Music.said(qsTr("В проекте помещается 40 отдельных звуков"))
            const next = Object.assign({}, sound, { id: Sums.id(), start: point, at: head, fadeIn: false }), id = sound.id
            change({ sounds: project.sounds.map(one => one.id === id ? Object.assign({}, one, { end: point, fadeOut: false }) : one).concat([next]) }); pickSound(next.id)
            return
        }
        if (project.clips.length >= Sums.MOST) return Music.said(qsTr("В проекте помещается 60 клипов"))
        const got = Sums.split(project.clips, laid, Math.min(head, lasts - 0.001))
        if (!got) return Music.said(qsTr("Поставьте головку внутрь клипа"))
        change({ clips: got.clips }); pick(got.id)
    }
    function remove() {
        if (pickedMusic) return dropMusic()
        if (leaf) { const id = pickedLayer; change({ layers: project.layers.filter(one => one.id !== id) }); return }
        if (sound) { const id = sound.id; change({ sounds: project.sounds.filter(one => one.id !== id) }); return }
        if (!picked.length) return
        const gone = new Set(picked), first = Math.min(...picked.map(id => spots.get(id).n))
        change({ clips: project.clips.filter(one => !gone.has(one.id)) })
        const next = project.clips[Math.min(first, project.clips.length - 1)]; if (next) pick(next.id)
    }
    function copy() {
        if (leaf) { if (project.layers.length >= Sums.LAYERS) return Music.said(qsTr("В проекте помещается 40 слоёв")); const one = leaf, next = Object.assign({}, one, { id: Sums.id() }); if (one.at + one.lasts * 1.5 < lasts) next.at = one.at + one.lasts; else { next.x = Math.min(0.95, one.x + 0.05); next.y = Math.min(0.95, one.y + 0.05) } change({ layers: project.layers.concat([next]) }); return pickLayer(next.id) }
        if (sound) { if (project.sounds.length >= Sums.SOUNDS) return; const next = Object.assign({}, sound, { id: Sums.id(), at: sound.at + Sums.soundLength(sound) }); change({ sounds: project.sounds.concat([next]) }); return pickSound(next.id) }
        const some = project.clips.filter(one => picked.includes(one.id))
        if (!some.length) return
        if (project.clips.length + some.length > Sums.MOST) return Music.said(qsTr("В проекте помещается 60 клипов"))
        const twins = some.map(one => Object.assign({}, one, { id: Sums.id() })), after = Math.max(...some.map(one => spots.get(one.id).n)) + 1, clips = project.clips.slice()
        clips.splice(after, 0, ...twins); change({ clips: clips }); picked = twins.map(one => one.id)
    }
    /// The sound of a clip on a row of its own.
    function detach() {
        const one = clip
        if (!one) return
        if (mute(one) || one.look.volume === 0) return Music.said(qsTr("У этого клипа нет звука"))
        if (project.sounds.length >= Sums.SOUNDS) return Music.said(qsTr("В проекте помещается 40 отдельных звуков"))
        const next = { id: Sums.id(), key: one.key, start: one.start, end: one.end, at: spots.get(one.id).at, speed: one.look.speed, volume: one.look.volume, fadeIn: one.look.fadeIn, fadeOut: one.look.fadeOut }
        change({ clips: project.clips.map(it => it.id === one.id ? Object.assign({}, it, { look: Object.assign({}, it.look, { volume: 0 }) }) : it), sounds: project.sounds.concat([next]) }); pickSound(next.id)
    }
    /// A change of the look goes to every chosen clip.
    function look(part, live) {
        const some = new Set(picked), next = { clips: project.clips.map(one => some.has(one.id) ? Object.assign({}, one, { look: Object.assign({}, one.look, part) }) : one) }
        if (live) { begin(); set_(next); sought(false) } else change(next)
    }
    function join(id, kind) { change({ clips: project.clips.map(one => one.id === id ? Object.assign({}, one, { look: Object.assign({}, one.look, { transition: kind }) }) : one) }) }
    function joinAll(kind) { change({ clips: project.clips.map((one, n) => n ? Object.assign({}, one, { look: Object.assign({}, one.look, { transition: kind }) }) : one) }) }
    function tune(part, live) { const id = pickedSound, next = { sounds: project.sounds.map(one => one.id === id ? Object.assign({}, one, part) : one) }; if (live) { begin(); set_(next) } else change(next) }
    function mark(edge) {
        const one = clip
        if (!one) return Music.said(qsTr("Сначала выберите клип"))
        const second = one.start + (head - spots.get(one.id).at) * one.look.speed
        if (second < one.start || second > one.end) return Music.said(qsTr("Поставьте головку внутрь клипа"))
        const id = one.id, part = Sums.trimmed(one, edge, second, reach(one))
        change({ clips: project.clips.map(it => it.id === id ? Object.assign({}, it, part) : it) })
        if (edge === "start") seek(spots.get(id).at)
    }
    // ---- In time with the music
    readonly property var beats: Sums.beatsOn(waves[project.music?.key]?.beats, project.music, Math.max(lasts, (waves[project.music?.key]?.bins ?? 0) / 100) + 60, (waves[project.music?.key]?.bins ?? 0) / 100)
    readonly property real pace: Math.round(waves[project.music?.key]?.bpm ?? 0)
    function dance(every) {
        if (!project.music) return Music.said(qsTr("Сначала добавьте музыку"))
        if (!waves[project.music.key]) return Music.said(qsTr("Ещё слушаю песню, секунду"))
        const next = Sums.rhythm(project.clips, beats, every)
        if (!next) return Music.said(beats.length < 8 ? qsTr("В этой музыке не слышно ровного ритма") : qsTr("Видео слишком короткое для такого шага"))
        change({ clips: next }); none(); fitted(); seek(0)
        Music.undo(qsTr("Склейки стоят по ритму: ") + Ui.plural(next.length, qsTr("клип"), qsTr("клипа"), qsTr("клипов")), () => undo())
    }
    function hush() {
        const one = clip
        if (!one) return Music.said(qsTr("Сначала выберите клип"))
        if (mute(one)) return Music.said(qsTr("У этого клипа нет звука"))
        const wave = waves[one.key]
        if (!wave) { hear(one.key); return Music.said(qsTr("Ещё слушаю этот клип, секунду")) }
        const next = Sums.without(one, wave.quiet, Sums.MOST - project.clips.length + 1)
        if (!next) return Music.said(qsTr("Длинных пауз в этом клипе нет"))
        const n = spots.get(one.id).n, saved = Sums.length(one) - next.reduce((sum, it) => sum + Sums.length(it), 0), clips = project.clips.slice()
        clips.splice(n, 1, ...next); change({ clips: clips }); picked = next.map(it => it.id)
        Music.undo(qsTr("Вырезано пауз: ") + Math.max(1, next.length - 1) + qsTr(", стало короче на ") + Sums.clock(saved, true), () => undo())
    }
    function picture() { const n = Sums.under(laid, Math.min(head, lasts - 0.001)), one = project.clips[n]; if (!one) return; if (one.photo) return Music.said(qsTr("Это и есть фото")); Core.call("cutPicture", { key: one.key, second: one.hold ?? one.start + (head - laid[n].at) * one.look.speed }, (file, error) => { if (!file) return Music.said(qsTr("Не получилось сохранить кадр: ") + error); Music.offer(qsTr("Кадр сохранён рядом с видео"), qsTr("Показать"), () => System.reveal(file)) }) }

    // ---- Playing
    property real head: 0
    property bool playing: false
    property real pace_: 1                                      // 1, 2, 4 forward; -1, -2, -4 back
    function seek(time) { head = Math.max(0, Math.min(lasts, time)); sought(true) }
    function play() { if (!project.clips.length) return; if (head >= lasts - 0.05) seek(0); if (Music.playing) Music.toggle(); pace_ = 1; playing = true }
    function rest() { playing = false; pace_ = 1 }
    function toggle() { if (playing) rest(); else play() }
    function faster(way) {
        if (!project.clips.length) return
        if (!playing) { play(); pace_ = way } else pace_ = Math.sign(pace_) === way ? Math.max(-4, Math.min(4, pace_ * 2)) : way
        sought(true)
    }
    function step(frames) { rest(); seek((Math.round(head * 30) + frames) / 30) }
    /// To the nearest cut before or after the head.
    function leap(way) { const all = laid.map(one => one.at).concat([lasts]); rest(); seek(way > 0 ? all.find(at => at > head + 0.01) ?? lasts : all.reverse().find(at => at < head - 0.01) ?? 0) }

    // ---- Saving the video
    property var choice: Sums.agreed(Object.assign({ format: "mp4", quality: 1080, codec: "h264", fps: 30, grade: "normal", folder: "" }, Store.get("cutSave") ?? {}))
    function prefer(part) { choice = Sums.agreed(Object.assign({}, choice, part)); Store.set("cutSave", choice) }
    property string title: ""                                  // the file's own name, when it is not the project's
    property bool saving: false
    property real part: 0
    property string made: ""
    property string trouble: ""
    property real since: 0
    readonly property real remains: saving && part > 0.03 ? (Date.now() - since) / 1000 * (1 - part) / part : 0
    Connections { target: Core; function onEvent(name, data) { if (name === "cut-part" && root.saving) root.part = data } }
    function save() {
        if (saving || !project.clips.length) return
        if (lost) { trouble = qsTr("Не хватает файлов: ") + lost + qsTr(". Верните их на место или уберите клипы"); return }
        end(); rest(); store(); saving = true; part = 0; made = ""; trouble = ""; since = Date.now()
        const done = (file, error) => {
            saving = false; System.progress(-1)
            if (!file) { trouble = error === "Cancelled" ? "" : /no space|not enough space/i.test(error) ? qsTr("На диске не хватает места") : /folder was not found/.test(error) ? qsTr("Папки для сохранения нет на месте. Выберите другую") : /no audio track/.test(error) ? qsTr("В одном из файлов нет звука") : /no longer at|not found/.test(error) ? qsTr("Одного из файлов нет на месте") : qsTr("Видео не сохранилось: ") + String(error).slice(0, 300); if (error === "Cancelled") Music.said(qsTr("Сохранение отменено")); return }
            made = file; Music.said(qsTr("Готово: ") + file.split(/[\\/]/).pop())
            Core.call("shelfAdd", { paths: [file] }, () => Vault.read())
        }
        // FFmpeg alone saves what it can; with layers, effects and the camera the program draws every frame itself.
        const drawn = !Sums.plainly(project) && Sums.FORMATS[choice.format].length + (choice.format === "gif" ? 1 : 0) > 0
        Core.call("cutRender", { project: Object.assign({}, project, choice, { name: title.trim() || project.name, drawn: drawn, beats: drawn ? beats.filter(at => at < lasts) : [] }) }, done)
    }
    onPartChanged: if (saving) System.progress(part)
    function stop() { Core.call("cutStop", {}) }
    /// For the checks from outside ("cut:<what>=<value>").
    function trial(what, about) {
        if (what === "text") putText(about); else if (what === "words") tuneLayer({ words: about.replace(/\\n/g, "\n") }); else if (what === "sign") putSticker(about); else if (what === "tune") tuneLayer(JSON.parse(about)); else if (what === "leaf") pickLayer(project.layers[Number(about)].id)
        else if (what === "over" || what === "photo") { const all = Vault.items.filter(one => one.kind === (what === "over" ? "video" : "photo") && !one.gone).sort((a, b) => a.title < b.title ? -1 : 1); putLayer(all[Number(about)].key) }
        else if (what === "still") put([Vault.items.filter(one => one.kind === "photo" && !one.gone)[Number(about)].key])
        else if (what === "raise") raise(Number(about)); else if (what === "grab") scene.grabToImage(got => got.saveToFile(about), Qt.size(scene.width * 2, scene.height * 2)); else if (what === "leafTab") leafTab = Number(about); else if (what === "shelf") shelf = about; else if (what === "say") console.warn("LAYERS", about, JSON.stringify(project.layers.map(one => [one.kind, +one.at.toFixed(2), +one.lasts.toFixed(2), one.words || one.key, pile.of.get(one.id), +one.x.toFixed(3), +one.y.toFixed(3), +one.size.toFixed(2), Math.round(one.turn)])))
    }
}
