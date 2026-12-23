import QtQuick
// The download of one song: an arrow, a cross while it is on its way, a tick when it lies on this computer.
Press {
    id: root
    property var item: null
    readonly property bool busy: !!item && Perks.saving.some(one => one.id === item.id)
    readonly property bool has: !busy && Files.has(item)
    name: busy ? "close" : has ? "check" : "load"
    tip: busy ? qsTr("Остановить скачивание") : has ? qsTr("Скачано. Показать файл") : qsTr("Скачать")
    onClicked: busy ? Perks.stop(item) : has ? System.reveal(Files.twin(item).file) : Perks.save(item)
}
