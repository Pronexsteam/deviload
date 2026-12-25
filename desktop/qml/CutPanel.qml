import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import "cut.mjs" as Sums
// What can be done to the thing that is chosen: a clip, a sound, the music, or the frame of the whole project.
Item {
    id: root
    readonly property var clip: Cut.clip
    readonly property var look: clip?.look ?? Sums.LOOK
    readonly property var sound: Cut.sound
    readonly property var leaf: Cut.leaf
    readonly property string mode: clip ? "clip" : leaf ? "leaf" : sound ? "sound" : Cut.pickedMusic && Cut.project.music ? "music" : "frame"
    readonly property bool once: Sums.ONCE.includes(look.effect)
    readonly property bool pulse: Sums.PULSES.includes(look.effect)
    readonly property bool first: clip ? Cut.spots.get(clip.id)?.n === 0 : true
    component Head: Text { color: Ui.soft; font.pixelSize: 12; font.weight: Font.Medium }
    // A name, a value and a bar. A double click on the name puts it back.
    component Knob: Item {
        id: knob
        property string label
        property string note
        property real value: 0
        property real usual: 0.5
        signal turned(real part, bool live)
        width: parent?.width ?? 0; height: 40
        Text { text: knob.label; color: Ui.ink; font.pixelSize: 13; TapHandler { onDoubleTapped: knob.turned(knob.usual, false) } }
        Text { anchors.right: parent.right; text: knob.note; color: Ui.soft; font.pixelSize: 12; font.features: { "tnum": 1 } }
        Slide { y: 19; width: parent.width; knob: 4.5; value: knob.value; onDragChanged: if (held) knob.turned(near(drag), true); onMoved: part => { knob.turned(near(part), true); Cut.end() }
            function near(part) { return Math.abs(part - knob.usual) < 0.018 ? knob.usual : part } }
    }
    component Mark: Item {
        id: mark
        property string name
        property string label
        property bool on: false
        signal clicked()
        width: (parent.width - 8) / 2; height: 38
        Accessible.role: Accessible.CheckBox; Accessible.name: label; Accessible.checked: on; Accessible.onPressAction: clicked()
        Gem { anchors.fill: parent; radius: 12; body: 0.8; chosen: mark.on; hand: hand; press: tap }
        Row { anchors.centerIn: parent; spacing: 7; Icon { visible: !!mark.name; anchors.verticalCenter: parent.verticalCenter; name: mark.name; side: 16; ink: mark.on ? "ink" : "soft"; stir: hand.hovered } Text { text: mark.label; color: Ui.ink; font.pixelSize: 13; font.weight: Font.Medium } }
        HoverHandler { id: hand; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: tap; onTapped: mark.clicked() }
    }
    /// What happens in time is seen only when it goes: the clip is played from its beginning.
    function show() { if (!clip) return; Cut.seek(Cut.spots.get(clip.id).at); Cut.play() }
    function part(value, low, high) { return (value - low) / (high - low) }
    function mix(value, low, high) { return Math.round((low + value * (high - low)) * 1000) / 1000 }
    function signed(value) { const n = Math.round(value * 100); return n > 0 ? "+" + n : String(n) }
    function second(text) { const all = String(text).trim().replace(",", ".").split(":").map(Number); return all.length && all.every(one => Number.isFinite(one) && one >= 0) && String(text).trim() ? all.reduce((sum, one) => sum * 60 + one, 0) : NaN }

    Column {
        id: top_
        x: 16; y: 14; width: parent.width - 32; spacing: 10
        Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium
            text: root.mode === "clip" ? Cut.picked.length > 1 ? qsTr("Выбрано клипов: ") + Cut.picked.length : Cut.name(root.clip.key) : root.mode === "leaf" ? Cut.called(root.leaf) : root.mode === "sound" ? Cut.name(root.sound.key) : root.mode === "music" ? Cut.name(Cut.project.music.key) : qsTr("Кадр") }
        Chips { visible: root.mode === "clip"; pad: 22; labels: [qsTr("Вид"), qsTr("Эффект"), qsTr("Звук"), qsTr("Стык")]; at: Cut.tab; onPicked: index => Cut.tab = index }
        Chips { visible: root.mode === "leaf"; labels: [root.leaf?.kind === "text" ? qsTr("Текст") : qsTr("Вид"), qsTr("Движение")]; at: Cut.leafTab; onPicked: index => Cut.leafTab = index }
    }
    Flickable {
        id: page
        x: 16; y: top_.y + top_.height + 14; width: parent.width - 26; height: parent.height - y - 10; clip: true; contentHeight: body.height + 14; boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: Scroll {}
        readonly property string what: root.mode + (root.mode === "clip" ? Cut.tab : root.mode === "leaf" ? Cut.leafTab + root.leaf.kind : "")
        onWhatChanged: { contentY = 0; come.restart() }
        NumberAnimation { id: come; target: body; property: "opacity"; from: 0; to: 1; duration: 200 }
        Column {
            id: body
            width: page.width - 12; spacing: 14
            Loader { width: parent.width; sourceComponent: root.mode === "clip" ? [looks, wonders, sounds, joints][Cut.tab] : root.mode === "leaf" ? Cut.leafTab ? ways : root.leaf.kind === "text" ? letters : pieces : root.mode === "sound" ? piece : root.mode === "music" ? song : frame }
        }
    }
    /// A small frame of the clip, to try the looks on.
    readonly property string glimpse: !clip ? "" : clip.photo ? Cut.address(clip.key) : Cut.shot(clip.key, Math.round((clip.hold ?? clip.start + Math.min(1, (clip.end - clip.start) / 2)) * 4) / 4, false)
    // ---- The look: moods are shown on the clip's own frame
    Component { id: looks; Column { spacing: 14
        Grid {
            id: moods
            width: parent.width; columns: 4; spacing: 7
            Image { id: still; visible: false; source: root.glimpse; autoTransform: true; retainWhileLoading: true }
            Repeater { model: Sums.MOODS
                Item {
                    id: mood
                    required property var modelData
                    readonly property bool on: Math.abs(root.look.brightness - modelData[1]) + Math.abs(root.look.contrast - modelData[2]) + Math.abs(root.look.saturation - modelData[3]) + Math.abs(root.look.warmth - modelData[4]) < 0.01
                    width: (moods.width - 21) / 4; height: width * 0.72 + 18
                    Accessible.role: Accessible.RadioButton; Accessible.name: modelData[0]; Accessible.onPressAction: pick()
                    function pick() { Cut.look({ brightness: modelData[1], contrast: modelData[2], saturation: modelData[3], warmth: modelData[4] }) }
                    scale: tap.pressed ? 0.95 : 1; Behavior on scale { NumberAnimation { duration: 140 } }
                    Rectangle { width: parent.width; height: parent.height - 18; radius: 10; color: "transparent"; border.width: 2; border.color: mood.on ? Ui.key : hand.hovered ? Ui.edge : Ui.wash(0.16); z: 2 }
                    ShaderEffect {
                        x: 2; y: 2; width: parent.width - 4; height: parent.height - 22; visible: still.status === Image.Ready
                        property var src: still
                        property var tiny: still
                        property real fit: 1
                        property size box: Qt.size(width, height)
                        property size film: Qt.size(Math.max(1, still.implicitWidth), Math.max(1, still.implicitHeight))
                        property real turn: 0
                        property real mirror: 0
                        property real brightness: mood.modelData[1]
                        property real contrast: mood.modelData[2]
                        property real saturation: mood.modelData[3]
                        property real warmth: mood.modelData[4]
                        property real shade: 0
                        property real zoom: 1
                        property point shift
                        fragmentShader: "/shaders/shot.frag.qsb"
                    }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; text: mood.modelData[0]; color: mood.on ? Ui.ink : Ui.soft; font.pixelSize: 12 }
                    HoverHandler { id: hand; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: tap; onTapped: mood.pick() }
                } }
        }
        Column { width: parent.width; spacing: 4
            Knob { label: qsTr("Яркость"); note: root.signed(root.look.brightness * 2); value: root.part(root.look.brightness, -0.5, 0.5); onTurned: (at, live) => Cut.look({ brightness: root.mix(at, -0.5, 0.5) }, live) }
            Knob { label: qsTr("Контраст"); note: Math.round(root.look.contrast * 100) + "%"; value: Math.log2(root.look.contrast) / 2 + 0.5; onTurned: (at, live) => Cut.look({ contrast: Math.round(Math.pow(2, (at - 0.5) * 2) * 1000) / 1000 }, live) }
            Knob { label: qsTr("Цвет"); note: Math.round(root.look.saturation * 100) + "%"; usual: 1 / 3; value: root.look.saturation / 3; onTurned: (at, live) => Cut.look({ saturation: root.mix(at, 0, 3) }, live) }
            Knob { label: qsTr("Тепло"); note: root.signed(root.look.warmth); value: root.part(root.look.warmth, -1, 1); onTurned: (at, live) => Cut.look({ warmth: root.mix(at, -1, 1) }, live) }
        }
        Column { visible: !root.stands; width: parent.width; spacing: 8; Head { text: qsTr("Скорость") }
            Flow { width: parent.width; spacing: 6; Repeater { model: Sums.SPEEDS; Pill { required property real modelData; implicitWidth: 60; implicitHeight: 34; label: modelData + "×"; main: root.look.speed === modelData; onClicked: { Cut.look({ speed: modelData }); if (root.clip) Cut.seek(Cut.spots.get(root.clip.id).at) } } } } }
        Row { width: parent.width; spacing: 8
            Mark { name: "turn"; label: root.look.rotate ? root.look.rotate + "°" : qsTr("Повернуть"); on: root.look.rotate > 0; onClicked: Cut.look({ rotate: (root.look.rotate + 90) % 360 }) }
            Mark { name: "flip"; label: qsTr("Отразить"); on: root.look.flip; onClicked: Cut.look({ flip: !root.look.flip }) } }
        // The edges by numbers, for those who know them.
        Column { visible: Cut.picked.length === 1 && !root.stands; width: parent.width; spacing: 8; Head { text: qsTr("Отрезок исходного видео") }
            Row { width: parent.width; spacing: 8
                component Time: Entry { property string edge; property real value: root.clip?.[edge] ?? 0; width: (parent.width - 8) / 2; height: 38; limit: 12
                    onValueChanged: text = Sums.clock(value, true); Component.onCompleted: text = Sums.clock(value, true)
                    onAccepted: { const at = root.second(text), one = root.clip; if (!one || !Number.isFinite(at)) { text = Sums.clock(value, true); return } const part = Sums.trimmed(one, edge, at, Cut.reach(one)); Cut.change({ clips: Cut.project.clips.map(it => it.id === one.id ? Object.assign({}, it, part) : it) }); text = Sums.clock(value, true) } }
                Time { edge: "start" } Time { edge: "end" } } }
    } }
    readonly property bool stands: !!clip && (clip.photo === true || clip.hold !== undefined)
    component Small: Mark { width: (parent.width - 8 * ((parent.columns ?? 3) - 1)) / (parent.columns ?? 3); height: 34 }
    Component { id: wonders; Column { id: wonders_; spacing: 14
        property int heap: Math.max(0, Sums.HEAPS.findIndex(one => one[0] === Sums.EFFECTS.find(two => two[0] === root.look.effect)?.[2]))
        Chips { pad: 14; labels: Sums.HEAPS.map(one => one[1]); at: wonders_.heap; onPicked: index => wonders_.heap = index }
        Grid {
            id: fx
            width: parent.width; columns: 4; spacing: 7
            Image { id: glimpse_; visible: false; source: root.glimpse; autoTransform: true; retainWhileLoading: true; sourceSize.height: 160 }
            Repeater { model: Sums.EFFECTS.filter(one => !one[2] || one[2] === Sums.HEAPS[wonders_.heap][0])
                Item {
                    id: wonder
                    required property var modelData
                    required property int index
                    readonly property bool on: root.look.effect === modelData[0]
                    readonly property real calm: Sums.PULSES.includes(modelData[0]) ? 0.07 : 0.62
                    property real t: calm
                    width: (fx.width - 21) / 4; height: width * 0.72 + 18
                    Accessible.role: Accessible.RadioButton; Accessible.name: modelData[1]; Accessible.onPressAction: Cut.look({ effect: modelData[0] })
                    scale: press_.pressed ? 0.95 : 1; Behavior on scale { NumberAnimation { duration: 140 } }
                    Rectangle { width: parent.width; height: parent.height - 18; radius: 10; color: "transparent"; border.width: 2; border.color: wonder.on ? Ui.key : over_.hovered ? Ui.edge : Ui.wash(0.16); z: 2 }
                    CutShot { x: 2; y: 2; width: parent.width - 4; height: parent.height - 22; visible: false; id: tried; film: glimpse_; shape: Qt.size(Math.max(1, glimpse_.implicitWidth), Math.max(1, glimpse_.implicitHeight)); fit: "fill"; time: wonder.t; inside: wonder.t; lasts: 100
                        look: Object.assign({}, root.look, { effect: wonder.modelData[0], force: 0.75, onBeat: false, move: "none", zoom: 1, panX: 0, panY: 0, fadeIn: false, fadeOut: false }) }
                    ShaderEffect { anchors.fill: tried; visible: glimpse_.status === Image.Ready; property var source: tried.paper }
                    // It moves only under the pointer.
                    NumberAnimation { target: wonder; property: "t"; from: 0; to: 6; duration: 6000; loops: Animation.Infinite; running: over_.hovered && wonder.index > 0; onStopped: wonder.t = wonder.calm }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; width: parent.width + 4; horizontalAlignment: Text.AlignHCenter; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 10; text: wonder.modelData[1]; color: wonder.on ? Ui.ink : Ui.soft; font.pixelSize: 12 }
                    HoverHandler { id: over_; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: press_; onTapped: { Cut.look({ effect: wonder.modelData[0] }); if (root.once || root.pulse) root.show() } }
                } }
        }
        Column { visible: root.look.effect !== "none"; width: parent.width; spacing: 10
            Knob { label: root.look.effect === "mirror" ? qsTr("Где излом") : root.once ? qsTr("Сколько длится") : qsTr("Сила"); note: root.once ? (0.45 + root.look.force * 1.55).toFixed(1) + qsTr(" с") : Math.round(root.look.force * 100) + "%"; value: root.look.force; onTurned: (at, live) => Cut.look({ force: Math.round(at * 100) / 100 }, live) }
            Mark { visible: root.look.effect !== "mirror" && !root.once && !root.pulse; width: parent.width; name: "bolt"; label: qsTr("Только на ударах музыки"); on: root.look.onBeat; onClicked: Cut.look({ onBeat: !root.look.onBeat }) }
            Text { visible: !Cut.beats.length && (root.pulse || root.look.onBeat && !root.once); width: parent.width; wrapMode: Text.Wrap; lineHeight: 1.2; text: qsTr("Добавьте музыку, и картинка пойдёт под её удары. Пока удар раз в секунду."); color: Ui.soft; font.pixelSize: 12 } }
        Column { width: parent.width; spacing: 8; Head { text: qsTr("Камера") }
            Grid { width: parent.width; columns: 4; spacing: 8; Repeater { model: Sums.MOVES; Small { required property var modelData; label: modelData[1]; on: root.look.move === modelData[0]; onClicked: { Cut.look({ move: modelData[0] }); if (modelData[0] !== "none") root.show() } } } } }
        Column { width: parent.width; spacing: 4
            Knob { label: qsTr("Приблизить"); note: Math.round(root.look.zoom * 100) + "%"; usual: 0; value: Math.log2(root.look.zoom) / 2; onTurned: (at, live) => Cut.look({ zoom: Math.round(Math.pow(2, at * 2) * 1000) / 1000 }, live) }
            Knob { visible: root.look.zoom > 1.001 || root.look.panX !== 0; label: qsTr("Влево и вправо"); note: root.signed(root.look.panX * 2); value: root.look.panX + 0.5; onTurned: (at, live) => Cut.look({ panX: Math.round((at - 0.5) * 1000) / 1000 }, live) }
            Knob { visible: root.look.zoom > 1.001 || root.look.panY !== 0; label: qsTr("Вверх и вниз"); note: root.signed(-root.look.panY * 2); value: 0.5 - root.look.panY; onTurned: (at, live) => Cut.look({ panY: Math.round((0.5 - at) * 1000) / 1000 }, live) } }
        Mark { visible: Cut.project.clips.length > 1; width: parent.width; name: "wand"; label: qsTr("Так на всех клипах"); onClicked: { const look = root.look, part = { effect: look.effect, force: look.force, onBeat: look.onBeat, move: look.move }; Cut.change({ clips: Cut.project.clips.map(one => Object.assign({}, one, { look: Object.assign({}, one.look, part) })) }); Music.said(qsTr("Эффект и камера стоят на всех клипах")) } }
    } }
    component Fades: Row { property bool a; property bool b; signal picked(var part); width: parent.width; spacing: 8
        Mark { label: qsTr("Плавно в начале"); on: parent.a; onClicked: parent.picked({ fadeIn: !parent.a }) }
        Mark { label: qsTr("Плавно в конце"); on: parent.b; onClicked: parent.picked({ fadeOut: !parent.b }) } }
    Component { id: sounds; Column { spacing: 14
        Knob { label: qsTr("Громкость"); note: Math.round(root.look.volume * 100) + "%"; usual: 0.5; value: root.look.volume / 2; onTurned: (at, live) => Cut.look({ volume: root.mix(at, 0, 2) }, live) }
        Text { visible: root.look.volume > 1; width: parent.width; wrapMode: Text.Wrap; text: qsTr("Усиление выше 100% слышно в сохранённом видео"); color: Ui.soft; font.pixelSize: 12 }
        Fades { a: root.look.fadeIn; b: root.look.fadeOut; onPicked: part => Cut.look(part) }
        Text { width: parent.width; wrapMode: Text.Wrap; text: qsTr("Картинка появляется из темноты вместе со звуком"); color: Ui.soft; font.pixelSize: 12 }
        Mark { width: parent.width; name: "mic"; label: qsTr("Чистый голос"); on: root.look.clean; onClicked: Cut.look({ clean: !root.look.clean }) }
        Text { visible: root.look.clean; width: parent.width; wrapMode: Text.Wrap; lineHeight: 1.2; text: qsTr("Уберёт шум и гул, выровняет речь. Слышно в сохранённом видео."); color: Ui.soft; font.pixelSize: 12 }
        Mark { width: parent.width; name: "wave"; label: qsTr("Отделить звук от видео"); onClicked: Cut.detach() }
        Mark { width: parent.width; name: "ear"; label: qsTr("Вырезать паузы в речи"); onClicked: Cut.hush() }
    } }
    // ---- Words over the film
    Component { id: letters; Column { spacing: 14
        Item { width: parent.width; height: Math.max(64, Math.min(140, said.implicitHeight + 4))
            Gem { anchors.fill: parent; radius: 14; body: 0.7 }
            Flickable { id: roll; anchors.fill: parent; anchors.margins: 2; clip: true; contentHeight: said.implicitHeight; boundsBehavior: Flickable.StopAtBounds
                TextArea.flickable: TextArea { id: said; readonly property string now: root.leaf?.words ?? ""; wrapMode: TextArea.Wrap; textFormat: TextEdit.PlainText; color: Ui.ink; placeholderText: qsTr("Напишите что-нибудь"); placeholderTextColor: Ui.soft; font.pixelSize: 14; selectByMouse: true; selectionColor: Ui.key; selectedTextColor: Ui.overKey; leftPadding: 14; rightPadding: 14; topPadding: 11; bottomPadding: 11; background: null
                    property string mine: Cut.pickedLayer
                    Component.onCompleted: { text = now; if (text === qsTr("Ваш текст")) { forceActiveFocus(); selectAll() } }
                    onNowChanged: if (text !== now) text = now
                    onTextChanged: { if (text === now || mine !== Cut.pickedLayer || !root.leaf) return; if (text.length > 300) { text = text.slice(0, 300); cursorPosition = 300; return } Cut.tuneLayer({ words: text }, true); Cut.typed() }
                    onActiveFocusChanged: if (!activeFocus) Cut.end()
                    Keys.onEscapePressed: root.forceActiveFocus() } } }
        Connections { target: Cut; function onPickedLayerChanged() { said.mine = Cut.pickedLayer; if (said.text !== said.now) said.text = said.now } }
        CutStyles { width: parent.width; columns: 4; at: root.leaf?.style ?? ""; ink: root.leaf?.ink ?? ""; font: root.leaf?.font ?? ""; onPicked: id => Cut.tuneLayer({ style: id }) }
        Column { width: parent.width; spacing: 8; Head { text: qsTr("Цвет") }
            Flow { width: parent.width; spacing: 6
                Repeater { model: Sums.INKS; Item { id: paint; required property string modelData; readonly property bool on: (root.leaf?.ink ?? "") === modelData; width: 26; height: 26
                    Accessible.role: Accessible.RadioButton; Accessible.name: modelData || qsTr("Как в стиле"); Accessible.onPressAction: Cut.tuneLayer({ ink: modelData })
                    Rectangle { anchors.fill: parent; radius: 13; color: "transparent"; border.width: 2; border.color: paint.on ? Ui.ink : "transparent" }
                    Rectangle { anchors.centerIn: parent; width: 18; height: 18; radius: 9; color: paint.modelData || "transparent"; border.color: Ui.wash(0.4); border.width: 1; scale: dab.hovered ? 1.12 : 1; Behavior on scale { NumberAnimation { duration: 120 } } Icon { visible: !paint.modelData; anchors.centerIn: parent; name: "close"; side: 12; ink: "soft" } }
                    HoverHandler { id: dab; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: Cut.tuneLayer({ ink: paint.modelData }) } } } } }
        Column { width: parent.width; spacing: 4
            Knob { label: qsTr("Размер"); note: Math.round((root.leaf?.size ?? 1) * 100) + "%"; value: root.part(Math.log2(root.leaf?.size ?? 1), -2, 2); onTurned: (at, live) => Cut.tuneLayer({ size: Math.round(Math.pow(2, root.mix(at, -2, 2)) * 1000) / 1000 }, live) }
            Turns {} }
        Column { width: parent.width; spacing: 8; Head { text: qsTr("Шрифт") }
            Flow { width: parent.width; spacing: 6; Repeater { model: root.faces; Item { id: type; required property string modelData; readonly property bool on: (root.leaf?.font || "Onest") === modelData; width: name_.implicitWidth + 24; height: 34
                Accessible.role: Accessible.RadioButton; Accessible.name: modelData; Accessible.onPressAction: Cut.tuneLayer({ font: modelData })
                Gem { anchors.fill: parent; radius: 12; body: 0.8; chosen: type.on; hand: hand_; press: tap_ }
                Text { id: name_; anchors.centerIn: parent; text: type.modelData; font.family: type.modelData; font.pixelSize: 13; color: Ui.ink }
                HoverHandler { id: hand_; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: tap_; onTapped: Cut.tuneLayer({ font: type.modelData === "Onest" ? "" : type.modelData }) } } } } }
        Column { visible: (root.leaf?.words ?? "").includes("\n") || (root.leaf?.words.length ?? 0) > 20; width: parent.width; spacing: 8; Head { text: qsTr("Строки") } Chips { labels: [qsTr("Слева"), qsTr("По центру"), qsTr("Справа")]; at: root.leaf?.align ?? 1; onPicked: index => Cut.tuneLayer({ align: index }) } }
        Places {}
    } }
    readonly property var faces: { const all = Qt.fontFamilies(); return Sums.FONTS.filter(one => one === "Onest" || all.includes(one)) }
    component Turns: Column { width: parent?.width ?? 0; spacing: 4
        Knob { label: qsTr("Поворот"); note: Math.round(root.leaf?.turn ?? 0) + "°"; value: root.part(root.leaf?.turn ?? 0, -180, 180); onTurned: (at, live) => Cut.tuneLayer({ turn: Math.round(root.mix(at, -180, 180)) }, live) }
        Knob { label: qsTr("Плотность"); note: Math.round((root.leaf?.alpha ?? 1) * 100) + "%"; usual: 1; value: root.leaf?.alpha ?? 1; onTurned: (at, live) => Cut.tuneLayer({ alpha: Math.round(at * 100) / 100 }, live) } }
    component Places: Column { width: parent?.width ?? 0; spacing: 8
        Row { width: parent.width; spacing: 8; Mark { name: "front"; label: qsTr("Выше"); onClicked: Cut.raise(1) } Mark { name: "under"; label: qsTr("Ниже"); onClicked: Cut.raise(-1) } }
        Mark { width: parent.width; name: "clock"; label: qsTr("На всё видео"); onClicked: { const one = root.leaf; Cut.tuneLayer(one.kind === "video" ? { at: 0, lasts: Math.min(Cut.lasts, (Cut.infos[one.key]?.duration ?? one.lasts) - one.start) } : { at: 0, lasts: Cut.lasts }) } }
        Mark { width: parent.width; name: "trash"; label: qsTr("Убрать слой"); onClicked: Cut.remove() } }
    // ---- A photo or a video over the film
    Component { id: pieces; Column { spacing: 14
        Column { width: parent.width; spacing: 4
            Knob { label: qsTr("Размер"); note: Math.round((root.leaf?.size ?? 1) * 100) + "%"; value: root.part(Math.log2(Math.max(0.07, root.leaf?.size ?? 1)), -3.8, 1.8); usual: root.part(0, -3.8, 1.8); onTurned: (at, live) => Cut.tuneLayer({ size: Math.round(Math.pow(2, root.mix(at, -3.8, 1.8)) * 1000) / 1000 }, live) }
            Knob { label: qsTr("Скругление"); note: Math.round((root.leaf?.round ?? 0) * 200) + "%"; usual: 0.12; value: (root.leaf?.round ?? 0) * 2; onTurned: (at, live) => Cut.tuneLayer({ round: Math.round(at * 500) / 1000 }, live) }
            Turns {}
            Knob { visible: root.leaf?.kind === "video" && Cut.infos[root.leaf?.key]?.audio !== false; label: qsTr("Громкость"); note: Math.round((root.leaf?.volume ?? 1) * 100) + "%"; value: (root.leaf?.volume ?? 1) / 2; onTurned: (at, live) => Cut.tuneLayer({ volume: root.mix(at, 0, 2) }, live) } }
        Row { width: parent.width; spacing: 8
            Mark { name: "flip"; label: qsTr("Отразить"); on: root.leaf?.flip ?? false; onClicked: Cut.tuneLayer({ flip: !root.leaf.flip }) }
            Mark { name: "grow"; label: qsTr("Во весь кадр"); onClicked: Cut.tuneLayer({ x: 0.5, y: 0.5, size: 1, turn: 0, round: 0 }) } }
        Column { width: parent.width; spacing: 10
            Mark { width: parent.width; name: "wand"; label: qsTr("Убрать фон одного цвета"); on: root.leaf?.keyed ?? false; onClicked: Cut.tuneLayer({ keyed: !root.leaf.keyed }) }
            Row { visible: root.leaf?.keyed ?? false; spacing: 8
                Repeater { model: ["#00c040", "#0a40ff", "#ffffff", "#000000", "#ff2020"]; Rectangle { id: wall; required property string modelData; width: 30; height: 30; radius: 15; color: modelData; border.width: 2; border.color: root.leaf?.tone === modelData ? Ui.ink : Ui.wash(0.25); HoverHandler { cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: Cut.tuneLayer({ tone: wall.modelData }) } } } }
            Knob { visible: root.leaf?.keyed ?? false; label: qsTr("Сколько убрать"); note: Math.round((root.leaf?.reach ?? 0.4) * 100) + "%"; usual: 0.4; value: root.leaf?.reach ?? 0.4; onTurned: (at, live) => Cut.tuneLayer({ reach: Math.round(at * 100) / 100 }, live) } }
        Places {}
    } }
    // ---- How a layer comes, stands and goes
    Component { id: ways; Column { id: ways_; spacing: 14
        readonly property bool text: root.leaf?.kind === "text"
        function show(from) { const one = root.leaf; if (!one) return; Cut.seek(from ? Math.max(one.at, one.at + one.lasts - 1.1) : one.at); Cut.play(); watch.till = from ? one.at + one.lasts : Math.min(one.at + one.lasts, one.at + 1.6); watch.id = one.id; watch.running = true }
        // It is played once to be seen, and the head comes back to where the layer is.
        Timer { id: watch; property real till; property string id; interval: 40; repeat: true; onTriggered: if (!Cut.playing || Cut.pickedLayer !== id) stop(); else if (Cut.head >= till) { stop(); Cut.rest(); const one = Cut.boards.get(id); if (one) Cut.seek(one.at + one.lasts * 0.5) } }
        Column { width: parent.width; spacing: 8; Head { text: qsTr("Как появляется") }
            Grid { width: parent.width; columns: 3; spacing: 8; Repeater { model: Sums.COMINGS.slice(0, ways_.text ? 12 : 10); Small { required property var modelData; label: modelData[1]; on: root.leaf?.come === modelData[0]; onClicked: { Cut.tuneLayer({ come: modelData[0] }); if (modelData[0] !== "none") ways_.show(false) } } } } }
        Column { width: parent.width; spacing: 8; Head { text: qsTr("Пока стоит") }
            Grid { width: parent.width; columns: 3; spacing: 8; Repeater { model: Sums.LOOPS; Small { required property var modelData; label: modelData[1]; on: root.leaf?.loop === modelData[0]; onClicked: { Cut.tuneLayer({ loop: modelData[0] }); if (modelData[0] !== "none") ways_.show(false) } } } } }
        Column { width: parent.width; spacing: 8; Head { text: qsTr("Как уходит") }
            Grid { width: parent.width; columns: 3; spacing: 8; Repeater { model: Sums.COMINGS.slice(0, 10); Small { required property var modelData; label: modelData[1]; on: root.leaf?.go === modelData[0]; onClicked: { Cut.tuneLayer({ go: modelData[0] }); if (modelData[0] !== "none") ways_.show(true) } } } } }
    } }
    Component { id: joints; Column { spacing: 14
        Text { visible: root.first; width: parent.width; wrapMode: Text.Wrap; lineHeight: 1.25; text: qsTr("Это первый клип. Переход ставится там, где один клип сменяет другой."); color: Ui.soft; font.pixelSize: 13 }
        Grid { visible: !root.first; width: parent.width; columns: 2; spacing: 8
            Repeater { model: Sums.TRANSITIONS; Mark { required property var modelData; label: modelData[1]; on: root.look.transition === modelData[0]
                onClicked: { Cut.join(root.clip.id, modelData[0]); const spot = Cut.spots.get(root.clip.id); if (modelData[0] !== "none") { Cut.seek(Math.max(0, spot.at - 0.7)); Cut.play() } } } } }
        Knob { visible: !root.first && root.look.transition !== "none"; label: qsTr("Сколько длится"); note: root.look.joint.toFixed(1) + qsTr(" с"); usual: root.part(0.5, 0.2, 1.5); value: root.part(root.look.joint, 0.2, 1.5); onTurned: (at, live) => Cut.look({ joint: Math.round(root.mix(at, 0.2, 1.5) * 10) / 10 }, live) }
        Mark { visible: !root.first && Cut.project.clips.length > 2; width: parent.width; name: "blend"; label: qsTr("Так на всех склейках"); onClicked: { Cut.joinAll(root.look.transition); Music.said(qsTr("Переход стоит на всех склейках")) } }
    } }
    Component { id: piece; Column { spacing: 14
        Knob { label: qsTr("Громкость"); note: Math.round((root.sound?.volume ?? 0) * 100) + "%"; value: (root.sound?.volume ?? 0) / 2; onTurned: (at, live) => Cut.tune({ volume: root.mix(at, 0, 2) }, live) }
        Fades { a: root.sound?.fadeIn ?? false; b: root.sound?.fadeOut ?? false; onPicked: part => Cut.tune(part) }
        Column { width: parent.width; spacing: 8; Head { text: qsTr("Скорость") } Flow { width: parent.width; spacing: 6; Repeater { model: Sums.SPEEDS; Pill { required property real modelData; implicitWidth: 60; implicitHeight: 34; label: modelData + "×"; main: root.sound?.speed === modelData; onClicked: Cut.tune({ speed: modelData }) } } } }
        Mark { width: parent.width; name: "trash"; label: qsTr("Убрать звук"); onClicked: Cut.remove() }
    } }
    Component { id: song; Column { spacing: 14
        Knob { label: qsTr("Громкость"); note: Math.round((Cut.project.music?.volume ?? 0) * 100) + "%"; value: (Cut.project.music?.volume ?? 0) / 2; onTurned: (at, live) => Cut.setMusicPart({ volume: root.mix(at, 0, 2) }, live) }
        Text { width: parent.width; wrapMode: Text.Wrap; lineHeight: 1.25; color: Ui.soft; font.pixelSize: 13; text: Cut.pace > 0 ? qsTr("Около ") + Cut.pace + qsTr(" ударов в минуту. Удары отмечены на дорожке, края клипов к ним прилипают.") : Cut.waves[Cut.project.music?.key] ? qsTr("Ровного ритма в этой музыке не слышно.") : qsTr("Слушаю песню, чтобы найти удары…") }
        Text { width: parent.width; wrapMode: Text.Wrap; lineHeight: 1.25; color: Ui.soft; font.pixelSize: 13; text: qsTr("Начинается с ") + Sums.clock(Cut.project.music?.start ?? 0, true) + qsTr(". Потяните дорожку влево или вправо, чтобы выбрать другое место песни.") }
        Mark { width: parent.width; name: "mic"; label: qsTr("Тише, когда говорят"); on: Cut.project.music?.under ?? false; onClicked: Cut.setMusicPart({ under: !Cut.project.music.under }) }
        Mark { width: parent.width; name: "trash"; label: qsTr("Убрать музыку"); onClicked: Cut.dropMusic() }
    } }
    Component { id: frame; Column { spacing: 14
        Column { width: parent.width; spacing: 8; Head { text: qsTr("Для чего видео") }
            Grid { width: parent.width; columns: 2; spacing: 8
                Repeater { model: [["16:9", "YouTube 16:9"], ["9:16", qsTr("Сторис 9:16")], ["1:1", qsTr("Квадрат 1:1")], ["4:5", qsTr("Лента 4:5")], ["source", qsTr("Как у видео")]]; Mark { required property var modelData; label: modelData[1]; on: Cut.project.canvas === modelData[0]; onClicked: Cut.change({ canvas: modelData[0] }) } } } }
        Column { width: parent.width; spacing: 8; Head { text: qsTr("Если форма не совпала") }
            Chips { labels: [qsTr("Поля"), qsTr("Обрезать"), qsTr("Размыть")]; at: ["fit", "fill", "blur"].indexOf(Cut.project.fit); onPicked: index => Cut.change({ fit: ["fit", "fill", "blur"][index] }) } }
        Column { visible: Cut.project.clips.length > 1; width: parent.width; spacing: 8; Head { text: qsTr("Между всеми клипами") }
            // What stands at every joint, when it is the same at all of them.
            Grid { width: parent.width; columns: 2; spacing: 8; readonly property string same: { const all = Cut.project.clips.slice(1).map(one => one.look.transition ?? "none"); return all.length && all.every(one => one === all[0]) ? all[0] : "" } id: joined
                Repeater { model: Sums.TRANSITIONS.slice(0, 4); Mark { required property var modelData; label: modelData[1]; on: joined.same === modelData[0]; onClicked: Cut.joinAll(modelData[0]) } } } }
        Column { visible: Cut.project.clips.length > 0; width: parent.width; spacing: 8; Head { text: qsTr("Сразу для всего видео") }
            Mark { visible: !Cut.project.music && !!Music.song; width: parent.width; name: "note"; label: qsTr("Песня из плеера под видео"); onClicked: Cut.takeSong(Music.song) }
            Mark { visible: Cut.project.clips.length > 1; width: parent.width; name: "theme"; label: qsTr("Вид и звук всех клипов"); onClicked: { Cut.picked = Cut.project.clips.map(one => one.id); Cut.tab = 0 } } }
        Text { visible: Cut.project.clips.length < 2; width: parent.width; wrapMode: Text.Wrap; lineHeight: 1.3; color: Ui.soft; font.pixelSize: 13; text: qsTr("Нажмите на клип, звук или музыку внизу, и здесь появятся их настройки.") }
    } }
}
