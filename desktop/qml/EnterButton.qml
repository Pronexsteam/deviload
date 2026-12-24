import QtQuick
// The sign of a service: a press signs in there, or opens what is kept there once that is done.
Item {
    id: root
    required property string service
    readonly property bool inside: !!Bring.own[service]
    readonly property string tip: Bring.opening === service ? qsTr("Окно входа открыто") : inside ? Bring.names[service] + qsTr(" подключён: моя музыка") : qsTr("Войти в ") + Bring.names[service]
    width: 42; height: 44
    Accessible.role: Accessible.Button; Accessible.name: tip; Accessible.onPressAction: Bring.enter(service)
    Brand { id: sign; anchors.centerIn: parent; service: root.service; side: 28; scale: tap.pressed ? 0.88 : over.hovered ? 1.16 : 1; Behavior on scale { SpringAnimation { spring: 5; damping: 0.35 } } }
    Rectangle { visible: root.inside; x: 29; y: 28; width: 10; height: 10; radius: 6; color: "#35d07f"; border.color: Ui.panel; border.width: 1.5 }
    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor; onHoveredChanged: Ui.hint(root, hovered) }
    TapHandler { id: tap; onTapped: { Ui.hint(root, false); Bring.enter(root.service) } }
    Component.onDestruction: Ui.hint(root, false)
}
