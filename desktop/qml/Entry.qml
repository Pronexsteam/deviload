import QtQuick
import QtQuick.Controls.Basic
// A line to type in.
Item {
    id: root
    property alias text: field.text
    property alias hint: field.placeholderText
    property alias limit: field.maximumLength
    property bool secret: false
    readonly property alias writing: field.activeFocus      // the keys go here now: nobody else changes the words
    signal accepted()
    signal typed(string value)
    function clear() { field.clear() }
    function focus_() { field.forceActiveFocus() }
    height: 40
    Gem { anchors.fill: parent; hand: over; lit: over.hovered || field.activeFocus; chosen: field.activeFocus }
    HoverHandler { id: over; cursorShape: Qt.IBeamCursor }
    TextField { id: field; onTextEdited: root.typed(text); anchors.fill: parent; leftPadding: 18; rightPadding: 18; background: null; color: Ui.ink; placeholderTextColor: Qt.alpha(Ui.ink, 0.65); selectionColor: Ui.glow(0.6); font.pixelSize: 14; selectByMouse: true; echoMode: root.secret ? TextInput.Password : TextInput.Normal; onAccepted: root.accepted() }
}
