import QtQuick
import QtQuick.Controls.Basic
import "news.mjs" as Told
// What is new: this version and the one before it in full, the earlier ones below, each opened by a press.
Popup {
    id: root
    anchors.centerIn: parent; width: 620; height: Math.min(parent.height - 96, 720); modal: true; padding: 0; focus: true
    Overlay.modal: Rectangle { color: "#80000000" }
    background: Sheet { radius: 22 }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 } NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: 240; easing.type: Easing.OutCubic } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 120 } }
    component Part: Column {
        id: part
        property string name
        property var lines: []
        visible: lines.length > 0; width: parent.width; spacing: 10
        Text { text: part.name; color: Ui.soft; font.pixelSize: 13; font.weight: Font.Medium }
        Repeater { model: part.lines; Item { required property string modelData; width: part.width; height: line.height
            Rectangle { x: 2; y: 8; width: 4; height: 4; radius: 2; color: Ui.soft }
            Text { id: line; x: 18; width: parent.width - x; wrapMode: Text.Wrap; text: modelData; textFormat: Text.PlainText; color: Ui.ink; font.pixelSize: 14; lineHeight: 1.25 } } }
    }
    contentItem: Item {
        Text { x: 28; y: 24; text: qsTr("Что нового"); color: Ui.ink; font.pixelSize: 24; font.weight: Font.DemiBold }
        Press { anchors.right: parent.right; anchors.rightMargin: 18; y: 18; name: "close"; tip: qsTr("Закрыть"); onClicked: root.close() }
        Flickable {
            y: 72; width: parent.width; height: parent.height - y - 8; contentHeight: all.height + 24; clip: true; boundsBehavior: Flickable.StopAtBounds
            layer.enabled: !atYEnd; layer.effect: Under { from: 0; to: 0; low: 36 }
            ScrollBar.vertical: Scroll {}
            Column {
                id: all
                x: 28; width: parent.width - 56
                Repeater {
                    model: Told.NEWS
                    Column {
                        id: one
                        required property var modelData
                        required property int index
                        readonly property var words: modelData[Ui.language] ?? modelData.en
                        property bool wide: index < 2
                        width: all.width
                        Item {
                            width: parent.width; height: 48
                            Accessible.role: Accessible.Button; Accessible.name: number.text; Accessible.onPressAction: one.wide = !one.wide
                            Rectangle { visible: one.index > 0; width: parent.width; height: 1; color: Ui.line }
                            Text { id: number; anchors.verticalCenter: parent.verticalCenter; text: "Deviload " + one.modelData.version; color: Ui.ink; font.pixelSize: 16; font.weight: Font.DemiBold }
                            Icon { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; name: "right"; side: 18; ink: over.hovered ? "ink" : "soft"; rotation: one.wide ? 270 : 90; Behavior on rotation { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } } }
                            HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: one.wide = !one.wide }
                        }
                        Loader { active: one.wide; visible: active; width: parent.width; sourceComponent: Column { spacing: 20; bottomPadding: 22
                            Part { name: qsTr("Новое"); lines: one.words.changes }
                            Part { name: qsTr("Исправлено"); lines: one.words.fixes } } }
                    }
                }
            }
        }
    }
}
