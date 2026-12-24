import QtQuick
import QtQuick.Controls.Basic
import "halls.mjs" as Halls
import "loads.mjs" as Sums
// Everything that has come, by days. A line of the list is the name of a day or a row of cards, so only what is seen exists.
ListView {
    id: root
    signal next()
    readonly property real wide: width - 2 * Ui.margin
    readonly property var fit: Halls.frames(wide, 236)
    readonly property int many: fit.many
    boundsBehavior: Flickable.StopAtBounds; bottomMargin: 120; cacheBuffer: 300
    model: Halls.days(Loads.got, many, Date.now())
    ScrollBar.vertical: Scroll {}
    header: Item {
        width: root.width; height: Ui.head + (Loads.got.length ? 64 : 58)
        LoadsTop { x: Ui.margin; y: Ui.browY }
        Title { x: Ui.margin; y: Ui.head; width: root.wide; text: qsTr("Готово"); note: Loads.got.length ? Ui.plural(Loads.got.length, qsTr("загрузка"), qsTr("загрузки"), qsTr("загрузок")) + (weight ? " · " + Sums.bytes(weight) : "") : ""; readonly property real weight: Loads.got.reduce((sum, one) => sum + (one.bytes || 0), 0) }
        Blank { visible: !Loads.got.length; x: (root.width - width) / 2; y: Math.max(200, root.height * 0.4 - 80); name: "s-done-0"; note: qsTr("Здесь будет всё, что скачалось"); Pill { main: true; name: "link"; label: qsTr("Скачать по ссылке"); onClicked: root.next() } }
    }
    delegate: Item {
        id: line
        required property var modelData
        width: root.width; height: modelData.day ? 58 : Math.round(root.fit.side * 9 / 16) + 48 + 20
        Text { visible: !!line.modelData.day; x: Ui.margin; y: 20; text: line.modelData.day; color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold }
        Row { visible: !line.modelData.day; x: Ui.margin; spacing: root.fit.gap; Repeater { model: line.modelData.cards; LoadCard { side: root.fit.side } } }
    }
}
