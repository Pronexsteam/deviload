import QtQuick
import QtQuick.Controls.Basic
import QtMultimedia
import "kino.mjs" as Sums
// The storefront of the cinema: the great screen with what is worth watching now, and a wall of the rest. Search,
// channels and playlists are the same wall under another heading.
GridView {
    id: root
    required property var stage
    readonly property real wide: Math.min(1360, width - 72)
    readonly property int across: Math.max(2, Math.round(wide / 318))
    readonly property real edge: (width - wide) / 2
    readonly property string name: Kino.page.name
    leftMargin: edge; rightMargin: edge - 10; bottomMargin: 170
    cellWidth: Math.floor(wide / across); cellHeight: Math.round((cellWidth - 18) * 9 / 16) + 116
    boundsBehavior: Flickable.StopAtBounds; cacheBuffer: 700; model: Kino.rows
    enabled: !Kino.big
    ScrollBar.vertical: Scroll {}
    Component.onCompleted: if (Ui.section === "cinema") Kino.open()
    delegate: Item { id: place; required property int n; width: root.cellWidth; height: root.cellHeight; KinoCard { anchors.fill: parent; item: Kino.items[place.n] ?? null; view: root }
        opacity: 0; Component.onCompleted: come.start(); NumberAnimation { id: come; target: place; property: "opacity"; to: 1; duration: 260 } }
    onContentYChanged: { if (contentY + height > originY + contentHeight - 900) soon.start(); if (contentY - originY > 60) Kino.seenHome = Kino.seenHome || name === "home" }
    onCountChanged: soon.start()
    Timer { id: soon; interval: 60; onTriggered: if (Kino.more && !Kino.busy && root.contentY + root.height > root.originY + root.contentHeight - 900) Kino.next_() }
    Connections { target: Kino; function onTurned() { glide.stop(); root.top_ = true; root.positionViewAtBeginning(); rise.restart() } }
    // The heading grows as its shelves arrive: whoever has not moved yet stays at the top.
    property bool top_: true
    onOriginYChanged: if (top_) Qt.callLater(() => { if (root.top_) root.positionViewAtBeginning() })
    WheelHandler { acceptedModifiers: Qt.NoModifier; blocking: false; onWheel: root.top_ = false }
    ParallelAnimation { id: rise; NumberAnimation { target: root.contentItem; property: "opacity"; from: 0; to: 1; duration: 240 } }
    NumberAnimation { id: glide; target: root; property: "contentY"; duration: 420; easing.type: Easing.OutCubic }

    // ---- One silent player for whatever lies under the pointer
    property string wished: ""
    property string peeked: ""
    readonly property bool living: !!peeked && peep.item?.moving === true
    readonly property var sheet: peep.item?.sheet ?? null
    function hover(card, on) {
        const item = card.item
        if (on) { if (!Kino.peeks || !item || item.kind !== "video" || item.live || Kino.film?.id === item.id) return; wished = item.id; dwell.restart() }
        else if (item && wished === item.id) { wished = ""; dwell.stop(); peeked = "" }
    }
    onMovementStarted: { top_ = false; wished = ""; dwell.stop(); peeked = "" }
    Timer { id: dwell; interval: 650; onTriggered: if (root.enabled && root.visible) { peep.active = true; root.peeked = root.wished } }
    onEnabledChanged: if (!enabled) { wished = peeked = ""; peep.active = false }
    Loader {
        id: peep
        active: false; parent: root; z: -1
        sourceComponent: Item {
            id: little
            property bool moving: false
            property alias sheet: paper
            readonly property string key: root.peeked
            property int turn: 0
            width: 320; height: 320
            onKeyChanged: {
                const mine = ++turn; moving = false; player.stop(); player.source = ""
                if (!key) return Core.call("cinemaFilm", { id: "", slot: "next" })
                const item = Kino.items.find(one => one.id === key) ?? Kino.stars.find(one => one.id === key), at = item?.seconds > 60 ? item.seconds * 0.2 : 0
                Core.call("cinemaFilm", { id: key, height: 360, at: at, slot: "next", what: "picture" }, data => { if (mine !== turn || !data?.picture) return; from = at; player.source = data.picture; player.play() })
            }
            property real from: 0
            Component.onCompleted: keyChanged()
            Component.onDestruction: { player.stop(); if (key) Core.call("cinemaFilm", { id: "", slot: "next" }) }
            Item { id: scene; width: 320; height: 320; VideoOutput { y: 70; width: 320; height: 180; id: screen; fillMode: VideoOutput.PreserveAspectCrop } }
            MediaPlayer { id: player; videoOutput: screen
                onMediaStatusChanged: if (player.mediaStatus === MediaPlayer.LoadedMedia && little.from > 1) player.position = little.from * 1000
                onPositionChanged: if (player.playing && player.position > little.from * 1000 + 120) little.moving = true }
            ShaderEffectSource { id: paper; sourceItem: scene; hideSource: true; live: little.moving; textureSize: Qt.size(640, 640); smooth: true; visible: false }
        }
    }

    header: Item {
        id: head
        width: root.wide; height: (loaded.item?.height ?? 300) + 20
        Loader { id: loaded; width: parent.width; sourceComponent: root.name === "home" ? front : other }
    }
    footer: Item { width: root.wide; height: 70; visible: Kino.busy && Kino.items.length > 0; Bars { anchors.centerIn: parent; side: 34; heard: false } }

    component Seek: Item {
        height: 43
        Entry { id: line; anchors.fill: parent; hint: qsTr("Фильм, канал, тема или ссылка с YouTube"); limit: 300; onAccepted: { still.stop(); Kino.search(text) } onTyped: still.restart()
            function told() { if (!activeFocus && !children[2]?.activeFocus) text = Kino.page.name === "search" && !Kino.page.title ? Kino.page.text : "" }
            Component.onCompleted: { told(); if (Kino.typing) { Kino.typing = false; focus_() } } }
        // Three letters and a short pause are enough.
        Timer { id: still; interval: 420; onTriggered: { const text = line.text.trim(); if (text.length > 2 && !Sums.link(text)) Kino.type(text) } }
        Connections { target: Kino; function onSeeking() { line.focus_() } function onPageChanged() { line.told() } }
        Icon { anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; name: "search"; ink: "soft"; side: 18 }
    }

    // ---- Home
    Component {
        id: front
        Item {
            id: hall
            height: wall_.y + wall_.height
            Text { y: 62; text: "DevilCinema"; color: Ui.ink; font.pixelSize: 40; font.weight: Font.Light; transform: Translate { x: root.stage.lean.x * -14; y: root.stage.lean.y * -8 } }
            Seek { y: 66; anchors.right: tools.left; anchors.rightMargin: 12; width: Math.min(420, parent.width * 0.38) }
            Row { id: tools; anchors.right: parent.right; anchors.rightMargin: 10; y: 70; spacing: 4
                Press { name: "clock"; side: 22; tip: qsTr("Отложенные") + (Kino.later.length ? ": " + Kino.later.length : ""); onClicked: Kino.go({ name: "later" }) }
                Press { id: other_; name: "dots"; side: 22; tip: qsTr("Ещё"); onClicked: Ui.menu(null, { choices: () => [["undo", qsTr("Что вы смотрели"), () => Kino.go({ name: "past" })], ["turn", qsTr("Обновить витрину"), () => Kino.refresh()], [Kino.peeks ? "check" : "", qsTr("Оживлять под мышкой"), () => Kino.choose("peeks", !Kino.peeks)], [Kino.keeps ? "check" : "", qsTr("Помнить, что я смотрю"), () => Kino.choose("keeps", !Kino.keeps)]].concat(Kino.nope.ids.length + Kino.nope.channels.length ? [["loved", qsTr("Вернуть всё, что я скрыл"), () => { Kino.nope = { ids: [], channels: [], words: [] }; Store.set("kinoNope", Kino.nope); Kino.refresh() }]] : []) }, other_.mapToItem(null, 0, 40)) } }

            // The great screen. Its neighbours stand at an angle, like the wings of a hall, and lie on the floor with it.
            Item {
                id: great
                readonly property var list: Kino.stars
                property int at: 0
                onListChanged: if (at >= list.length) at = 0
                readonly property var now: list[at] ?? null
                readonly property real big: Math.min(640, hall.width * 0.52)
                visible: list.length > 0; y: 134; width: parent.width; height: big * 9 / 16 + 118
                function turn(by) { if (list.length > 1) at = (at + by + list.length) % list.length; root.peeked = ""; look.restart() }
                Timer { id: look; interval: 1400; running: true; onTriggered: if (Kino.peeks && great.now && !great.now.live && root.enabled && root.visible && !Kino.film && root.contentY - root.originY < 200 && great.met) { peep.active = true; root.peeked = great.now.id } }
                Connections { target: root; function onEnabledChanged() { if (root.enabled) look.restart() } }
                property bool met: false
                WheelHandler { acceptedModifiers: Qt.ShiftModifier; onWheel: event => great.turn(event.angleDelta.y > 0 ? -1 : 1) }
                Repeater {
                    model: great.list
                    Item {
                        id: frame
                        required property var modelData
                        required property int index
                        // The shortest way round: 0 is the middle.
                        property real step: { const n = great.list.length; let far = index - great.at; if (far > n / 2) far -= n; if (far < -n / 2) far += n; return far }
                        Behavior on step { enabled: frame.come === 1; NumberAnimation { duration: 560; easing.type: Easing.OutCubic } }
                        readonly property real turn: step + root.stage.lean.x * -0.22
                        readonly property real away: Math.abs(turn)
                        readonly property bool middle: index === great.at
                        property real come: 0
                        NumberAnimation on come { from: 0; to: 1; duration: 640 + frame.index * 80; easing.type: Easing.OutCubic }
                        z: 20 - away; width: great.big; height: width * 9 / 16; visible: opacity > 0.01
                        x: great.width / 2 - width / 2 + Math.sign(turn) * Math.min(1, away) * great.big * 0.60 * come + Math.sign(turn) * Math.max(0, away - 1) * great.big * 0.24 * come; y: 4 + root.stage.lean.y * -8
                        scale: (1 - Math.min(0.5, away * 0.24)) * (0.86 + 0.14 * come); opacity: come * Math.max(0, 1 - Math.max(0, away - 1.7) * 0.9)
                        transform: Rotation { origin.x: frame.width / 2; origin.y: frame.height / 2; axis { x: 0; y: 1; z: 0 } angle: Math.max(-46, Math.min(46, -frame.turn * 40)) }
                        Cover { id: still; anchors.fill: parent; radius: 24; picture: "https://i.ytimg.com/vi/" + frame.modelData.id + "/maxresdefault.jpg"; others: ["https://i.ytimg.com/vi/" + frame.modelData.id + "/hqdefault.jpg"]; rim: 0.7
                            film: frame.middle && root.peeked === frame.modelData.id ? root.sheet : null; alive: film && root.living ? 1 : 0; Behavior on alive { NumberAnimation { duration: 500 } } }
                        Cover { width: parent.width; height: parent.height; y: parent.height + 6; radius: 24; mirror: true; shallow: true; texture: still.texture; rim: 0; visible: frame.away < 2 }
                        Rectangle { anchors.fill: parent; radius: 24; color: "black"; opacity: Math.min(0.62, frame.away * 0.42) }
                        Item { anchors.fill: parent; opacity: Math.max(0, 1 - frame.away * 2.2); visible: opacity > 0
                            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: parent.height * 0.62; radius: 24; gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: "#e0050304" } } }
                            Column { x: 26; anchors.bottom: parent.bottom; anchors.bottomMargin: 24; width: parent.width - 190; spacing: 6
                                Text { visible: !!text; text: frame.modelData.reason ?? ""; color: "#e8ffffff"; font.pixelSize: 13; font.weight: Font.DemiBold; textFormat: Text.PlainText }
                                Text { width: parent.width; text: frame.modelData.title; color: "white"; font.pixelSize: Math.max(18, great.big * 0.037); font.weight: Font.Bold; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; textFormat: Text.PlainText }
                                Text { width: parent.width; elide: Text.ElideRight; text: [frame.modelData.channel, frame.modelData.seconds ? Sums.clock(frame.modelData.seconds) : ""].filter(one => one).join(" · "); color: "#c8ffffff"; font.pixelSize: 13; textFormat: Text.PlainText } }
                            Item { anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 26; width: 62; height: 62; scale: go.pressed ? 0.92 : reach.hovered ? 1.08 : 1; Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutBack } }
                                Gem { anchors.fill: parent; main: true; lit: reach.hovered } Icon { anchors.centerIn: parent; name: "play"; ink: "on"; side: 28 } }
                            Rectangle { readonly property real passed: Kino.watched.get(frame.modelData.id)?.part ?? 0; visible: passed > 0.01; x: 26; anchors.bottom: parent.bottom; anchors.bottomMargin: 12; width: parent.width - 52; height: 3; radius: 1.5; color: "#60ffffff"; Rectangle { width: parent.width * parent.passed; height: 3; radius: 1.5; color: Ui.red } }
                        }
                        HoverHandler { id: reach; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered && frame.middle) { great.met = true; if (!root.peeked) look.restart() } }
                        TapHandler { id: go; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: frame.middle ? Kino.play(frame.modelData) : great.turn(frame.step > 0 ? 1 : -1) }
                        TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => Kino.menu(frame.modelData, frame.mapToItem(null, point.position)) }
                    }
                }
                Row { anchors.horizontalCenter: parent.horizontalCenter; y: great.big * 9 / 16 + 34; spacing: 8; z: 30; visible: great.list.length > 1
                    Press { anchors.verticalCenter: parent.verticalCenter; name: "left"; side: 22; tip: qsTr("Прошлый"); onClicked: great.turn(-1) }
                    Repeater { model: great.list.length; Rectangle { required property int index; anchors.verticalCenter: parent.verticalCenter; width: index === great.at ? 26 : 7; height: 7; radius: 3.5; color: index === great.at ? Ui.red : Ui.wash(0.3); Behavior on width { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } } Behavior on color { ColorAnimation { duration: 260 } } TapHandler { onTapped: { great.at = index; root.peeked = "" } } } }
                    Press { anchors.verticalCenter: parent.verticalCenter; name: "right"; side: 22; tip: qsTr("Следующий"); onClicked: great.turn(1) } }
            }
            Item { visible: !great.visible; y: 134; width: parent.width; height: 330
                Bars { visible: Kino.reading; anchors.centerIn: parent; side: 60; heard: false }
                Column { visible: !Kino.reading && !!Kino.failed; anchors.centerIn: parent; spacing: 16; Text { text: Kino.failed; color: Ui.ink; font.pixelSize: 17 } Pill { anchors.horizontalCenter: parent.horizontalCenter; name: "turn"; label: qsTr("Повторить"); onClicked: Kino.refresh() } } }

            // Rows of what is one's own, and the topics.
            Column {
                id: wall_
                y: great.visible ? great.y + great.height : 480; width: parent.width; spacing: 26; bottomPadding: 6
                KinoShelf { visible: Kino.begun.length > 2; width: parent.width; view: root; title: qsTr("Продолжить"); note: qsTr("Всё"); items: Kino.begun.slice(0, 14).map(one => one.item); onAll: Kino.go({ name: "past" }) }
                KinoShelf { visible: Kino.news.length > 0; width: parent.width; view: root; title: qsTr("Новое на ваших каналах"); items: Kino.news.slice(0, 20) }
                KinoShelf { visible: Kino.subs.length > 0; people: true; width: parent.width; view: root; title: qsTr("Каналы, за которыми вы следите"); items: Kino.subs.map(one => ({ kind: "channel", id: one.id, title: one.title, image: one.image })) }
                KinoShelf { readonly property var films: Vault.items.filter(one => one.kind === "video" && !one.gone).slice(0, 16); visible: films.length > 0; width: parent.width; view: root; title: qsTr("Ваши файлы"); note: qsTr("Открыть раздел"); files: true; items: films; onAll: Ui.go_("files") }
                Column { width: parent.width; spacing: 12
                    Text { text: Kino.past.length > 2 ? qsTr("Для вас") : qsTr("С чего начать"); color: Ui.ink; font.pixelSize: 21; font.weight: Font.Bold }
                    Flow { width: parent.width; spacing: 8
                        Repeater { model: Sums.TOPICS
                            Pill { required property var modelData; implicitHeight: 36; label: modelData[0]; onClicked: Kino.go({ name: "search", text: modelData[1], title: modelData[0], kind: "" }) } } } }
            }
        }
    }

    // ---- Everything else: a heading and what can be done with it
    Component {
        id: other
        Item {
            id: page
            height: below.y + below.height
            readonly property var head_: Kino.head
            readonly property bool station: root.name === "channel"
            Press { x: -6; y: 70; name: "left"; side: 24; tip: qsTr("Назад"); onClicked: Kino.back() }
            Seek { id: find; x: 42; y: 66; width: Math.min(560, parent.width - 60) }
            Item {
                id: banner
                visible: page.station; y: 128; width: parent.width - 18; height: page.head_?.banner ? Math.min(190, width / 6.2) : 0
                Image { anchors.fill: parent; fillMode: Image.PreserveAspectCrop; asynchronous: true; mipmap: true; source: (page.head_?.banner ?? "").replace(/=w\d+/, "=w2120"); opacity: status === Image.Ready ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 260 } } layer.enabled: true; layer.smooth: true; layer.effect: ShaderEffect { property real radius: 24; property size box: Qt.size(width, height); fragmentShader: "/shaders/round.frag.qsb" } }
            }
            Item {
                id: title_
                y: page.station ? banner.y + banner.height + (banner.height ? 16 : 0) : 128; width: parent.width - 18; height: page.station ? 92 : big.height + (note.visible ? 26 : 0)
                Cover { id: mug; visible: page.station; width: 84; height: 84; radius: 42; picture: page.head_?.face ?? ""; rim: 0.6 }
                Text { id: big; x: page.station ? 104 : 2; y: page.station ? 14 : 0; width: parent.width - x - deeds.width - 20; elide: Text.ElideRight; color: Ui.ink; font.pixelSize: 30; font.weight: Font.Light; textFormat: Text.PlainText
                    text: root.name === "search" ? Kino.page.title ?? "«" + Kino.page.text + "»" : root.name === "later" ? qsTr("Отложенные") : root.name === "past" ? qsTr("Что вы смотрели") : page.head_?.title ?? Kino.page.title ?? "…" }
                Text { id: note; visible: !!text; x: big.x; anchors.top: big.bottom; anchors.topMargin: 4; width: big.width; elide: Text.ElideRight; color: Ui.soft; font.pixelSize: 13; textFormat: Text.PlainText
                    text: page.station ? [page.head_?.followers, (page.head_?.about ?? "").replace(/\s+/g, " ").slice(0, 160)].filter(one => one).join(" · ") : root.name === "list" ? [page.head_?.channel, page.head_?.count].filter(one => one).join(" · ") : root.name === "later" ? Ui.plural(Kino.later.length, qsTr("видео"), qsTr("видео"), qsTr("видео")) : root.name === "past" ? qsTr("Хранится только на этом компьютере") : "" }
                Row { id: deeds; anchors.right: parent.right; y: page.station ? 22 : 0; spacing: 8
                    Pill { visible: page.station && !!page.head_?.id; readonly property bool on: Kino.followed.has(page.head_?.id ?? ""); main: !on; name: on ? "check" : "bell"; label: on ? qsTr("Слежу") : qsTr("Следить"); onClicked: Kino.follow({ id: page.head_.id, title: page.head_.title, image: page.head_.face }) }
                    Pill { visible: ["list", "later"].includes(root.name) && Kino.items.length > 0; main: true; name: "play"; label: qsTr("Смотреть всё"); onClicked: { Kino.line({ items: Kino.items, title: root.name === "later" ? qsTr("Отложенные") : page.head_?.title ?? "", more: Kino.more }, root.name === "later" ? "later" : Kino.page.id, Kino.items[0].id); Kino.play(Kino.items[0], { keep: true }) } }
                    Pill { visible: root.name === "list" && !!page.head_; name: "load"; label: qsTr("Скачать"); onClicked: { Ui.go_("loads"); Loads.text = "https://www.youtube.com/playlist?list=" + Kino.page.id } }
                    Pill { visible: root.name === "past" && Kino.past.length > 0; name: "trash"; label: qsTr("Очистить"); onClicked: Kino.forget("") } }
            }
            Item {
                id: below
                y: title_.y + title_.height + 18; width: parent.width; height: chips.visible || state_.visible ? Math.max(chips.visible ? 44 : 0, state_.visible ? 260 : 0) : 0
                Chips { id: chips; visible: root.name === "search" || page.station; side: 38
                    readonly property var all: page.station ? [["", qsTr("Видео")], ["lists", qsTr("Плейлисты")], ["live", qsTr("Эфиры")]] : Sums.KINDS
                    labels: all.map(one => one[1]); at: Math.max(0, all.findIndex(one => one[0] === (page.station ? Kino.page.tab ?? "" : Kino.page.kind ?? "")))
                    onPicked: index => { const next = Object.assign({}, Kino.page); if (page.station) next.tab = all[index][0]; else next.kind = all[index][0]; Kino.page = next; Kino.read() } }
                Item { id: state_; visible: !Kino.items.length; width: parent.width - 18; height: 260
                    Bars { visible: Kino.busy; anchors.centerIn: parent; side: 54; heard: false }
                    Column { visible: !Kino.busy; anchors.centerIn: parent; spacing: 16
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: Kino.trouble || (root.name === "later" ? qsTr("Нажмите часы на любом видео, и оно подождёт вас здесь") : root.name === "past" ? qsTr("Здесь появится то, что вы посмотрите") : ""); color: Ui.ink; font.pixelSize: 17 }
                        Pill { visible: /YouTube/.test(Kino.trouble); anchors.horizontalCenter: parent.horizontalCenter; name: "turn"; label: qsTr("Повторить"); onClicked: Kino.read() } } }
            }
        }
    }
}
