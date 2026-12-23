import QtQuick
// A song that could be had on the disk: a press puts it in the queue.
Item {
    id: root
    required property var modelData
    property real side: ListView.view?.side ?? 160
    property bool asked: false
    width: side; height: side + 48
    Accessible.role: Accessible.Button; Accessible.name: modelData.title; Accessible.onPressAction: take()
    function take() { if (asked) return; asked = true; Loads.bringSong(modelData) }
    Cover { width: root.side; height: root.side; radius: 10; rim: 0; picture: Music.picture(root.modelData.image, root.side * 2) }
    Rectangle { width: root.side; height: root.side; radius: 10; color: "black"; opacity: tap.pressed ? 0.34 : over.hovered ? 0.2 : 0; Behavior on opacity { NumberAnimation { duration: 110 } } }
    Rectangle { x: (root.side - 44) / 2; y: x; width: 44; height: 44; radius: 22; color: "#d9161618"; visible: opacity > 0; opacity: over.hovered || root.asked ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 110 } } Icon { anchors.centerIn: parent; name: root.asked ? "check" : "load"; ink: "white"; side: 20 } }
    Column { y: root.side + 9; width: parent.width; spacing: 3
        Text { width: parent.width; elide: Text.ElideRight; text: root.modelData.title; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText }
        Text { width: parent.width; elide: Text.ElideRight; text: Music.byline(root.modelData); color: Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText } }
    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.take() }
}
