import QtQuick
// The upper row of the downloads: where they go, and what can be done with all of them at once.
Row {
    id: root
    spacing: 10
    readonly property string name: Loads.page
    Pill { id: where; height: Ui.brow; Spot { name: "loads-where"; round: Ui.brow / 2 } name: "folder"; label: Loads.place.split(/[\\/]/).filter(part => part).pop() || qsTr("Папка")
        onClicked: Ui.menu(null, { choices: () => [["folder", qsTr("Открыть папку"), () => System.reveal(Loads.place)], ["tone", qsTr("Скачивать в другую"), () => Ui.pick("loads")]] }, where.mapToItem(null, 0, where.height + 6)) }
    Pill { height: Ui.brow; visible: Loads.running > 1 && (root.name === "new" || root.name === "now"); name: "pause"; label: qsTr("Всё на паузу"); onClicked: Loads.pauseAll() }
    Pill { height: Ui.brow; visible: root.name !== "done" && root.name !== "follow" && Loads.jobs.some(one => one.status === "paused" && root.name !== "bad" || one.status === "interrupted" && root.name !== "now"); name: "play"; label: qsTr("Продолжить всё"); onClicked: Loads.resumeAll() }
    Pill { height: Ui.brow; visible: Loads.got.length > 0 && root.name === "done"; name: "trash"; label: qsTr("Очистить список"); onClicked: Loads.clear() }
}
