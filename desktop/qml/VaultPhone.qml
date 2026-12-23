import QtQuick
import QtQuick.Controls.Basic
import "qr.mjs" as Code
import "vault.mjs" as Sums
// Files to the phone and back: a code for its camera, and what is on its way.
Popup {
    id: root
    readonly property var there: Vault.phone
    anchors.centerIn: parent; width: 700; height: 440; modal: true; padding: 0; focus: true; visible: Vault.linked
    onClosed: Vault.linked = false
    Overlay.modal: Rectangle { color: "#80000000" }
    background: Sheet { radius: 20 }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 } NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 220; easing.type: Easing.OutCubic } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 120 } }
    contentItem: Item {
        QrPlate { x: 28; y: 28; width: 290; height: 290; code: Vault.link ? Code.qr(Vault.link) : []; on: !!Vault.link }
        Row { x: 28; y: 336; spacing: 9
            Rectangle { width: 9; height: 9; radius: 6; anchors.verticalCenter: parent.verticalCenter; color: root.there?.connected ? "#4fd18b" : "#e0a030" }
            Text { width: 270; elide: Text.ElideRight; text: root.there?.connected ? qsTr("На связи: ") + root.there.device : qsTr("Жду телефон…"); color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText } }
        Pill { x: 28; y: 370; name: "close"; label: qsTr("Выключить связь"); onClicked: Vault.hang() }
        Press { anchors.right: parent.right; anchors.margins: 16; y: 16; name: "close"; tip: qsTr("Закрыть окно. Связь останется"); onClicked: root.close() }
        Text { x: 350; y: 30; width: 290; wrapMode: Text.Wrap; text: qsTr("Наведите камеру на код"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold; font.letterSpacing: -0.7 }
        Text { x: 350; y: 72; width: 320; wrapMode: Text.Wrap; lineHeight: 1.3; text: qsTr("Телефон должен быть в том же Wi-Fi. На открытой странице можно забрать файлы и прислать свои."); color: Ui.soft; font.pixelSize: 13 }
        ListView {
            x: 350; y: 150; width: 322; height: 262; clip: true; spacing: 8; boundsBehavior: Flickable.StopAtBounds
            model: Array.from(root.there?.offers ?? []).map(one => Object.assign({ mine: true, sent: one.received }, one)).concat(Array.from(root.there?.files ?? []))
            delegate: Item {
                id: row
                required property var modelData
                readonly property bool asks: modelData.state === "waiting"
                width: 322; height: asks ? 92 : 56
                Gem { anchors.fill: parent; radius: 12; body: 0.6; chosen: row.asks }
                Text { x: 16; y: 10; width: 290; elide: Text.ElideMiddle; text: row.modelData.name; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText }
                Text { x: 16; y: 31; text: Sums.bytes(row.modelData.size) + " · " + (row.modelData.mine ? ({ waiting: qsTr("телефон хочет прислать"), accepted: qsTr("начинаю"), declined: qsTr("отказано"), receiving: Math.floor(row.modelData.sent / row.modelData.size * 100) + "%", done: qsTr("получено"), failed: qsTr("не получилось") })[row.modelData.state]
                    : row.modelData.done ? qsTr("на телефоне") : row.modelData.sent > 0 ? Math.floor(row.modelData.sent / Math.max(1, row.modelData.size) * 100) + "%" : qsTr("ждёт телефон")); color: Ui.soft; font.pixelSize: 12 }
                Row { visible: row.asks; x: 12; y: 52; spacing: 8; Pill { implicitHeight: 32; main: true; label: qsTr("Принять"); onClicked: Vault.answer(row.modelData.id, true) } Pill { implicitHeight: 32; label: qsTr("Отказать"); onClicked: Vault.answer(row.modelData.id, false) } }
            }
        }
    }
}
