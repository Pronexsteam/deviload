import QtQuick
import QtQuick.Controls.Basic
import "loads.mjs" as Sums
// The downloads section. Its first page is a place for a link, with ready ways of downloading, what is on its way and what came
// last; what came is a wall by days.
Item {
    id: root
    required property var stage
    readonly property string name: Loads.page
    readonly property bool fresh: name === "new"
    property string offer: ""          // a link waiting in the clipboard
    property bool more: false
    property real flow: Loads.running ? 1 : 0
    Behavior on flow { NumberAnimation { duration: 1400; easing.type: Easing.InOutQuad } }
    onNameChanged: { wall.top_ = true; wall.contentY = wall.originY; rise.restart() }
    NumberAnimation { id: rise; target: root; property: "come"; from: 0; to: 1; duration: 220; easing.type: Easing.OutCubic }
    property real come: 1
    // The clock of the falling light: it gathers speed instead of jumping.
    property real fallen: 0
    property real seen: flow > 0 ? stage.time : 0
    onSeenChanged: { if (!visible) return void (last = seen); const step = seen - last; last = seen; if (step > 0 && step < 0.5) fallen += step * (1 + flow * 5) }
    property real last: 0
    Component.onCompleted: if (Ui.section === "loads") { Loads.open(); peek() }
    onEnabledChanged: if (enabled) { Loads.open(); peek() }
    function peek() { const all = Sums.links(System.copied()); offer = all.length === 1 && !Loads.text && !Loads.jobs.some(one => one.url === all[0]) ? all[0] : "" }
    Connections { target: root.Window.window; function onActiveChanged() { if (root.Window.window.active) root.peek() } }
    function put(text) { const all = Sums.links(text); if (!all.length) return false; wall.top_ = true; Loads.text = all.join("\n"); offer = ""; return true }
    signal wanted()                    // the slot is asked to take the keys

    Loader { anchors.fill: parent; active: root.name === "done"; sourceComponent: LoadsDone { opacity: root.come; onNext: Loads.page = "new" } }
    ListView {
        id: wall
        visible: root.name !== "done"; anchors.fill: parent; opacity: root.come
        boundsBehavior: Flickable.StopAtBounds; bottomMargin: 120; spacing: 10; cacheBuffer: 400
        model: visible && !(root.fresh && Loads.words) ? Loads.tasks : null
        // The heading grows as a link comes: whoever has not moved yet stays at its top.
        property bool top_: true
        onMovementStarted: top_ = false
        onMovementEnded: top_ = contentY - originY < 4
        onOriginYChanged: if (top_) Qt.callLater(() => { if (wall.top_) wall.contentY = wall.originY })
        WheelHandler { acceptedModifiers: Qt.NoModifier; blocking: false; onWheel: wall.top_ = false }
        ScrollBar.vertical: Scroll {}
        add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 250 } NumberAnimation { property: "scale"; from: 0.97; to: 1; duration: 250; easing.type: Easing.OutCubic } }
        remove: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 167 } }
        displaced: Transition { NumberAnimation { property: "y"; duration: 250; easing.type: Easing.OutCubic } NumberAnimation { properties: "opacity,scale"; to: 1; duration: 120 } }
        delegate: Item { id: place; required property var model; width: wall.width; height: 96; LoadRow { x: Ui.margin; width: parent.width - 2 * Ui.margin; model: place.model; list: wall } }
        header: Item {
            id: head
            width: wall.width; height: form.y + form.height + 24
            readonly property bool one: Loads.links.length === 1
            readonly property bool any: Loads.links.length > 0
            // What a link of this kind is for: to be followed, or to be brought once.
            readonly property bool follows: Loads.wish === "follow" && Loads.lasting
            Loader { width: parent.width; height: 330; active: root.fresh && root.flow > 0; sourceComponent: ShaderEffect {
                opacity: root.flow * Math.max(0, 1 - wall.contentY / 900)
                property real time: root.fallen
                property real flow: root.flow
                property real light: Ui.light ? 1 : 0
                property size box: Qt.size(width, height)
                property point lean: root.stage.lean
                property size slot: Qt.size(form.width / 2, line.y + form.y + 4)
                property color accent: Ui.red
                property color high: Ui.high
                property color deep: Ui.deep
                fragmentShader: "/shaders/fall.frag.qsb"
            } }
            LoadsTop { x: Ui.margin; y: Ui.browY }
            Title { x: Ui.margin; y: Ui.head; width: parent.width - 2 * x
                text: root.fresh ? Loads.running > 1 ? qsTr("Качаю: ") + Loads.running : Loads.running ? qsTr("Качаю") : qsTr("Что скачать?") : root.name === "now" ? qsTr("В работе") : root.name === "bad" ? qsTr("Не вышло") : qsTr("Слежу")
                note: root.fresh ? Loads.running ? qsTr("Окно можно свернуть, прогресс виден на панели задач") : qsTr("Видео, музыка и плейлисты с YouTube, TikTok, Instagram, VK и ещё тысячи сайтов") : root.name === "follow" ? qsTr("Каналы и плейлисты, с которых новое скачивается само") : "" }
            Column {
                id: form
                x: Ui.margin; y: Ui.head + (root.fresh || root.name === "follow" ? 84 : 58); width: parent.width - 2 * x; spacing: 16
                // ---- The slot itself
                Item {
                    id: line
                    visible: root.fresh; width: parent.width; height: 64
                    Spot { name: "loads-line"; round: 20 }
                    Gem { anchors.fill: parent; radius: 20; body: 1.2; hand: over; lit: over.hovered || field.activeFocus; chosen: field.activeFocus }
                    HoverHandler { id: over; cursorShape: Qt.IBeamCursor }
                    Icon { x: 24; anchors.verticalCenter: parent.verticalCenter; name: Loads.words ? "search" : "link"; ink: field.activeFocus ? "ink" : "soft"; side: 24 }
                    TextField {
                        id: field
                        x: 54; width: (go.visible ? go.x : parent.width - 12) - 54 - (wipe.visible ? 40 : 8); height: parent.height; background: null; color: Ui.ink; font.pixelSize: 16; selectByMouse: true; maximumLength: 20000
                        placeholderText: Loads.wishes[Loads.wished]?.hint ?? qsTr("Вставьте ссылку или напишите, что найти"); placeholderTextColor: Qt.alpha(Ui.ink, 0.65); selectionColor: Ui.glow(0.6)
                        text: Loads.text.replace(/\n/g, " ")
                        onTextEdited: Loads.text = text
                        onAccepted: head.go_()
                        Keys.onEscapePressed: focus = false
                        Connections { target: root; function onWanted() { field.forceActiveFocus() } }
                    }
                    Press { id: wipe; visible: !!field.text; x: (go.visible ? go.x : parent.width - 12) - 42; anchors.verticalCenter: parent.verticalCenter; name: "close"; side: 18; tip: Loads.before && head.any ? qsTr("К найденному") : qsTr("Очистить"); onClicked: { Loads.wipe(); root.peek() } }
                    Pill { id: go; visible: !Loads.words; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; implicitHeight: 48; main: head.any || !offered.visible; name: head.follows ? "bell" : head.any ? "load" : "link"; label: head.follows ? Loads.watching ? qsTr("Смотрю список…") : qsTr("Следить за новым") : Loads.links.length > 1 ? qsTr("Скачать ") + Loads.links.length : head.any ? qsTr("Скачать") : qsTr("Вставить")
                        onClicked: head.any ? head.go_() : root.put(System.copied()) || Music.said(qsTr("В буфере нет ссылки")) }
                }
                // ---- A link that waits in the clipboard is a film already, not an address: one press brings it.
                Item {
                    id: offered
                    readonly property string key: Sums.videoId(root.offer)
                    readonly property var known: Loads.names[root.offer] ?? []
                    visible: root.fresh && !!root.offer && !Loads.text; width: parent.width; height: 92
                    Gem { anchors.fill: parent; radius: 20; body: 0.7 }
                    Rectangle { x: 12; y: 12; width: 121; height: 68; radius: 10; color: Ui.wash(0.07); Icon { anchors.centerIn: parent; name: "link"; ink: "soft"; side: 26 } }
                    Cover { visible: !!offered.key; x: 12; y: 12; width: 121; height: 68; radius: 10; rim: 0; picture: offered.key ? "https://i.ytimg.com/vi/" + offered.key + "/mqdefault.jpg" : "" }
                    Column { x: 152; width: deeds.x - x - 16; anchors.verticalCenter: parent.verticalCenter; spacing: 5
                        Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; font.pixelSize: 16; font.weight: Font.DemiBold; color: Ui.ink; text: offered.known[0] || qsTr("Ссылка в буфере") }
                        Text { width: parent.width; elide: Text.ElideMiddle; textFormat: Text.PlainText; font.pixelSize: 13; color: Ui.soft; text: root.offer.replace(/^https?:\/\/(www\.)?/, "") } }
                    Row { id: deeds; anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                        Pill { name: "tone"; label: qsTr("Настроить"); onClicked: root.put(root.offer) }
                        Pill { main: true; name: "load"; label: qsTr("Скачать"); onClicked: { root.put(root.offer); head.go_() } } }
                }
                // ---- What is behind the link
                Item {
                    id: card
                    width: parent.width; height: head.one ? 118 : 0; visible: root.fresh && height > 0; clip: true; opacity: head.one ? 1 : 0
                    Behavior on height { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } } Behavior on opacity { NumberAnimation { duration: 167 } }
                    Gem { width: parent.width; height: 118; radius: 20; body: 0.7 }
                    Rectangle { visible: !face.visible; x: 12; y: 12; width: 167; height: 94; radius: 10; color: Ui.wash(0.07); Icon { anchors.centerIn: parent; name: Loads.whole ? "list" : "film"; ink: "soft"; side: 34 } }
                    Cover { id: face; visible: String(picture) !== ""; x: 12; y: 12; width: 167; height: 94; radius: 10; rim: 0; picture: Loads.info?.thumbnail || Loads.names[Loads.links[0]]?.[2] || (Sums.videoId(Loads.links[0] ?? "") ? "https://i.ytimg.com/vi/" + Sums.videoId(Loads.links[0]) + "/mqdefault.jpg" : "") }
                    Rectangle { readonly property real lasts: (Loads.info ? Loads.info.duration : Loads.names[Loads.links[0]]?.[3]) ?? 0; visible: lasts > 0; x: 171 - width; y: 100 - height; width: clocked.implicitWidth + 12; height: 21; radius: 6; color: "#b8000000"; Text { id: clocked; anchors.centerIn: parent; text: Sums.clock(parent.lasts); color: "white"; font.pixelSize: 12; font.weight: Font.Medium; font.features: Ui.digits } }
                    Column {
                        x: 198; width: parent.width - x - 20; y: 59 - height / 2; spacing: 6
                        Text { width: parent.width; elide: Text.ElideRight; wrapMode: Text.Wrap; maximumLineCount: 2; textFormat: Text.PlainText; font.pixelSize: 16; font.weight: Font.DemiBold; color: Loads.trouble ? Ui.high : Ui.ink; text: Loads.info ? Loads.info.title || qsTr("Без названия") : Loads.trouble || Loads.names[Loads.links[0]]?.[0] || qsTr("Смотрю, что там…") }
                        Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; font.pixelSize: 14; color: Ui.soft
                            text: Loads.info ? [Loads.info.channel, Loads.info.isList && !/youtube\.com\/(@|channel\/|c\/|user\/)[^/?#]+\/?$/.test(Loads.links[0] ?? "") ? Ui.plural(Loads.info.itemCount ?? 0, qsTr("видео"), qsTr("видео"), qsTr("видео")) : "", Loads.info.chapterCount ? Ui.plural(Loads.info.chapterCount, qsTr("глава"), qsTr("главы"), qsTr("глав")) : ""].filter(one => one).join(" · ") : Loads.trouble ? qsTr("Всё равно можно попробовать скачать") : Loads.names[Loads.links[0]]?.[1] || Sums.site(Loads.links[0] ?? "") }
                        Row { visible: !!Loads.info?.isList || /[?&]list=/.test(Loads.links[0] ?? ""); spacing: 10
                            Chips { labels: [qsTr("Одно видео"), qsTr("Весь список")]; at: Loads.whole ? 1 : 0; onPicked: index => Loads.whole = index === 1 }
                            Entry { visible: Loads.whole; width: 210; height: 34; hint: qsTr("Все или 1-10,15"); limit: 80; text: Loads.only; onAccepted: Loads.add(); Component.onCompleted: typed.connect(value => Loads.only = value) } }
                    }
                    // Looking: a light runs along the lower edge.
                    Rectangle { visible: Loads.looking; y: 115; height: 3; radius: 1.5; width: parent.width * 0.25; color: Ui.red; NumberAnimation on x { running: Loads.looking && card.visible; loops: Animation.Infinite; from: -card.width * 0.25; to: card.width; duration: 1300; easing.type: Easing.InOutQuad } }
                }
                // ---- What to make of it
                Flow {
                    id: kinds
                    visible: root.fresh && !head.follows; width: parent.width; spacing: 12
                    Item { width: 0; height: 40; Item { width: kinds.childrenRect.width; height: kinds.height; Spot { name: "loads-kind"; round: 20 } } }
                    Chips { side: 40; labels: [qsTr("Видео"), qsTr("Музыка")]; at: Loads.sound ? 1 : 0; onPicked: index => Loads.choose("sound", index === 1) }
                    Chips {
                        id: qualities
                        side: 40
                        readonly property var all: Loads.sound ? Sums.AUDIO : Sums.VIDEO.filter(one => one[0] === "best" || !Loads.info?.formats?.length || !Loads.sizes.best || Number(one[0]) <= Loads.sizes.best.height)
                        readonly property int near: all.findIndex(one => one[0] === Loads.quality)
                        labels: all.map(one => { const size = Loads.sizes[one[0]]; return (one[0] === "best" && size?.height && !all.some(other => other[0] === String(size.height)) ? size.height + "p" : one[1]) + (size?.bytes ? " · " + Sums.bytes(size.bytes) : "") })
                        at: near < 0 ? 0 : near; onPicked: index => Loads.choose(Loads.sound ? "song" : "film", all[index][0])
                    }
                    Pill { visible: Loads.lasting; implicitHeight: 40; name: "bell"; label: Loads.watching ? qsTr("Смотрю список…") : qsTr("Следить за новым"); onClicked: Loads.watch() }
                    Pill { implicitHeight: 40; name: "tone"; label: root.more ? qsTr("Меньше") : qsTr("Ещё"); main: root.more; onClicked: root.more = !root.more }
                }
                SettingRow { visible: root.fresh && Loads.whole && head.one; icon: "tag"; label: qsTr("Коллекция"); note: qsTr("Файлы соберутся вместе, а новое докачается одной кнопкой"); plain: true
                    Entry { width: 260; height: 36; hint: qsTr("Без коллекции"); limit: 60; text: Loads.bunch; onAccepted: Loads.add(); Component.onCompleted: typed.connect(value => Loads.bunch = value) }
                    Press { id: ready_; visible: Vault.groups.length > 0; anchors.verticalCenter: parent.verticalCenter; name: "tag"; side: 20; tip: qsTr("Выбрать из своих"); onClicked: Ui.menu(null, { choices: () => Vault.groups.slice(0, 14).map(one => [one[0] === Loads.bunch ? "check" : "", one[0], () => Loads.bunch = one[0]]) }, ready_.mapToItem(null, 0, 40)) } }
                // From which minute to which: at hand when a piece is wanted, and among the finer choices otherwise.
                SettingRow { id: piece; visible: root.fresh && !Loads.whole && (root.more || Loads.gif || Loads.wish === "piece" && head.any); icon: "cut"; label: Loads.gif ? qsTr("Кусок для GIF") : qsTr("Только кусок"); plain: true
                    note: Loads.piece?.error ?? (Loads.piece ? qsTr("Длина ") + Sums.clock(Loads.piece.end - Loads.piece.start) : qsTr("С какой по какую минуту. Пусто: целиком"))
                    Entry { width: 86; height: 36; hint: "0:00"; limit: 9; text: Loads.from; onAccepted: Loads.add(); Component.onCompleted: typed.connect(value => Loads.from = value) }
                    Entry { width: 86; height: 36; hint: Loads.info?.duration ? Sums.clock(Loads.info.duration) : qsTr("конец"); limit: 9; text: Loads.to; onAccepted: Loads.add(); Component.onCompleted: typed.connect(value => Loads.to = value) }
                    Pill { implicitHeight: 34; anchors.verticalCenter: parent.verticalCenter; visible: !Loads.sound; label: "GIF"; main: Loads.gif; onClicked: Loads.gif = !Loads.gif } }
                Item { visible: root.fresh && height > 0; width: parent.width; height: root.more ? finer.height : 0; clip: true; opacity: root.more ? 1 : 0
                    Behavior on height { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } } Behavior on opacity { NumberAnimation { duration: 167 } }
                    Loader { id: finer; width: parent.width; active: root.more || parent.height > 0; sourceComponent: LoadsMore {} } }
                // ---- Ready ways: a press takes the link from the clipboard, or says which one is wanted
                Recipes { visible: root.fresh && !Loads.text; width: parent.width; items: Loads.wishes; at: Loads.wished
                    onPicked: index => { Loads.want(Loads.wishes[index].id); if (!Loads.wish) return; if (!root.offer || !root.put(root.offer)) root.wanted() } }
                Thanks { visible: root.fresh && !Loads.text; width: parent.width }
                // ---- Channels that are followed
                Column { visible: root.name === "follow" && Loads.watched.length > 0; width: parent.width; spacing: 8
                    Repeater { model: root.name === "follow" ? Loads.watched : []
                        SettingRow { required property var modelData; icon: modelData.kind === "artist" ? "person" : "bell"; label: modelData.title; plain: true
                            note: modelData.error ? qsTr("В прошлый раз не открылось") : qsTr("Проверено ") + Qt.formatDateTime(new Date(modelData.checkedAt * 1000), "d MMMM, HH:mm") + (modelData.queued ? qsTr(" · скачано ") + modelData.queued : "")
                            Pill { implicitHeight: 34; label: Loads.checking === modelData.id ? qsTr("Проверяю…") : qsTr("Проверить"); onClicked: Loads.check(modelData.id) }
                            Press { anchors.verticalCenter: parent.verticalCenter; name: "close"; tip: qsTr("Не следить"); onClicked: Loads.unwatch(modelData.id) } } } }
                Text { visible: root.fresh && !Loads.words && Loads.tasks.count > 0; topPadding: 8; text: qsTr("В очереди"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold; font.letterSpacing: -0.4 }
                Item { visible: !root.fresh && root.name !== "follow" && !Loads.tasks.count; width: parent.width; height: Math.max(260, wall.height - 420)
                    Blank { anchors.centerIn: parent; name: root.name === "now" ? "s-run-0" : "s-done-0"; note: root.name === "now" ? qsTr("Сейчас ничего не качается") : qsTr("Здесь будет то, что не скачалось"); Pill { main: true; name: "link"; label: qsTr("Скачать по ссылке"); onClicked: Loads.page = "new" } } }
                // The channels one watches in the cinema are the ones worth following here.
                LoadsKnown { visible: root.name === "follow"; width: parent.width; active: visible; empty: !Loads.watched.length }
            }
            function go_() { if (Loads.words) Loads.search(); else if (follows) Loads.watch(); else Loads.add() }
        }
        footer: Item {
            width: wall.width; height: shelves.active ? shelves.height + 24 : 1
            Loader { id: shelves; x: Ui.margin; y: 14; width: parent.width - 2 * x; active: root.fresh && !root.more; asynchronous: true; sourceComponent: Loads.words ? finds : shelf }
            Component { id: shelf; LoadsShelves { onWanted: url => root.put(url) } }
            Component { id: finds; LoadsFound {} }
        }
    }
}
