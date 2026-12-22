import QtQuick
import QtQuick.Controls.Basic
// How the words are shown, when each line comes, and which text it is.
Popup {
    id: root
    property bool choosing: false
    width: 380; height: choosing ? Math.min(560, parent.height - 210) : body.height + 40; padding: 20; modal: false; closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
    Behavior on height { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
    background: Rectangle { color: Ui.sheet; radius: 26; border.color: Ui.line }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 150 } NumberAnimation { property: "scale"; from: 0.9; to: 1; duration: 260; easing.type: Easing.OutBack } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 120 } }
    transformOrigin: Popup.TopRight; clip: true
    onAboutToShow: choosing = false
    component Head: Text { color: Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold }
    component Line: Item { id: line; property string label; property bool on; signal flipped(); width: parent?.width ?? 0; height: 40
        Head { anchors.verticalCenter: parent.verticalCenter; text: line.label }
        Pill { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; implicitHeight: 34; label: line.on ? qsTr("Включено") : qsTr("Выключено"); main: line.on; onClicked: line.flipped() } }
    contentItem: Item {
        Column {
            id: body
            width: parent.width; spacing: 12; visible: !root.choosing
            Head { text: qsTr("Размер") }
            Chips { readonly property var all: [0.75, 1, 1.25, 1.55]; labels: [qsTr("Мельче"), qsTr("Обычный"), qsTr("Крупнее"), qsTr("Огромный")]; at: all.indexOf(Verse.size); onPicked: index => Verse.size = all[index] }
            Head { visible: Verse.lines.length > 0; topPadding: 6; text: !Verse.shift ? qsTr("Строки вовремя?") : qsTr("Строки ") + (Verse.shift > 0 ? qsTr("позже на ") : qsTr("раньше на ")) + Math.abs(Verse.shift).toFixed(1).replace(".", qsTr(",")) + qsTr(" с") }
            Row { visible: Verse.lines.length > 0; spacing: 8
                Pill { implicitHeight: 34; label: "−0,5"; onClicked: Verse.move(-0.5) } Pill { implicitHeight: 34; label: "−0,1"; onClicked: Verse.move(-0.1) }
                Pill { implicitHeight: 34; label: "0"; enabled: Verse.shift !== 0; onClicked: Verse.move(0) }
                Pill { implicitHeight: 34; label: "+0,1"; onClicked: Verse.move(0.1) } Pill { implicitHeight: 34; label: "+0,5"; onClicked: Verse.move(0.5) } }
            Line { visible: Verse.lines.length > 0; label: qsTr("Поверх всех окон"); on: Ui.floating; onFlipped: Ui.choose("floating", !Ui.floating) }
            Line { visible: Verse.extras.romanize; label: qsTr("Латинскими буквами"); on: Verse.letters; onFlipped: Verse.letters = !Verse.letters }
            Pill { width: parent.width; name: "words"; label: qsTr("Не тот текст? Выбрать другой"); onClicked: { root.choosing = true; if (!Verse.others) Verse.browse("") } }
            Text { visible: !!Verse.picked; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: qsTr("Вернуть обычный текст"); color: Ui.red; font.pixelSize: 13; HoverHandler { cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: Verse.pick(null) } }
        }
        Item {
            anchors.fill: parent; visible: root.choosing
            Press { x: -6; name: "left"; tip: qsTr("Назад"); onClicked: root.choosing = false }
            Entry { id: query; x: 36; width: parent.width - 36; height: 38; hint: qsTr("Искать иначе: артист и песня"); limit: 120; onAccepted: if (text.trim()) Verse.browse(text.trim()) }
            Text { anchors.centerIn: parent; visible: !Verse.others?.length; width: parent.width - 40; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: Verse.others ? qsTr("Ничего не нашлось") : qsTr("Ищу тексты…"); color: Ui.soft; font.pixelSize: 14 }
            ListView {
                y: 52; width: parent.width; height: parent.height - y; clip: true; spacing: 4; model: Verse.others ?? []; boundsBehavior: Flickable.StopAtBounds
                delegate: Item {
                    id: one
                    required property var modelData
                    readonly property bool mine: Verse.picked === modelData.id
                    width: ListView.view.width; height: 58
                    Gem { anchors.fill: parent; radius: 16; body: 0; hand: over; press: tap; chosen: one.mine }
                    Column { x: 14; width: parent.width - 28; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                        Text { width: parent.width; elide: Text.ElideRight; text: one.modelData.artist + " – " + one.modelData.title; color: one.mine ? Ui.red : Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold; textFormat: Text.PlainText }
                        Text { width: parent.width; elide: Text.ElideRight; color: Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText
                            text: [Music.clock(one.modelData.duration ?? 0), one.modelData.words ? qsTr("по словам") : one.modelData.synced ? qsTr("по строкам") : qsTr("без времени"), Ui.plural(one.modelData.lines, qsTr("строка"), qsTr("строки"), qsTr("строк"))].join(" · ") } }
                    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: tap; onTapped: Verse.pick(one.modelData) }
                }
            }
        }
    }
}
