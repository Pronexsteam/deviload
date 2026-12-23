import QtQuick
Panel {
    id: root
    title: qsTr("Пульт с телефона")
    Component.onCompleted: Phone.start()
    Item {
        width: parent.width; height: width
        QrPlate { anchors.fill: parent; code: Phone.code; on: Phone.on }
        Bars { visible: Phone.busy; anchors.centerIn: parent; side: 44; heard: false }
        Text { visible: !!Phone.trouble; anchors.centerIn: parent; width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: Phone.trouble; color: Ui.ink; font.pixelSize: 14 }
    }
    Row { spacing: 9; visible: Phone.on
        Rectangle { width: 9; height: 9; radius: 6; anchors.verticalCenter: parent.verticalCenter; color: Phone.near ? "#4fd18b" : "#e0a030"; SequentialAnimation on opacity { running: Phone.on && !Phone.near && root.visible; loops: Animation.Infinite; alwaysRunToEnd: true; NumberAnimation { to: 0.3; duration: 700 } NumberAnimation { to: 1; duration: 700 } } }
        Text { text: Phone.near ? qsTr("Телефон на связи") : qsTr("Жду телефон…"); color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium } }
    Repeater { model: [qsTr("Подключите телефон к тому же Wi-Fi, что и компьютер."), qsTr("Наведите камеру на код и откройте ссылку."), qsTr("Если Windows спросит про доступ к сети, разрешите частные сети.")]
        Row { required property string modelData; required property int index; spacing: 10
            Text { text: index + 1; color: Ui.red; font.pixelSize: 14; font.weight: Font.DemiBold }
            Text { width: 280; wrapMode: Text.Wrap; text: modelData; color: Ui.soft; font.pixelSize: 13 } } }
    Pill { visible: Phone.on || !!Phone.trouble; name: Phone.on ? "close" : "phone"; label: Phone.on ? qsTr("Выключить пульт") : qsTr("Попробовать ещё раз"); onClicked: { if (Phone.on) { Phone.stop(); Ui.side = "" } else Phone.start() } }
}
