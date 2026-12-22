import QtQuick
import "export.mjs" as Papers
// The listener's own pages: favourites, history, one playlist.
Page {
    id: root
    property string which
    property string list
    readonly property var own: Music.lists.find(one => one.id === list)
    readonly property var from: which === "liked" ? Music.liked : which === "history" ? Music.history : which === "today" ? Perks.today?.items ?? [] : own?.songs ?? []
    title: which === "liked" ? qsTr("Избранное") : which === "history" ? qsTr("История") : which === "today" ? Perks.todayName || qsTr("Плейлист дня") : own?.title ?? qsTr("Плейлист")
    note: from.length ? Ui.plural(from.length, qsTr("песня"), qsTr("песни"), qsTr("песен")) + (which === "history" ? "" : length()) : ""
    empty: which === "liked" ? qsTr("Нажмите на сердечко у песни, и она появится здесь") : which === "history" ? qsTr("Здесь будет всё, что вы слушали") : which === "today" ? qsTr("Послушайте ещё немного, и плейлист соберётся сам") : qsTr("Добавьте песни через «⋯»")
    about: which === "own" ? { list: list } : ({})
    // Songs brought from elsewhere may come without their length: a wrong sum is worse than none.
    function length() { if (from.some(item => !item.duration)) return ""; const s = from.reduce((sum, item) => sum + (item.duration || 0), 0); return s ? " · " + (s >= 3600 ? Math.floor(s / 3600) + qsTr(" ч ") : "") + Math.max(1, Math.floor(s / 60) % 60) + qsTr(" мин") : "" }
    function day(when) {
        const then = new Date(when), now = new Date(); then.setHours(0, 0, 0, 0); now.setHours(0, 0, 0, 0)
        const days = Math.round((now - then) / 86400000)
        return days <= 0 ? qsTr("Сегодня") : days === 1 ? qsTr("Вчера") : days < 7 ? qsTr("На этой неделе") : Qt.locale("ru_RU").standaloneMonthName(then.getMonth())
    }
    function build() {
        const at = contentY, out = []
        let head = ""
        for (const item of from) {
            if (which === "history") { const name = day(item.when); if (name !== head) out.push({ type: "head", title: head = name }) }
            out.push({ type: "row", item: item })
        }
        const seen = new Set()
        songs = from.filter(item => !seen.has(item.id) && seen.add(item.id))
        entries = out
        if (at > 0) contentY = at
    }
    onFromChanged: build()
    Component.onCompleted: build()
    sortable: (which === "own" || which === "liked") && from.length > 1
    onMoved: (a, b) => Music.arrange(which === "liked" ? "liked" : list, a, b)
    onNamed: text => Music.rename(list, text)
    extra: which === "own" || which === "liked" && from.length ? tools : which === "history" && from.length ? forget : null
    readonly property int missing: from.filter(item => !Files.has(item)).length
    function deeds() {
        const paper = kind => ["list", qsTr("Выгрузить ") + kind.toUpperCase(), () => Ui.keep(title + "." + kind, Papers.exportLibrary({ favorites: [], playlists: [{ name: title, items: from }] }, kind))]
        return [].concat(which === "own" ? [["pen", qsTr("Переименовать"), () => { naming = true }]] : [], from.length ? [paper("csv"), paper("m3u"), paper("json")] : [],
            which === "own" ? [["trash", qsTr("Удалить плейлист"), () => { const gone = own; Music.dropList(list); Ui.back(); Music.undo(qsTr("Плейлист «") + gone.title + qsTr("» удалён"), () => Music.putList(gone)) }]] : [])
    }
    Component { id: tools; Row { spacing: 10
        Pill { visible: root.from.length > 0; enabled: root.missing > 0; name: root.missing ? "load" : "check"; label: Perks.saving.length ? qsTr("Осталось скачать: ") + Perks.saving.length : root.missing ? qsTr("Скачать") : qsTr("Скачано"); onClicked: Perks.saving.length ? Perks.stopSaving() : Perks.saveAll(root.from) }
        Pill { id: rest; name: "dots"; label: qsTr("Ещё"); onClicked: Ui.menu(null, { choices: () => root.deeds() }, rest.mapToItem(null, 0, rest.height + 6)) } } }
    Component { id: forget; Pill { name: "trash"; label: qsTr("Очистить"); property bool sure: false; onClicked: { if (!sure) { sure = true; label = qsTr("Точно очистить?"); return } Music.forgetHistory() } } }
}
