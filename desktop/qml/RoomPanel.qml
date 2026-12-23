import QtQuick
Panel {
    id: root
    title: Ui.section === "cinema" ? qsTr("Смотреть вместе") : qsTr("Слушать вместе")
    RoomBody { width: parent.width; film: Ui.section === "cinema" }
}
