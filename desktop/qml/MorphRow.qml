import QtQuick
import "morph.mjs" as Sums
// One file of the converter: what it is, what it becomes, and how far it is.
Item {
    id: root
    required property string key
    readonly property var file: Morph.byId[key] ?? null
    readonly property bool on: Morph.now === key
    readonly property string state_: file?.state ?? "wait"
    readonly property real part: Morph.working[key] ?? (state_ === "done" ? 1 : 0)
    readonly property string wrong: file ? file.trouble || Morph.wrong(file) : ""
    height: 68
    Accessible.role: Accessible.ListItem; Accessible.name: file?.name ?? ""; Accessible.onPressAction: Morph.now = key
    Gem { anchors.fill: parent; anchors.margins: 1; radius: 20; body: 0.55; chosen: root.on; hand: over; press: tap }
    // How far it is, as light that fills the row.
    Item { anchors.fill: parent; anchors.margins: 1; visible: root.state_ === "run"; clip: true
        Rectangle { width: Math.max(40, parent.width * root.part); height: parent.height; radius: 20; opacity: 0.42; Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } } gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Qt.alpha(Ui.deep, 0.5) } GradientStop { position: 1; color: Ui.red } } } }
    HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: point => { if (!deeds.contains(deeds.mapFromItem(root, point.position))) Morph.now = root.key }
        onDoubleTapped: if (root.state_ === "done") Vault.show(root.file.made) }
    Cover { x: 9; y: 9; width: 82; height: 50; radius: 13; picture: Morph.face(root.key); rim: 0.5 }
    Column {
        x: 106; width: parent.width - x - tail.width - 28; anchors.verticalCenter: parent.verticalCenter; spacing: 3
        Text { width: parent.width; elide: Text.ElideMiddle; textFormat: Text.PlainText; color: Ui.ink; font.pixelSize: 15; font.weight: Font.DemiBold; text: root.state_ === "done" ? root.file.made.split(/[\\/]/).pop() : root.file?.name ?? "" }
        Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; font.pixelSize: 13; color: root.wrong ? Ui.high : Ui.soft; text: !root.file ? "" : root.wrong || Sums.facts(root.file) }
    }
    Row {
        id: tail
        anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 10
        Text { visible: !!root.file && !root.wrong; anchors.verticalCenter: parent.verticalCenter; color: root.state_ === "done" ? Ui.ink : Ui.soft; font.pixelSize: 13; font.weight: Font.DemiBold; font.features: { "tnum": 1 }
            text: !root.file || root.wrong ? "" : root.state_ === "run" ? Math.round(root.part * 100) + "%" : root.state_ === "done" ? Sums.bytes(root.file.size) + " · " + Sums.change(root.file.bytes, root.file.size) : Morph.line.includes(root.key) ? qsTr("ждёт") : Sums.shown(Morph.choiceOf(root.file).copy ? Morph.choiceOf(root.file).format : Morph.choiceOf(root.file).format) + " · ~" + Sums.bytes(Morph.expected(root.file)) }
        Row { id: deeds; anchors.verticalCenter: parent.verticalCenter; spacing: 0
            Press { visible: root.state_ === "done"; name: "play"; side: 18; tip: qsTr("Открыть"); onClicked: Vault.show(root.file.made) }
            Press { visible: root.state_ === "done"; name: "folder"; side: 18; tip: qsTr("Показать в папке"); onClicked: System.reveal(root.file.made) }
            Press { opacity: over.hovered || root.state_ === "run" ? 1 : 0.35; Behavior on opacity { NumberAnimation { duration: 140 } } name: "close"; side: 18; tip: root.state_ === "run" ? qsTr("Остановить") : qsTr("Убрать из списка"); onClicked: Morph.drop(root.key) } }
    }
}
