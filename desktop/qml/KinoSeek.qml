import QtQuick
// The search of the cinema. The same line stands on the storefront, over what was found and above a film that is on, so
// another film is looked for without leaving the one that plays: it goes on in the corner.
Item {
    id: root
    property bool dark: false          // the hall is dark in every theme
    height: Ui.brow; z: 6
    function go(text) { advice.none(); line.leave(); Kino.search(text); line.told() }
    Spot { name: "kino-line"; round: root.height / 2 }
    Entry { id: line; anchors.fill: parent; dark: root.dark; tail: 48; hint: qsTr("Фильм, канал, тема или ссылка с YouTube"); limit: 300; onAccepted: root.go(advice.answer(text)); onTyped: value => advice.typed(value); onTouched: advice.open()
        Keys.onDownPressed: if (advice.on) advice.move(1); else advice.open()
        Keys.onUpPressed: advice.move(-1)
        Keys.onEscapePressed: event => { if (advice.on) advice.none(); else if (root.dark) line.leave(); else event.accepted = false }
        // The words of the search stand in the line, and nobody touches them while they are being typed.
        function told() { if (!writing) text = Kino.page.name === "search" && !Kino.page.title ? Kino.page.text : "" }
        Component.onCompleted: told() }
    Advice { id: advice; line: line; past: Kino.asked.map(one => one.text); y: root.height + 8; width: parent.width; onTook: text => { line.text = text; root.go(text) } onForgot: text => Kino.unask(text) }
    Connections { target: Kino; function onSeeking() { if (root.enabled && root.visible) { line.focus_(); advice.open() } } function onPageChanged() { line.told() } }
    Icon { visible: !wipe.visible; anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; name: "search"; ink: root.dark ? "white" : "soft"; opacity: root.dark ? 0.7 : 1; side: 18 }
    Press { id: wipe; visible: !!line.text && line.writing; anchors.right: parent.right; anchors.rightMargin: 5; anchors.verticalCenter: parent.verticalCenter; name: "close"; ink: root.dark ? "white" : "soft"; side: 16; tip: qsTr("Очистить"); onClicked: { line.clear(); line.focus_(); advice.open() } }
}
