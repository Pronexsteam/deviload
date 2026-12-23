import QtQuick
import QtQuick.Controls.Basic
Item {
    id: root
    property Item behind: null
    property bool slim: false         // in the small window: the list alone
    // The glass belongs to the main window: the list in the small one must not even hold it.
    Loader { active: !root.slim; anchors.fill: parent; sourceComponent: Glass { behind: root.behind; mover: root.parent; radius: 20; dark: 0.6 } }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
    Text { visible: !root.slim; x: 20; y: 18; text: qsTr("Очередь"); color: Ui.ink; font.pixelSize: 16; font.weight: Font.DemiBold }
    KeysRow {
        visible: !root.slim; anchors.right: parent.right; anchors.rightMargin: 12; y: 12
        Press { name: "wave"; on: Music.endless; tip: Music.endless ? qsTr("Дальше сами пойдут похожие песни") : qsTr("Остановиться в конце очереди"); onClicked: Music.endless = !Music.endless }
        Press { visible: Music.queue.length > 1; name: "plus"; tip: qsTr("Сохранить как плейлист"); onClicked: { Music.newList(qsTr("Очередь ") + new Date().toLocaleDateString(Qt.locale(), "d MMMM"), Array.from(Music.queue).map(Music.plain)); Music.said(qsTr("Очередь сохранена в плейлисты")) } }
        Press { visible: Music.queue.length > Music.index + 1; name: "trash"; tip: qsTr("Убрать всё, что дальше"); onClicked: { const all = Music.queue; Music.queue = all.slice(0, Music.index + 1); Music.undo(qsTr("Очередь очищена"), () => Music.queue = all) } }
        Press { name: "close"; tip: qsTr("Закрыть"); onClicked: Ui.side = "" }
    }
    Text { anchors.centerIn: parent; visible: !Music.queue.length; text: qsTr("Очередь пуста"); color: Ui.soft; font.pixelSize: 14 }
    ListView {
        id: list
        // A song is carried with the mouse, the wheel turns the list.
        acceptedButtons: Qt.NoButton
        property int held: -1
        property int aim: -1
        function change(what) { const at = contentY; what(); forceLayout(); contentY = Math.max(0, Math.min(at, contentHeight - height)) }
        x: 8; y: root.slim ? 0 : 58; width: parent.width - 16; height: parent.height - (root.slim ? 0 : 70); clip: true; model: Music.queue; boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: Scroll {}
        // The mark of the song now playing slides to the next one.
        currentIndex: Music.index; highlightFollowsCurrentItem: false; highlightMoveDuration: 0
        highlight: Gem { z: 0; body: 0; chosen: true; radius: 12; width: list.width; height: 54; y: list.currentItem?.y ?? 0; visible: Music.index >= 0; Behavior on y { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } } }
        Component.onCompleted: positionViewAtIndex(Math.max(0, Music.index - 1), ListView.Beginning)
        delegate: Item {
            id: entry
            required property var modelData
            required property int index
            readonly property bool now: index === Music.index
            readonly property bool mine: list.held === index
            z: mine ? 5 : 1; scale: mine ? 0.975 : 1; Behavior on scale { NumberAnimation { duration: 160 } }
            transform: Translate { y: entry.mine ? carry.activeTranslation.y : list.held < 0 ? 0 : list.held < entry.index && entry.index <= list.aim ? -54 : list.aim <= entry.index && entry.index < list.held ? 54 : 0
                Behavior on y { enabled: list.held >= 0 && !entry.mine; NumberAnimation { duration: 190; easing.type: Easing.OutCubic } } }
            DragHandler {
                id: carry
                target: null; xAxis.enabled: false; grabPermissions: PointerHandler.CanTakeOverFromAnything | PointerHandler.ApprovesTakeOverByAnything
                onActiveChanged: {
                    if (active) { list.aim = entry.index; list.held = entry.index; return }
                    const from = list.held, to = list.aim; list.held = -1
                    if (from >= 0 && from !== to) list.change(() => Music.move(from, to))
                }
                onActiveTranslationChanged: if (active) list.aim = Math.max(0, Math.min(list.count - 1, entry.index + Math.round(activeTranslation.y / 54)))
            }
            Rectangle { visible: entry.mine; anchors.fill: parent; radius: 12; color: Ui.sheet; border.color: Ui.edge }
            width: list.width; height: 54; opacity: index < Music.index && !over.hovered ? 0.5 : 1; Behavior on opacity { NumberAnimation { duration: 200 } }
            Gem { anchors.fill: parent; radius: 12; body: 0; hand: over; press: tap; chosen: entry.mine && entry.now }
            Cover { x: 8; y: 7; width: 40; height: 40; radius: 10; picture: Music.picture(entry.modelData.image, 96)
                Rectangle { anchors.fill: parent; radius: 10; color: "#a0100409"; visible: entry.now; Bars { anchors.centerIn: parent; side: 20; moving: Music.playing } } }
            Column {
                x: 60; width: parent.width - (over.hovered && !root.slim ? 136 : 104); anchors.verticalCenter: parent.verticalCenter; spacing: 1
                Text { width: parent.width; elide: Text.ElideRight; text: entry.modelData.title; color: Ui.ink; font.pixelSize: 13; font.weight: Font.Medium; textFormat: Text.PlainText }
                Text { width: parent.width; elide: Text.ElideRight; text: (entry.modelData.fresh ? qsTr("✦ Новое · ") : "") + Music.byline(entry.modelData); color: entry.modelData.fresh ? Ui.high : Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText }
            }
            HoverHandler { id: over; cursorShape: carry.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor }
            TapHandler { id: tap; onTapped: entry.now ? Music.toggle() : Music.jump(entry.index) }
            TapHandler { enabled: !root.slim; acceptedButtons: Qt.RightButton; onTapped: point => Ui.menu(entry.modelData, {}, entry.mapToItem(null, point.position)) }
            Press { id: dots; visible: over.hovered && !root.slim; anchors.right: parent.right; anchors.rightMargin: entry.now ? 6 : 38; anchors.verticalCenter: parent.verticalCenter; name: "dots"; side: 16; tip: qsTr("Ещё"); onClicked: Ui.menu(entry.modelData, {}, dots.mapToItem(null, 0, dots.height)) }
            Press { anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter; visible: over.hovered && !entry.now; name: "close"; side: 16; tip: qsTr("Убрать"); onClicked: { const n = entry.index; list.change(() => Music.drop(n)) } }
        }
    }
}
