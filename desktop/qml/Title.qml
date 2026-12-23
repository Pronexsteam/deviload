import QtQuick
// The name of a page and a line about it, on the same line in every section.
Column {
    id: root
    property string text
    property string note
    spacing: 6
    Text { width: parent.width; elide: Text.ElideRight; text: root.text; color: Ui.ink; font.pixelSize: 32; font.weight: Font.DemiBold; font.letterSpacing: -0.7; font.features: Ui.digits; textFormat: Text.PlainText }
    Text { visible: !!text; width: parent.width; elide: Text.ElideRight; text: root.note; color: Ui.soft; font.pixelSize: 14; font.features: Ui.digits; textFormat: Text.PlainText }
}
