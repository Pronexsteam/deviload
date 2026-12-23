import QtQuick
import "export.mjs" as Papers
import "fast.mjs" as Fast
// The listener's own pages: favourites, history, one playlist.
Page {
    id: root
    property string which
    property string list
    sign: which === "liked" ? "heart" : which === "history" ? "clock" : "list"; offers: true
    readonly property var own: Music.lists.find(one => one.id === list)
    readonly property var from: which === "liked" ? Music.liked : which === "history" ? Music.history : which === "today" ? Perks.today?.items ?? [] : own?.songs ?? []
    title: which === "liked" ? qsTr("Избранное") : which === "history" ? qsTr("История") : which === "today" ? Perks.todayName || qsTr("Плейлист дня") : own?.title ?? qsTr("Плейлист")
    note: from.length ? Ui.plural(from.length, qsTr("песня"), qsTr("песни"), qsTr("песен")) + (which === "history" ? "" : length()) : ""
    empty: which === "liked" ? qsTr("Нажмите на сердечко у песни, и она появится здесь") : which === "history" ? qsTr("Здесь будет всё, что вы слушали") : which === "today" ? qsTr("Послушайте ещё немного, и плейлист соберётся сам") : qsTr("Добавьте песни через «⋯»")
    pictures: Music.faces(from).slice(0, 4)
    badge: which === "liked" ? "loved" : which === "history" ? "clock" : ""
    about: which === "own" ? { list: list } : ({})
    // Songs brought from elsewhere may come without their length: a wrong sum is worse than none.
    function length() { if (from.some(item => !item.duration)) return ""; const s = from.reduce((sum, item) => sum + (item.duration || 0), 0); return s ? " · " + (s >= 3600 ? Math.floor(s / 3600) + qsTr(" ч ") : "") + Math.max(1, Math.floor(s / 60) % 60) + qsTr(" мин") : "" }
    // The days are counted once for the whole list: a date for every song of a long history is what made this page slow to open.
    function days() {
        const today = new Date(); today.setHours(0, 0, 0, 0)
        const back = n => new Date(today.getFullYear(), today.getMonth(), today.getDate() - n).getTime(), now = today.getTime(), before = back(1), week = back(6), names = {}
        return when => {
            if (when >= now) return qsTr("Сегодня"); if (when >= before) return qsTr("Вчера"); if (when >= week) return qsTr("На этой неделе")
            const month = new Date(when).getMonth(); return names[month] ?? (names[month] = Qt.locale().standaloneMonthName(month))
        }
    }
    property bool made: false
    function build() {
        if (!made) return
        const at = contentY, out = [], day = which === "history" ? days() : null, seen = new Fast.Set()
        let head = ""
        for (const item of from) {
            if (day) { const name = day(item.when); if (name !== head) out.push({ type: "head", title: head = name }) }
            out.push({ type: "row", item: item })
        }
        songs = from.filter(item => !seen.has(item.id) && seen.add(item.id))
        entries = out
        if (at > 0) contentY = at
    }
    onFromChanged: build()
    Component.onCompleted: { made = true; build() }
    sortable: (which === "own" || which === "liked") && from.length > 1
    onMoved: (a, b) => Music.arrange(which === "liked" ? "liked" : list, a, b)
    onNamed: text => Music.rename(list, text)
    extra: which === "own" || which === "liked" && from.length ? tools : which === "history" && from.length ? forget : null
    // The playlist on YouTube or Spotify this one follows.
    readonly property var source: which === "own" ? Bring.sources[list] : undefined
    property bool linking: false
    readonly property bool missing: from.some(item => !Files.has(item))
    function deeds() {
        const paper = kind => ["list", qsTr("Выгрузить ") + kind.toUpperCase(), () => Ui.keep(title + "." + kind, Papers.exportLibrary({ favorites: [], playlists: [{ name: title, items: from }] }, kind))]
        return [].concat(which === "own" ? [["pen", qsTr("Переименовать"), () => { naming = true }]].concat(source ? [["link", qsTr("Скопировать ссылку"), () => { System.copyText(source.url); Music.said(qsTr("Ссылка скопирована")) }], ["close", qsTr("Отвязать плейлист"), () => Bring.untie(list)]] : [["link", qsTr("Привязать плейлист по ссылке"), () => { linking = true }]]) : [], from.length ? [paper("csv"), paper("m3u"), paper("json")] : [],
            which === "own" ? [["trash", qsTr("Удалить плейлист"), () => { const gone = own; Music.dropList(list); Ui.back(); Music.undo(qsTr("Плейлист «") + gone.title + qsTr("» удалён"), () => Music.putList(gone)) }]] : [])
    }
    Component { id: tools; Row { spacing: 10
        Entry { id: address; visible: root.linking; width: 300; hint: qsTr("Ссылка на плейлист YouTube или Spotify"); limit: 500; onVisibleChanged: if (visible) focus_(); onAccepted: if (!text.trim() || Bring.tie(root.list, text)) { clear(); root.linking = false } }
        Pill { visible: root.linking; main: true; name: "check"; label: qsTr("Привязать"); onClicked: address.accepted() }
        Pill { visible: !!root.source && !root.linking; enabled: !Bring.running && !Bring.reading; name: "loop"; label: Bring.renewing === root.list ? qsTr("Синхронизирую…") : qsTr("Синхронизировать"); onClicked: Bring.renew(root.list) }
        Pill { visible: root.from.length > 0 && !root.linking; enabled: root.missing; name: root.missing ? "load" : "check"; label: Perks.saving.length ? qsTr("Осталось скачать: ") + Perks.saving.length : root.missing ? qsTr("Скачать") : qsTr("Скачано"); onClicked: Perks.saving.length ? Perks.stopSaving() : Perks.saveAll(root.from) }
        Pill { id: rest; visible: !root.linking; name: "dots"; label: qsTr("Ещё"); onClicked: Ui.menu(null, { choices: () => root.deeds() }, rest.mapToItem(null, 0, rest.height + 6)) } } }
    Component { id: forget; Pill { name: "trash"; label: qsTr("Очистить"); property bool sure: false; onClicked: { if (!sure) { sure = true; label = qsTr("Точно очистить?"); return } Music.forgetHistory() } } }
}
