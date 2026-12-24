import QtQuick
// For checks only, and made only when a check asks (see Mini.check). It tells what the program holds and it presses things
// by their name, not by coordinates, so a check outlives a change of layout.
// The words after "minicheck:?" are a verb and its matter, split by "|":
//   say|label          a line "PROBE label {json}" with the state
//   press|path         a press by the pointer in the middle of what the path names; hover|path only brings the pointer there
//   list|path          the names of everything that can be pointed at under the path, to find the right one
//   drag|path|dy       the thing is taken, carried dy points down and let go
//   away               a press beside the menu that is open, which closes it
//   end                the song is taken a second and a half before its end
// A path is parts split by "/", each looked for inside the one before: n=plus (the sign of a button; "n=heart,loved"
// takes either), t=text (a word, a tip, a label), type=TrackRow, id=someObjectName, s=1 (the sleeve next to the planet),
// q=2 (the third song of the queue). "#2" takes the third of them, "#-1" the last. "@0.25" at the end presses a quarter
// of the way along instead of in the middle.
QtObject {
    id: probe
    property Window home
    property Window small

    function kids(item) { return Array.from(item.children ?? []) }
    function type(item) { return String(item).split("_QMLTYPE")[0].split("_QML_")[0].split("(")[0] }
    function seen(item) { return item.visible && item.opacity > 0.05 && item.enabled }
    function is(item, key, value) {
        if (key === "n") return value.split(",").includes(item.name) && (item.clicked !== undefined || item.side !== undefined)
        if (key === "s") return item.n !== undefined && item.far !== undefined && Math.round(item.s) === Number(value) && !!item.item
        if (key === "q") return item.mine !== undefined && item.now !== undefined && item.index === Number(value)
        if (key === "type") return type(item) === value
        if (key === "id") return item.objectName === value
        if (value.endsWith("*")) return !!item.text?.startsWith?.(value.slice(0, -1))     // a key whose text counts down
        return item.tip === value || item.label === value || item.text === value || item.title === value && item.height < 90 || item.Accessible.name === value
    }
    // Everything seen under an item that answers to one part of a path, in the order of the picture.
    function all(root, part) {
        const [rule] = part.split("#"), eq = rule.indexOf("="), key = rule.slice(0, eq), value = rule.slice(eq + 1), out = []
        const walk = item => { for (const one of kids(item)) { if (!seen(one)) continue; if (is(one, key, value)) out.push(one); else walk(one) } }
        walk(root)
        return out
    }
    function find(path) {
        let at = home.contentItem
        const parts = path.split("/")
        if (parts[0] === "mini") { at = small.contentItem; parts.shift() }
        for (const part of parts) {
            const found = all(at, part), n = Number(part.split("#")[1] ?? 0)
            at = found[n < 0 ? found.length + n : n]
            if (!at) return null
        }
        return at
    }
    // A list or a page is turned until the thing is in sight.
    function reveal(item) {
        for (let up = item.parent; up; up = up.parent) {
            if (up.contentY === undefined || up.contentHeight === undefined || up.contentHeight <= up.height) continue
            const y = item.mapToItem(up, 0, item.height / 2).y
            if (y < 90 || y > up.height - 100) up.contentY = Math.max(up.originY, Math.min(up.originY + up.contentHeight - up.height, up.contentY + y - up.height / 2))
        }
    }
    function point(verb, matter, dy) {
        const [path, part] = matter.split("@")
        const item = find(path)
        if (!item) return console.warn("PROBE-MISS", verb, path)
        reveal(item)
        const win = path.startsWith("mini/") ? small : home, at = item.mapToItem(null, item.width * Number(part ?? 0.5), item.height / 2)
        if (at.x < 0 || at.y < 0 || at.x > win.width || at.y > win.height) return console.warn("PROBE-MISS", verb, path, "it is outside the window at", Math.round(at.x), Math.round(at.y))
        System.point(win, "move", at.x, at.y)
        if (verb === "hover") return
        System.point(win, "down", at.x, at.y)
        if (verb === "drag") for (let n = 1; n <= 8; n++) System.point(win, "move", at.x, at.y + dy * n / 8)
        System.point(win, "up", at.x, at.y + (dy ?? 0))
    }
    function list(path) {
        const root = path ? find(path) : home.contentItem, out = []
        const walk = item => { for (const one of kids(item)) { if (!seen(one)) continue
            if (one.clicked !== undefined || one.chosen !== undefined && one.item !== undefined) out.push(type(one) + " " + (one.name ?? "") + " " + (one.tip || one.label || one.item?.title || ""))
            walk(one) } }
        if (root) walk(root)
        console.warn("PROBE-LIST", JSON.stringify(out))
    }
    function one(path) { return all(home.contentItem, path)[0] ?? null }
    // The planet is asked after on every page, seen or not: it keeps moving behind the others.
    function deep(item, name) { if (type(item) === name) return item; for (const one of kids(item)) { const got = deep(one, name); if (got) return got } return null }
    // In sight, whether or not it can be pressed: what lies under a menu is out of reach and still has to be there.
    function drawn(item, name) { if (!item.visible || item.opacity < 0.05) return false; if (type(item) === name) return true; for (const one of kids(item)) if (drawn(one, name)) return true; return false }
    function state() {
        const planet = deep(home.contentItem, "Scene"), word = item => item ? item.id : "", titles = items => Array.from(items ?? []).map(item => item.id)
        return {
            section: Ui.section, host: Ui.host, page: Ui.page.name, view: Ui.view, side: Ui.side, theme: Ui.themeId, language: Ui.language, tucked: Ui.tucked, stowed: Ui.stowed,
            glass: Ui.glass, coverlight: Ui.coverlight, wide: Ui.wide, living: Ui.living, tray: Ui.tray, covered: Ui.covered, rowsSeen: drawn(home.contentItem, "TrackRow"), floating: Ui.floating, width: home.width, height: home.height,
            song: word(Music.song), title: Music.song?.title ?? "", index: Music.index, queue: titles(Music.queue), playing: Music.playing, wanted: Music.wanted, loading: Music.loading,
            trouble: Music.trouble, position: +Music.position.toFixed(2), duration: +Music.duration.toFixed(2), volume: +Music.volume.toFixed(2), muted: Music.muted, rate: Music.rate,
            shuffled: Music.shuffled, smart: Music.smart, repeat: Music.repeat, endless: Music.endless, share: Music.share, cross: Music.cross, seamless: Music.seamless, mixing: Music.mixing,
            liked: titles(Music.liked), lists: Array.from(Music.lists).map(list => [list.title, list.songs.length]), hidden: Music.hidden.size,
            saving: titles(Perks.saving), part: +Perks.part.toFixed(2), saved: Perks.saved, kind: Perks.kind, polite: Perks.polite, skipping: Perks.skipping, discord: Perks.discord,
            sleeping: Perks.sleeping, dj: Dj.on, often: Dj.often, letters: Verse.letters,
            planet: planet ? { at: planet.at, ring: +planet.ring.toFixed(3), front: word(planet.front) } : null,
            apps: one("type=Sections")?.open ?? false, mini: small.visible, shown: home.visible, film: Kino.film?.id ?? "", kino: Kino.page.name, hall: Kino.big, level: Kino.deck?.level ?? 0, gate: Kino.deck?.gate ?? "", opening: Bring.opening, typing: home.typing,
            advised: Array.from(Kino.advised).map(one => one.reason), sought: Kino.asked.map(one => one.text), asked: Ui.asked.map(one => one.text), hints: one("type=Advice")?.list ?? [], loads: Loads.page,
            room: !!one("type=RoomBody"), vault: Vault.only || Vault.kind, cut: Cut.editing, morph: Morph.only,
        }
    }
    function run(what) {
        const [verb, matter, more] = what.split("|")
        if (verb === "say") console.warn("PROBE", matter, JSON.stringify(state()))
        else if (verb === "list") list(matter)
        else if (verb === "end") Music.seek(Music.duration - 1.5)
        else if (verb === "away") for (const type of ["down", "up"]) System.point(home, type, 130, home.height - 200)
        else point(verb, matter, more === undefined ? undefined : Number(more))
    }
}
