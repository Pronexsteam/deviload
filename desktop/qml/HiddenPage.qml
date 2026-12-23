import QtQuick
import QtQuick.Controls.Basic
// Songs and artists the listener does not want to be offered, each with a way back.
ListView {
    id: root
    readonly property var rows: { Music.hidden; Music.blocked; return Array.from(Music.blocked).map(name => ({ id: name, title: name, artist: qsTr("Артист"), image: "", person: true })).concat(Music.hiddenList()) }
    topMargin: Ui.head; bottomMargin: 140; spacing: 6; boundsBehavior: Flickable.StopAtBounds; model: rows; ScrollBar.vertical: Scroll {}
    header: Column { width: root.width - 24; spacing: 6; bottomPadding: 18
        Text { text: qsTr("Не предлагать"); color: Ui.ink; font.pixelSize: 32; font.weight: Font.DemiBold; font.letterSpacing: -0.7 }
        Text { text: qsTr("Этого не будет в радио, подборках и умной очереди. Вручную включить можно всегда"); color: Ui.soft; font.pixelSize: 14; width: parent.width; wrapMode: Text.Wrap } }
    footer: Item { width: root.width - 24; height: root.rows.length ? 0 : Math.max(260, root.height - 380); visible: !root.rows.length
        Blank { anchors.centerIn: parent; name: "hide"; title: qsTr("Здесь пусто"); note: qsTr("Чтобы песню или артиста больше не предлагали, откройте меню песни и выберите «Не предлагать»"); Pill { name: "search"; label: qsTr("Найти музыку"); onClicked: Ui.search() } } }
    delegate: Item {
        id: row
        required property var modelData
        width: root.width - 24; height: 64
        Gem { anchors.fill: parent; radius: 14; body: 0.4; hand: over }
        HoverHandler { id: over }
        Cover { visible: !row.modelData.person; x: 10; anchors.verticalCenter: parent.verticalCenter; width: 44; height: 44; radius: 12; picture: Music.picture(row.modelData.image, 96) }
        Rectangle { visible: !!row.modelData.person; x: 10; anchors.verticalCenter: parent.verticalCenter; width: 44; height: 44; radius: 22; color: Ui.wash(0.08); Icon { anchors.centerIn: parent; name: "person"; ink: "soft" } }
        Column { x: 68; width: parent.width - 220; anchors.verticalCenter: parent.verticalCenter; spacing: 3
            Text { width: parent.width; elide: Text.ElideRight; text: row.modelData.title; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText; font.capitalization: row.modelData.person ? Font.Capitalize : Font.MixedCase }
            Text { width: parent.width; elide: Text.ElideRight; text: row.modelData.artist; color: Ui.soft; font.pixelSize: 13; textFormat: Text.PlainText } }
        Pill { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; implicitHeight: 34; label: qsTr("Вернуть"); onClicked: { const name = row.modelData.title; Music.forgive(row.modelData.id); Music.said(qsTr("Снова буду предлагать: ") + name) } }
    }
}
