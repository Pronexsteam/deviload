import QtQuick
// The left edge of the window. On top stands the program that is open: a press shows the others. Everything below it
// belongs to this program alone, so each of them looks and works as a program of its own.
Item {
    id: root
    required property Item behind
    property bool taken: false
    property bool overFilm: false       // the hall is dark in every theme, and coloured by its film
    property bool open: false           // the list of the programs
    readonly property var all: [["music", "music", "Devil", "Music"], ["cinema", "cinema", "Devil", "Cinema"], ["loads", "load", "Devi", "load"], ["files", "files", "Devil", "Files"], ["cut", "cut", "Devil", "Cut"], ["convert", "convert", "Devil", "Convert"]]
    // The settings and one's own theme are drawn among the pages of the music, but they are asked for from anywhere.
    readonly property bool aside: Ui.section === "music" && Ui.common
    readonly property string app: aside ? Ui.host : Ui.section
    readonly property var now: all.find(one => one[0] === app) ?? all[0]
    readonly property bool failed: Loads.broken > 0
    readonly property bool editing: Cut.editing
    readonly property var menu: app === "music" ? [["home", "home", qsTr("Главная")], ["library", "shelf", qsTr("Библиотека")], ["liked", "heart", qsTr("Избранное")], ["saved", "kept", qsTr("Скачанное")], ["history", "clock", qsTr("История")], ["more", "more", qsTr("Ещё")]]
        : app === "cinema" ? [["home", "home", qsTr("Главная")], ["subs", "subs", qsTr("Каналы")], ["later", "later", qsTr("Позже")], ["past", "clock", qsTr("История")]]
        : app === "loads" ? [["new", "add", qsTr("Скачать")], ["now", "run", qsTr("В работе")], ["done", "done", qsTr("Готово")]].concat(failed ? [["bad", "bad", qsTr("Не вышло")]] : [], [["follow", "bell", qsTr("Слежу")]])
        : app === "files" ? [["all", "files", qsTr("Все")], ["video", "film", qsTr("Видео")], ["audio", "note", qsTr("Музыка")], ["photo", "photo", qsTr("Фото")], ["fav", "heart", qsTr("Избранное")]]
        : app === "cut" ? [["list", "reel", qsTr("Проекты")], ["new", "add", qsTr("Новый")]].concat(editing ? [["video", "film", qsTr("Видео")], ["audio", "note", qsTr("Музыка")], ["text", "text", qsTr("Текст")]] : [])
        : [["all", "convert", qsTr("Все")], ["video", "film", qsTr("Видео")], ["audio", "note", qsTr("Музыка")], ["photo", "photo", qsTr("Фото")]]
    readonly property string here: aside ? "" : app === "music" ? ({ stats: "more", map: "more", hidden: "more" })[Ui.page.name] ?? Ui.page.name
        : app === "cinema" ? Kino.big && Kino.film ? "" : Kino.page.name : app === "loads" ? Loads.page
        : app === "files" ? Vault.only === "fav" ? "fav" : Vault.kind : app === "cut" ? editing ? Cut.shelf : "list" : Morph.only || "all"
    // A page put away comes back while it is open, and while something waits in it.
    function shown(id) { return !Ui.stowed.includes(app + ":" + id) || id === here || app === "loads" && count(id) > 0 }
    readonly property var seen_: menu.filter(one => shown(one[0]))
    readonly property int at: seen_.findIndex(one => one[0] === here)
    readonly property var away: menu.filter(one => !shown(one[0]))
    // ---- The whole menu put away: the edge of the window calls it out
    property bool peek: false
    readonly property bool wanted: edge.hovered || within.hovered || open || peek && Ui.covered
    onWantedChanged: if (wanted) { hiding.stop(); if (!peek) showing.restart() } else { showing.stop(); hiding.restart() }
    Timer { id: showing; interval: 90; onTriggered: root.peek = Ui.tucked }
    Timer { id: hiding; interval: 480; onTriggered: root.peek = false }       // it does not run away from a pointer that slipped
    function tuck() { open = false; peek = false; Ui.hush(); Ui.choose("tucked", !Ui.tucked); if (Ui.tucked) Music.said(qsTr("Меню спрятано. Оно выезжает у левого края окна")) }
    onPeekChanged: Ui.hush()
    HoverHandler { id: within }
    Item { parent: root.parent; z: 3; width: 12; height: parent.height; visible: Ui.tucked && root.on
        HoverHandler { id: edge }
        Rectangle { x: 4; anchors.verticalCenter: parent.verticalCenter; width: 4; height: 48; radius: 2; color: root.overFilm ? "white" : Ui.ink; opacity: root.peek ? 0 : edge.hovered ? 0.7 : 0.28; Behavior on opacity { NumberAnimation { duration: 180 } } } }
    /// What can be done with a page of the menu, or with the menu itself.
    function about(id, where) {
        const page = menu.find(one => one[0] === id), fixed = !page || page === menu[0] || ["more", "bad", "video", "audio", "text"].includes(id) && app === "cut" || id === "more" || id === "bad"
        Ui.menu(null, { choices: () => (fixed ? [] : [["hide", qsTr("Убрать из меню: ") + page[2], () => Ui.stow(app + ":" + id, true)]]).concat(back(), [["panel", Ui.tucked ? qsTr("Закрепить меню") : qsTr("Прятать меню слева"), () => root.tuck()]]) }, where)
    }
    function back() { const mine = app; return away.map(one => ["plus", qsTr("Вернуть в меню: ") + one[2], () => Ui.stow(mine + ":" + one[0], false)]) }
    function count(id) { return app === "loads" ? id === "now" ? Loads.waiting : id === "bad" ? Loads.broken : 0 : app === "cinema" && id === "later" ? Kino.later.length : 0 }
    function press(id) {
        if (Ui.section !== app) Ui.go_(app)
        if (app === "music") Ui.open(id)
        else if (app === "cinema") { Kino.big = false; if (id === "home") Kino.home(); else if (Kino.page.name !== id) Kino.go({ name: id }) }
        else if (app === "loads") Loads.page = id
        else if (app === "files") { Vault.twins = null; Vault.only = id === "fav" ? "fav" : ""; Vault.kind = id === "fav" ? "all" : id }
        else if (app === "cut") { if (id === "list") Cut.leave(); else if (id === "new") Cut.fresh(); else Cut.shelf = id }
        else Morph.look(id === "all" ? "" : id)
    }
    function enter(name) { open = false; if (name === "music" && (Ui.section !== "music" || aside) && Ui.common) { Ui.go_("music"); Ui.open("home") } else Ui.go_(name) }
    // How far the work of a program is, or -1.
    function part(name) { return name === "cut" && Cut.saving ? Cut.part : name === "convert" && Morph.busy ? Morph.part : name === "loads" && Loads.running > 0 ? Loads.part : -1 }
    readonly property real work: { for (const name of ["loads", "cut", "convert"]) { const far = part(name); if (far >= 0) return far } return -1 }
    // The player goes from edge to edge under the menu: the menu ends above it.
    property real foot: 0
    property bool calmly: false
    Behavior on foot { enabled: root.calmly; NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
    readonly property real low: Math.max(24, foot + 12)
    width: 84; z: open || Ui.tucked ? 5 : 0
    // It is a part of the window, not a thing on it: the signs lie on the same light, a little calmer towards the edge.
    Loader { active: Ui.tucked; x: 0; y: Ui.browY - 6; width: 84; height: root.height - y - 4 - root.foot; sourceComponent: Item { Glass { anchors.fill: parent; radius: 22; behind: root.behind; mover: root; dark: 1 } MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: event => event.accepted = true; onClicked: event => { if (event.button === Qt.RightButton) root.about("", mapToItem(null, event.x, event.y)) } } } }
    MouseArea { enabled: !Ui.tucked; width: 84; height: root.height; acceptedButtons: Qt.RightButton; onClicked: event => root.about("", mapToItem(null, event.x, event.y)) }
    Rectangle { visible: !Ui.tucked; width: 104; y: -root.y; height: root.height + root.y; gradient: Gradient { orientation: Gradient.Horizontal
        GradientStop { position: 0; color: root.overFilm ? "#a0000000" : Qt.alpha(Ui.floor, 0.62) } GradientStop { position: 0.5; color: root.overFilm ? "#60000000" : Qt.alpha(Ui.floor, 0.36) } GradientStop { position: 1; color: root.overFilm ? "#00000000" : Qt.alpha(Ui.floor, 0) } } }
    onAtChanged: settle()
    Component.onCompleted: settle()
    function settle() { if (at >= 0) mark.go(at * Ui.step, at * Ui.step + Ui.rung) }
    Repeater { model: root.all; Item { required property int index; required property var modelData; Shortcut { context: Qt.ApplicationShortcut; enabled: !Ui.covered; sequence: "Ctrl+" + (index + 1); onActivated: root.enter(modelData[0]) } } }

    component Line: Rectangle { x: 26; width: 32; height: 1; color: root.overFilm ? "#30ffffff" : Ui.wash(0.12) }
    component Tab: Item {
        id: tab
        property string icon
        property string word
        property string name: word
        property bool on: false
        property bool marked: false      // wears the mark itself
        property bool bare: false        // the sign alone: its name is told under the pointer
        property int count: 0
        property string spot: ""
        Loader { active: !!tab.spot; anchors.fill: parent; sourceComponent: Spot { name: tab.spot; air: 2 } }
        readonly property string tip: name
        readonly property bool beside: true
        signal clicked()
        signal asked(point where)
        property Item lamp: parent?.lamp ?? null
        onOnChanged: if (on) lamp?.go(tab, false)
        width: 72; height: bare ? 44 : Ui.rung
        Accessible.role: Accessible.PageTab; Accessible.name: name; Accessible.onPressAction: clicked()
        Gem { anchors.fill: parent; radius: 16; wet: tab.marked && tab.on; body: tab.marked && tab.on ? 1.4 : 0; hand: over; press: tap; lit: over.hovered && !tab.on && !tab.lamp }
        // At rest a line, chosen a solid shape: the one flows into the other. A chosen heart is red, as everywhere.
        Icon { id: rest; anchors.horizontalCenter: parent.horizontalCenter; y: tab.bare ? 10 : 6; side: 24; stir: over.hovered; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 180 } } name: "s-" + tab.icon + "-0"; ink: root.overFilm ? "white" : over.hovered ? "ink" : "soft"; opacity: tab.on ? 0 : 1 }
        Icon { anchors.horizontalCenter: parent.horizontalCenter; y: tab.bare ? 10 : 6; side: 24; stir: over.hovered; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 180 } } name: "s-" + tab.icon + "-1"; ink: tab.icon === "heart" ? "red" : root.overFilm ? "white" : "ink"; opacity: tab.on ? 1 : 0 }
        Text { visible: !tab.bare; anchors.horizontalCenter: parent.horizontalCenter; y: 32; width: 70; horizontalAlignment: Text.AlignHCenter; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 10; text: tab.word; color: root.overFilm ? (tab.on || over.hovered ? "white" : "#a6ffffff") : tab.on || over.hovered ? Ui.ink : Ui.soft; font.pixelSize: 12; font.weight: Font.Medium; Behavior on color { ColorAnimation { duration: 180 } } }
        Rectangle { visible: tab.count > 0; x: 45; y: 1; width: Math.max(16, many.implicitWidth + 8); height: 16; radius: 8; color: Ui.key; Text { id: many; anchors.centerIn: parent; text: tab.count > 99 ? "99+" : tab.count; color: Ui.overKey; font.pixelSize: 10; font.weight: Font.DemiBold; font.features: Ui.digits } }
        HoverHandler { id: over; cursorShape: Qt.PointingHandCursor; onHoveredChanged: { tab.lamp?.go(tab, hovered && !tab.on); if (tab.bare) Ui.hint(tab, hovered) } }
        TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { Ui.hint(tab, false); tab.clicked() } }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => { Ui.hint(tab, false); tab.asked(tab.mapToItem(null, point.position)) } }
        Component.onDestruction: Ui.hint(tab, false)
    }

    // ---- The program that is open
    Item {
        id: badge
        readonly property string tip: met ? qsTr("Все разделы") : qsTr("Остальные разделы здесь")
        // Told once, by itself: a menu under a key is found much later than one in sight. Said by itself it stands under the
        // upper row of the front page, where nothing is; beside the key it would lie on the search.
        property bool met: Store.get("metApps") === true
        property bool low: false
        property bool said: false       // once in a sitting
        Connections { target: root; function onOpenChanged() { if (!badge.met) { badge.met = true; Store.set("metApps", true) } } }
        Timer { interval: 2600; running: !Ui.guiding && !badge.met && !badge.said && root.visible && !root.open && !Ui.tucked && root.app === "music" && Ui.page.name === "home" && !Ui.view; onTriggered: { badge.said = true; badge.low = true; Ui.hinted = badge; Ui.told = true; enough.start() } }
        Timer { id: enough; interval: 5000; onTriggered: { Ui.hint(badge, false); badge.low = false } }
        function hush_() { if (low) { enough.stop(); Ui.hush(); low = false } }
        Connections { target: Ui; function onPageChanged() { badge.hush_() } function onSectionChanged() { badge.hush_() } function onViewChanged() { badge.hush_() } function onSideChanged() { badge.hush_() } }
        readonly property bool beside: true
        x: 6; y: Ui.browY; width: 72; height: Ui.rung
        Accessible.role: Accessible.Button; Accessible.name: root.now[2] + root.now[3] + ". " + tip; Accessible.onPressAction: root.open = !root.open
        Gem { anchors.fill: parent; radius: 16; body: 1; light: root.overFilm ? 0 : Ui.light ? 1 : 0; ink: root.overFilm ? "#ffffff" : Ui.ink; hand: above; press: hit; chosen: root.open }
        Spot { name: "badge" }
        Icon { anchors.horizontalCenter: parent.horizontalCenter; y: 6; side: 24; stir: above.hovered; name: "s-" + root.now[1] + "-1"; ink: root.overFilm ? "white" : "ink" }
        Row { anchors.horizontalCenter: parent.horizontalCenter; y: 32; spacing: 3
            Text { text: root.now[0] === "loads" ? "Load" : root.now[3]; color: root.overFilm ? "white" : Ui.ink; font.pixelSize: 12; font.weight: Font.DemiBold }
            Icon { anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 1; name: "s-down-0"; side: 9; ink: root.overFilm ? "white" : "soft"; rotation: root.open ? -90 : 0; Behavior on rotation { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } } } }
        // How far the work of any of them is, seen from everywhere.
        Rectangle { visible: root.work >= 0; anchors.horizontalCenter: parent.horizontalCenter; y: 49; width: 34; height: 2; radius: 1; color: Ui.wash(0.18); Rectangle { width: parent.width * Math.max(0, root.work); height: 2; radius: 1; color: Ui.red; Behavior on width { NumberAnimation { duration: 400 } } } }
        HoverHandler { id: above; cursorShape: Qt.PointingHandCursor; onHoveredChanged: { if (hovered) badge.low = false; Ui.hint(badge, hovered && !root.open) } }
        TapHandler { id: hit; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { Ui.hint(badge, false); root.open = !root.open } }
    }
    Line { y: Ui.browY + Ui.step + 4 }

    // ---- Its own menu
    Item {
        id: own_
        x: 6; y: Ui.browY + Ui.step + 14; width: 72; height: Ui.step * (root.seen_.length + (root.away.length ? 1 : 0)) - Ui.step + Ui.rung
        // Another program brings another menu: it comes in from the edge.
        readonly property string app: root.app
        property real late: 0
        onAppChanged: { mark.placed = false; root.settle(); arrive.restart() }
        NumberAnimation { id: arrive; target: own_; property: "late"; from: 1; to: 0; duration: 240; easing.type: Easing.OutCubic }
        opacity: 1 - late; transform: Translate { x: own_.late * -14 }
        Marker { id: mark; vertical: true; radius: 18; opacity: root.at >= 0 ? 1 : 0; Behavior on opacity { NumberAnimation { duration: 180 } } }
        Lamp { id: lampA; round: 16; ink: root.overFilm ? "white" : Ui.ink }
        Loader { active: root.app === "cinema"; anchors.fill: parent; sourceComponent: Spot { name: "kino-menu"; air: 2 } }
        Column { property Item lamp: lampA; spacing: Ui.step - Ui.rung
            Repeater {
                model: root.menu
                Tab { required property var modelData; spot: root.app === "music" && modelData[0] === "more" ? "more" : ""; visible: root.shown(modelData[0]); icon: modelData[1]; word: modelData[2]; on: modelData[0] === root.here; onAsked: where => root.about(modelData[0], where); count: root.count(modelData[0]); onClicked: root.press(modelData[0]) }
            }
            Tab { id: rest_; visible: root.away.length > 0; bare: true; height: Ui.rung; icon: "dots"; name: qsTr("Убранное из меню"); onAsked: where => root.about("", where)
                onClicked: Ui.menu(null, { choices: () => root.away.map(one => ["s-" + one[1] + "-0", one[2], () => root.press(one[0])]).concat(root.back()) }, rest_.mapToItem(null, Qt.point(66, 0))) }
        }
    }

    // ---- What the listener keeps at hand: the playlists as covers, the followed channels as faces.
    Line { visible: pins.on && pins.count > 0; y: pins.y - 7; opacity: 1 - own_.late }
    ListView {
        id: pins
        // However many there are: only the ones in sight are built, the wheel goes through them, and the key for a new one stays below.
        // In a low window that key would take the place of the covers: there it is the last of them.
        readonly property real room: root.height - y - 108 - (Fresh.version ? 60 : 0) - root.low
        readonly property bool roomy: room >= 216
        readonly property int shown: songs && Ui.page.name === "own" ? Music.lists.findIndex(one => one.id === Ui.page.about?.id) : -1
        // The open one glides out from under the soft edges into the middle.
        onShownChanged: { const at = shown * 56 - contentY; if (shown < 0 || contentHeight <= height || at >= 30 && at <= height - 82) return; find.to = Math.max(0, Math.min(contentHeight - height, shown * 56 - (height - 52) / 2)); find.restart() }
        NumberAnimation { id: find; target: pins; property: "contentY"; duration: 280; easing.type: Easing.OutCubic }
        readonly property bool songs: root.app === "music"
        readonly property bool on: songs || root.app === "cinema" && Kino.subs.length > 0
        x: 6; y: own_.y + own_.height + 14; width: 72; height: Math.max(0, Math.min(contentHeight, room - (songs && roomy ? 48 : 0))); clip: true; spacing: 4; model: songs ? Music.lists : root.app === "cinema" ? Kino.subs : []
        boundsBehavior: Flickable.StopAtBounds; enabled: on; opacity: on ? 1 - own_.late : 0; visible: opacity > 0
        layer.enabled: contentHeight > height + 1; layer.effect: Under { from: 0; to: pins.atYBeginning ? 0 : 34; low: pins.atYEnd ? 0 : 34 }
        delegate: Item {
            id: one
            required property var modelData
            readonly property bool list: !!modelData.songs
            readonly property bool on: list ? Ui.page.name === "own" && Ui.page.about?.id === modelData.id : Kino.page.name === "channel" && Kino.page.id === modelData.id && !(Kino.big && Kino.film)
            readonly property string tip: modelData.title
            readonly property bool beside: true
            readonly property var images: list ? Music.faces(modelData.songs) : [modelData.image ?? ""]
            function show() { Ui.hint(one, false); if (list) Ui.open("own", { id: modelData.id }); else Kino.channel(modelData.id) }
            width: 72; height: 52
            Accessible.role: Accessible.Button; Accessible.name: modelData.title; Accessible.onPressAction: show()
            Gem { anchors.fill: parent; radius: 16; wet: one.on; body: one.on ? 1.4 : 0; hand: above_; press: push; lit: above_.hovered && !one.on }
            Cover { anchors.centerIn: parent; width: 40; height: 40; radius: one.list ? 10 : 20; picture: one.list ? Music.picture(one.images[0] ?? "", 96) : one.images[0]; others: one.list ? one.images.slice(1).map(url => Music.picture(url, 96)) : [] }
            HoverHandler { id: above_; cursorShape: Qt.PointingHandCursor; onHoveredChanged: Ui.hint(one, hovered) }
            TapHandler { id: push; onTapped: one.show() }
            TapHandler { enabled: one.list; acceptedButtons: Qt.RightButton; onTapped: point => { Ui.hint(one, false); Ui.menu(null, { choices: () => root.deeds(one.modelData) }, one.mapToItem(null, point.position)) } }
            Component.onDestruction: Ui.hint(one, false)
        }
        footer: Item { width: 72; height: pins.songs && !pins.roomy ? 48 : 0; Loader { anchors.centerIn: parent; active: parent.height > 0; sourceComponent: another } }
    }
    Component { id: another; Press { name: "plus"; side: 20; pad: 20; tip: qsTr("Новый плейлист"); onClicked: Ui.begin() } }
    Loader { active: pins.songs && pins.roomy; visible: pins.visible; opacity: pins.opacity; x: 6; y: pins.y + pins.height; width: 72; height: 48; sourceComponent: Item { Loader { anchors.centerIn: parent; sourceComponent: another } } }
    function deeds(list) {
        return [["play", qsTr("Слушать"), () => { Music.shuffled = false; Music.play(list.songs, 0) }], ["shuffle", qsTr("Вперемешку"), () => { Music.shuffled = true; Music.play(list.songs, Math.floor(Math.random() * list.songs.length)) }],
            ["list", qsTr("В конец очереди"), () => Music.playLast(list.songs)], ["load", qsTr("Скачать"), () => Perks.saveAll(list.songs)],
            ["trash", qsTr("Удалить плейлист"), () => { Music.dropList(list.id); if (Ui.page.name === "own" && Ui.page.about?.id === list.id) Ui.open("library"); Music.undo(qsTr("Плейлист «") + list.title + qsTr("» удалён"), () => Music.putList(list)) }]]
    }
    // What belongs to all of them.
    Lamp { id: lampB; round: 16; ink: root.overFilm ? "white" : Ui.ink }
    Column { property Item lamp: lampB; x: 6; anchors.bottom: parent.bottom; anchors.bottomMargin: root.low; spacing: 4
        // A new version waits: the one coloured thing here, until it is put in.
        Item {
            id: newer
            visible: Fresh.version !== ""; width: 72; height: 56
            readonly property string tip: Fresh.trouble ? Fresh.trouble : qsTr("Вышла версия ") + Fresh.version
            readonly property bool beside: true
            function press() { Ui.hint(newer, false); if (!Fresh.bringing) Fresh.go() }
            Accessible.role: Accessible.Button; Accessible.name: tip; Accessible.onPressAction: press()
            Gem { anchors.fill: parent; radius: 16; body: 0; hand: nigh; press: take; lit: nigh.hovered }
            Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: 5; width: 28; height: 28; radius: 14; color: Ui.red; Icon { anchors.centerIn: parent; name: Fresh.file ? "check" : "load"; ink: "white"; side: 16; stir: nigh.hovered } }
            Text { anchors.horizontalCenter: parent.horizontalCenter; y: 36; width: 70; horizontalAlignment: Text.AlignHCenter; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 9; text: Fresh.bringing ? Math.round(Fresh.part * 100) + " %" : Fresh.file ? qsTr("Перезапустить") : qsTr("Обновить"); color: root.overFilm ? "white" : Ui.ink; font.pixelSize: 12; font.weight: Font.Medium; font.features: Ui.digits }
            HoverHandler { id: nigh; cursorShape: Qt.PointingHandCursor; onHoveredChanged: Ui.hint(newer, hovered) }
            TapHandler { id: take; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: newer.press() }
            Component.onDestruction: Ui.hint(newer, false)
        }
        Tab { bare: true; spot: "look"; icon: "look"; name: qsTr("Оформление"); on: Ui.side === "looks" || root.aside && Ui.page.name === "themes"
            // The hall and the editor have no room for a panel: the home page has.
            onClicked: if (root.taken) { Ui.go_("music"); Ui.side = "looks" } else Ui.aside("looks") }
        Tab { bare: true; marked: true; icon: "gear"; name: qsTr("Настройки"); on: root.aside && Ui.page.name === "settings"; onClicked: Ui.open("settings") }
    }

    // ---- All the programs
    MouseArea { parent: root.parent; anchors.fill: parent; z: 4; enabled: root.open; visible: root.open; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onClicked: root.open = false; onWheel: root.open = false }      // on the release: closed at the press, it would let the click through to what lies under it
    onOpenChanged: if (open) { Ui.hush(); sheet.at = Math.max(0, all.findIndex(one => one[0] === app)); sheet.forceActiveFocus() } else sheet.focus = false
    Item {
        id: sheet
        property int at: 0
        x: root.open ? 86 : 72; Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        y: Ui.browY; width: 296; height: root.all.length * 56 + 16 + 53
        opacity: root.open ? 1 : 0; visible: opacity > 0; enabled: root.open; Behavior on opacity { NumberAnimation { duration: 150 } }
        Keys.onShortcutOverride: event => { event.accepted = [Qt.Key_Escape, Qt.Key_Up, Qt.Key_Down, Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].includes(event.key) }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) root.open = false
            else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) at = (at + (event.key === Qt.Key_Up ? -1 : 1) + root.all.length + 1) % (root.all.length + 1)
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) { if (at < root.all.length) root.enter(root.all[at][0]); else root.tuck() } else return
            event.accepted = true
        }
        Glass { anchors.fill: parent; radius: 22; behind: root.behind; dark: 1 }
        Spot { name: "programs"; round: 22 }
        MouseArea { anchors.fill: parent; hoverEnabled: true }
        TapHandler { gesturePolicy: TapHandler.WithinBounds }      // what is pressed here is pressed only here
        Column { x: 8; y: 8; width: parent.width - 16
            Repeater {
                model: root.all
                Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool on: modelData[0] === root.app
                    readonly property real far: root.part(modelData[0])
                    width: parent.width; height: 56
                    Accessible.role: Accessible.MenuItem; Accessible.name: modelData[2] + modelData[3]; Accessible.onPressAction: root.enter(modelData[0])
                    Gem { anchors.fill: parent; radius: 16; wet: row.on; body: row.on ? 1.4 : 0; hand: near; press: go; lit: near.hovered || sheet.at === row.index && !row.on }
                    Icon { x: 16; anchors.verticalCenter: parent.verticalCenter; side: 24; stir: near.hovered; name: "s-" + row.modelData[1] + (row.on ? "-1" : "-0") }
                    Column { x: 54; width: parent.width - x - 60; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                        Text { text: row.modelData[2] + row.modelData[3]; color: Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold }
                        Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; color: Ui.soft; font.pixelSize: 12; text: root.state_(row.modelData[0], row.far) } }
                    Text { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; text: Ui.os === "osx" ? "⌘" + (row.index + 1) : "Ctrl " + (row.index + 1); color: Ui.soft; font.pixelSize: 12; font.features: Ui.digits }
                    HoverHandler { id: near; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) sheet.at = row.index }
                    TapHandler { id: go; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.enter(row.modelData[0]) }
                }
            }
            Item { width: parent.width; height: 9; Rectangle { x: 16; y: 4; width: parent.width - 32; height: 1; color: Ui.wash(0.1) } }
            Item {
                id: put
                width: parent.width; height: 44
                Accessible.role: Accessible.MenuItem; Accessible.name: said_.text; Accessible.onPressAction: root.tuck()
                Gem { anchors.fill: parent; radius: 14; body: 0; hand: by; press: push_; lit: by.hovered || sheet.at === root.all.length }
                Icon { x: 18; anchors.verticalCenter: parent.verticalCenter; name: "panel"; side: 20; ink: "soft" }
                Text { id: said_; x: 54; anchors.verticalCenter: parent.verticalCenter; text: Ui.tucked ? qsTr("Закрепить меню") : qsTr("Прятать меню слева"); color: Ui.ink; font.pixelSize: 13; font.weight: Font.Medium }
                Text { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; text: Ui.os === "osx" ? "⌘\\" : "Ctrl \\"; color: Ui.soft; font.pixelSize: 12 }
                HoverHandler { id: by; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) sheet.at = root.all.length }
                TapHandler { id: push_; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.tuck() }
            }
        }
    }
    function state_(name, far) {
        return name === "music" ? Music.playing && Music.song ? qsTr("Играет: ") + Music.song.title : qsTr("Музыка и плейлисты")
            : name === "cinema" ? Kino.film ? qsTr("Идёт: ") + Kino.film.title : qsTr("Фильмы и видео")
            : name === "loads" ? Loads.running ? qsTr("Качаю: ") + Loads.running : qsTr("Скачать по ссылке")
            : name === "files" ? qsTr("Всё, что есть на диске")
            : name === "cut" ? far >= 0 ? qsTr("Сохраняю ") + Math.round(far * 100) + "%" : qsTr("Монтаж видео")
            : far >= 0 ? qsTr("Преобразую ") + Math.round(far * 100) + "%" : qsTr("Из одного формата в другой")
    }
}
