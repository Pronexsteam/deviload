import QtQuick
import "kino.mjs" as Sums
// A film, a playlist or a channel on the storefront: it leans after the pointer and comes alive under it.
Item {
    id: root
    required property var item
    required property var view
    property real wide: width - 18
    readonly property string kind: item?.kind ?? "video"
    readonly property bool near: over.hovered
    readonly property bool peeked: !!item && view.peeked === item.id && kind === "video"
    readonly property bool on: Kino.film?.id === item?.id && kind === "video"
    readonly property real passed: kind === "video" ? Kino.watched.get(item?.id)?.part ?? 0 : 0
    Accessible.role: Accessible.ListItem; Accessible.name: item?.title ?? ""; Accessible.onPressAction: Kino.visit(item)
    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor; onHoveredChanged: root.view.hover(root, hovered) }
    Component.onDestruction: view.hover(root, false)
    TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: point => {
        const inside = one => one.visible && one.opacity > 0.3 && one.contains(one.mapFromItem(root, point.position.x, point.position.y))
        if (inside(dots)) return Kino.menu(root.item, dots.mapToItem(null, 0, 0)); if (inside(wait)) return Kino.keepLater(root.item)
        if (inside(by) && root.kind === "video" && root.item?.channelId) return Kino.channel(root.item?.channelId)
        if (point.modifiers & Qt.ControlModifier && root.kind === "video") return Kino.put(root.item)
        Kino.visit(root.item) } }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => Kino.menu(root.item, root.mapToItem(null, point.position)) }

    Item {
        id: art
        width: root.wide; height: Math.round(width * 9 / 16)
        property real tx: root.near ? (over.point.position.x / Math.max(1, width) - 0.5) * 9 : 0
        property real ty: root.near ? (0.5 - Math.min(1, over.point.position.y / Math.max(1, height))) * 7 : 0
        Behavior on tx { SmoothedAnimation { velocity: -1; duration: 220 } } Behavior on ty { SmoothedAnimation { velocity: -1; duration: 220 } }
        transform: [Rotation { origin.x: art.width / 2; origin.y: art.height / 2; axis { x: 0; y: 1; z: 0 } angle: art.tx }, Rotation { origin.x: art.width / 2; origin.y: art.height / 2; axis { x: 1; y: 0; z: 0 } angle: art.ty }]
        scale: tap.pressed ? 0.97 : root.near ? 1.03 : 1; Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        // A playlist is a pile.
        Rectangle { visible: root.kind === "list"; x: 14; y: root.near ? -13 : -9; width: parent.width - 28; height: 30; radius: 14; color: Qt.tint(Ui.panel, Ui.glow(0.35)); border.color: Ui.line; Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } } }
        Rectangle { visible: root.kind === "list"; x: 7; y: root.near ? -6 : -4; width: parent.width - 14; height: 30; radius: 16; color: Qt.tint(Ui.panel, Ui.glow(0.55)); border.color: Ui.line; Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } } }
        Cover {
            id: face
            readonly property bool round: root.kind === "channel"
            x: round ? (parent.width - width) / 2 : 0; width: round ? height : parent.width; height: parent.height; radius: round ? height / 2 : 18; picture: root.item?.image ?? ""; rim: root.near ? 1 : 0.35
            film: root.peeked ? root.view.sheet : null; alive: root.peeked && root.view.living ? 1 : 0; Behavior on alive { NumberAnimation { duration: 320 } }
        }
        Rectangle { visible: root.on; anchors.fill: parent; radius: 18; color: "#70000000"; border.width: 2; border.color: Ui.red; Bars { anchors.centerIn: parent; side: 38; heard: false; color: "white" } }
        Rectangle { visible: root.kind === "video" && ((root.item?.seconds ?? 0) > 0 || !!root.item?.live); anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 9; width: lasts.implicitWidth + 13; height: 21; radius: 8; color: root.item?.live ? Ui.redGoal : "#b8000000"; Text { id: lasts; anchors.centerIn: parent; text: root.item?.live ? qsTr("В эфире") : Sums.clock(root.item?.seconds ?? 0); color: root.item?.live ? Ui.overRed : "white"; font.pixelSize: 12; font.weight: Font.DemiBold } }
        Rectangle { visible: root.kind === "list" && !!root.item?.count; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 9; width: many.width + 16; height: 24; radius: 9; color: "#c0000000"; Row { id: many; anchors.centerIn: parent; spacing: 6; Icon { anchors.verticalCenter: parent.verticalCenter; name: "list"; ink: "white"; side: 14 } Text { text: root.item?.count ?? ""; color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold } } }
        Rectangle { visible: root.passed > 0.01; x: 9; anchors.bottom: parent.bottom; anchors.bottomMargin: 5; width: parent.width - 18; height: 3; radius: 1.5; color: "#80ffffff"; Rectangle { width: parent.width * root.passed; height: 3; radius: 1.5; color: Ui.red } }
        Rectangle { id: wait; readonly property bool kept: Kino.saved.has(root.item?.id); visible: root.kind === "video"; anchors.right: parent.right; y: 9; anchors.rightMargin: 9; width: 32; height: 32; radius: 16; color: "#a8000000"; opacity: root.near || kept ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 160 } }
            Icon { anchors.centerIn: parent; name: wait.kept ? "check" : "clock"; ink: "white"; side: 17 } }
    }
    Cover { id: person; visible: root.kind === "video" && !!root.item?.face; y: art.height + 12; width: 34; height: 34; radius: 17; picture: visible ? root.item?.face : "" }
    Column {
        x: person.visible ? 44 : 2; y: art.height + 10; width: root.wide - x - 26; spacing: 3
        Text { width: parent.width; text: root.item?.title ?? ""; color: root.on ? Ui.red : Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; horizontalAlignment: root.kind === "channel" ? Text.AlignHCenter : Text.AlignLeft; lineHeight: 1.08; textFormat: Text.PlainText }
        Text { id: by; width: root.kind === "channel" ? parent.width : Math.min(implicitWidth, parent.width); elide: Text.ElideRight; horizontalAlignment: root.kind === "channel" ? Text.AlignHCenter : Text.AlignLeft; visible: !!text; text: root.kind === "channel" ? root.item?.followers ?? "" : root.item?.channel ?? ""; color: Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText }
        Text { width: parent.width; elide: Text.ElideRight; visible: !!text; text: root.item?.reason && !root.near ? root.item?.reason : [root.item?.views, root.item?.when].filter(one => one).join(" · "); color: root.item?.reason && !root.near ? Ui.red : Ui.soft; opacity: 0.9; font.pixelSize: 12; textFormat: Text.PlainText }
    }
    Item { id: dots; x: root.wide - 26; y: art.height + 8; width: 28; height: 28; opacity: root.near ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 140 } } Icon { anchors.centerIn: parent; name: "dots"; ink: "soft"; side: 18 } }
}
