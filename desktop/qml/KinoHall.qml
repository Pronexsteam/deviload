import QtQuick
import QtQuick.Controls.Basic
import "kino.mjs" as Sums
import "halls.mjs" as Halls
// The hall: the screen with its light on the walls, what is told about the film, and what comes next. Outside the hall
// the same screen goes on as a small one in the corner, over any section.
Item {
    id: root
    required property var stage
    signal full()
    readonly property bool filling: Window.visibility === Window.FullScreen
    readonly property bool seated: Kino.big && Ui.section === "cinema" && !Ui.view
    readonly property bool wide: seated && (Kino.wide || filling)
    readonly property bool corner: !seated && !Kino.loose
    readonly property var film: Kino.film
    property alias deck: deck

    // ---- Where the screen is; it flies from place to place in one movement
    readonly property bool roomy: width > 1040
    readonly property real side: roomy ? Math.min(400, width * 0.29) : 0
    // The sections stand at the left of the hall and never on the film.
    readonly property real left_: (stage.base ?? 80) + 28
    readonly property real space: width - left_ - (side ? side + 52 : 28)
    readonly property real hallWide: Math.min(space, (height - 58 - 150) * 16 / 9)
    readonly property real hallX: left_ + Math.max(0, (space - hallWide) / 2)
    readonly property rect goal: wide ? Qt.rect(0, 0, width, height) : seated ? Qt.rect(hallX, 58, hallWide, hallWide * 9 / 16) : Qt.rect(width - 352 - 29 - (Ui.side ? 356 : 0), height - 198 - 84 - 20, 352, 198)
    property bool settled: false
    Component.onCompleted: Qt.callLater(() => { root.settled = true })
    property bool resizing: false
    onWidthChanged: { resizing = true; calm.restart() }
    onHeightChanged: { resizing = true; calm.restart() }
    Timer { id: calm; interval: 160; onTriggered: root.resizing = false }

    // ---- The dark and the light of the film in it
    ShaderEffectSource { id: small; sourceItem: deck; live: root.seated && !root.wide; textureSize: Qt.size(48, 27); smooth: true; visible: false; hideSource: false }
    ShaderEffect {
        id: gloom
        anchors.fill: parent; visible: opacity > 0; opacity: root.seated ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
        property var film: small
        property real power: deck.ready ? 1 : 0; Behavior on power { NumberAnimation { duration: 900; easing.type: Easing.OutCubic } }
        property real radius: 12
        property size box: Qt.size(width, height)
        property vector4d screen: Qt.vector4d(shell.x, shell.y, shell.width, shell.height)
        property color base: Qt.hsla(Math.max(0, Ui.redGoal.hslHue), 0.18, 0.075, 1)
        fragmentShader: "/shaders/hall.frag.qsb"
    }
    MouseArea { anchors.fill: parent; enabled: root.seated; hoverEnabled: true; onPressed: root.forceActiveFocus(); onWheel: event => event.accepted = true }

    component Key: Item {
        id: key
        property string name
        property string label
        property bool main: false
        property string tip              // for a key that shows only its sign
        signal clicked()
        width: words.width + (label ? 30 : 22); height: 38; scale: tap.pressed ? 0.96 : 1; Behavior on scale { NumberAnimation { duration: 150 } }
        Accessible.role: Accessible.Button; Accessible.name: label || tip; Accessible.onPressAction: clicked()
        Rectangle { anchors.fill: parent; radius: 12; color: key.main ? over.hovered ? Qt.darker(Ui.theme.clean ? "#f4f3f1" : Ui.redGoal, 1.08) : Ui.theme.clean ? "#f4f3f1" : Ui.redGoal : over.hovered ? "#38ffffff" : "#20ffffff"; border.color: key.main ? "transparent" : "#18ffffff"; Behavior on color { ColorAnimation { duration: 160 } } }
        Row { id: words; anchors.centerIn: parent; spacing: 8
            Icon { visible: !!key.name; anchors.verticalCenter: parent.verticalCenter; name: key.name; ink: key.main ? "on" : "white"; side: 17; stir: over.hovered }
            Text { visible: !!text; anchors.verticalCenter: parent.verticalCenter; text: key.label; color: key.main ? Ui.overKey : "white"; font.pixelSize: 13; font.weight: Font.Medium } }
        HoverHandler { id: over; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (key.tip) Ui.hint(key, hovered) }
        TapHandler { id: tap; onTapped: { if (key.tip) Ui.hint(key, false); key.clicked() } }
    }

    // ---- Under the screen
    Item {
        id: under
        x: root.hallX; width: root.hallWide; y: shell.y + shell.height + 18; height: root.height - y - 16
        opacity: root.seated && !root.wide ? 1 : 0; visible: opacity > 0; enabled: opacity > 0.5; Behavior on opacity { NumberAnimation { duration: 240 } }
        Text { id: name; width: parent.width; elide: Text.ElideRight; text: root.film?.title ?? ""; color: "white"; font.pixelSize: 20; font.weight: Font.DemiBold; textFormat: Text.PlainText }
        Item {
            y: 40; width: parent.width; height: 44
            Cover { id: face; width: 42; height: 42; radius: 21; picture: Kino.info?.face || root.film?.face || ""
                HoverHandler { cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: Kino.channel(root.film?.channelId) } }
            Column { x: 54; anchors.verticalCenter: face.verticalCenter; width: Math.max(60, keys.x - 54 - (sub.visible ? sub.width + 26 : 12)); id: who
                Text { width: Math.min(implicitWidth, parent.width); elide: Text.ElideRight; text: root.film?.channel ?? ""; color: "white"; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText; font.underline: by.hovered; HoverHandler { id: by; cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: Kino.channel(root.film?.channelId) } }
                Text { width: parent.width; elide: Text.ElideRight; text: Kino.info?.followers ?? ""; visible: !!text; color: "#b0ffffff"; font.pixelSize: 12; textFormat: Text.PlainText } }
            Key { id: sub; readonly property bool on: Kino.followed.has(root.film?.channelId ?? ""); visible: !!root.film?.channelId; x: 54 + Math.min(who.width, Math.max(who.children[0].implicitWidth, who.children[1].implicitWidth)) + 16; anchors.verticalCenter: face.verticalCenter; main: !on; name: on ? "check" : "bell"; label: on ? qsTr("Слежу") : qsTr("Следить"); onClicked: Kino.follow({ id: root.film.channelId, title: root.film.channel, image: Kino.info?.face || root.film.face }) }
            Row { id: keys; anchors.right: parent.right; anchors.verticalCenter: face.verticalCenter; spacing: 8
                Key { visible: under.width > 460; name: Room.mode ? "s-room-1" : "s-room-0"; label: !Room.mode ? qsTr("Вместе") : Room.mode === "host" ? qsTr("Вместе · ") + (Room.listeners + 1) : qsTr("Вы в комнате"); onClicked: root.together() }
                Key { visible: under.width > 560; name: "share"; label: qsTr("Поделиться"); onClicked: Ui.share(root.film, deck.place) }
                Key { readonly property string said: Kino.saved.has(root.film?.id ?? "") ? qsTr("Отложено") : qsTr("Отложить"); visible: under.width > 780; name: Kino.saved.has(root.film?.id ?? "") ? "check" : "s-later-0"; label: under.width > 960 ? said : ""; tip: label ? "" : said; onClicked: Kino.keepLater(root.film) }
                Key { visible: under.width > 640; name: "load"; label: qsTr("Скачать"); onClicked: { Loads.bring(Kino.address(root.film)); Music.said(qsTr("Скачиваю")) } }
                Press { id: dots; name: "dots"; ink: "white"; side: 24; tip: qsTr("Ещё"); onClicked: Kino.menu(root.film, dots.mapToItem(null, 0, 0), [["link", qsTr("Ссылка на этот момент"), () => { System.copyText(Kino.address(root.film, deck.place)); Music.said(qsTr("Ссылка скопирована")) }], ["cut", qsTr("Скачать кусок отсюда"), () => { const at = deck.place; deck.pause(); Ui.go_("loads"); Loads.text = "https://youtu.be/" + root.film.id; Qt.callLater(() => { Loads.from = Sums.clock(at); Loads.to = Sums.clock(Math.min(deck.duration, at + 30)) }) }]]) } }
        }
        // The film as a strip: its chapters, or pictures taken evenly.
        ListView {
            id: strip
            readonly property var chapters: Kino.info?.chapters?.length > 1 ? Array.from(Kino.info.chapters) : []
            readonly property var cells: { const lasts = deck.duration; if (!(lasts > 60) || !deck.boards.length && !chapters.length) return []; if (chapters.length) return chapters.map(one => ({ at: one.at, title: one.title })); const n = Math.max(8, Math.min(24, Math.round(lasts / 45))); return Array.from({ length: n }, (one, k) => ({ at: lasts * k / n, title: "" })) }
            readonly property int here: Sums.chapterAt(cells, deck.place)
            // Whole pictures from the first line to the last.
            readonly property var fit: Halls.frames(width, 140, 10, 3)
            readonly property real tall: Math.round(fit.side * 9 / 16)
            y: 104; width: parent.width; height: tall + 28; visible: parent.height > 214 && cells.length > 0; orientation: ListView.Horizontal; spacing: fit.gap; clip: true; boundsBehavior: Flickable.StopAtBounds; model: cells
            onHereChanged: if (!moving && here >= 0) { slide.from = contentX; positionViewAtIndex(here, ListView.Contain); slide.to = contentX; if (slide.from !== slide.to) slide.restart() }
            NumberAnimation { id: slide; target: strip; property: "contentX"; duration: 380; easing.type: Easing.OutCubic }
            WheelHandler { onWheel: event => { slide.stop(); strip.contentX = Math.max(0, Math.min(strip.contentWidth - strip.width, strip.contentX - event.angleDelta.y)) } }
            delegate: Item {
                id: cell
                required property var modelData
                required property int index
                readonly property var cut: Sums.still(deck.boards, modelData.at + Math.min(4, deck.duration / 200), deck.duration, 150)
                readonly property bool on: index === strip.here
                width: strip.fit.side; height: strip.height
                Rectangle { width: parent.width; height: strip.tall; radius: 12; color: "#14ffffff" }
                Item { x: 1; y: 1; width: parent.width - 2; height: strip.tall - 2; clip: true; layer.enabled: true; layer.effect: ShaderEffect { property real radius: 10; property size box: Qt.size(width, height); fragmentShader: "/shaders/round.frag.qsb" }
                    Image { readonly property real big: cell.cut ? Math.max(parent.width / cell.cut.wide, parent.height / cell.cut.tall) : 1; source: cell.cut?.url ?? ""; asynchronous: true; x: -(cell.cut?.x ?? 0) * big + (parent.width - (cell.cut?.wide ?? 0) * big) / 2; y: -(cell.cut?.y ?? 0) * big + (parent.height - (cell.cut?.tall ?? 0) * big) / 2; width: (cell.cut?.across ?? 0) * big; height: implicitWidth > 0 ? implicitHeight * width / implicitWidth : 0 } }
                Rectangle { width: parent.width; height: strip.tall; radius: 12; color: "transparent"; border.width: cell.on ? 2 : 1; border.color: cell.on ? Ui.red : hand.hovered ? "#90ffffff" : "#28ffffff"; Behavior on border.color { ColorAnimation { duration: 160 } } }
                Rectangle { x: 6; y: strip.tall - 25; width: stamp.implicitWidth + 10; height: 19; radius: 6; color: "#b0000000"; Text { id: stamp; anchors.centerIn: parent; text: Sums.clock(cell.modelData.at); color: "white"; font.pixelSize: 12; font.weight: Font.Medium } }
                Text { y: strip.tall + 6; width: parent.width; elide: Text.ElideRight; text: cell.modelData.title; color: cell.on ? "white" : "#c0ffffff"; font.pixelSize: 12; textFormat: Text.PlainText }
                HoverHandler { id: hand; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: deck.seek(cell.modelData.at) }
            }
        }
    }

    // ---- What comes next, and what is told
    Item {
        id: beside
        property int tab: 0
        readonly property bool on: root.seated && !root.wide && root.side > 0
        width: root.side; x: root.width - (on ? width + 28 : -20); y: 58; height: root.height - y - 24; opacity: on ? 1 : 0; visible: opacity > 0; enabled: on
        Behavior on x { enabled: root.settled && !root.resizing; NumberAnimation { duration: 420; easing.type: Easing.OutCubic } } Behavior on opacity { NumberAnimation { duration: 260 } }
        Rectangle { anchors.fill: parent; radius: 14; color: "#5c0c090b"; border.color: "#1effffff" }
        Chips { id: tabs; x: 14; y: 14; dark: true; readonly property var all: (Kino.list ? [qsTr("Плейлист")] : []).concat([qsTr("Дальше"), qsTr("О видео"), qsTr("Вместе")]); labels: all; at: beside.tab; onPicked: index => beside.tab = index }
        readonly property string page: tabs.all[tab] ?? qsTr("Дальше")
        Connections { target: Kino; function onRunChanged() { beside.tab = 0 } }
        readonly property bool wall: page !== qsTr("О видео") && page !== qsTr("Вместе")
        Row { visible: beside.wall && tabs.width < beside.width - 110; anchors.right: parent.right; anchors.rightMargin: 16; y: 14; height: 34; spacing: 8
            Text { visible: beside.width > 360; anchors.verticalCenter: parent.verticalCenter; text: qsTr("Само"); color: "#b0ffffff"; font.pixelSize: 12 }
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 38; height: 22; radius: 11; color: Kino.auto ? "#f4f3f1" : "#40ffffff"; Behavior on color { ColorAnimation { duration: 180 } }
                Rectangle { x: Kino.auto ? 18 : 2; y: 2; width: 18; height: 18; radius: 9; color: Kino.auto ? "#141315" : "white"; Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } } }
                HoverHandler { id: self; cursorShape: Qt.PointingHandCursor; onHoveredChanged: Ui.hint(self.parent, hovered) } property string tip: qsTr("Включать следующее само")
                TapHandler { onTapped: Kino.choose("auto", !Kino.auto) } }
        }
        ListView {
            id: line
            visible: beside.wall; x: 10; y: 60; width: parent.width - 20; height: parent.height - 70; clip: true; spacing: 2; boundsBehavior: Flickable.StopAtBounds; cacheBuffer: 400
            readonly property bool own: beside.page === qsTr("Плейлист")
            model: own ? Kino.list?.items ?? [] : Kino.soon.concat(Kino.beside)
            onOwnChanged: if (own) Qt.callLater(() => line.positionViewAtIndex(Math.max(0, Kino.list?.at ?? 0), ListView.Center))
            onModelChanged: if (own) Qt.callLater(() => line.positionViewAtIndex(Math.max(0, Kino.list?.at ?? 0), ListView.Center))
            ScrollBar.vertical: Scroll {}
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool now: line.own && index === Kino.list?.at
                readonly property real passed: Kino.watched.get(modelData.id)?.part ?? 0
                width: line.width - 8; height: 82
                Rectangle { anchors.fill: parent; radius: 12; color: row.now ? "#30ffffff" : over.hovered ? "#1cffffff" : "transparent"; Behavior on color { ColorAnimation { duration: 140 } } }
                Cover { id: art; x: 7; y: 7; width: 121; height: 68; radius: 10; picture: row.modelData.image; rim: 0.4 }
                Rectangle { visible: !!row.modelData.seconds || row.modelData.live; anchors.right: art.right; anchors.bottom: art.bottom; anchors.margins: 5; width: lasts.implicitWidth + 10; height: 18; radius: 6; color: row.modelData.live ? Ui.redGoal : "#b8000000"; Text { id: lasts; anchors.centerIn: parent; text: row.modelData.live ? qsTr("эфир") : Sums.clock(row.modelData.seconds); color: "white"; font.pixelSize: 12; font.weight: Font.Medium } }
                Rectangle { visible: row.passed > 0.02; x: 13; y: 69; width: 109; height: 3; radius: 1.5; color: "#70ffffff"; Rectangle { width: parent.width * row.passed; height: 3; radius: 1.5; color: Ui.red } }
                Column { x: 138; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 138 - (over.hovered ? 40 : 10); spacing: 4
                    Text { width: parent.width; text: row.modelData.title; color: "white"; font.pixelSize: 13; font.weight: Font.Medium; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; lineHeight: 1.1; textFormat: Text.PlainText }
                    Text { width: parent.width; elide: Text.ElideRight; text: !line.own && row.index < Kino.soon.length ? qsTr("Поставлено вами") : [row.modelData.channel, row.modelData.views].filter(one => one).join(" · "); color: !line.own && row.index < Kino.soon.length ? Ui.high : "#a8ffffff"; font.pixelSize: 12; textFormat: Text.PlainText } }
                HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: point => { if (more.visible && point.position.x > more.x) return; if (line.own) Kino.jump(row.index); else if (row.index < Kino.soon.length) { Kino.soon = Kino.soon.filter((one, n) => n !== row.index); Kino.play(row.modelData, { keep: true }) } else Kino.play(row.modelData) } }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => Kino.menu(row.modelData, row.mapToItem(null, point.position)) }
                Press { id: more; visible: over.hovered; anchors.right: parent.right; anchors.rightMargin: 4; anchors.verticalCenter: parent.verticalCenter; name: "dots"; ink: "white"; side: 18; onClicked: Kino.menu(row.modelData, more.mapToItem(null, 0, 0)) }
            }
            Text { visible: !line.count; anchors.horizontalCenter: parent.horizontalCenter; y: 60; text: Kino.info ? qsTr("Похожих нет") : qsTr("Ищу похожее…"); color: "#a0ffffff"; font.pixelSize: 14 }
        }
        Loader {
            active: beside.page === qsTr("Вместе") && beside.visible; x: 18; y: 66; width: parent.width - 36
            sourceComponent: RoomBody { dark: true; film: true }
        }
        Flickable {
            visible: beside.page === qsTr("О видео"); x: 18; y: 62; width: parent.width - 30; height: parent.height - 76; contentHeight: told.height + 20; clip: true; boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: Scroll {}
            Column { id: told; width: parent.width - 14; spacing: 12
                Text { width: parent.width; wrapMode: Text.Wrap; text: root.film?.title ?? ""; color: "white"; font.pixelSize: 16; font.weight: Font.DemiBold; textFormat: Text.PlainText }
                Text { width: parent.width; wrapMode: Text.Wrap; text: [Kino.info?.views, Kino.info?.date].filter(one => one).join(" · "); color: "#c0ffffff"; font.pixelSize: 13; font.weight: Font.Medium; textFormat: Text.PlainText }
                Key { readonly property var crest: Sums.peak(Array.from(Kino.info?.heat ?? []), deck.duration); visible: crest !== null; name: "bolt"; label: crest === null ? "" : qsTr("Самое пересматриваемое · ") + Sums.clock(crest); onClicked: deck.seek(crest) }
                Text { width: parent.width; wrapMode: Text.Wrap; lineHeight: 1.25; text: Sums.linked(Kino.info?.about ?? ""); color: "#d8ffffff"; linkColor: Ui.high; font.pixelSize: 13; textFormat: Text.StyledText
                    onLinkActivated: link => { if (/^at:/.test(link)) deck.seek(Number(link.slice(3))); else if (!Kino.take(link)) { deck.pause(); Qt.openUrlExternally(link) } }
                    HoverHandler { cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor } } }
        }
    }

    /// The room beside the film; in a narrow window it is the panel of the front page.
    function together() { if (Kino.wide) Kino.wide = false; if (side > 0) beside.tab = tabs.all.length - 1; else { Kino.big = false; Ui.side = "room" } }
    readonly property rect screen: Qt.rect(shell.x, shell.y, shell.width, shell.height)

    // ---- The screen
    Item {
        id: shell
        x: root.goal.x; y: root.goal.y; width: root.goal.width; height: root.goal.height
        readonly property bool moving: root.settled && !root.resizing
        Behavior on x { enabled: shell.moving; NumberAnimation { duration: 440; easing.type: Easing.OutCubic } } Behavior on y { enabled: shell.moving; NumberAnimation { duration: 440; easing.type: Easing.OutCubic } }
        Behavior on width { enabled: shell.moving; NumberAnimation { duration: 440; easing.type: Easing.OutCubic } } Behavior on height { enabled: shell.moving; NumberAnimation { duration: 440; easing.type: Easing.OutCubic } }
        opacity: Kino.loose && !root.seated || !root.seated && Ui.view ? 0 : 1; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 240 } }
        readonly property bool flat: root.wide && width >= root.width - 1
        Item {
            id: picture
            anchors.fill: parent
            layer.enabled: !shell.flat; layer.smooth: true
            layer.effect: ShaderEffect { property real radius: 12; property size box: Qt.size(width, height); fragmentShader: "/shaders/round.frag.qsb" }
            Rectangle { anchors.fill: parent; color: "black" }
            // Until the film begins its own picture is there, dim and slowly coming nearer.
            Image { anchors.fill: parent; source: root.film ? "https://i.ytimg.com/vi/" + root.film.id + "/mqdefault.jpg" : ""; fillMode: Image.PreserveAspectCrop; asynchronous: true; opacity: deck.ready ? 0 : 0.45; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 300 } } scale: deck.ready ? 1.06 : 1; Behavior on scale { NumberAnimation { duration: 1600; easing.type: Easing.OutCubic } } }
            KinoDeck { id: deck; anchors.fill: parent; screenTall: root.seated || Kino.loose ? root.goal.height * Screen.devicePixelRatio : 360
                onEnded: if (Kino.auto && Kino.upnext && !Room.guiding) goon.start_(); else root.stir() }
        }
        Rectangle { visible: !shell.flat; anchors.fill: parent; radius: 12; color: "transparent"; border.color: root.corner ? "#50ffffff" : "#1cffffff" }
        Bars { anchors.centerIn: parent; heard: false; side: root.corner ? 30 : 54; color: "white"; visible: deck.waiting && deck.wanted && !deck.trouble && !deck.over && late.done; Timer { id: late; property bool done: false; interval: 350; running: deck.waiting; onRunningChanged: if (running) done = false; onTriggered: done = true } }
        // Over the bar of the film: what lies under it cannot be pressed.
        Column { z: 2; visible: !!deck.trouble; anchors.centerIn: parent; spacing: 14; width: parent.width - 40
            Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; text: deck.trouble; color: "white"; font.pixelSize: root.corner ? 13 : 19 }
            Row { visible: !root.corner; anchors.horizontalCenter: parent.horizontalCenter; spacing: 10; z: 3
                Key { visible: !!deck.gate; main: true; name: "person"; label: Bring.opening === "youtube" ? qsTr("Окно входа открыто") : qsTr("Войти в YouTube"); onClicked: Bring.admit("youtube", () => deck.retry()) }
                Key { main: !deck.gate; name: "turn"; label: qsTr("Ещё раз"); onClicked: deck.retry() } Key { name: "globe"; label: qsTr("Открыть на YouTube"); onClicked: Qt.openUrlExternally(Kino.address(root.film)) } } }

        KinoBar { id: bar; anchors.fill: parent; visible: root.seated; hall: root; deck: deck; onFull: root.full() }

        // The small one in the corner.
        Item {
            anchors.fill: parent; visible: root.corner
            HoverHandler { id: cornerOver; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: { Ui.go_("cinema"); Kino.big = true } }
            Rectangle { anchors.fill: parent; radius: 12; color: "#90000000"; opacity: cornerOver.hovered || !deck.wanted ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 180 } }
                Row { anchors.centerIn: parent; spacing: 14
                    Press { name: deck.wanted ? "pause" : "play"; ink: "white"; side: 34; onClicked: deck.toggle() }
                    Press { visible: !!Kino.upnext; anchors.verticalCenter: parent.verticalCenter; name: "next"; ink: "white"; side: 24; onClicked: Kino.next() } }
                Text { x: 14; y: 12; width: parent.width - 60; elide: Text.ElideRight; text: root.film?.title ?? ""; color: "white"; font.pixelSize: 13; font.weight: Font.Medium; textFormat: Text.PlainText }
                Press { anchors.right: parent.right; anchors.margins: 6; y: 4; name: "close"; ink: "white"; side: 18; tip: qsTr("Закрыть"); onClicked: Kino.close() } }
            Rectangle { x: 12; width: parent.width - 24; anchors.bottom: parent.bottom; anchors.bottomMargin: 7; height: 3; radius: 1.5; color: "#50ffffff"; Rectangle { width: deck.duration > 0 ? parent.width * Math.min(1, deck.place / deck.duration) : 0; height: 3; radius: 1.5; color: Ui.red } }
        }

        // The end: the next one is a few seconds away.
        Rectangle {
            id: goon
            property real rest: 0
            property bool on: false
            function start_() { on = true; rest = 1; if (root.corner || Kino.loose) { on = false; Kino.next() } else count.restart() }
            anchors.fill: parent; radius: shell.flat ? 0 : 12; color: "#c0080507"; opacity: on ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 260 } }
            Connections { target: Kino; function onRunChanged() { goon.on = false; count.stop() } function onBigChanged() { if (!Kino.big && goon.on) { goon.on = false; count.stop() } } }      // there is no room for it in the corner
            NumberAnimation { id: count; target: goon; property: "rest"; from: 1; to: 0; duration: 6000; onFinished: if (goon.on) { goon.on = false; Kino.next() } }
            MouseArea { anchors.fill: parent; hoverEnabled: true }
            Column { anchors.centerIn: parent; spacing: 14; width: Math.min(380, parent.width - 60)
                Text { text: qsTr("Дальше"); color: "#c0ffffff"; font.pixelSize: 14 }
                Cover { width: parent.width; height: width * 9 / 16; radius: 14; picture: Kino.upnext ? "https://i.ytimg.com/vi/" + Kino.upnext.id + "/mqdefault.jpg" : ""; rim: 0.8 }
                Text { width: parent.width; text: Kino.upnext?.title ?? ""; color: "white"; font.pixelSize: 16; font.weight: Font.DemiBold; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; textFormat: Text.PlainText }
                Rectangle { width: parent.width; height: 3; radius: 1.5; color: "#40ffffff"; Rectangle { width: parent.width * (1 - goon.rest); height: 3; radius: 1.5; color: Ui.red } }
                Row { spacing: 10; Key { main: true; name: "play"; label: qsTr("Смотреть"); onClicked: { goon.on = false; count.stop(); Kino.next() } } Key { label: qsTr("Остаться"); onClicked: { goon.on = false; count.stop() } } } }
        }
    }
    // Another film is looked for from here as well: the line stands above the screen, beside the window's own keys.
    KinoSeek { id: line_; dark: true; x: root.hallX; y: 10; height: 38; width: Math.max(220, Math.min(560, root.hallWide, root.width - x - 170)); readonly property bool on: root.seated && !root.wide; enabled: on; opacity: on ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 240 } } }
    property alias bar: bar
    readonly property bool dark: seated && gloom.opacity === 1
    function stir() { bar.stir() }
    function toggle() { seated ? bar.toggle() : deck.toggle() }
    function jump(by) { seated ? bar.jump(by) : deck.step(by) }
    function stretch() { bar.stretch() }
    function words() { bar.words() }
    function float_() { bar.float_() }
    function leave() { bar.leave() }
    function hurry(way) { if (deck.live) return; if (Room.mode) return Music.said(qsTr("В комнате скорость обычная")); const all = Sums.SPEEDS, n = all.indexOf(deck.rate); deck.rate = all[Math.max(0, Math.min(all.length - 1, (n < 0 ? 2 : n) + way))]; Music.said(qsTr("Скорость ") + deck.rate + "×") }

    // ---- A window of its own over everything
    property alias aloft: floating.item
    Loader { id: floating; active: Kino.loose; sourceComponent: KinoFloat { deck: root.deck } }
}
