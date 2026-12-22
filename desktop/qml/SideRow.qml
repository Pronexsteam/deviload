import QtQuick
// A place in the side panel: a sign, or a cover with two lines. Everything stands on one axis and stays there while
// the panel narrows; only the words fade.
Item {
    id: root
    property string icon
    property string label
    property string note
    property var images: null         // covers of a playlist, the first that loads is shown
    property bool on: false
    property bool own: true           // wears the mark itself; otherwise one mark flows between the rows
    property real said: 1             // how much of the words is seen
    property real room: 190           // for the words when the panel is open
    readonly property bool tall: images !== null
    readonly property string tip: said < 0.5 ? label : ""
    readonly property bool beside: true
    signal clicked()
    signal asked(point at)
    width: parent?.width ?? 214; height: tall ? 54 : 38
    Accessible.role: Accessible.Button; Accessible.name: label; Accessible.onPressAction: clicked()
    Gem { anchors.fill: parent; radius: root.tall ? 16 : 19; body: 0; main: root.own && root.on && !root.tall; chosen: root.tall && root.on; hand: over; press: tap; lit: over.hovered && !root.on }
    Icon { visible: !root.tall; x: 17; anchors.verticalCenter: parent.verticalCenter; name: root.icon; stir: over.hovered; ink: root.on ? "on" : "ink"; side: 18 }
    Loader {
        active: root.tall; x: 5; y: 6
        sourceComponent: Cover {
            width: 42; height: 42; radius: 11; picture: Music.picture(root.images[0] ?? "", 96); others: root.images.slice(1).map(one => Music.picture(one, 96))
        }
    }
    Column {
        x: root.tall ? 58 : 46; width: root.room - x; opacity: root.said; visible: opacity > 0; anchors.verticalCenter: parent.verticalCenter; spacing: 2
        Text { width: parent.width; text: root.label; color: root.on ? (root.tall ? Ui.red : Ui.overRed) : Ui.ink; Behavior on color { ColorAnimation { duration: 200 } } font.pixelSize: 14; font.weight: Font.DemiBold; elide: Text.ElideRight; textFormat: Text.PlainText }
        Text { visible: !!root.note; width: parent.width; text: root.note; color: Ui.soft; font.pixelSize: 12; elide: Text.ElideRight; textFormat: Text.PlainText }
    }
    onTipChanged: if (!tip) Ui.hint(root, false)
    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (root.tip || !hovered) Ui.hint(root, hovered) }
    TapHandler { id: tap; onTapped: { Ui.hint(root, false); root.clicked() } }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => root.asked(root.mapToItem(null, point.position)) }
    Component.onDestruction: Ui.hint(root, false)
}
