import QtQuick
import "vault.mjs" as Sums
// One file of the library: a picture that leans after the pointer and comes alive under it, or a line of the list.
Item {
    id: root
    required property string key
    required property var view
    readonly property var item: Vault.map.get(key) ?? null
    readonly property var mark: Vault.marks.get(key) ?? ({ fav: false, group: "", tags: [] })
    readonly property bool line: Vault.look === "list"
    readonly property bool small: Vault.look === "small"
    readonly property bool gone: item?.gone ?? false
    readonly property bool picked: Vault.picked.includes(key)
    readonly property bool near: over.hovered
    readonly property bool sounding: item?.kind === "audio" && Music.song?.id === Vault.songId(item)
    readonly property bool peeked: view.peeked === key
    readonly property real passed: item?.duration > 0 ? Vault.leftOf(item) / item.duration : 0
    readonly property string note: !item ? "" : gone ? qsTr("Нет на месте") : [item.channel, small && !line ? "" : Sums.bytes(item.bytes), small && !line ? "" : Sums.ago(item.at, Date.now())].filter(one => one).join(" · ")
    Accessible.role: Accessible.ListItem; Accessible.name: item?.title ?? ""; Accessible.onPressAction: Vault.start(key)
    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor; onHoveredChanged: root.view.hover(root, hovered) }
    Component.onDestruction: view.hover(root, false)
    function within(button, point) { const at = button.mapFromItem(root, point.x, point.y); return button.visible && button.contains(at) }
    TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: (point, button) => { if (root.within(tick, point.position) || root.within(dots, point.position) || root.within(heart, point.position)) return; if (Vault.picked.length || point.modifiers & Qt.ControlModifier) Vault.pick(root.key); else if (root.sounding) Music.toggle(); else Vault.start(root.key) } }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => root.view.ask(root.key, root.mapToItem(null, point.position)) }

    Gem { visible: root.line; anchors.fill: parent; anchors.bottomMargin: 8; radius: 20; body: 0.6; hand: over; press: tap; chosen: root.picked }
    Item {
        id: art
        x: root.line ? 8 : 0; y: root.line ? 8 : 0; width: root.line ? 100 : root.width - 18; height: root.line ? 56 : Math.round(width * 9 / 16)
        // The pointer presses the nearer edge down.
        property real tx: root.near && !root.line ? (over.point.position.x / Math.max(1, width) - 0.5) * 11 : 0
        property real ty: root.near && !root.line ? (0.5 - Math.min(1, over.point.position.y / Math.max(1, height))) * 9 : 0
        Behavior on tx { SmoothedAnimation { velocity: -1; duration: 220 } } Behavior on ty { SmoothedAnimation { velocity: -1; duration: 220 } }
        transform: [Rotation { origin.x: art.width / 2; origin.y: art.height / 2; axis { x: 0; y: 1; z: 0 } angle: art.tx }, Rotation { origin.x: art.width / 2; origin.y: art.height / 2; axis { x: 1; y: 0; z: 0 } angle: art.ty }]
        scale: tap.pressed ? 0.97 : root.near && !root.line ? 1.03 : 1; Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        Cover { id: face; anchors.fill: parent; radius: root.line ? 13 : 18; picture: Vault.face(root.item); rim: root.near ? 1 : 0.35; opacity: root.gone ? 0.35 : 1
            film: root.peeked ? root.view.sheet : null; alive: root.peeked && root.view.living ? 1 : 0; Behavior on alive { NumberAnimation { duration: 320 } } }
        Rectangle { visible: !face.ready; anchors.fill: parent; radius: face.radius; gradient: Gradient { GradientStop { position: 0; color: Ui.panel } GradientStop { position: 1; color: Qt.tint(Ui.panel, Ui.glow(0.22)) } } border.color: Ui.line
            Icon { visible: !root.sounding; anchors.centerIn: parent; name: root.item?.kind === "audio" ? "note" : root.item?.kind === "photo" ? "photo" : "film"; ink: "soft"; side: root.line ? 24 : 38 } }
        Rectangle { visible: root.picked && !root.line; anchors.fill: parent; radius: face.radius; color: Ui.glow(0.22); border.width: 2; border.color: Ui.red }
        Rectangle { visible: !root.line && (root.item?.duration ?? 0) >= 0.5 && root.item.kind !== "photo"; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 9; width: length.implicitWidth + 12; height: 20; radius: 8; color: "#b0000000"; Text { id: length; anchors.centerIn: parent; text: Sums.clock(root.item?.duration ?? 0); color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold } }
        Rectangle { visible: !root.line && Sums.moving(root.item ?? { name: "" }); anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 9; width: 36; height: 20; radius: 8; color: "#b0000000"; Text { anchors.centerIn: parent; text: "GIF"; color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold } }
        // How far it was watched.
        Rectangle { visible: root.passed > 0; x: 9; anchors.bottom: parent.bottom; anchors.bottomMargin: root.line ? 4 : 5; width: parent.width - 18; height: 3; radius: 1.5; color: "#70ffffff"; Rectangle { width: parent.width * root.passed; height: 3; radius: 1.5; color: Ui.red } }
        Bars { visible: root.sounding; anchors.centerIn: parent; side: root.line ? 22 : 40; heard: Music.playing; color: "white" }
        Rectangle {
            id: tick
            x: 9; y: 9; width: 28; height: 28; radius: 14; color: root.picked ? Ui.red : "#80000000"; border.color: root.picked ? "transparent" : "#b0ffffff"; border.width: 1.5
            opacity: !root.line && (root.near || root.picked || Vault.picked.length) ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 160 } } Behavior on color { ColorAnimation { duration: 160 } }
            Icon { visible: root.picked; anchors.centerIn: parent; name: "check"; ink: "on"; side: 16 }
            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: Vault.pick(root.key) }
        }
    }
    Column {
        x: root.line ? 126 : 2; y: root.line ? (root.height - 8 - height) / 2 : art.height + 10; width: root.line ? tail.x - x - 16 : root.width - 18 - 34; spacing: 3
        Text { width: parent.width; elide: Text.ElideRight; text: root.item?.title ?? ""; color: root.sounding ? Ui.red : Ui.ink; font.pixelSize: root.small ? 13 : 15; font.weight: Font.DemiBold; textFormat: Text.PlainText }
        Text { width: parent.width; elide: Text.ElideRight; text: root.note; color: root.gone ? Ui.high : Ui.soft; font.pixelSize: root.small ? 12 : 13; textFormat: Text.PlainText }
    }
    Row { id: tail; visible: root.line; anchors.right: parent.right; anchors.rightMargin: 92; y: (root.height - 8 - height) / 2; spacing: 22
        Text { width: 150; elide: Text.ElideRight; horizontalAlignment: Text.AlignRight; text: root.mark.group || root.mark.tags.join(", "); color: Ui.soft; font.pixelSize: 13; textFormat: Text.PlainText }
        Text { width: 60; horizontalAlignment: Text.AlignRight; text: root.item?.duration >= 0.5 && root.item.kind !== "photo" ? Sums.clock(root.item.duration) : ""; color: Ui.soft; font.pixelSize: 13 }
        Text { width: 44; horizontalAlignment: Text.AlignRight; text: Sums.ending(root.item?.name ?? ""); color: Ui.soft; font.pixelSize: 13 } }
    Press { id: heart; visible: root.mark.fav || root.line; opacity: root.mark.fav || root.near ? 1 : 0; x: root.line ? root.width - 82 : art.width - 40; y: root.line ? (root.height - 8 - height) / 2 : 7; side: 18; name: root.mark.fav ? "loved" : "heart"; on: root.mark.fav; tip: root.mark.fav ? qsTr("Убрать из избранного") : qsTr("В избранное"); onClicked: Vault.love(root.key) }
    Press { id: dots; x: root.line ? root.width - 44 : art.width - 32; y: root.line ? (root.height - 8 - height) / 2 : art.height + 8; side: 18; name: "dots"; tip: qsTr("Ещё"); onClicked: root.view.ask(root.key, dots.mapToItem(null, 0, dots.height)) }
}
