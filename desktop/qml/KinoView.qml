import QtQuick
import QtQuick.Controls.Basic
import QtMultimedia
import "kino.mjs" as Sums
import "halls.mjs" as Halls
// The storefront of the cinema: the great screen with what is worth watching now, and a wall of the rest. Search,
// channels and playlists are the same wall under another heading.
GridView {
    id: root
    required property var stage
    readonly property real wide: width - 2 * Ui.margin
    readonly property var fit: Halls.frames(wide, 286, 18)
    readonly property real gap: fit.gap             // a card has the room to its right in its own cell
    readonly property string name: Kino.page.name
    leftMargin: Ui.margin; rightMargin: Ui.margin - gap; bottomMargin: 130
    cellWidth: fit.side + gap; cellHeight: Math.round(fit.side * 9 / 16) + 108
    boundsBehavior: Flickable.StopAtBounds; cacheBuffer: 300; model: Kino.rows
    // A width that changed while nobody saw the page is laid out when it is seen: a hidden view lets it be.
    onVisibleChanged: if (visible) forceLayout()
    enabled: !Kino.big
    ScrollBar.vertical: Scroll {}
    Component.onCompleted: if (Ui.section === "cinema") Kino.open()
    delegate: Item { id: place; required property int n; width: root.cellWidth; height: root.cellHeight; KinoCard { anchors.fill: parent; item: Kino.items[place.n] ?? null; view: root }
        opacity: 0; Component.onCompleted: come.start(); NumberAnimation { id: come; target: place; property: "opacity"; to: 1; duration: 260 } }
    Binding { target: Kino; property: "high"; value: root.contentY - root.originY < 60 }
    onContentYChanged: { if (contentY + height > originY + contentHeight - 900) soon.start(); if (contentY - originY > 60) Kino.seenHome = Kino.seenHome || name === "home" }
    onCountChanged: soon.start()
    Timer { id: soon; interval: 60; onTriggered: if (Kino.more && !Kino.busy && root.contentY + root.height > root.originY + root.contentHeight - 900) Kino.next_() }
    Connections { target: Kino; function onTurned() { glide.stop(); root.top_ = true; root.up_(); rise.restart() } }
    function up_() { if (count) positionViewAtBeginning(); else contentY = originY }      // an empty wall has no beginning to go to
    // The heading grows as its shelves arrive: whoever has not moved yet stays at the top.
    property bool top_: true
    onOriginYChanged: if (top_) Qt.callLater(() => { if (root.top_) root.up_() })
    WheelHandler { acceptedModifiers: Qt.NoModifier; blocking: false; onWheel: root.top_ = false }
    ParallelAnimation { id: rise; NumberAnimation { target: root.contentItem; property: "opacity"; from: 0; to: 1; duration: 240 } }
    NumberAnimation { id: glide; target: root; property: "contentY"; duration: 333; easing.type: Easing.OutCubic }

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
            // The answer may come when the hall has been left and this is gone: then there is nobody to show it to.
            onKeyChanged: {
                const mine = ++turn, me = little; moving = false; player.stop(); player.source = ""
                if (!key) return Core.call("cinemaFilm", { id: "", slot: "next" })
                const item = Kino.items.find(one => one.id === key) ?? Kino.stars.find(one => one.id === key), at = item?.seconds > 60 ? item.seconds * 0.2 : 0
                Core.call("cinemaFilm", { id: key, height: 360, at: at, slot: "next", what: "picture" }, data => { if (me?.turn !== mine || !data?.picture) return; from = at; player.source = data.picture; player.play() })
            }
            property real from: 0
            Component.onCompleted: keyChanged()
            Component.onDestruction: { player.source = ""; if (key) Core.call("cinemaFilm", { id: "", slot: "next" }) }
            Item { id: scene; width: 320; height: 320; VideoOutput { y: 70; width: 320; height: 180; id: screen; fillMode: VideoOutput.PreserveAspectCrop } }
            MediaPlayer { id: player; videoOutput: screen
                onMediaStatusChanged: if (player.mediaStatus === MediaPlayer.LoadedMedia && little.from > 1) player.position = little.from * 1000
                onPositionChanged: if (player.playing && player.position > little.from * 1000 + 120) little.moving = true }
            ShaderEffectSource { id: paper; sourceItem: scene; hideSource: true; live: little.moving; textureSize: Qt.size(640, 640); smooth: true; visible: false }
        }
    }

    // Above the cards: the list under the search hangs over them, and cards made later would lie on it.
    header: Item {
        id: head
        z: 3
        width: root.wide; height: (loaded.item?.height ?? 300) + 20
        Loader { id: loaded; width: parent.width; sourceComponent: root.name === "home" ? front : other }
    }
    footer: Item { width: root.wide; height: 70; visible: Kino.busy && Kino.items.length > 0; Bars { anchors.centerIn: parent; side: 34; heard: false } }

    // ---- Home
    Component {
        id: front
        Item {
            id: hall
            height: wall_.y + wall_.height
            KinoSeek { id: seek; y: Ui.browY; width: Math.max(220, Math.min(520, parent.width - 100 - Ui.corner)) }
            Row { id: tools; anchors.left: seek.right; anchors.leftMargin: 8; anchors.verticalCenter: seek.verticalCenter; spacing: 0
                Press { name: Room.mode ? "s-room-1" : "s-room-0"; on: !!Room.mode; side: 22; tip: qsTr("Смотреть вместе"); onClicked: Ui.aside("room") }
                Press { id: other_; name: "dots"; side: 22; tip: qsTr("Ещё"); onClicked: Ui.menu(null, { choices: () => [["turn", qsTr("Обновить витрину"), () => Kino.refresh(true)], [Kino.peeks ? "check" : "", qsTr("Оживлять под мышкой"), () => Kino.choose("peeks", !Kino.peeks)], [Kino.keeps ? "check" : "", qsTr("Помнить, что я смотрю и ищу"), () => Kino.choose("keeps", !Kino.keeps)]].concat(Kino.nope.ids.length + Kino.nope.channels.length ? [["loved", qsTr("Вернуть всё, что я скрыл"), () => { Kino.nope = { ids: [], channels: [], words: [] }; Store.set("kinoNope", Kino.nope); Kino.refresh() }]] : []) }, other_.mapToItem(null, 0, 40)) } }

            // The first screen: one film large, the next four beside it. Nothing is written over a picture, because the
            // pictures of films have words of their own; the whole is as tall as leaves the wall below in sight.
            Item {
                id: great
                readonly property var list: Kino.stars
                property int at: 0
                onListChanged: if (at >= list.length) at = 0
                readonly property var now: list[at] ?? null
                readonly property bool beside: width > 880 && list.length > 2
                readonly property real tall: Math.max(320, Math.min(500, root.height - 384))
                readonly property real wide: beside ? Math.min(width * 0.56, (tall - 68) * 16 / 9) : Math.min(width, (tall - 68) * 16 / 9 * 1.2)
                visible: list.length > 0; y: Ui.head - 8; width: parent.width; height: big.height + 68 + 28
                function turn(by) { if (list.length > 1) at = (at + by + list.length) % list.length; root.peeked = ""; look.restart() }
                Timer { id: look; interval: 1400; running: true; onTriggered: if (Kino.peeks && great.now && !great.now.live && root.enabled && root.visible && !Kino.film && root.contentY - root.originY < 200 && great.met) { peep.active = true; root.peeked = great.now.id } }
                Connections { target: root; function onEnabledChanged() { if (root.enabled) look.restart() } }
                property bool met: false
                Item {
                    id: big
                    width: great.wide; height: Math.round(width * 9 / 16)
                    Cover { id: still; anchors.fill: parent; radius: 14; rim: 0; picture: great.now ? "https://i.ytimg.com/vi/" + great.now.id + "/maxresdefault.jpg" : ""; others: great.now ? ["https://i.ytimg.com/vi/" + great.now.id + "/hqdefault.jpg"] : []
                        film: !!great.now && root.peeked === great.now.id ? root.sheet : null; alive: film && root.living ? 1 : 0; Behavior on alive { NumberAnimation { duration: 400 } } }
                    Rectangle { anchors.fill: parent; radius: 14; color: "black"; opacity: go.pressed ? 0.3 : reach.hovered && root.peeked !== great.now?.id ? 0.12 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 110 } } }
                    Rectangle { readonly property real passed: Kino.watched.get(great.now?.id)?.part ?? 0; visible: passed > 0.01; x: 14; anchors.bottom: parent.bottom; anchors.bottomMargin: 6; width: parent.width - 28; height: 3; radius: 1.5; color: "#60ffffff"; Rectangle { width: parent.width * parent.passed; height: 3; radius: 1.5; color: Ui.red } }
                    HoverHandler { id: reach; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) { great.met = true; if (!root.peeked) look.restart() } }
                    TapHandler { id: go; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: Kino.play(great.now) }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => Kino.menu(great.now, big.mapToItem(null, point.position)) }
                }
                Column { id: told; anchors.top: big.bottom; anchors.topMargin: 14; width: big.width - 152; spacing: 4
                    Text { width: parent.width; text: great.now?.title ?? ""; color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold; font.letterSpacing: -0.3; elide: Text.ElideRight; textFormat: Text.PlainText }
                    Text { width: parent.width; elide: Text.ElideRight; text: [great.now?.reason, great.now?.channel, great.now?.seconds ? Sums.clock(great.now.seconds) : ""].filter(one => one).join("  ·  "); color: Ui.soft; font.pixelSize: 14; textFormat: Text.PlainText } }
                Row { anchors.right: big.right; anchors.top: big.bottom; anchors.topMargin: 12; spacing: 0
                    Press { visible: great.list.length > 1; anchors.verticalCenter: parent.verticalCenter; name: "left"; side: 22; pad: 18; tip: qsTr("Прошлый"); onClicked: great.turn(-1) }
                    Press { visible: great.list.length > 1; anchors.verticalCenter: parent.verticalCenter; name: "right"; side: 22; pad: 18; tip: qsTr("Следующий"); onClicked: great.turn(1) }
                    Item { width: 10; height: 1 }
                    PlayKey { side: 48; over: reach.hovered; onClicked: Kino.play(great.now) } }
                Column {
                    id: line_
                    visible: great.beside; y: -8; x: big.width + 16; width: parent.width - x; spacing: 4
                    readonly property int many: Math.min(4, great.list.length - 1)
                    readonly property real each: Math.min(124, (big.height + 4) / 4)
                    Repeater {
                        model: great.beside ? line_.many : 0
                        Item {
                            id: row
                            required property int index
                            readonly property var item: great.list[(great.at + 1 + index) % great.list.length] ?? null
                            width: line_.width; height: line_.each
                            Accessible.role: Accessible.Button; Accessible.name: item?.title ?? ""; Accessible.onPressAction: Kino.play(item)
                            Gem { anchors.fill: parent; body: 0; hand: aim; press: hit }
                            Cover { id: thumb; x: 8; y: 8; height: parent.height - 16; width: Math.round(height * 16 / 9); radius: 8; rim: 0; picture: row.item ? "https://i.ytimg.com/vi/" + row.item.id + "/mqdefault.jpg" : "" }
                            Column { x: thumb.x + thumb.width + 16; width: parent.width - x - 16; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                                Text { width: parent.width; text: row.item?.title ?? ""; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; lineHeight: 1.1; textFormat: Text.PlainText }
                                Text { width: parent.width; elide: Text.ElideRight; text: [row.item?.channel, row.item?.seconds ? Sums.clock(row.item.seconds) : ""].filter(one => one).join("  ·  "); color: Ui.soft; font.pixelSize: 13; textFormat: Text.PlainText } }
                            HoverHandler { id: aim; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: hit; onTapped: Kino.play(row.item) }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => Kino.menu(row.item, row.mapToItem(null, point.position)) }
                        }
                    }
                }
            }
            Item { visible: !great.visible; y: 96; width: parent.width; height: 330
                Bars { visible: Kino.reading; anchors.centerIn: parent; side: 60; heard: false }
                Column { visible: !Kino.reading && !!Kino.failed; anchors.centerIn: parent; spacing: 16; Text { text: Kino.failed; color: Ui.ink; font.pixelSize: 16 } Pill { anchors.horizontalCenter: parent.horizontalCenter; name: "turn"; label: qsTr("Повторить"); onClicked: Kino.refresh() } } }

            // Rows of what is one's own, and the topics.
            Column {
                id: wall_
                y: great.visible ? great.y + great.height : 440; width: parent.width; spacing: 26; bottomPadding: 6
                KinoShelf { visible: Kino.begun.length > 2; width: parent.width; view: root; title: qsTr("Продолжить"); note: qsTr("Всё"); items: Kino.begun.slice(0, 14).map(one => one.item); onAll: Kino.go({ name: "past" }) }
                KinoShelf { visible: Kino.news.length > 0; width: parent.width; view: root; title: qsTr("Новое на ваших каналах"); note: qsTr("Всё"); items: Kino.news.slice(0, 20); onAll: Kino.go({ name: "subs" }) }
                KinoShelf { readonly property var films: Vault.items.filter(one => one.kind === "video" && !one.gone).slice(0, 16); visible: films.length > 0; width: parent.width; view: root; title: qsTr("Ваши файлы"); note: qsTr("Открыть раздел"); files: true; items: films; onAll: Ui.go_("files") }
                Column { width: parent.width; spacing: 12
                    Text { text: Kino.past.length > 2 ? qsTr("Для вас") : qsTr("С чего начать"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold }
                    Flow { width: parent.width; spacing: 8
                        // One's own searches and channels first, then what anybody may like.
                        Repeater { model: Kino.leads
                            Pill { required property var modelData; implicitHeight: 36; name: modelData.id ? "person" : "clock"; label: modelData.text; onClicked: modelData.id ? Kino.go({ name: "channel", id: modelData.id }) : Kino.search(modelData.text) } }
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
            readonly property bool own: ["subs", "later", "past"].includes(root.name)      // a page of the menu, not one that was come to
            Item { visible: !page.own; y: Ui.browY; width: Ui.brow; height: Ui.brow; Gem { anchors.fill: parent; radius: Ui.brow / 2; hand: near_ } HoverHandler { id: near_ } Press { anchors.fill: parent; name: "left"; side: 22; tip: qsTr("Назад"); onClicked: Kino.back() } }
            KinoSeek { id: find; x: page.own ? 0 : Ui.brow + 10; y: Ui.browY; width: Math.max(220, Math.min(520, parent.width - 100 - Ui.corner)) }
            Item {
                id: banner
                visible: page.station; y: Ui.head - 8; width: parent.width; height: page.head_?.banner ? Math.min(190, width / 6.2) : 0
                Image { anchors.fill: parent; fillMode: Image.PreserveAspectCrop; asynchronous: true; mipmap: true; source: (page.head_?.banner ?? "").replace(/=w\d+/, "=w2120"); opacity: status === Image.Ready ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 260 } } layer.enabled: true; layer.smooth: true; layer.effect: ShaderEffect { property real radius: 20; property size box: Qt.size(width, height); fragmentShader: "/shaders/round.frag.qsb" } }
            }
            Item {
                id: title_
                y: page.station ? banner.y + banner.height + (banner.height ? 16 : 0) : Ui.head; width: parent.width; height: page.station ? 92 : big.height + (note.visible ? 26 : 0)
                Cover { id: mug; visible: page.station; width: 84; height: 84; radius: 42; picture: page.head_?.face ?? ""; rim: 0.6 }
                Text { id: big; x: page.station ? 104 : 0; y: page.station ? 14 : 0; width: parent.width - x - deeds.width - 20; elide: Text.ElideRight; color: Ui.ink; font.pixelSize: page.station ? 24 : 32; font.weight: Font.DemiBold; font.letterSpacing: -0.7; textFormat: Text.PlainText
                    text: root.name === "search" ? Kino.page.title ?? "«" + Kino.page.text + "»" : root.name === "subs" ? qsTr("Каналы") : root.name === "later" ? qsTr("Отложенные") : root.name === "past" ? qsTr("Что вы смотрели") : page.head_?.title ?? Kino.page.title ?? "…" }
                Text { id: note; visible: !!text; x: big.x; anchors.top: big.bottom; anchors.topMargin: 4; width: big.width; elide: Text.ElideRight; color: Ui.soft; font.pixelSize: 13; textFormat: Text.PlainText
                    text: page.station ? [page.head_?.followers, (page.head_?.about ?? "").replace(/\s+/g, " ").slice(0, 160)].filter(one => one).join(" · ") : root.name === "list" ? [page.head_?.channel, page.head_?.count].filter(one => one).join(" · ") : root.name === "later" ? !Kino.later.length ? qsTr("Нажмите закладку на любом видео, и оно подождёт вас здесь") : Ui.plural(Kino.later.length, qsTr("видео"), qsTr("видео"), qsTr("видео")) : root.name === "subs" ? Kino.subs.length ? "" : qsTr("Нажмите «Следить» на странице канала, и новые видео будут ждать вас здесь") : root.name === "past" ? !Kino.past.length ? qsTr("Здесь появится то, что вы посмотрите") : qsTr("Хранится только на этом компьютере") : "" }
                Row { id: deeds; anchors.right: parent.right; y: page.station ? 22 : 0; spacing: 8
                    Pill { visible: page.station && !!page.head_?.id; readonly property bool on: Kino.followed.has(page.head_?.id ?? ""); main: !on; name: on ? "check" : "bell"; label: on ? qsTr("Слежу") : qsTr("Следить"); onClicked: Kino.follow({ id: page.head_.id, title: page.head_.title, image: page.head_.face }) }
                    Pill { visible: ["list", "later"].includes(root.name) && Kino.items.length > 0; main: true; name: "play"; label: qsTr("Смотреть всё"); onClicked: { Kino.line({ items: Kino.items, title: root.name === "later" ? qsTr("Отложенные") : page.head_?.title ?? "", more: Kino.more }, root.name === "later" ? "later" : Kino.page.id, Kino.items[0].id); Kino.play(Kino.items[0], { keep: true }) } }
                    Pill { visible: root.name === "list" && !!page.head_; name: "load"; label: qsTr("Скачать"); onClicked: { Ui.go_("loads"); Loads.text = "https://www.youtube.com/playlist?list=" + Kino.page.id } }
                    Pill { visible: root.name === "past" && Kino.past.length > 0; name: "trash"; label: qsTr("Очистить"); onClicked: Kino.forget("") } }
            }
            KinoShelf { id: crew; visible: root.name === "subs" && items.length > 0; y: title_.y + title_.height + 24; people: true; width: parent.width; view: root; title: Kino.subs.length ? qsTr("Вы следите") : qsTr("Каналы с вашей витрины"); items: root.name !== "subs" ? [] : (Kino.subs.length ? Kino.subs : Kino.around).map(one => ({ kind: "channel", id: one.id, title: one.title, image: one.image })) }
            Item {
                id: below
                y: title_.y + title_.height + 18 + (crew.visible ? crew.height + 18 : 0); width: parent.width; height: state_.visible ? state_.y + state_.height : chips.visible ? tools.height + 6 : 0
                Chips { id: chips; visible: root.name === "search" || page.station; side: 38
                    readonly property var all: page.station ? [["", qsTr("Видео")], ["lists", qsTr("Плейлисты")], ["live", qsTr("Эфиры")]] : Sums.KINDS
                    labels: all.map(one => one[1]); at: page.station && Kino.page.find ? -1 : Math.max(0, all.findIndex(one => one[0] === (page.station ? Kino.page.tab ?? "" : Kino.page.kind ?? "")))
                    onPicked: index => { if (page.station) return Kino.within({ tab: all[index][0] }); Kino.page = Object.assign({}, Kino.page, { kind: all[index][0] }); Kino.read() } }
                // A channel: in which order its videos stand, and a search among them. In a narrow window the order goes under the parts.
                Item {
                    id: tools
                    readonly property bool low: page.station && orders.visible && chips.width + orders.width + 200 + 24 > width
                    width: parent.width; height: low ? 84 : 38
                    Chips { id: orders; side: 38; readonly property var all: page.station && !Kino.page.find ? Array.from(page.head_?.orders ?? []) : []
                        visible: all.length > 1; labels: all.map(one => one.name); at: Math.min(all.length - 1, Kino.page.order ?? 0)
                        x: tools.low ? 0 : inside.x - width - 12; y: tools.low ? 46 : 0
                        onPicked: index => Kino.within({ tab: Kino.page.tab ?? "", order: index }) }
                    Entry { id: inside; visible: page.station && !!page.head_?.id; anchors.right: parent.right; width: Math.max(150, Math.min(260, tools.width - chips.width - 12)); height: 38; tail: 42; limit: 200; hint: qsTr("Поиск по каналу")
                        readonly property string now: Kino.page.find ?? ""; onNowChanged: if (!writing) text = now
                        onAccepted: { if (text.trim()) { leave(); Kino.within({ find: text.trim() }) } else if (now) Kino.within({}) }
                        Keys.onEscapePressed: { clear(); leave(); if (now) Kino.within({}) }
                        Icon { visible: !drop.visible; anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; name: "search"; ink: "soft"; side: 17 }
                        Press { id: drop; visible: !!inside.text; anchors.right: parent.right; anchors.rightMargin: 3; anchors.verticalCenter: parent.verticalCenter; name: "close"; ink: "soft"; side: 15; tip: qsTr("Очистить"); onClicked: { inside.clear(); if (inside.now) Kino.within({}); else inside.focus_() } } }
                }
                Column { id: state_; visible: !Kino.items.length; y: chips.visible ? tools.height + 20 : 0; width: parent.width; spacing: 18
                    KinoWait { visible: Kino.busy; width: parent.width; topPadding: 6 }
                    Row { visible: !Kino.busy && !!Kino.trouble; spacing: 16
                        Text { anchors.verticalCenter: parent.verticalCenter; text: Kino.trouble; color: Ui.ink; font.pixelSize: 14; textFormat: Text.PlainText }
                        Pill { visible: /YouTube/.test(Kino.trouble); name: "turn"; label: qsTr("Повторить"); onClicked: Kino.read() } }
                    // An empty page of one's own offers films to begin it with; each has its bookmark under the pointer.
                    Text { visible: offers.active && offers.films.length > 0; topPadding: 8; text: root.name === "subs" ? qsTr("Новое на витрине") : root.name === "later" ? qsTr("Есть что отложить") : qsTr("С чего начать"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold }
                    Loader { id: offers; width: parent.width; active: page.own && !Kino.busy && !Kino.items.length; visible: active; asynchronous: true
                        readonly property var films: { const seen = new Set(), out = []; for (const one of Kino.stars.concat(Kino.advised)) if (one.kind === "video" && !seen.has(one.id) && !Kino.watched.has(one.id)) { seen.add(one.id); out.push(one); if (out.length >= root.fit.many * 3) break } return out }
                        sourceComponent: Grid { columns: root.fit.many; Repeater { model: offers.films; KinoCard { required property var modelData; width: root.cellWidth; height: root.cellHeight; item: modelData; view: root } } } }
                }
            }
        }
    }
}
