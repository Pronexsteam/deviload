import QtQuick
import "stats.mjs" as Stats
// The front page: the eclipse, the doors and the shelves.
Flickable {
    id: root
    required property var stage
    property alias scene: scene
    readonly property bool sceneSeen: visible && contentY < scene.y + scene.height
    contentHeight: column.height + 240; boundsBehavior: Flickable.StopAtBounds
    property var shelves: []
    property bool broken: false
    property bool busy: true
    Component.onCompleted: read()
    // Nothing here depends on the country: the shelves grow out of what is listened to. The one who has not listened to
    // anything yet gets what the whole world knows until then.
    readonly property bool novice: Music.history.length < 6 && !Follow.artists.length
    function read() {
        broken = false; busy = true; Follow.due()
        const best = Stats.recap(Music.history, 60).songs.concat(Stats.recap(Music.history, 36500).songs), seeds = [], by = new Set()
        for (const one of best) if (seeds.length < 3 && one.artist && !by.has(one.artist)) { by.add(one.artist); seeds.push(one.item) }
        if (novice || !seeds.length) return Follow.world(6, (found, whole) => { if (!whole) return; shelves = found; busy = false; broken = !found.length; scene.starters = found[0]?.items ?? [] })
        const out = []; let left = seeds.length
        const heard = new Set(Music.history.slice(0, 200).map(one => one.id))
        seeds.forEach((seed, n) => Ui.ask("catalog", { kind: "radio", value: seed.id, language: Ui.language }, data => {
            const items = Music.songsOf(data?.sections?.[0]?.items).filter(one => !heard.has(one.id) && Music.welcome(one)).slice(0, 20)
            if (items.length > 3) out[n] = { title: qsTr("В духе «") + seed.title + "»", items: items }
            if (!--left) { shelves = out.filter(one => one); busy = false; broken = !shelves.length }
        }))
    }
    readonly property int hour: new Date().getHours()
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
            const out = [], known = new Set()
            for (let n = 0; n < 18; n++) for (const list of all) if (list[n] && !known.has(list[n].id)) { known.add(list[n].id); if (Music.welcome(list[n])) out.push(list[n]) }
            Music.play(out, 0)
        })
    }

    Column {
        id: column
        y: 91; width: root.width - 24; spacing: 28
        Scene { id: scene; stage: root.stage; opacity: root.contentY < y + height + 90 ? 1 : 0; width: parent.width; height: Math.max(400, Math.min(520, root.height - 370)) }
        Item {
            width: parent.width; height: 72
            Column {
                anchors.verticalCenter: parent.verticalCenter; spacing: 3
                Text { text: root.hour < 5 ? qsTr("Доброй ночи") : root.hour < 12 ? qsTr("Доброе утро") : root.hour < 18 ? qsTr("Добрый день") : qsTr("Добрый вечер"); color: Ui.ink; font.pixelSize: 28 }
                Text { text: qsTr("Самое время для хорошей песни."); color: Ui.soft; font.pixelSize: 13 }
            }
            Pill { visible: !!Perks.today && root.width > 760; anchors.right: parent.right; anchors.rightMargin: root.week.minutes > 0 ? Math.max(174, best.implicitWidth + 32) + 80 : 0; anchors.verticalCenter: parent.verticalCenter; name: Perks.today?.slot === "night" ? "moon" : "sun"; label: Perks.todayName; onClicked: Ui.open("today") }
            Item {
                visible: root.week.minutes > 0
                anchors.right: parent.right; width: Math.max(174, best.implicitWidth + 32) + 66; height: 80; scale: seen.pressed ? 0.975 : 1; Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Gem { anchors.fill: parent; radius: 20; hand: over; press: seen }
                HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: seen; onTapped: Ui.open("stats") }
                StoryRing { x: 12; anchors.verticalCenter: parent.verticalCenter; side: 58; days: 7; picture: Music.picture(root.week.image, 120) }
                Column {
                    x: 82; anchors.verticalCenter: parent.verticalCenter
                    Text { text: qsTr("За 7 дней"); color: Ui.soft; font.pixelSize: 12 }
                    Text { text: root.week.minutes >= 60 ? Math.floor(root.week.minutes / 60) + qsTr(" ч ") + root.week.minutes % 60 + qsTr(" мин") : root.week.minutes + qsTr(" мин"); color: Ui.ink; font.pixelSize: 19; font.weight: Font.Bold }
                    Text { id: best; text: root.week.best ? qsTr("Чаще всего: ") + root.week.best : ""; color: Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText }
                }
            }
        }
        Row {
            id: doors
            width: parent.width; spacing: 13
            readonly property bool roomy: width > 900
            readonly property real each: roomy ? (width - 52) / 5.7 : (width - 52) / 5
            Door { width: doors.roomy ? doors.each * 1.7 : doors.each; fan: doors.roomy ? (Music.liked.length > 2 ? Music.liked : root.recent).slice(0, 3) : []; name: qsTr("Моя волна"); note: qsTr("Похоже на любимое"); drawing: "wave"; onClicked: root.wave() }
            Door { width: doors.each; shift: 0.075; name: qsTr("Хиты мира"); note: qsTr("По жанрам"); drawing: "charts"; onClicked: Ui.open("list", { kind: "world", value: "", title: qsTr("Хиты мира") }) }
            Door { width: doors.each; shift: -0.09; name: qsTr("Новинки"); note: qsTr("У ваших артистов"); drawing: "fresh"; onClicked: Ui.open("list", { kind: "fresh", value: "", title: qsTr("Новинки") }) }
            Door { width: doors.each; shift: -0.19; name: qsTr("Настроения"); note: qsTr("Под любой момент"); drawing: "moods"; onClicked: Ui.open("list", { kind: "browse", value: "FEmusic_moods_and_genres", title: qsTr("Настроения и жанры") }) }
            Door { width: doors.each; shift: 0.13; name: qsTr("Возможности"); note: qsTr("Звук, комнаты, пульт…"); drawing: "more"; onClicked: Ui.open("more") }
        }
        Shelf { visible: items.length > 0; port: root; above: column.y; width: parent.width; section: ({ title: qsTr("Недавно слушали"), items: root.recent }) }
        Shelf { visible: items.length > 0; port: root; above: column.y; width: parent.width; section: ({ title: qsTr("Новое у ваших артистов"), items: Follow.fresh.slice(0, 20) }) }
        Repeater { model: root.shelves; Shelf { port: root; above: column.y; required property var modelData; width: column.width; section: modelData } }
        Shelf { visible: items.length > 0; port: root; above: column.y; width: parent.width; section: ({ title: qsTr("Похожие исполнители"), items: Follow.near.slice(0, 20) }) }
        Pill { visible: root.broken; label: qsTr("Не удалось загрузить. Повторить"); onClicked: root.read() }
    }
    readonly property var recent: { const seen = new Set(); return Music.history.filter(item => !seen.has(item.id) && seen.add(item.id)).slice(0, 20) }
}
