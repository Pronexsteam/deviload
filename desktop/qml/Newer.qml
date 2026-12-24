import QtQuick
// A new version is out: said once a day in every section, beside the menu. The sign in the menu stays until it is put in.
Item {
    id: root
    required property Item behind
    width: 340; height: all.height + 36
    readonly property bool busy: Fresh.bringing
    Accessible.role: Accessible.Notification; Accessible.name: title.text
    Glass { anchors.fill: parent; radius: 24; behind: root.behind; dark: 1 }
    MouseArea { anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: event => event.accepted = true }
    Column {
        id: all
        x: 18; y: 18; width: parent.width - 36; spacing: 16
        Item {
            width: parent.width; height: Math.max(44, words.height)
            Rectangle { width: 44; height: 44; radius: 14; color: Ui.red; Icon { anchors.centerIn: parent; name: Fresh.file ? "check" : "load"; ink: "white"; side: 22 } }
            Column { id: words; x: 58; width: parent.width - x - 26; spacing: 4
                Text { id: title; width: parent.width; wrapMode: Text.Wrap; text: qsTr("Вышла версия ") + Fresh.version; color: Ui.ink; font.pixelSize: 16; font.weight: Font.DemiBold; textFormat: Text.PlainText }
                Text { width: parent.width; wrapMode: Text.Wrap; color: Ui.soft; font.pixelSize: 13; lineHeight: 1.2; textFormat: Text.PlainText
                    text: Fresh.trouble ? Fresh.trouble : root.busy ? qsTr("Скачиваю ") + Math.round(Fresh.part * 100) + " %" : Fresh.file ? qsTr("Скачана. Нужен только перезапуск") : Fresh.can ? qsTr("Плеер перезапустится сам, всё останется на месте") : qsTr("Скачайте её на странице выпуска") } }
            Press { anchors.right: parent.right; anchors.rightMargin: -8; y: -8; name: "close"; side: 16; pad: 16; tip: qsTr("Закрыть"); onClicked: Fresh.later() }
        }
        Rectangle { visible: root.busy; width: parent.width; height: 4; radius: 2; color: Ui.wash(0.14); Rectangle { width: Math.max(4, parent.width * Fresh.part); height: 4; radius: 2; color: Ui.red; Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } } } }
        Row { visible: !root.busy; spacing: 8
            Pill { main: true; label: Fresh.file ? qsTr("Перезапустить") : Fresh.trouble ? qsTr("Ещё раз") : Fresh.can ? qsTr("Обновить") : qsTr("Открыть страницу"); onClicked: Fresh.go() }
            Pill { visible: Fresh.notes !== "" && Fresh.can; label: qsTr("Что нового"); onClicked: Qt.openUrlExternally(Fresh.notes) }
            Pill { visible: !Fresh.notes || !Fresh.can; label: qsTr("Позже"); onClicked: Fresh.later() }
        }
    }
}
