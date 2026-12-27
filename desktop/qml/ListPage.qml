import QtQuick
import "region.mjs" as Region
import "fast.mjs" as Fast
// Anything from the catalogue: an album, artist, playlist, mix, chart or mood.
Page {
    id: root
    property var where
    property string next
    property var sections: []
    title: where.title ?? ""; note: where.note ?? ""; round: where.sort === "artist"
    empty: where.kind === "fresh" ? qsTr("Послушайте несколько песен, и здесь появятся новинки этих артистов") : qsTr("Здесь пока пусто")
    albums: !whole || where.kind === "mix"
    numbered: whole && songs.length > 1 && songs.every(one => (one.image || "") === (songs[0].image || ""))
    readonly property bool artist: where.sort === "artist" || /^UC/.test(where.value ?? "") && !where.params
    readonly property bool whole: where.kind === "browse" && !artist && !/^FE/.test(where.value ?? "") && songs.length > 0
    // Albums can share a name: the one in the library is known by its songs.
    readonly property var ids: new Fast.Set(songs.map(one => one.id))
    extra: artist ? following : whole ? taking : null
    Component { id: following; Pill { readonly property bool on: Follow.follows(root.where.value); name: on ? "check" : "bell"; label: on ? qsTr("Вы следите") : qsTr("Следить за новым"); onClicked: Follow.turn({ id: root.where.value, title: root.title, image: root.image }) } }
    Component { id: taking; Row { spacing: 10
        Pill { readonly property var mine: Music.lists.find(one => one.title === root.title && one.songs.some(song => root.ids.has(song.id))); name: mine ? "check" : "plus"; label: mine ? qsTr("В библиотеке") : qsTr("В библиотеку"); onClicked: { if (mine) return Ui.open("own", { id: mine.id }); const id = Music.newList(root.title, root.songs.map(Music.plain)); if (/^VL/.test(root.where.value)) Bring.adopt(id, "list:" + root.where.value.slice(2), root.songs); Music.said("«" + root.title + qsTr("» теперь в ваших плейлистах")) } }
        Pill { name: "load"; label: Perks.saving.length ? qsTr("Осталось скачать: ") + Perks.saving.length : qsTr("Скачать"); onClicked: Perks.saving.length ? Perks.stopSaving() : Perks.saveAll(root.songs) } } }
    Component.onCompleted: read()
    onRetry: { asked = false; broken = false; read() }
    onEnding: if (next && !busy) read(true)
    // New music of one's own artists: gathered by Follow, nothing by the country.
    Connections { target: Follow; enabled: root.where.kind === "fresh"; function onReadingChanged() { root.read() } function onFreshChanged() { root.read() } }
    function releases() {
        const mine = Follow.fresh.filter(one => !one.often), often = Follow.fresh.filter(one => one.often), out = []
        if (mine.length) out.push({ type: "head", title: qsTr("За кем вы следите") }, { type: "grid", items: mine })
        if (often.length) out.push({ type: "head", title: qsTr("Кого вы часто слушаете") }, { type: "grid", items: often })
        entries = out; busy = Follow.reading && !out.length; broken = !Follow.reading && !out.length && asked && Follow.refused; next = ""
        if (!out.length && !Follow.reading && !asked) { asked = true; Follow.read(true) }
    }
    property bool asked: false
    function read(further) {
        if (where.kind === "fresh") return releases()
        if (where.kind === "world") { busy = true; broken = false; next = ""; return Follow.world(12, (found, whole) => { entries = found.map(section => ({ type: "shelf", section: section })); busy = !whole; broken = whole && !found.length }) }
        busy = true; broken = false
        const args = { kind: where.kind, value: where.value, params: where.params ?? "", filter: "all", language: Ui.language, continuation: further ? next : "" }
        Ui.ask("catalog", args, (data, error) => {
            busy = false
            if (!data) { broken = !further; next = ""; return }
            const cover = where.image || data.artwork?.image || ""
            if (cover) image = cover
            next = data.continuation === next ? "" : data.continuation ?? ""
            show(/^FEmusic_moods/.test(where.value ?? "") ? Region.sieve(data.sections, Region.heard(Music.history.concat(Music.liked)), root.title) : data.sections, further)
        })
    }
    // Songs are rows, everything else is cards.
    function show(more, further) {
        const out = further ? entries : [], play = further ? songs : []
        for (const section of more) {
            const tracks = section.items.filter(item => item.kind === "song")
            const mostly = tracks.length * 2 > section.items.length
            // Albums carry no pictures for their songs: they wear the album's.
            if (mostly) for (const track of tracks) if (!track.image) track.image = image
            if (mostly && (more.length === 1 || !/^FE/.test(where.value))) {
                if (section.title && !further) out.push({ type: "head", title: section.title })
                for (const item of tracks) out.push({ type: "row", item: item })
                play.push(...tracks)
            } else if (/^FE/.test(where.value) && more.length < 3) out.push({ type: "head", title: section.title }, { type: "grid", items: section.items })
            else out.push({ type: "shelf", section: section })
        }
        const at = contentY
        entries = out.slice(); songs = play.slice()
        if (further) contentY = at
    }
}
