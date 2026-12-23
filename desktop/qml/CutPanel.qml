import QtQuick
import QtQuick.Controls.Basic
import "cut.mjs" as Sums
// What can be done to the thing that is chosen: a clip, a sound, the music, or the frame of the whole project.
Item {
    id: root
    readonly property var clip: Cut.clip
    readonly property var look: clip?.look ?? Sums.LOOK
    readonly property var sound: Cut.sound
    readonly property string mode: clip ? "clip" : sound ? "sound" : Cut.pickedMusic && Cut.project.music ? "music" : "frame"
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
    function part(value, low, high) { return (value - low) / (high - low) }
    function mix(value, low, high) { return Math.round((low + value * (high - low)) * 1000) / 1000 }
    function signed(value) { const n = Math.round(value * 100); return n > 0 ? "+" + n : String(n) }
    function second(text) { const all = String(text).trim().replace(",", ".").split(":").map(Number); return all.length && all.every(one => Number.isFinite(one) && one >= 0) && String(text).trim() ? all.reduce((sum, one) => sum * 60 + one, 0) : NaN }

    Column {
        id: top_
        x: 16; y: 14; width: parent.width - 32; spacing: 10
        Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium
            text: root.mode === "clip" ? Cut.picked.length > 1 ? qsTr("Выбрано клипов: ") + Cut.picked.length : Cut.name(root.clip.key) : root.mode === "sound" ? Cut.name(root.sound.key) : root.mode === "music" ? Cut.name(Cut.project.music.key) : qsTr("Кадр") }
        Chips { visible: root.mode === "clip"; labels: [qsTr("Вид"), qsTr("Звук"), qsTr("Текст"), qsTr("Переход")]; at: Cut.tab; onPicked: index => Cut.tab = index }
    }
    Flickable {
        id: page
        x: 16; y: top_.y + top_.height + 14; width: parent.width - 26; height: parent.height - y - 10; clip: true; contentHeight: body.height + 14; boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: Scroll {}
        readonly property string what: root.mode + (root.mode === "clip" ? Cut.tab : "")
        onWhatChanged: { contentY = 0; come.restart() }
        NumberAnimation { id: come; target: body; property: "opacity"; from: 0; to: 1; duration: 200 }
        Column {
            id: body
            width: page.width - 12; spacing: 14
            Loader { width: parent.width; sourceComponent: root.mode === "clip" ? [looks, sounds, words, joints][Cut.tab] : root.mode === "sound" ? piece : root.mode === "music" ? song : frame }
        }
    }
    // ---- The look: moods are shown on the clip's own frame
    Component { id: looks; Column { spacing: 14
        Grid {
            id: moods
            width: parent.width; columns: 4; spacing: 7
            Image { id: still; visible: false; source: root.clip ? Cut.shot(root.clip.key, Math.round((root.clip.start + Math.min(1, (root.clip.end - root.clip.start) / 2)) * 4) / 4, false) : ""; retainWhileLoading: true }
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
        Column { width: parent.width; spacing: 8; Head { text: qsTr("Скорость") }
            Flow { width: parent.width; spacing: 6; Repeater { model: Sums.SPEEDS; Pill { required property real modelData; implicitWidth: 60; implicitHeight: 34; label: modelData + "×"; main: root.look.speed === modelData; onClicked: { Cut.look({ speed: modelData }); if (root.clip) Cut.seek(Cut.spots.get(root.clip.id).at) } } } } }
        Row { width: parent.width; spacing: 8
            Mark { name: "turn"; label: root.look.rotate ? root.look.rotate + "°" : qsTr("Повернуть"); on: root.look.rotate > 0; onClicked: Cut.look({ rotate: (root.look.rotate + 90) % 360 }) }
            Mark { name: "flip"; label: qsTr("Отразить"); on: root.look.flip; onClicked: Cut.look({ flip: !root.look.flip }) } }
        // The edges by numbers, for those who know them.
        Column { visible: Cut.picked.length === 1; width: parent.width; spacing: 8; Head { text: qsTr("Отрезок исходного видео") }
            Row { width: parent.width; spacing: 8
                component Time: Entry { property string edge; property real value: root.clip?.[edge] ?? 0; width: (parent.width - 8) / 2; height: 38; limit: 12
                    onValueChanged: text = Sums.clock(value, true); Component.onCompleted: text = Sums.clock(value, true)
                    onAccepted: { const at = root.second(text), one = root.clip; if (!one || !Number.isFinite(at)) { text = Sums.clock(value, true); return } const part = Sums.trimmed(one, edge, at, Cut.infos[one.key]?.duration ?? one.end); Cut.change({ clips: Cut.project.clips.map(it => it.id === one.id ? Object.assign({}, it, part) : it) }); text = Sums.clock(value, true) } }
                Time { edge: "start" } Time { edge: "end" } } }
    } }
    component Fades: Row { property bool a; property bool b; signal picked(var part); width: parent.width; spacing: 8
        Mark { label: qsTr("Плавно в начале"); on: parent.a; onClicked: parent.picked({ fadeIn: !parent.a }) }
        Mark { label: qsTr("Плавно в конце"); on: parent.b; onClicked: parent.picked({ fadeOut: !parent.b }) } }
    Component { id: sounds; Column { spacing: 14
        Knob { label: qsTr("Громкость"); note: Math.round(root.look.volume * 100) + "%"; usual: 0.5; value: root.look.volume / 2; onTurned: (at, live) => Cut.look({ volume: root.mix(at, 0, 2) }, live) }
        Text { visible: root.look.volume > 1; width: parent.width; wrapMode: Text.Wrap; text: qsTr("Усиление выше 100% слышно в сохранённом видео"); color: Ui.soft; font.pixelSize: 12 }
        Fades { a: root.look.fadeIn; b: root.look.fadeOut; onPicked: part => Cut.look(part) }
        Text { width: parent.width; wrapMode: Text.Wrap; text: qsTr("Картинка появляется из темноты вместе со звуком"); color: Ui.soft; font.pixelSize: 12 }
        Mark { width: parent.width; name: "wave"; label: qsTr("Отделить звук от видео"); onClicked: Cut.detach() }
        Mark { width: parent.width; name: "ear"; label: qsTr("Вырезать паузы в речи"); onClicked: Cut.hush() }
    } }
    Component { id: words; Column { spacing: 14
        Entry { id: said; width: parent.width; hint: qsTr("Надпись на клипе"); limit: 120; readonly property string now: root.look.caption; Component.onCompleted: text = now; onNowChanged: if (text !== now) text = now; onTyped: value => { Cut.look({ caption: value }, true); Cut.typed() } onAccepted: Cut.end(); Component.onDestruction: Cut.end() }
        Column { width: parent.width; spacing: 8; Head { text: qsTr("Где стоит") } Chips { labels: [qsTr("Сверху"), qsTr("В центре"), qsTr("Снизу")]; at: ["top", "center", "bottom"].indexOf(root.look.captionPosition); onPicked: index => Cut.look({ captionPosition: ["top", "center", "bottom"][index] }) } }
        Column { width: parent.width; spacing: 8; Head { text: qsTr("Как выглядит") } Chips { labels: [qsTr("С обводкой"), qsTr("На плашке")]; at: root.look.captionStyle === "box" ? 1 : 0; onPicked: index => Cut.look({ captionStyle: index ? "box" : "outline" }) } }
        Knob { label: qsTr("Размер"); note: Math.round(root.look.captionSize * 100) + "%"; usual: 1 / 3; value: root.part(root.look.captionSize, 0.5, 2); onTurned: (at, live) => Cut.look({ captionSize: root.mix(at, 0.5, 2) }, live) }
    } }
    Component { id: joints; Column { spacing: 14
        Text { visible: root.first; width: parent.width; wrapMode: Text.Wrap; lineHeight: 1.25; text: qsTr("Это первый клип. Переход ставится там, где один клип сменяет другой."); color: Ui.soft; font.pixelSize: 13 }
        Grid { visible: !root.first; width: parent.width; columns: 2; spacing: 8
            Repeater { model: Sums.TRANSITIONS; Mark { required property var modelData; label: modelData[1]; on: root.look.transition === modelData[0]
                onClicked: { Cut.join(root.clip.id, modelData[0]); const spot = Cut.spots.get(root.clip.id); if (modelData[0] !== "none") { Cut.seek(Math.max(0, spot.at - 0.7)); Cut.play() } } } } }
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
