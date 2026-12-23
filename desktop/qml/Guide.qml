import QtQuick
// The guide. The window goes dark around one place, a card beside it says what lives there, and the guide goes on by
// itself when the person has done it: a thing that was pressed is remembered better than one that was read about.
// Every program has a short guide of its own, shown the first time it is opened; one that was left goes on later.
Item {
    id: root
    required property var stage
    required property var programs           // the menu at the left edge
    property string tour: ""
    property int at: 0
    property bool did: false                 // what the step asks for has been done
    property bool leaving: false
    readonly property var steps: tour ? tours[tour] ?? [] : []
    readonly property var step: steps[at] ?? null
    readonly property bool on: !!step && !leaving
    property var kept: Store.get("guide") ?? ({})          // by program: "done", or the step it was left at
    function keep(name, value) { const all = Object.assign({}, kept); all[name] = value; kept = all; Store.set("guide", all) }
    onOnChanged: Ui.guiding = on

    readonly property var tours: ({
        music: [
            { hello: true, title: qsTr("Добро пожаловать в Deviload"), text: qsTr("Шесть программ в одном окне. Покажу, где что лежит: нажимайте туда, где светло.") },
            { spot: () => programs.open ? "programs" : "badge", title: qsTr("Все программы под этим значком"), text: qsTr("Музыка, кино, загрузки, файлы, монтаж и конвертер. У каждой своё меню слева."), ask: qsTr("Нажмите на значок"), done: () => programs.open, stay: 1900, after: () => { programs.open = false } },
            { spot: () => "search", title: qsTr("Найдите свою песню"), text: qsTr("Название, исполнитель или альбом."), ask: qsTr("Напишите и нажмите Enter"), done: () => Ui.page.name === "search" && !!Ui.page.about?.text && root.answered, stay: 700 },
            { spot: () => "found", title: qsTr("Включите её"), text: qsTr("Наведите на строку, и справа появятся сердечко, скачивание и очередь."), ask: qsTr("Нажмите на песню"), done: () => Music.wanted, stay: 900 },
            { spot: () => "player", title: qsTr("Управление всегда внизу"), text: qsTr("Посередине песня, справа текст, клип, очередь, звук и мини-плеер поверх других окон.") },
            { spot: () => "doors", title: qsTr("Заберите свою музыку"), text: qsTr("Войдите в YouTube или Spotify, и любимые песни и плейлисты переедут сюда.") },
            { spot: () => Ui.side === "looks" ? "looks" : "look", title: qsTr("Выберите вид"), text: qsTr("Темы, свет от обложки, свои фото или видео на фоне."), ask: qsTr("Откройте оформление"), done: () => Ui.side === "looks", stay: 1900, after: () => { Ui.side = "" } },
            { spot: () => "more", title: qsTr("Остальное здесь"), text: qsTr("Узнать песню на слух, слушать вместе с другом, пульт с телефона, таймер сна.") },
            { hello: true, last: true, title: qsTr("Готово"), text: qsTr("В других программах будет своя короткая подсказка. Повторить всё можно в настройках.") }
        ],
        loads: [
            { spot: () => "loads-line", title: qsTr("Вставьте ссылку"), text: qsTr("YouTube, TikTok, Instagram, VK и ещё тысячи сайтов. Ссылку можно бросить в окно мышью или просто написать, что найти.") },
            { spot: () => "loads-kind", title: qsTr("Видео или только звук"), text: qsTr("Качество выбирается здесь. Под «Ещё» субтитры, кусок ролика и GIF. Выбор запоминается.") },
            { spot: () => "loads-where", title: qsTr("Куда сохранять"), text: qsTr("Папку можно сменить в любой момент. Готовое само появится в DevilFiles.") }
        ],
        cinema: [
            { spot: () => "kino-line", title: qsTr("Фильм, канал или ссылка"), text: qsTr("Напишите, что хотите посмотреть, или вставьте ссылку с YouTube.") },
            { spot: () => "kino-menu", title: qsTr("Ваше кино"), text: qsTr("Каналы, за которыми следите, отложенное и история. Фильм продолжится с того же места.") }
        ],
        files: [
            { spot: () => "files-line", title: qsTr("Всё скачанное и своё"), text: qsTr("Ищите по названию, каналу или своей метке.") },
            { spot: () => "files-more", title: qsTr("Добавьте свои файлы"), text: qsTr("Здесь можно добавить папку и найти повторы. Файлы остаются на своих местах.") }
        ],
        cut: [
            { spot: () => "cut-new", title: qsTr("Начните монтаж"), text: qsTr("Пустой проект или сразу с файлов. Видео можно бросить в окно мышью.") },
            { spot: () => "cut-ways", title: qsTr("Или готовый приём"), text: qsTr("Склейки в ритм песни, рассказ без пауз, вертикальное для сторис. Остаётся выбрать видео.") }
        ],
        convert: [
            { spot: () => "convert-drop", title: qsTr("Бросьте файлы сюда"), text: qsTr("Видео, музыку, фото или целую папку. Исходные файлы не меняются.") },
            { spot: () => "convert-ways", title: qsTr("Готовые рецепты"), text: qsTr("Уместить в чат, вынуть звук, сделать GIF. Рецепт сам подберёт настройки.") }
        ]
    })

    // ---- Where it is shown by itself: the first time a program is open and nothing else asks for attention.
    readonly property bool trial: startArgs.indexOf("--do") >= 0 || startArgs.indexOf("--watch") >= 0
    readonly property string place: Ui.common && Ui.section === "music" ? "" : Ui.section
    readonly property bool calm: stage.visible && stage.active && !Ui.view && !Ui.covered && !Ui.side && !stage.taken
    Timer { interval: 1500; running: !root.trial && !root.tour && root.calm && root.kept.off !== true && !!root.tours[root.place] && root.kept[root.place] !== "done"; onTriggered: root.begin(root.place) }
    onPlaceChanged: if (tour && place !== tour) pause()
    function begin(name) { tour = name; leaving = false; if (name === "music" && Ui.page.name !== "home" && !(kept[name] > 0)) Ui.open("home"); go(typeof kept[name] === "number" ? kept[name] : 0, 1) }
    function again() { kept = {}; Store.set("guide", {}); Ui.side = ""; Ui.view = ""; Ui.go_("music"); Ui.open("home"); begin("music") }
    Connections { target: Ui; function onGuide(name) { if (root.tours[name]) { root.kept[name] = 0; root.begin(name) } else root.again() } }

    // ---- From step to step
    function found(one) { const item = one?.spot ? Ui.spots[one.spot()] : null; return item && item.visible && item.width > 0 && item.height > 0 ? item : null }
    function go(to, by) {
        while (steps[to] && !steps[to].hello && !found(steps[to])) to += by
        if (to < 0) return
        if (!steps[to]) return finish()
        lost.n = 0; at = to; did = false; keep(tour, to); swap.restart(); measure(); if (!stage.typing) card.forceActiveFocus()
    }
    function next() { const after = step?.after; if (did && after) after(); go(at + 1, 1) }
    function finish() { keep(tour, "done"); leave() }
    function none() { keep("off", true); leave() }
    function pause() { leave() }
    function leave() { going.stop(); leaving = true; if (card.activeFocus) card.focus = false; ends.restart() }
    Timer { id: ends; interval: 260; onTriggered: { root.tour = ""; root.at = 0; root.did = false; root.leaving = false; root.shownStep = null } }
    readonly property bool ready: on && !!step.done && step.done()
    onReadyChanged: if (ready && !did) { did = true; going.interval = step.stay ?? 900; going.restart() }
    Timer { id: going; onTriggered: if (root.on && root.did) root.next() }

    // ---- The light. The place may move or go away, so it is looked at again and again while the guide is open.
    property rect hole: Qt.rect(width / 2, height / 2, 0, 0)
    property real round: 16
    property bool placed: false
    property bool answered: false            // the search has brought a song that can be pressed
    Timer { id: lost; property int n: 0; interval: 90; repeat: true; running: root.on; onTriggered: root.measure() }
    function measure() {
        const item = found(step); answered = !!Ui.spots.found
        if (!item) { if (step?.hello) { placed = false; hole = Qt.rect(width / 2, height / 2, 0, 0) } else if (++lost.n > 9) next(); return }
        lost.n = 0
        const p = item.mapToItem(root, 0, 0), air = item.air, x = Math.max(4, p.x - air), y = Math.max(4, p.y - air)
        const r = Qt.rect(x, y, Math.min(width - 4, p.x + item.width + air) - x, Math.min(height - 4, p.y + item.height + air) - y)
        round = Math.min(item.round + air, r.width / 2, r.height / 2)
        if (r.x !== hole.x || r.y !== hole.y || r.width !== hole.width || r.height !== hole.height) hole = r
        placed = true
    }
    // From nowhere it opens in its place; from place to place it glides.
    property real hx: hole.x; property real hy: hole.y; property real hw: hole.width; property real hh: hole.height
    property bool glides: false
    onPlacedChanged: Qt.callLater(() => { root.glides = root.placed })
    component Way: NumberAnimation { duration: 380; easing.type: Easing.OutCubic }
    Behavior on hx { enabled: root.glides; Way {} } Behavior on hy { enabled: root.glides; Way {} }
    Behavior on hw { enabled: root.glides; Way {} } Behavior on hh { enabled: root.glides; Way {} }
    opacity: on ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
    ShaderEffect {
        anchors.fill: parent; blending: true; fragmentShader: "qrc:/shaders/spot.frag.qsb"
        property real dim: Ui.light ? 0.46 : 0.66
        property real round_: root.round
        property real ring: root.placed ? 1 : 0; Behavior on ring { NumberAnimation { duration: 260 } }
        property vector2d box: Qt.vector2d(root.width, root.height)
        property vector4d hole: Qt.vector4d(root.hx, root.hy, root.hw, root.hh)
        property color line: root.did ? Ui.red : "#d8ffffff"; Behavior on line { ColorAnimation { duration: 200 } }
    }
    // What is dark cannot be pressed; what is light can.
    MouseArea {
        anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.AllButtons; preventStealing: true; onWheel: wheel => { wheel.accepted = true }
        containmentMask: QtObject { function contains(p: point): bool { return !(root.placed && p.x >= root.hole.x && p.x <= root.hole.x + root.hole.width && p.y >= root.hole.y && p.y <= root.hole.y + root.hole.height) } }
        onClicked: nudge.restart()
    }

    // ---- The card
    property var shownStep: null
    SequentialAnimation {
        id: swap
        NumberAnimation { target: words; property: "opacity"; to: 0; duration: root.shownStep ? 90 : 0 }
        ScriptAction { script: root.shownStep = root.step }
        ParallelAnimation { NumberAnimation { target: words; property: "opacity"; to: 1; duration: 220; easing.type: Easing.OutCubic } NumberAnimation { target: words; property: "lift"; from: 8; to: 0; duration: 300; easing.type: Easing.OutCubic } }
    }
    SequentialAnimation { id: nudge; NumberAnimation { target: card; property: "swell"; to: 1.018; duration: 90; easing.type: Easing.OutCubic } NumberAnimation { target: card; property: "swell"; to: 1; duration: 240; easing.type: Easing.OutCubic } }
    readonly property point spotFor: {
        const w = card.width, h = card.height, gap = 16, b = hole
        if (!placed) return Qt.point(Math.round((width - w) / 2), Math.round((height - h) / 2))
        const across = Math.min(width - w - 16, Math.max(16, b.x + b.width / 2 - w / 2)), down = Math.min(height - h - 16, Math.max(16, b.y + Math.min(0, b.height / 2 - h / 2)))
        const all = [[b.x + b.width + gap, Math.max(16, down)], [b.x - w - gap, Math.max(16, down)], [across, b.y + b.height + gap], [across, b.y - h - gap]]
        // A wide thing is spoken of from below or above, a tall one from the side.
        const order = b.width > 420 && b.height < 200 ? [2, 3, 0, 1] : [0, 1, 2, 3]
        for (const n of order) { const [x, y] = all[n]; if (x >= 16 && y >= 16 && x + w <= width - 16 && y + h <= height - 16) return Qt.point(Math.round(x), Math.round(y)) }
        return Qt.point(Math.round((width - w) / 2), Math.round((height - h) / 2))
    }
    FocusScope {
        id: card
        property real swell: 1
        readonly property bool big: root.shownStep?.hello === true
        x: root.spotFor.x; y: root.spotFor.y; width: big ? 420 : 348; height: words.height + 40; scale: swell
        Behavior on x { enabled: root.glides && words.opacity > 0; Way {} } Behavior on y { enabled: root.glides && words.opacity > 0; Way {} }
        Behavior on height { enabled: root.glides; NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        Accessible.role: Accessible.Dialog; Accessible.name: root.step?.title ?? ""; Accessible.description: root.step?.text ?? ""
        Keys.onShortcutOverride: event => { event.accepted = [Qt.Key_Escape, Qt.Key_Return, Qt.Key_Enter, Qt.Key_Left, Qt.Key_Right].includes(event.key) }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) root.finish()
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Right) root.next()
            else if (event.key === Qt.Key_Left) root.go(root.at - 1, -1); else return
            event.accepted = true
        }
        Sheet { anchors.fill: parent; radius: 22; lift: card }
        TapHandler { gesturePolicy: TapHandler.WithinBounds }
        HoverHandler {}
        Column {
            id: words
            property real lift: 0
            x: 22; y: 20 + lift; width: parent.width - 44; spacing: 8
            Mark { id: sign; visible: card.big; side: 52; onVisibleChanged: if (visible) play() }
            Item { visible: card.big; width: 1; height: 4 }
            Text { width: parent.width; wrapMode: Text.Wrap; text: root.shownStep?.title ?? ""; color: Ui.ink; font.pixelSize: card.big ? 24 : 16; font.weight: Font.DemiBold }
            Text { width: parent.width; wrapMode: Text.Wrap; text: root.shownStep?.text ?? ""; color: Ui.soft; font.pixelSize: 14; lineHeight: 1.25 }
            // What to press, and the tick once it is pressed.
            Item {
                visible: !!root.shownStep?.ask; width: parent.width; height: 34
                Row { anchors.verticalCenter: parent.verticalCenter; spacing: 8
                    Icon { anchors.verticalCenter: parent.verticalCenter; side: 18; name: root.did ? "check" : "right"; ink: root.did ? "red" : "ink" }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: root.did ? qsTr("Получилось") : root.shownStep?.ask ?? ""; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium } }
            }
            Item { width: 1; height: 2 }
            Item {
                width: parent.width; height: 40
                // How far it is: a short line for every step, the present one longer.
                Row { visible: !card.big && root.steps.length > 1; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    Repeater { model: root.steps.length; Rectangle { required property int index; visible: !root.steps[index]?.hello; width: index === root.at ? 16 : 6; height: 4; radius: 2; color: index === root.at ? Ui.ink : Ui.wash(index < root.at ? 0.42 : 0.18); Behavior on width { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } } } } }
                Row { x: card.big ? 0 : parent.width - width; spacing: 8
                    Pill { visible: card.big; main: true; label: root.shownStep?.last ? qsTr("Начать") : qsTr("Покажите"); onClicked: root.next() }
                    Pill { visible: card.big && !root.shownStep?.last; label: qsTr("Разберусь сам"); onClicked: root.none() }
                    Pill { visible: card.big && !!root.shownStep?.last; label: qsTr("Что нового"); onClicked: { root.finish(); Ui.news() } }
                    Pill { visible: !card.big; label: qsTr("Закрыть"); onClicked: root.finish() }
                    Pill { visible: !card.big; main: !root.shownStep?.ask || root.did; label: root.at === root.steps.length - 1 ? qsTr("Готово") : qsTr("Дальше"); onClicked: root.next() } }
            }
        }
    }
}
