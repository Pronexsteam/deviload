import QtQuick
import "fast.mjs" as Fast
// Everything that plays without the internet: the listener's folders, songs saved here, songs Deviload has downloaded.
Page {
    id: root
    title: qsTr("Скачанное")
    note: (songs.length ? Ui.plural(songs.length, qsTr("песня"), qsTr("песни"), qsTr("песен")) + qsTr(" играют без интернета") : "") + (Files.scanning ? (songs.length ? " · " : "") + qsTr("читаю папку: ") + Files.scanned : "")
    empty: qsTr("Скачайте песню через «⋯» или добавьте папку с музыкой")
    hollow: qsTr("Музыка, которая играет без интернета"); sign: "s-kept-0"; offers: true
    deed: Component { Pill { main: true; name: "folder"; label: qsTr("Добавить папку"); onClicked: Ui.pick("folder") } }
    readonly property string mark: Files.gone.size + "|" + Files.kept.length + "|" + Files.theirs.length + "|" + Files.local.length + "|" + (Files.local[Files.local.length - 1]?.id ?? "")
    onMarkChanged: build()
    Component.onCompleted: { build(); Files.shared() }
    function build() {
        const at = contentY, out = [], all = [], seen = new Fast.Set()
        const put = (name, list) => {
            const rest = list.filter(item => !Files.gone.has(item.file) && !seen.has(item.id) && seen.add(item.id))
            if (!rest.length) return
            out.push({ type: "head", title: name }); for (const item of rest) { out.push({ type: "row", item: item }); all.push(item) }
        }
        put(qsTr("Сохранено здесь"), Files.kept); put(qsTr("Скачано в Deviload"), Files.theirs); put(qsTr("Ваши папки"), Files.local)
        songs = all; entries = out
        if (at > 0) contentY = at
    }
    extra: Component { Pill { id: door; name: "folder"; label: Files.roots.length ? qsTr("Папки") : qsTr("Добавить папку"); onClicked: Files.roots.length ? Ui.menu(null, { choices: () => root.folders() }, door.mapToItem(null, 0, door.height + 6)) : Ui.pick("folder") } }
    function folders() {
        return [["plus", qsTr("Добавить папку"), () => Ui.pick("folder")], ["loop", qsTr("Проверить снова"), () => Files.scan()]]
            .concat(Files.roots.map(path => ["close", qsTr("Убрать ") + path.split("\\").pop(), () => { Files.drop(path); Music.said(qsTr("Папка убрана из плеера, файлы на месте")) }]))
    }
}
