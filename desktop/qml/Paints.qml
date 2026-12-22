import QtQuick
import QtQuick.Controls.Basic
// Three colours picked by hand: which one, its shade, its hue; or a ready set to start from.
Item {
    id: root
    property int at: 0
    property real h: 0
    property real s: 1
    property real v: 1
    readonly property color now: Qt.hsva(h, s, v, 1)
    height: 264
    function take(index) { at = index; const c = Qt.color(Ui.ownHand[index]); if (c.hsvHue >= 0) h = c.hsvHue; s = c.hsvSaturation; v = c.hsvValue }
    function put(save) { const next = Ui.ownHand.slice(); next[at] = String(now); Ui.ownHand = next; Ui.trying = !save; if (save) Store.set("ownHand", next) }
    function start(three) { Ui.choose("ownHand", Array.from(three).slice(0, 3).map(String)); take(at) }
    Component.onCompleted: take(0)
    Rectangle { anchors.fill: parent; radius: 20; color: Ui.wash(0.09); opacity: 0.6 }
    Column {
        x: 20; y: 20; spacing: 10; width: 190
        Repeater {
            model: [qsTr("Главный"), qsTr("Второй"), qsTr("Глубина")]
            Rectangle {
                id: slot
                required property int index
                required property string modelData
                width: 190; height: 52; radius: 16; color: root.at === index ? Ui.wash(0.2) : over.hovered ? Ui.wash(0.12) : "transparent"; border.width: root.at === index ? 1 : 0; border.color: Ui.edge
                Accessible.role: Accessible.RadioButton; Accessible.name: modelData; Accessible.checked: root.at === index; Accessible.onPressAction: root.take(index)
                Rectangle { x: 10; anchors.verticalCenter: parent.verticalCenter; width: 32; height: 32; radius: 16; color: Ui.ownHand[slot.index]; border.width: 2; border.color: "#60ffffff" }
                Column { x: 54; anchors.verticalCenter: parent.verticalCenter
                    Text { text: slot.modelData; color: Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold }
                    Text { text: [qsTr("кнопки и кольцо"), qsTr("отблески"), qsTr("фон без файла")][slot.index]; color: Ui.soft; font.pixelSize: 12 } }
                HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: root.take(slot.index) }
            }
        }
        Rectangle {
            width: 190; height: 34; radius: 17; color: Ui.wash(0.12); border.width: code.activeFocus ? 1 : 0; border.color: Ui.edge
            TextField {
                id: code
                anchors.fill: parent; leftPadding: 16; background: null; color: Ui.ink; font.pixelSize: 14; maximumLength: 7; selectByMouse: true
                Accessible.name: qsTr("Код цвета")
                validator: RegularExpressionValidator { regularExpression: /#?[0-9a-fA-F]{6}/ }
                onTextEdited: if (acceptableInput) { const next = Ui.ownHand.slice(); next[root.at] = "#" + text.replace("#", ""); root.start(next) }
                Binding on text { when: !code.activeFocus; value: String(root.now) }
            }
        }
    }
    // Shade: to the right purer, upwards lighter.
    Item {
        id: field
        x: 234; y: 20; width: Math.min(360, root.width - 234 - 20 - 230); height: 180
        Rectangle { anchors.fill: parent; radius: 14; color: Qt.hsva(root.h, 1, 1, 1) }
        Rectangle { anchors.fill: parent; radius: 14; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "#ffffffff" } GradientStop { position: 1; color: "#00ffffff" } } }
        Rectangle { anchors.fill: parent; radius: 14; gradient: Gradient { GradientStop { position: 0; color: "#00000000" } GradientStop { position: 1; color: "#ff000000" } } }
        Rectangle { width: 22; height: 22; radius: 11; color: root.now; border.width: 3; border.color: "white"; x: root.s * field.width - 11; y: (1 - root.v) * field.height - 11 }
        MouseArea {
            anchors.fill: parent; preventStealing: true; cursorShape: Qt.CrossCursor
            function to(mouse) { root.s = Math.max(0, Math.min(1, mouse.x / width)); root.v = 1 - Math.max(0, Math.min(1, mouse.y / height)); root.put(false) }
            onPressed: mouse => to(mouse); onPositionChanged: mouse => to(mouse); onReleased: root.put(true); onCanceled: root.put(true)
        }
    }
    Rectangle {
        id: hues
        x: field.x; y: 218; width: field.width; height: 18; radius: 9
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#ff0000" } GradientStop { position: 0.1667; color: "#ffff00" } GradientStop { position: 0.3333; color: "#00ff00" } GradientStop { position: 0.5; color: "#00ffff" }
            GradientStop { position: 0.6667; color: "#0000ff" } GradientStop { position: 0.8333; color: "#ff00ff" } GradientStop { position: 1; color: "#ff0000" } }
        Rectangle { width: 24; height: 24; radius: 12; y: -3; x: root.h * hues.width - 12; color: Qt.hsva(root.h, 1, 1, 1); border.width: 3; border.color: "white" }
        MouseArea {
            anchors.fill: parent; anchors.margins: -6; preventStealing: true; cursorShape: Qt.PointingHandCursor
            function to(mouse) { root.h = Math.max(0, Math.min(0.9999, (mouse.x - 6) / hues.width)); root.put(false) }
            onPressed: mouse => to(mouse); onPositionChanged: mouse => to(mouse); onReleased: root.put(true); onCanceled: root.put(true)
        }
    }
    Column {
        anchors.right: parent.right; anchors.rightMargin: 20; y: 20; width: 210; spacing: 10
        Text { text: qsTr("Начать с готового"); color: Ui.soft; font.pixelSize: 13 }
        Grid {
            columns: 4; spacing: 10
            Repeater {
                model: [["#ff4262", "#7a2be2", "#12101c"], ["#ff8a3d", "#e0245e", "#1b0a12"], ["#ffd166", "#ef7b45", "#1c1208"], ["#7ee081", "#1fa2a6", "#07181a"],
                        ["#4cc9ff", "#4361ee", "#070d24"], ["#b18cff", "#ff6ad5", "#150a24"], ["#ff9ecb", "#8fd3ff", "#1a1220"], ["#e8e4dc", "#8c8577", "#121110"]]
                Item {
                    id: ready
                    required property var modelData
                    width: 45; height: 40
                    Accessible.role: Accessible.Button; Accessible.name: qsTr("Готовая палитра ") + modelData[0]; Accessible.onPressAction: root.start(modelData)
                    scale: near.hovered ? 1.1 : 1; Behavior on scale { NumberAnimation { duration: 120 } }
                    Rectangle { anchors.fill: parent; radius: 12; color: ready.modelData[2]; border.width: 1; border.color: Ui.line }
                    Rectangle { x: 18; y: 10; width: 20; height: 20; radius: 10; color: ready.modelData[1] }
                    Rectangle { x: 7; y: 10; width: 20; height: 20; radius: 10; color: ready.modelData[0] }
                    HoverHandler { id: near; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: root.start(ready.modelData) }
                }
            }
        }
        Text { text: qsTr("Или взять и поправить"); color: Ui.soft; font.pixelSize: 13; topPadding: 6 }
        Row { spacing: 8
            Pill { implicitHeight: 34; visible: !!Ui.tinted; label: qsTr("С обложки"); onClicked: root.start(Ui.tinted) }
            Pill { implicitHeight: 34; visible: !!Ui.seen && !!Ui.ownFile; label: Ui.ownFilm ? qsTr("Из видео") : qsTr("Из фото"); onClicked: root.start(Ui.seen) } }
    }
}
