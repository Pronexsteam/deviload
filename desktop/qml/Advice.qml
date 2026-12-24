import QtQuick
import QtQuick.Effects
import "kino.mjs" as Sums
// What people look for with the letters typed so far. It hangs under its line and never touches the line itself: the
// typing goes on, a press or the arrows and Enter take one of the words. With nothing typed it shows what was looked for before.
Item {
    id: root
    required property var line             // the line to type in
    property string call: "cinemaSuggest"
    property var past: []                 // what was looked for here, the latest first
    property var found: []                // what the site advised last
    property bool whole: false            // only the past is shown
    property var list: []
    property int chosen: -1
    signal took(string text)
    signal forgot(string text)            // one of the past, or all of it: ""
    readonly property bool on: list.length > 0 && !!line?.writing
    function typed(text) {
        chosen = -1; const said = text.trim()
        if (!said) { pause.stop(); return open() }
        if (/https?:|www\./i.test(said)) return none()
        whole = false; if (said.length > 1) pause.restart(); else { pause.stop(); found = [] }
        list = Sums.hints(past, found, said)
    }
    /// The last searches, whatever stands in the line.
    function open() { pause.stop(); found = []; chosen = -1; whole = true; list = Sums.hints(past, [], "") }
    function none() { pause.stop(); found = []; list = []; chosen = -1; whole = false }
    onPastChanged: if (list.length) list = whole ? Sums.hints(past, [], "") : Sums.hints(past, found, line.text)
    function move(by) { if (on) chosen = Math.max(-1, Math.min(list.length - 1, chosen + by)) }
    function answer(text) { const one = on && chosen >= 0 ? list[chosen] : text; none(); return one }
    Timer { id: pause; interval: 160; onTriggered: { const asked = root.line.text.trim(); Core.call(root.call, { value: asked, language: Ui.language }, data => { if (root && root.line?.writing && asked === root.line.text.trim()) { root.found = Array.from(data ?? []); root.list = Sums.hints(root.past, root.found, asked); root.chosen = -1 } }) } }
    readonly property bool clears: whole && list.length > 1
    height: list.length * 40 + 16 + (clears ? 44 : 0); visible: opacity > 0; enabled: on
    opacity: on ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 140 } }
    transform: Translate { y: root.on ? 0 : -8; Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } } }
    RectangularShadow { anchors.fill: parent; radius: 20; blur: 40; offset.y: 14; color: "#80000000" }
    // Not the glass of the menus: this list is a part of the page that the glass would show, and would see itself.
    Rectangle { anchors.fill: parent; radius: 20; color: Ui.sheet; border.color: Ui.line }
    MouseArea { anchors.fill: parent; hoverEnabled: true; onWheel: event => event.accepted = true }
    Column {
        x: 8; y: 8; width: parent.width - 16
        Repeater {
            model: root.list
            Item {
                id: one
                required property string modelData
                required property int index
                readonly property bool old: root.past.includes(modelData)
                width: parent.width; height: 40
                Gem { anchors.fill: parent; radius: 12; body: 0; hand: over; lit: root.chosen === one.index || over.hovered }
                Icon { x: 10; anchors.verticalCenter: parent.verticalCenter; name: one.old ? "clock" : "search"; ink: "soft"; side: 16 }
                Text { x: 38; width: parent.width - (one.old ? 78 : 50); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: one.modelData; color: Ui.ink; font.pixelSize: 14; textFormat: Text.PlainText }
                HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { const said = one.modelData; root.none(); root.took(said) } }
                Press { visible: one.old; anchors.right: parent.right; anchors.rightMargin: 5; anchors.verticalCenter: parent.verticalCenter; name: "close"; side: 14; pad: 16; tip: qsTr("Убрать из истории поиска"); onClicked: root.forgot(one.modelData) }
            }
        }
        Item {
            visible: root.clears; width: parent.width; height: 44
            Rectangle { x: 10; y: 4; width: parent.width - 20; height: 1; color: Ui.line }
            Gem { x: 0; y: 8; width: parent.width; height: 36; radius: 12; body: 0; hand: all }
            Text { x: 38; y: 8; height: 36; verticalAlignment: Text.AlignVCenter; text: qsTr("Очистить историю поиска"); color: Ui.soft; font.pixelSize: 13 }
            HoverHandler { id: all; cursorShape: Qt.PointingHandCursor }
            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.forgot("") }
        }
    }
}
