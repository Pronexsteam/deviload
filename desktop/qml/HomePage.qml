import QtQuick
import "stats.mjs" as Stats
import "fast.mjs" as Fast
// The front page: the eclipse, the doors and the shelves.
Flickable {
    id: root
    required property var stage
    property alias scene: scene
    readonly property bool sceneSeen: visible && contentY < scene.y + scene.height
    contentHeight: column.height + 240; boundsBehavior: Flickable.StopAtBounds
    property real over: 0            // how much of it lies under the panel at the right
    property var shelves: []
    property bool broken: false
    property bool busy: true
    Component.onCompleted: read()
    // Nothing here depends on the country: the shelves grow out of what is listened to. The one who has not listened to
    // anything yet gets what the whole world knows until then.
    readonly property bool novice: Music.history.length < 6 && !Follow.artists.length
    function read() {
        broken = false; busy = true; Follow.due()
        const best = Stats.recap(Music.history, 60).songs.concat(Stats.recap(Music.history, 36500).songs), seeds = [], by = new Fast.Set()
        for (const one of best) if (seeds.length < 3 && one.artist && !by.has(one.artist)) { by.add(one.artist); seeds.push(one.item) }
        if (novice || !seeds.length) return Follow.world(6, (found, whole) => { if (!whole) return; shelves = found; busy = false; broken = !found.length; scene.starters = found[0]?.items ?? [] })
        const out = []; let left = seeds.length
        const heard = new Fast.Set(Music.history.slice(0, 200).map(one => one.id))
        seeds.forEach((seed, n) => Ui.ask("catalog", { kind: "radio", value: seed.id, language: Ui.language }, data => {
            const items = Music.songsOf(data?.sections?.[0]?.items).filter(one => !heard.has(one.id) && Music.welcome(one)).slice(0, 20)
            if (items.length > 3) out[n] = { title: qsTr("В духе «") + seed.title + "»", items: items }
            if (!--left) { shelves = out.filter(one => one); busy = false; broken = !shelves.length }
        }))
    }
    // Counted as the statistics and the stories count it, or the three would argue.
    readonly property var week: { const all = Stats.recap(Music.history, 7); return { minutes: all.minutes, image: all.songs[0]?.image ?? "", best: all.artists[0]?.name ?? "" } }
    /// Songs like a few of the favourites, or like the last ones heard, dealt together.
    function wave() {
        const from = (Music.liked.length ? Music.liked : Music.history).slice(0, 60)
        if (!from.length) { Music.shuffled = false; return Music.play(scene.starters, 0) }
        const seeds = []
        for (let n = 0; n < 40 && seeds.length < 3; n++) { const one = from[Math.floor(Math.random() * from.length)]; if (!seeds.some(seed => seed.id === one.id)) seeds.push(one) }
        let left = seeds.length; const all = []
        for (const seed of seeds) Ui.ask("catalog", { kind: "radio", value: seed.id, language: Ui.language }, data => {
            all.push(Music.songsOf(data?.sections?.[0]?.items).slice(0, 18))
            if (--left) return
            const out = [], known = new Fast.Set()
            for (let n = 0; n < 18; n++) for (const list of all) if (list[n] && !known.has(list[n].id)) { known.add(list[n].id); if (Music.welcome(list[n])) out.push(list[n]) }
            Music.play(out, 0)
        })
    }

    Column {
        id: column
        y: Ui.head - 12; width: root.width - over_ - 24; readonly property real over_: root.over; spacing: 24
        // Reckoned so that the first shelf is seen whole: the player, the tiles, the thanks, the shelf and the gaps take 604.
        Scene { id: scene; stage: root.stage; opacity: root.contentY < y + height + 90 ? 1 : 0; width: parent.width; height: Math.max(300, Math.min(460, root.height - 604)) }
        // Where to begin.
        Grid {
            id: doors
            readonly property int many: 5 + (Perks.today ? 1 : 0)
            width: parent.width; rowSpacing: 8; columnSpacing: between; columns: width > (many === 5 ? 840 : 1000) ? many : 3
            // The gap is the one, from 8 on, with which the doors end exactly on the page's line.
            readonly property int between: { const wide = Math.floor(width); for (let gap = 8; gap < 8 + columns; gap++) if ((wide - gap * (columns - 1)) % columns === 0) return gap; return 8 }
            readonly property real each: Math.floor((width - between * (columns - 1)) / columns)
            // In a narrow tile the name alone is read; cut words tell nothing.
            readonly property bool brief: each < 196
            component Way: Item {
                id: way
                property string icon
                property string name
                property string note
                property bool main: false
                default property alias face: plate.data
                signal clicked()
                width: doors.each; height: 60
                Accessible.role: Accessible.Button; Accessible.name: name; Accessible.onPressAction: clicked()
                Gem { anchors.fill: parent; hand: point; press: push }
                Rectangle { id: plate; x: 8; y: 8; width: 44; height: 44; radius: 8; color: way.main ? Ui.key : Ui.wash(0.08); Icon { visible: !!way.icon; anchors.centerIn: parent; name: way.icon || "wave"; side: 22; ink: way.main ? "on" : "ink" } }
                Column { x: 64; width: parent.width - x - 8; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                    Text { width: parent.width; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12; text: way.name; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; elide: Text.ElideRight; textFormat: Text.PlainText }
                    Text { visible: !doors.brief; width: parent.width; text: way.note; color: Ui.soft; font.pixelSize: 12; elide: Text.ElideRight; textFormat: Text.PlainText } }
                HoverHandler { id: point; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: push; onTapped: way.clicked() }
            }
            Way { main: true; icon: "wave"; name: qsTr("Моя волна"); note: qsTr("Похоже на любимое"); onClicked: root.wave() }
            Way { visible: !!Perks.today; icon: Perks.today?.slot === "night" ? "moon" : "sun"; readonly property var said: Perks.todayName.split(": "); name: said[0]; note: said.slice(1).join(": "); onClicked: Ui.open("today") }
            Way { icon: "stats"; name: qsTr("Хиты мира"); note: qsTr("По жанрам"); onClicked: Ui.open("list", { kind: "world", value: "", title: qsTr("Хиты мира") }) }
            Way { icon: "disc"; name: qsTr("Новинки"); note: qsTr("У ваших артистов"); onClicked: Ui.open("list", { kind: "fresh", value: "", title: qsTr("Новинки") }) }
            Way { icon: "moon"; name: qsTr("Настроения"); note: qsTr("Под любой момент"); onClicked: Ui.open("list", { kind: "browse", value: "FEmusic_moods_and_genres", title: qsTr("Настроения и жанры") }) }
            // The week, once there is something to tell; until then the way to everything the player can do.
            Way { visible: root.week.minutes > 0; name: qsTr("Ваша неделя"); note: root.week.minutes >= 60 ? Math.floor(root.week.minutes / 60) + qsTr(" ч ") + root.week.minutes % 60 + qsTr(" мин") : root.week.minutes + qsTr(" мин"); onClicked: Ui.open("stats")
                StoryRing { anchors.centerIn: parent; side: 44; days: 7; picture: Music.picture(root.week.image, 120) } }
            Way { visible: !(root.week.minutes > 0); icon: "more"; name: qsTr("Возможности"); note: qsTr("Звук, комнаты, пульт…"); onClicked: Ui.open("more") }
        }
        Thanks { width: parent.width }
        Shelf { visible: items.length > 0; port: root; above: column.y; width: parent.width; section: ({ title: qsTr("Недавно слушали"), items: root.recent }) }
        Shelf { visible: items.length > 0; port: root; above: column.y; width: parent.width; section: ({ title: qsTr("Новое у ваших артистов"), items: Follow.fresh.slice(0, 20) }) }
        Repeater { model: root.shelves; Shelf { port: root; above: column.y; required property var modelData; width: column.width; section: modelData } }
        Shelf { visible: items.length > 0; port: root; above: column.y; width: parent.width; section: ({ title: qsTr("Похожие исполнители"), items: Follow.near.slice(0, 20) }) }
        Pill { visible: root.broken; label: qsTr("Не удалось загрузить. Повторить"); onClicked: root.read() }
    }
    readonly property var recent: { const seen = new Fast.Set(); return Music.history.filter(item => !seen.has(item.id) && seen.add(item.id)).slice(0, 20) }
}
