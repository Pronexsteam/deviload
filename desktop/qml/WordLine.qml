import QtQuick
// The line being sung, for where there is room for one: over a clip and in the small window.
Item {
    id: root
    required property var stage
    property int size: 26
    property bool boxed: true
    property int active: -1
    readonly property var line: active >= 0 && active < Verse.lines.length && stage.now - Verse.shift < Verse.lines[active].end + 1.5 ? Verse.lines[active] : null
    height: whole.visible ? whole.height : sung.height
    onVisibleChanged: count()
    Component.onCompleted: count()
    Component.onDestruction: if (reading) Verse.readers--
    property bool reading: false
    function count() { if (visible !== reading) { reading = visible; Verse.readers += visible ? 1 : -1 } }
    Connections { target: root.stage; enabled: root.visible; function onNowChanged() { const n = Verse.lineAt(root.stage.now + 0.1, root.active); if (n !== root.active) root.active = n } }
    Connections { target: Verse; function onLinesChanged() { root.active = -1 } }
    Rectangle { visible: root.boxed && !!root.line?.text; anchors.centerIn: parent; width: Math.min(root.width, whole.implicitWidth) + 30; height: root.height + 12; radius: 10; color: "#a8000000" }
    Text { id: whole; visible: !root.line?.words.length; width: root.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: root.line?.text ?? ""; color: "white"; font.pixelSize: root.size; font.weight: Font.DemiBold; textFormat: Text.PlainText }
    SungLine { id: sung; visible: !whole.visible; anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(root.width, whole.implicitWidth + 6); words: root.line?.words ?? []; now: root.stage.now; font: whole.font; ink: "white" }
}
