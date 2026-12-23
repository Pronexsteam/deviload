import QtQuick
// The words of the song, each lit as it is sung.
Item {
    id: root
    required property var stage
    property bool slim: false         // in the small window: the words alone
    readonly property var lines: Verse.lines
    readonly property string plain: Verse.plain
    readonly property string source: Verse.source
    readonly property string state_: Verse.status
    property int active: -1
    property real handled: 0          // until when the listener's own scrolling is respected
    readonly property real now: stage.now
    onNowChanged: follow()
    onLinesChanged: { active = -1; follow(true); again.restart() }
    Connections { target: Verse; function onShiftChanged() { root.active = -1; root.follow() } function onSizeChanged() { again.restart() } }
    // Larger words are laid out first, then the line is found again.
    Timer { id: again; interval: 60; onTriggered: { list.forceLayout(); root.follow(true); if (root.active >= 0) root.lead() } }
    readonly property alias tune: tune
    Component.onCompleted: { Verse.readers++; follow(true) }
    Component.onDestruction: Verse.readers--
    function follow(jump) {
        if (!lines.length) return
        // Lights a line a breath early, the way it is read.
        const n = Verse.lineAt(now + 0.12, active)
        if (n !== active) active = n
        if (jump) list.positionViewAtIndex(Math.max(0, n), ListView.Center)
    }
    onActiveChanged: if (active >= 0 && Date.now() > handled) lead()
    function lead() {
        glide.stop()
        const from = list.contentY
        list.positionViewAtIndex(active, ListView.Center)
        const to = list.contentY - root.height * 0.08
        list.contentY = from; glide.from = from; glide.to = Math.max(list.originY - list.topMargin, to); glide.start()
    }
    NumberAnimation { id: glide; target: list; property: "contentY"; duration: 520; easing.type: Easing.OutCubic }

    Item {
        id: left
        // A record, a paper sun and the magnet's ring are solid: the song's name stands clear of them.
        readonly property bool solid: !!Ui.theme.disc || Ui.light || !!Ui.theme.over
        width: root.slim ? 0 : Math.min(400, root.width * 0.34); height: root.height; visible: !root.slim
        Halo { stage: root.stage; square: true; width: moon.width * 2.3; height: width; anchors.centerIn: moon; z: Ui.theme.over ? 1 : 0; opacity: 0.8 }
        Cover {
            id: moon
            width: left.solid ? Math.min(190, parent.width * 0.44) : Math.min(320, parent.width - 40); height: width; radius: Ui.theme.plain ? Ui.theme.plain : width / 2; ball: Ui.theme.plain ? 0 : 1; lean: root.stage.lean; disc: !!Ui.theme.disc; spin: disc ? root.stage.spin : 0
            anchors.horizontalCenter: parent.horizontalCenter; y: root.height / 2 - height / 2 - 50; picture: Music.picture(Music.song?.image, 720); film: root.slim ? null : root.stage.live.sheet; alive: root.slim ? 0 : root.stage.live.alive
        }
        Column {
            anchors.top: moon.bottom; anchors.topMargin: left.solid ? moon.width * 0.62 + 16 : Ui.theme.own ? moon.width * 0.17 + 18 : 34; width: parent.width; spacing: 5
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: Music.song?.title ?? ""; color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold; textFormat: Text.PlainText }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: Music.byline(Music.song); color: Ui.soft; font.pixelSize: 14; textFormat: Text.PlainText }
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; visible: root.state_ === "ready"; topPadding: 6; text: qsTr("Текст: ") + root.source; color: Ui.soft; opacity: 0.7; font.pixelSize: 12 }
        }
    }
    ListView {
        id: list
        visible: root.lines.length > 0
        x: root.slim ? 18 : left.width + 40; width: root.width - x - (root.slim ? 18 : 40); height: root.height
        topMargin: root.height * 0.42; bottomMargin: root.height * 0.5; spacing: root.slim ? 12 : 22; model: root.lines
        cacheBuffer: 4000; boundsBehavior: Flickable.StopAtBounds
        onMovementStarted: { glide.stop(); root.handled = Date.now() + 4000 }
        layer.enabled: true; Component.onCompleted: System.calm(list)
        layer.effect: ShaderEffect { property real fade: 0.16; fragmentShader: "/shaders/fade.frag.qsb" }
        delegate: Item {
            id: line
            required property var modelData
            required property int index
            readonly property bool on: index === root.active
            readonly property bool past: index < root.active
            width: list.width; readonly property real tall: words.visible ? words.height : whole.height
            height: tall + (roman.visible ? roman.height + 4 : 0) + (under.visible ? under.height + 4 : 0)
            opacity: on ? 1 : past ? 0.32 : 0.46
            Behavior on opacity { NumberAnimation { duration: 260 } }
            scale: on ? 1 : 0.95; transformOrigin: Item.Left
            Behavior on scale { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
            Text { id: whole; visible: !words.visible; width: parent.width; text: line.modelData.text || "♪"; color: Ui.ink; font.pixelSize: Math.round((root.slim ? Math.max(18, Math.min(30, root.width / 17)) : 34) * Verse.size); font.weight: Font.DemiBold; wrapMode: Text.Wrap; textFormat: Text.PlainText }
            SungLine { id: words; visible: line.on && line.modelData.words.length > 0; width: parent.width; words: visible ? line.modelData.words : []; now: root.now - Verse.shift; font: whole.font }
            Text { id: roman; visible: Verse.letters && !!text && Verse.latin.id === Verse.songId; y: line.tall + 4; width: parent.width; text: Verse.latin[line.modelData.text.trim()] ?? ""; color: Ui.ink; opacity: 0.72; font.pixelSize: root.slim ? 14 : 19; font.weight: Font.Medium; wrapMode: Text.Wrap; textFormat: Text.PlainText }
            Text { id: under; visible: Verse.wish && !!text && Verse.russian.id === Verse.songId; y: line.tall + 4 + (roman.visible ? roman.height + 4 : 0); width: parent.width; text: Verse.russian[line.modelData.text.trim()] ?? ""; color: Ui.high; font.pixelSize: root.slim ? 14 : 19; font.weight: Font.DemiBold; wrapMode: Text.Wrap; textFormat: Text.PlainText }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: { root.handled = 0; Music.seek(Math.max(0, line.modelData.at + Verse.shift)) } }
        }
    }
    Flickable {
        visible: root.state_ === "ready" && !root.lines.length
        x: root.slim ? 18 : left.width + 40; width: root.width - x - (root.slim ? 18 : 40); clip: root.slim; height: root.height; contentHeight: text.height + (root.slim ? 40 : 260); boundsBehavior: Flickable.StopAtBounds
        Text { id: text; y: root.slim ? 10 : 110; width: parent.width; text: root.plain; color: Ui.ink; font.pixelSize: Math.round((root.slim ? 16 : 22) * Verse.size); lineHeight: 1.45; wrapMode: Text.Wrap; textFormat: Text.PlainText }
    }
    Row { visible: !root.slim; anchors.right: parent.right; anchors.rightMargin: 24; y: 42; spacing: 10
        Pill { visible: root.lines.length > 0; name: "card"; label: qsTr("Карточка"); onClicked: Ui.card() }
        Pill { visible: !!Verse.tongue && root.lines.length > 0; name: "globe"; label: Verse.translating ? qsTr("Перевожу…") : qsTr("Перевод"); main: Verse.wish; onClicked: Verse.wish = !Verse.wish }
        Pill { visible: !!Music.song; name: "tone"; label: qsTr("Настроить"); main: tune.opened; onClicked: tune.opened ? tune.close() : tune.open() }
    }
    WordsTune { id: tune; x: root.width - width - 24; y: 94 }
    Text {
        visible: root.state_ !== "ready"; x: root.slim ? 18 : left.width + 40; width: root.slim ? root.width - 36 : implicitWidth; horizontalAlignment: root.slim ? Text.AlignHCenter : Text.AlignLeft; wrapMode: root.slim ? Text.Wrap : Text.NoWrap; anchors.verticalCenter: parent.verticalCenter; color: Ui.soft; font.pixelSize: root.slim ? 17 : 26; font.weight: Font.Light
        text: !Music.song ? qsTr("Включите песню") : root.state_ === "loading" ? qsTr("Ищу текст…") : root.state_ === "instrumental" ? qsTr("Здесь только музыка") : root.state_ === "failed" ? qsTr("Сервис с текстами не отвечает, пробую ещё") : qsTr("Для этой песни текста не нашлось")
    }
}
