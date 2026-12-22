import QtQuick
Panel {
    id: root
    title: qsTr("Слушать вместе")
    Component.onCompleted: Room.look()
    component Said: Text { width: parent.width; wrapMode: Text.Wrap; color: Ui.soft; font.pixelSize: 13; lineHeight: 1.2 }
    // Two moons round one sun: who leads and who listens.
    Item {
        width: parent.width; height: 150
        Rectangle { anchors.centerIn: parent; width: 122; height: 122; radius: 61; color: "transparent"; border.color: Ui.line; border.width: 1.5 }
        Item { id: orbit; anchors.centerIn: parent; width: 122; height: 122; RotationAnimation on rotation { running: root.visible && !!Room.mode; from: 0; to: 360; duration: 16000; loops: Animation.Infinite }
            Repeater { model: Room.mode === "guest" ? 1 : Math.min(8, Room.listeners); Rectangle { required property int index; readonly property real turn: index * 2.4; x: 61 + Math.cos(turn) * 61 - 9; y: 61 + Math.sin(turn) * 61 - 9; width: 18; height: 18; radius: 9; color: Ui.high; border.color: Ui.ink; border.width: 1.5 } } }
        Cover { anchors.centerIn: parent; width: 78; height: 78; radius: 39; ball: 1; picture: Music.picture(Music.song?.image, 240) }
    }
    Column {
        visible: !Room.mode; width: parent.width; spacing: 12
        Said { text: qsTr("Включайте музыку, а друг в другом месте услышит ту же секунду той же песни. По сети идут только название и время, звук у каждого свой.") }
        Pill { name: "room"; label: Room.busy ? qsTr("Минуту…") : Room.helper ? qsTr("Открыть комнату") : qsTr("Скачать модуль и открыть"); main: true; enabled: !Room.busy; onClicked: Room.host() }
        Said { visible: !Room.helper; text: qsTr("Для первой комнаты плеер скачает с GitHub модуль Cloudflare (cloudflared, 53 МБ) и проверит его подпись.") }
        Panel.Head { text: qsTr("Меня пригласили") }
        Entry { id: invite; width: parent.width; hint: qsTr("Ссылка на комнату"); limit: 300; onAccepted: Room.join(text) }
        Pill { visible: Room.busy; name: "close"; label: qsTr("Отмена"); onClicked: Room.leave() }
        Pill { visible: !Room.busy; name: "right"; label: qsTr("Войти"); enabled: !!invite.text && !Room.busy; onClicked: Room.join(invite.text) }
    }
    Column {
        visible: !!Room.mode; width: parent.width; spacing: 12
        Text { width: parent.width; wrapMode: Text.Wrap; color: Ui.ink; font.pixelSize: 17; font.weight: Font.DemiBold; text: Room.mode === "guest" ? qsTr("Музыку ведёт друг") : !Room.listeners ? qsTr("Комната открыта, пока никого") : qsTr("С вами ") + (Room.listeners === 1 ? qsTr("один слушатель") : Ui.plural(Room.listeners, qsTr("слушатель"), qsTr("слушателя"), qsTr("слушателей"))) }
        Said { text: Room.mode === "guest" ? qsTr("Песни, паузу и место выбирает хозяин комнаты. Громкость и звук остаются вашими.") : qsTr("Отправьте ссылку другу. Она открывается в DevilMusic или Deviload. Новая комната начинает отвечать примерно через полминуты. Пока комната открыта, у ссылки есть доступ только к названию песни и времени.") }
        Pill { visible: Room.mode === "host"; name: "link"; label: qsTr("Скопировать ссылку"); main: true; onClicked: Music.said(System.copyText(Room.link) ? qsTr("Ссылка скопирована") : qsTr("Не получилось скопировать")) }
        Pill { name: "close"; label: Room.mode === "host" ? qsTr("Закрыть комнату") : qsTr("Выйти"); onClicked: Room.leave() }
    }
    Said { visible: !!Room.note; text: Room.note; color: Ui.high }
}
