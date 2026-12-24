import QtQuick
import QtQuick.Controls.Basic
// A line to type in.
Item {
    id: root
    property alias text: field.text
    property alias hint: field.placeholderText
    property alias limit: field.maximumLength
    property bool secret: false
    property bool dark: false          // stands on what is dark in every theme
    property real tail: 18             // room at the right for what stands inside
    readonly property alias writing: field.activeFocus      // the keys go here now: nobody else changes the words
    signal accepted()
    signal typed(string value)
    signal touched()                   // pressed, whether the keys were here already or not
    function clear() { field.clear() }
    function focus_() { field.forceActiveFocus() }
    function leave() { field.focus = false }
    height: 40
    Gem { anchors.fill: parent; hand: over; lit: over.hovered || field.activeFocus; chosen: field.activeFocus; ink: root.dark ? "#ffffff" : Ui.ink; light: root.dark ? 0 : Ui.light ? 1 : 0 }
    HoverHandler { id: over; cursorShape: Qt.IBeamCursor }
    TextField { id: field; onTextEdited: root.typed(text); onPressed: root.touched(); anchors.fill: parent; leftPadding: 18; rightPadding: root.tail; background: null; color: root.dark ? "#ffffff" : Ui.ink; placeholderTextColor: root.dark ? "#a6ffffff" : Qt.alpha(Ui.ink, 0.65); selectionColor: Ui.glow(0.6); font.pixelSize: 14; selectByMouse: true; echoMode: root.secret ? TextInput.Password : TextInput.Normal; onAccepted: root.accepted() }
}
