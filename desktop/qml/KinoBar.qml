import QtQuick
import QtQuick.Controls.Basic
import "kino.mjs" as Sums
// What lies over the film: nothing while it goes, and everything the moment the mouse moves.
Item {
    id: root
    required property var hall
    required property var deck
    property string menu: ""           // "", main, quality, speed, voice, words, to
    property bool awake: true
    readonly property bool up: awake || !deck.wanted || !!menu || line.held || loud.held || !!deck.trouble || deck.over
    readonly property bool small: width < 760
    signal full()
    function stir() { awake = true; rest.restart() }
    Timer { id: rest; interval: 2500; onTriggered: root.awake = over.hovered }
    Connections { target: Kino; function onRunChanged() { root.menu = ""; root.stir() } function onWideChanged() { root.menu = "" } }
    MouseArea {
        id: pad
        anchors.fill: parent; hoverEnabled: true; cursorShape: root.up ? Qt.ArrowCursor : Qt.BlankCursor
        property point last
        onPositionChanged: mouse => { if (Math.abs(mouse.x - last.x) + Math.abs(mouse.y - last.y) > 2) { last = Qt.point(mouse.x, mouse.y); root.stir() } }
        onExited: if (!over.hovered) root.awake = false
        onPressed: root.hall.forceActiveFocus()      // the keys belong to the film again, not to the line of the search
        onClicked: { if (root.menu) { root.menu = ""; return } once.restart() }
        onDoubleClicked: mouse => { once.stop()
            // The sides jump, the middle opens the whole screen.
            const part = mouse.x / width; if (part < 0.28) root.jump(-10); else if (part > 0.72) root.jump(10); else root.full() }
        onWheel: event => { Music.louder(event.angleDelta.y > 0 ? 0.05 : -0.05); root.stir(); level.show_() }
    }
    function jump(by) { deck.step(by); flash.show(by > 0 ? "right" : "left", (by > 0 ? "+" : "−") + Math.abs(by), by > 0 ? 0.82 : 0.18); stir() }
    function toggle() { deck.toggle(); flash.show(deck.wanted ? "play" : "pause", "", 0.5); stir() }
    Timer { id: once; interval: 220; onTriggered: root.toggle() }
    Rectangle {
        id: flash
        property real place: 0.5
        x: parent.width * place - 42; anchors.verticalCenter: parent.verticalCenter; width: 84; height: 84; radius: 42; color: "#90000000"; opacity: 0
        function show(name, words, at) { sign.name = name; note.text = words; place = at; pop.restart() }
        Column { anchors.centerIn: parent; Icon { id: sign; anchors.horizontalCenter: parent.horizontalCenter; name: "play"; ink: "white"; side: note.text ? 28 : 40 } Text { id: note; visible: !!text; anchors.horizontalCenter: parent.horizontalCenter; color: "white"; font.pixelSize: 14; font.weight: Font.DemiBold } }
        ParallelAnimation { id: pop
            NumberAnimation { target: flash; property: "opacity"; from: 1; to: 0; duration: 560; easing.type: Easing.InQuad }
            NumberAnimation { target: flash; property: "scale"; from: 0.8; to: 1.35; duration: 560; easing.type: Easing.OutCubic } }
    }
    Rectangle { id: level; anchors.horizontalCenter: parent.horizontalCenter; y: 70; width: 74; height: 32; radius: 16; color: "#b0000000"; opacity: 0; function show_() { gone.restart() } Text { anchors.centerIn: parent; text: Math.round(Music.volume * 100) + " %"; color: "white"; font.pixelSize: 14; font.weight: Font.Medium }
        SequentialAnimation { id: gone; NumberAnimation { target: level; property: "opacity"; to: 1; duration: 80 } PauseAnimation { duration: 700 } NumberAnimation { target: level; property: "opacity"; to: 0; duration: 260 } } }

    Rectangle {
        visible: !!root.deck.said; anchors.horizontalCenter: parent.horizontalCenter; y: root.height - height - (root.up ? 104 : Math.max(18, root.height * 0.045)); width: said.width + 26; height: said.height + 12; radius: 10; color: "#a8000000"; Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        Text { id: said; anchors.centerIn: parent; width: Math.min(implicitWidth, root.width * 0.8); wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter; text: root.deck.said; textFormat: Text.PlainText; color: "white"; font.pixelSize: Math.max(16, Math.min(40, root.height * 0.036)) * look.size; font.weight: Font.DemiBold }
    }
    QtObject { id: look; property real size: Store.get("kinoWordSize") ?? 1 }

    Item {
        anchors.fill: parent; opacity: root.up ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        Rectangle { visible: root.hall.wide; width: parent.width; height: 130; gradient: Gradient { GradientStop { position: 0; color: "#b0000000" } GradientStop { position: 1; color: "transparent" } } }
        Rectangle { width: parent.width; height: Math.min(190, parent.height * 0.5); anchors.bottom: parent.bottom; radius: root.hall.wide ? 0 : 12; gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: "#d8000000" } } }
        Rectangle { visible: !root.hall.wide; x: 12; y: 12; width: 44; height: 44; radius: 22; color: "#70000000"
            Press { anchors.centerIn: parent; name: "left"; ink: "white"; side: 22; tip: qsTr("К витрине, фильм останется в углу (Esc)"); onClicked: Kino.big = false } }
        Press { visible: root.hall.wide; x: 22; y: 40; name: "left"; ink: "white"; side: 24; tip: qsTr("Назад (Esc)"); onClicked: root.leave() }
        Column { visible: root.hall.wide; x: 72; y: 42; width: parent.width - 260
            Text { width: parent.width; elide: Text.ElideRight; text: Kino.film?.title ?? ""; color: "white"; font.pixelSize: 16; font.weight: Font.DemiBold; textFormat: Text.PlainText }
            Text { width: parent.width; elide: Text.ElideRight; text: Kino.film?.channel ?? ""; color: "#d0ffffff"; font.pixelSize: 13; textFormat: Text.PlainText } }
        Rectangle { visible: !!Room.mode; anchors.right: parent.right; anchors.rightMargin: root.hall.wide ? 22 : 12; y: root.hall.wide ? 38 : 12; width: signs.width + many.width + 30; height: 44; radius: 22; color: "#8c000000"
            Row { id: many; x: 14; height: 44; spacing: 6
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "s-room-1"; ink: "white"; side: 18 }
                Text { visible: Room.mode === "host"; anchors.verticalCenter: parent.verticalCenter; text: Room.listeners + 1; color: "white"; font.pixelSize: 13; font.weight: Font.DemiBold; font.features: Ui.digits } }
            Signs { id: signs; visible: !root.small || !root.hall.wide; anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; side: 34 } }
        Item {
            id: bar
            x: 20; width: parent.width - 40; anchors.bottom: parent.bottom; anchors.bottomMargin: root.up ? 6 : -14; height: 74; Behavior on anchors.bottomMargin { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
            HoverHandler { id: over; onPointChanged: root.stir() }
            KinoLine { id: line; visible: !root.deck.live; deck: root.deck; width: parent.width }
            KeysRow { ink: "white";
                y: 26; spacing: 3
                Press { name: root.deck.over ? "turn" : root.deck.wanted ? "pause" : "play"; ink: "white"; side: 30; tip: root.deck.wanted ? qsTr("Пауза (пробел)") : qsTr("Смотреть (пробел)"); onClicked: root.deck.toggle() }
                Press { visible: !!Kino.list; enabled: (Kino.list?.at ?? 0) > 0; opacity: enabled || Ui.covered ? 1 : 0.35; name: "back"; ink: "white"; side: 24; anchors.verticalCenter: parent.verticalCenter; tip: qsTr("Прошлое видео"); onClicked: Kino.before() }
                Press { visible: !!Kino.upnext; name: "next"; ink: "white"; side: 24; anchors.verticalCenter: parent.verticalCenter; tip: qsTr("Дальше: ") + (Kino.upnext?.title ?? "").slice(0, 60) + " (N)"; onClicked: Kino.next() }
                Press { name: Music.muted || !Music.volume ? "silent" : "sound"; ink: "white"; side: 24; anchors.verticalCenter: parent.verticalCenter; tip: qsTr("Звук (M)"); onClicked: Music.muted = !Music.muted }
                Slide { id: loud; visible: !root.small; width: 80; clear: true; anchors.verticalCenter: parent.verticalCenter; value: Music.muted ? 0 : Music.volume
                    onDragChanged: if (held) { Music.muted = false; Music.volume = drag } onMoved: part => { Music.muted = false; Music.volume = part } onWheel: by => Music.louder(by * 0.05) }
                Text { visible: !root.deck.live; leftPadding: 14; anchors.verticalCenter: parent.verticalCenter; text: Sums.clock(line.held ? line.drag * root.deck.duration : root.deck.place) + " / " + Sums.clock(root.deck.duration); color: "white"; font.pixelSize: 13 }
                Row { visible: root.deck.live; leftPadding: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 7; Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 6; color: Ui.red } Text { text: qsTr("Прямой эфир"); color: "white"; font.pixelSize: 13 } }
                Text { readonly property var one: line.chapters[Sums.chapterAt(line.chapters, line.held ? line.drag * root.deck.duration : root.deck.place)]; visible: !!one && root.width > 900; leftPadding: 10; anchors.verticalCenter: parent.verticalCenter; width: Math.min(implicitWidth, 300); elide: Text.ElideRight; text: "· " + (one?.title ?? ""); color: "#c8ffffff"; font.pixelSize: 13; textFormat: Text.PlainText }
            }
            KeysRow { ink: "white";
                y: 28; anchors.right: parent.right; spacing: 3
                Press { visible: root.deck.texts.length > 0; name: "words"; ink: "white"; on: !!root.deck.cueFor; side: 24; tip: qsTr("Субтитры (C)"); onClicked: root.words() }
                Press { name: "gear"; ink: "white"; on: !!root.menu; side: 24; tip: qsTr("Настройки"); onClicked: root.menu = root.menu ? "" : "main"
                    Rectangle { visible: root.deck.level >= 720; x: 23; y: 3; width: 21; height: 13; radius: 3; color: "#f4f3f1"; Text { anchors.centerIn: parent; text: root.deck.level >= 4320 ? "8K" : root.deck.level >= 2160 ? "4K" : root.deck.level >= 1440 ? "2K" : "HD"; color: "#141315"; font.pixelSize: 11; font.weight: Font.DemiBold } } }
                Press { visible: !root.small; name: "desk"; ink: "white"; side: 24; tip: qsTr("Поверх всех окон (P)"); onClicked: root.float_() }
                Press { visible: !root.hall.filling; name: "fill"; ink: "white"; on: Kino.wide; side: 24; tip: Kino.wide ? qsTr("Вернуть зал (T)") : qsTr("На всё окно (T)"); onClicked: root.stretch() }
                Press { name: root.hall.filling ? "shrink" : "grow"; ink: "white"; side: 24; tip: qsTr("Весь экран (F)"); onClicked: root.full() }
            }
        }
        Rectangle {
            id: box
            property bool shown: !!root.menu; visible: opacity > 0; opacity: shown ? 1 : 0; scale: shown ? 1 : 0.9; transformOrigin: Item.BottomRight; clip: true
            Behavior on opacity { NumberAnimation { duration: 140 } } Behavior on scale { NumberAnimation { duration: 240; easing.type: Easing.OutBack } } Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            width: 300; height: shown ? Math.min(root.height - 110, choices.contentHeight + 16) : height; radius: 14; color: "#f0151013"; border.color: "#30ffffff"
            anchors.right: parent.right; anchors.rightMargin: 60; anchors.bottom: bar.top; anchors.bottomMargin: 8
            readonly property var names: ({ 4320: "4320p 8K", 2160: "2160p 4K", 1440: "1440p 2K", 1080: "1080p HD", 720: "720p HD" })
            function lang(code) { return Sums.language(code) }
            readonly property var upward: name => ({ icon: "left", name: name, value: "", run: () => root.menu = "main" })
            readonly property string spoken: { const [code, to] = root.deck.cueFor.split(">"); return !code ? qsTr("Выкл") : lang(to || code) + (to ? qsTr(", перевод") : "") }
            readonly property var list: root.menu === "main" ? (root.deck.levels.length ? [{ icon: "gear", name: qsTr("Качество"), value: root.deck.switching ? root.deck.spareWanted + "p…" : (root.deck.wish ? "" : qsTr("Авто · ")) + (root.deck.level ? root.deck.level + "p" + (root.deck.fps > 40 ? root.deck.fps : "") : "…"), run: () => root.menu = "quality" }] : [])
                    .concat(root.deck.live || Room.mode ? [] : [{ icon: "speed", name: qsTr("Скорость"), value: root.deck.rate === 1 ? qsTr("Обычная") : root.deck.rate + "×", run: () => root.menu = "speed" }],
                        root.deck.voices.length > 1 ? [{ icon: "voice", name: qsTr("Озвучка"), value: lang(root.deck.voices.find(one => one.id === root.deck.voice)?.language ?? ""), run: () => root.menu = "voice" }] : [],
                        root.deck.texts.length ? [{ icon: "words", name: qsTr("Субтитры"), value: spoken, run: () => root.menu = "words" }] : [],
                        root.deck.facts?.even ? [{ icon: "tone", name: qsTr("Ровная громкость"), value: root.deck.even ? qsTr("Вкл") : qsTr("Выкл"), run: () => root.deck.level_(!root.deck.even) }] : [],
                        [{ icon: "skip", name: qsTr("Пропуск рекламы"), value: Kino.skips ? qsTr("Сам") : qsTr("По кнопке"), run: () => Kino.choose("skips", !Kino.skips) }])
                : root.menu === "quality" ? [upward(qsTr("Качество")), { icon: root.deck.wish ? "" : "check", name: qsTr("Авто"), value: qsTr("по окну и сети"), run: () => { root.deck.choose(0); root.menu = "" } }].concat(root.deck.levels.map(one => ({ icon: one.level === root.deck.wish ? "check" : "", name: names[one.level] ?? one.level + "p", value: one.fps > 40 ? one.fps + qsTr(" к/с") : "", run: () => { root.deck.choose(one.level); root.menu = "" } })))
                : root.menu === "speed" ? [upward(qsTr("Скорость"))].concat(Sums.SPEEDS.map(one => ({ icon: one === root.deck.rate ? "check" : "", name: one === 1 ? qsTr("Обычная") : one + "×", value: "", run: () => { root.deck.rate = one; root.menu = "" } })))
                : root.menu === "voice" ? [upward(qsTr("Озвучка"))].concat(root.deck.voices.map((one, n) => ({ one: one, at: one.original ? -2 : one.language?.startsWith(Ui.language) ? -1 : n })).sort((a, b) => a.at - b.at).map(each => each.one).map(one => ({ icon: one.id === root.deck.voice ? "check" : "", name: lang(one.language), value: one.original ? qsTr("оригинал") : one.made ? qsTr("сделана машиной") : "", run: () => { root.deck.speakAs(one.id); root.menu = "" } })))
                : root.menu === "words" ? [upward(qsTr("Субтитры")), { icon: root.deck.cueFor ? "" : "check", name: qsTr("Выключить"), value: "", run: () => { root.deck.speak(""); root.menu = "" } }]
                    .concat(root.deck.texts.some(one => one.code.split("-")[0] === Ui.language) ? [] : [{ icon: root.deck.cueFor === Ui.language ? "check" : "globe", name: { "en": "English", "es": "Español" }[Ui.language] ?? "Русский", value: qsTr("перевод"), run: () => { const one = root.deck.texts.find(one => !one.made && /^en/.test(one.code)) ?? root.deck.texts.find(one => !one.made) ?? root.deck.texts[0]; root.deck.speak(one.code, Ui.language); root.menu = "" } }],
                        Sums.languages(root.deck.texts).map(one => ({ icon: root.deck.cueFor === one.code + ">" ? "check" : "", name: lang(one.code), value: one.made ? qsTr("распознаны") : "", run: () => { root.deck.speak(one.code, ""); root.menu = "" } })),
                        [{ icon: "note", name: qsTr("Размер букв"), value: Math.round(look.size * 100) + " %", run: () => { look.size = look.size >= 1.5 ? 0.75 : look.size + 0.25; Store.set("kinoWordSize", look.size) } }]) : []
            MouseArea { anchors.fill: parent; hoverEnabled: true; onPositionChanged: root.stir(); onWheel: event => event.accepted = true }
            ListView {
                id: choices
                x: 8; y: 8; width: parent.width - 16; height: parent.height - 16; model: box.list; clip: true; boundsBehavior: Flickable.StopAtBounds; interactive: contentHeight > height + 1
                ScrollBar.vertical: Scroll {}
                delegate: Item {
                    id: row
                    required property var modelData
                    width: choices.width; height: 38
                    Gem { anchors.fill: parent; radius: 12; body: 0; hand: hand; press: tap; ink: "#ffffff"; light: 0 }
                    Icon { visible: !!row.modelData.icon; x: 10; anchors.verticalCenter: parent.verticalCenter; name: row.modelData.icon || "check"; ink: "white"; side: 18 }
                    Text { x: 38; width: parent.width - 50 - worth.implicitWidth; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: row.modelData.name; color: "white"; font.pixelSize: 14; textFormat: Text.PlainText }
                    Text { id: worth; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; text: row.modelData.value; color: "#a8ffffff"; font.pixelSize: 13; textFormat: Text.PlainText }
                    HoverHandler { id: hand; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: tap; onTapped: row.modelData.run() }
                }
            }
        }
    }
    // Advertising inside the film, marked by its viewers.
    Rectangle {
        id: skip
        readonly property bool on: !!root.deck.ad && !Kino.skips && !root.menu
        anchors.right: parent.right; anchors.rightMargin: on ? 24 : -20; y: root.height - height - (root.up ? 100 : 30); width: words_.width + 34; height: 44; radius: 20; color: skipOver.hovered ? "#f0ffffff" : "#e0ffffff"; opacity: on ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 200 } } Behavior on anchors.rightMargin { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } } Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        property var last: null
        onOnChanged: if (on) last = root.deck.ad
        Row { id: words_; anchors.centerIn: parent; spacing: 9; Text { anchors.verticalCenter: parent.verticalCenter; text: (skip.last?.own ? qsTr("Пропустить самопиар") : qsTr("Пропустить рекламу")) + " · " + Math.max(1, Math.round((skip.last?.end ?? 0) - root.deck.place)) + qsTr(" с"); color: "#17100f"; font.pixelSize: 14; font.weight: Font.DemiBold } }
        HoverHandler { id: skipOver; cursorShape: Qt.PointingHandCursor }
        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.deck.seek(skip.last.end) }
    }

    // It was skipped by itself: the way back.
    Rectangle {
        id: back_
        readonly property bool on: !!root.deck.missed && !root.menu      // the menu opens over the same corner
        anchors.right: parent.right; anchors.rightMargin: on ? 24 : -20; y: root.height - height - (root.up ? 100 : 30); width: told_.width + again_.width + 34; height: 44; radius: 22; color: "#d9161618"; opacity: on ? 1 : 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 167 } } Behavior on anchors.rightMargin { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } } Behavior on y { NumberAnimation { duration: 167; easing.type: Easing.OutCubic } }
        HoverHandler { onHoveredChanged: root.deck.linger(hovered) }
        Text { id: told_; x: 18; anchors.verticalCenter: parent.verticalCenter; text: qsTr("Реклама пропущена"); color: "white"; font.pixelSize: 14 }
        Rectangle { id: again_; x: told_.x + told_.width + 12; anchors.verticalCenter: parent.verticalCenter; width: way_.implicitWidth + 28; height: 36; radius: 18; color: wayOver.hovered ? "#ffffff" : "#e8ffffff"
            Accessible.role: Accessible.Button; Accessible.name: way_.text; Accessible.onPressAction: root.deck.bring()
            Text { id: way_; anchors.centerIn: parent; text: qsTr("Вернуть"); color: "#17100f"; font.pixelSize: 14; font.weight: Font.Medium }
            HoverHandler { id: wayOver; cursorShape: Qt.PointingHandCursor }
            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.deck.bring() } }
    }

    // ---- Keys come here too
    function words() { if (deck.cueFor) return deck.speak(""); const texts = deck.texts, own = texts.find(one => one.code.startsWith(Ui.language) && !one.made), other = texts.find(one => !one.made && /^en/.test(one.code)) ?? texts.find(one => !one.made) ?? texts[0]; if (own) deck.speak(own.code, ""); else if (other) deck.speak(other.code, other.code.startsWith(Ui.language) ? "" : Ui.language) }
    function stretch() { Kino.wide = !Kino.wide; Store.set("kinoWide", Kino.wide) }
    function float_() { if (hall.filling) full(); Kino.loose = true; Kino.big = false }
    function leave() { if (hall.filling) full(); else if (Kino.wide) stretch(); else Kino.big = false }
}
