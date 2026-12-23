import QtQuick
import QtQuick.Effects
import "story.mjs" as Story
// One story, 540 by 960. Everything on it is placed by "t", its own second, so it can be stopped, seen again or kept as a picture.
Item {
    id: face
    required property var slide
    required property int number
    required property int count
    property real t: 0
    property real clock: 0            // of the ground, never stops
    property real beat: 0
    property real near: 1             // 1 in the middle, 0 at the side
    property point lean: Qt.point(0, 0)
    property bool clean: false        // for a picture: no bars, no round corners
    property int days: 7
    width: 540; height: 960
    // Each story has a pair of its own, so the week is colourful whatever was heard; the artist and the song wear their cover.
    readonly property var wild: ({ intro: ["#ff3d6e", "#7b2cff"], minutes: ["#19a8ff", "#6a35ff"], artist: ["#ff7a1f", "#ff2e63"], song: ["#ff2e63", "#ff8a1f"], songs: ["#ff4fc4", "#6a3dff"], hour: ["#ff9a3d", "#ff4a5d"], day: ["#ff6a1f", "#ff2263"], fresh: ["#1fd6a0", "#0a7cff"], missed: ["#7f9cd8", "#4a5a90"], summary: ["#a03cff", "#ff3d8e"] })[slide.kind]
    property var dyes: null
    property color a: dyes ? dyes[0] : wild[0]
    property color b: dyes ? dyes[1] : wild[1]
    Behavior on a { ColorAnimation { duration: 500 } } Behavior on b { ColorAnimation { duration: 500 } }
    Component.onCompleted: if (slide.image && (slide.kind === "artist" || slide.kind === "song")) Tint.of(Music.picture(slide.image, 120), found => { if (face && found?.length > 1 && Qt.color(String(found[0])).hslSaturation > 0.14) face.dyes = pair(Qt.color(String(found[0])), Qt.color(String(found[1]))) })
    // Two hues that stand far apart mix into mud: then the second is a neighbour of the first. Dark yellow is mud too, so it becomes gold.
    function pair(first, second) {
        const h = Math.max(0, first.hslHue), k = Math.max(0, second.hslHue), far = Math.min(Math.abs(h - k), 1 - Math.abs(h - k)), other = second.hslSaturation > 0.16 && far > 0.05 && far < 0.24 ? k : (h + (h > 0.12 && h < 0.45 ? 0.13 : 0.90)) % 1
        const pure = (hue, light) => { if (hue > 0.12 && hue < 0.2) hue = 0.115; return Qt.hsla(hue, 0.86, hue > 0.08 && hue < 0.5 ? light - 0.06 : light, 1) }
        return [pure(h, 0.58), pure(other, 0.50)]
    }
    function at(from, length) { return Story.ease(t, from, length) }
    function leap(from, length) { return Story.pop(t, from, length) }
    function big(n) { return String(n).replace(/\B(?=(\d{3})+$)/g, " ") }
    function span() { const l = Qt.locale(), a = new Date(slide.from), b = new Date(slide.to), same = a.getMonth() === b.getMonth(); return a.toLocaleDateString(l, same ? "d" : "d MMMM") + " – " + b.toLocaleDateString(l, "d MMMM") }

    ShaderEffect {
        anchors.fill: parent
        property real time: face.clock + face.number * 13
        property real beat: face.beat
        property real look: face.slide.look
        property real part: Math.min(1, face.t / face.slide.seconds)
        property real radius: face.clean ? 0 : 34
        property real sun: face.slide.peak === undefined ? 0 : -Math.cos(face.slide.peak / 24 * 2 * Math.PI)
        property size box: Qt.size(width, height)
        property point lean: face.lean
        property color a: face.a
        property color b: face.b
        fragmentShader: "/shaders/story.frag.qsb"
    }
    // Words that rise from behind a line.
    component Rise: Item {
        id: rise
        property string text
        property real from: 0
        property real size: 40
        property color color: "#ffffff"
        property int weight: Font.Bold
        property int lines: 2
        readonly property real part: face.at(from, 0.75)
        width: 460; height: said.height; clip: part < 1
        Text { id: said; width: parent.width; y: (1 - rise.part) * height; opacity: Math.min(1, rise.part * 1.6); horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; maximumLineCount: rise.lines; elide: Text.ElideRight; text: rise.text; color: rise.color; font.pixelSize: rise.size; font.weight: rise.weight; lineHeight: 0.98; textFormat: Text.PlainText; fontSizeMode: Text.Fit; minimumPixelSize: Math.min(rise.size, 24); renderType: Text.QtRendering }
    }
    component Shade: RectangularShadow { anchors.fill: parent; blur: 46; offset.y: 18; color: "#90000000"; cached: true }
    component Layer: Item { property real depth: 1; anchors.fill: parent; transform: Translate { x: face.lean.x * 34 * depth; y: face.lean.y * 24 * depth } }

    Loader {
        anchors.fill: parent
        sourceComponent: ({ intro: intro, minutes: minutes, artist: artist, song: song, songs: songs, hour: hour, day: day, fresh: fresh, missed: missed, summary: summary })[face.slide.kind]
    }
    Component {
        id: intro
        Item {
            Repeater {
                model: face.slide.images
                Layer {
                    id: tile
                    required property var modelData
                    required property int index
                    readonly property var spot: [[0.50, 0.33, 210, -4], [0.20, 0.22, 140, -13], [0.81, 0.24, 150, 11], [0.17, 0.44, 128, 9], [0.84, 0.45, 136, -8], [0.33, 0.135, 100, 7], [0.67, 0.125, 104, -10]][index]
                    readonly property real part: face.leap(0.15 + index * 0.11, 0.9)
                    depth: spot[2] / 120; z: spot[2]
                    Item {
                        width: tile.spot[2]; height: width
                        x: 270 + (tile.spot[0] - 0.5) * 540 * tile.part - width / 2; y: 360 + (tile.spot[1] * 960 - 360) * tile.part - height / 2 + Math.sin(face.clock * 0.8 + tile.index * 1.9) * 7
                        rotation: tile.spot[3] * tile.part + Math.sin(face.clock * 0.5 + tile.index) * 1.6; scale: Math.max(0, tile.part) * (1 + face.beat * 0.035); opacity: Math.min(1, tile.part * 2)
                        Shade { radius: 24 }
                        Cover { anchors.fill: parent; radius: 22; rim: 0.5; picture: Music.picture(tile.modelData, 420) }
                    }
                }
            }
            Layer { depth: 0.4; z: 999; Column { x: 40; y: 600; spacing: 0
                Rise { from: 0.7; size: 92; weight: Font.Black; text: face.days === 365 ? qsTr("Ваш год") : face.days === 30 ? qsTr("Ваш месяц") : qsTr("Ваша неделя") }
                Item { width: 1; height: 14 }
                Rise { from: 1.0; size: 28; weight: Font.DemiBold; color: "#d9ffffff"; text: face.span() } } }
        }
    }
    Component {
        id: minutes
        Item {
            Layer { depth: 0.9; Column { x: 20; y: 262; width: 500; spacing: 0
                Text { width: 500; horizontalAlignment: Text.AlignHCenter; text: face.big(Math.round(face.slide.minutes * face.at(0.2, 2.1))); color: "#ffffff"; font.pixelSize: 230; font.weight: Font.Black; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 90; opacity: Math.min(1, face.t * 4); scale: 0.7 + 0.3 * face.leap(0.1, 0.9) + face.beat * 0.03; renderType: Text.QtRendering }
                Rise { x: 20; from: 0.9; size: 44; text: Ui.plural(face.slide.minutes, qsTr("минута"), qsTr("минуты"), qsTr("минут")).replace(/^\S+\s/, "") + qsTr(" музыки") } } }
            Layer { depth: 0.4; Column { x: 40; y: 650; spacing: 16
                Rise { from: 1.6; size: 27; weight: Font.DemiBold; color: "#e0ffffff"; text: (face.slide.minutes >= 60 ? qsTr("Это ") + Math.floor(face.slide.minutes / 60) + qsTr(" ч ") + face.slide.minutes % 60 + qsTr(" мин и ") : qsTr("Это ")) + Ui.plural(face.slide.plays, qsTr("песня"), qsTr("песни"), qsTr("песен")) }
                Item {
                    visible: face.slide.change !== null; width: 460; height: 54; readonly property real part: face.leap(2.2, 0.7); scale: Math.max(0, part); opacity: Math.min(1, part * 2)
                    Rectangle { anchors.centerIn: parent; width: gain.width + 44; height: 54; radius: 27; color: "#ffffff"; Text { id: gain; anchors.centerIn: parent; color: Qt.darker(face.b, 1.7); font.pixelSize: 22; font.weight: Font.Bold; text: !face.slide.change ? qsTr("Столько же, сколько в прошлый раз") : (face.slide.change > 0 ? "+" : "−") + Math.abs(face.slide.change) + qsTr(" % к прошлому разу") } } } } }
        }
    }
    Component {
        id: artist
        Item {
            Layer { depth: 0.3; Rise { x: 40; y: 128; from: 0.1; size: 28; weight: Font.DemiBold; color: "#e0ffffff"; text: face.days === 7 ? qsTr("Артист недели") : face.days === 30 ? qsTr("Артист месяца") : qsTr("Артист года") } }
            Layer { depth: 1.5; Item {
                x: 100; y: 212; width: 340; height: 340; readonly property real part: face.leap(0.2, 1.1); scale: Math.max(0, part) * (1 + face.beat * 0.05); rotation: (1 - part) * -40
                Repeater { model: 3; Rectangle { required property int index; readonly property real way: (face.clock * 0.28 + index / 3) % 1; anchors.centerIn: parent; width: 340 + way * 240; height: width; radius: width / 2; color: "transparent"; border.width: 3; border.color: "#ffffff"; opacity: (1 - way) * 0.45 * Math.min(1, face.t) } }
                Shade { radius: 170 }
                Cover { anchors.fill: parent; radius: 170; ball: 1; rim: 0.6; picture: Music.picture(face.slide.image, 680); lean: face.lean; accent: Qt.lighter(face.a, 1.3) } } }
            Layer { depth: 0.6; Column { x: 30; y: 622; spacing: 14
                Rise { width: 480; from: 0.8; size: 68; weight: Font.Black; text: face.slide.name }
                Rise { width: 480; from: 1.3; size: 26; weight: Font.DemiBold; color: "#e0ffffff"; text: face.slide.minutes + qsTr(" мин вместе · ") + Ui.plural(face.slide.count, qsTr("песня"), qsTr("песни"), qsTr("песен")) } } }
        }
    }
    Component {
        id: song
        Item {
            Layer { depth: 0.3; Rise { x: 40; y: 128; from: 0.1; size: 28; weight: Font.DemiBold; color: "#e0ffffff"; text: qsTr("Эта песня не отпускала") } }
            // The record leaves its sleeve.
            Layer { depth: 0.8; Item { x: 100 + 118 * face.at(0.9, 1.1); y: 222; width: 330; height: 330; rotation: face.clock * 40; opacity: face.at(0.5, 0.5)
                Rectangle { anchors.fill: parent; radius: 165; color: "#0b0a0d"; Repeater { model: 7; Rectangle { required property int index; anchors.centerIn: parent; width: 316 - index * 26; height: width; radius: width / 2; color: "transparent"; border.color: "#24ffffff"; border.width: 1 } } }
                Cover { anchors.centerIn: parent; width: 124; height: 124; radius: 62; rim: 0; picture: Music.picture(face.slide.image, 240) }
                Rectangle { anchors.centerIn: parent; width: 14; height: 14; radius: 7; color: "#0b0a0d" } } }
            Layer { depth: 1.6; Item { x: 100 - 48 * face.at(0.9, 1.1); y: 212; width: 340; height: 340; readonly property real part: face.leap(0.15, 0.9); scale: Math.max(0, part) * (1 + face.beat * 0.045); rotation: -5 * part
                Shade { radius: 24 } Cover { anchors.fill: parent; radius: 22; rim: 0.6; picture: Music.picture(face.slide.image, 680) } } }
            Layer { depth: 0.6; Column { x: 30; y: 618; spacing: 10
                Rise { width: 480; from: 0.8; size: 46; weight: Font.Black; text: face.slide.title }
                Rise { width: 480; from: 1.1; size: 25; weight: Font.DemiBold; color: "#d9ffffff"; lines: 1; text: face.slide.artist }
                Item { width: 480; height: 60; readonly property real part: face.leap(1.7, 0.7); scale: Math.max(0, part)
                    Rectangle { anchors.centerIn: parent; width: times.width + 48; height: 56; radius: 28; color: "#ffffff"; Text { id: times; anchors.centerIn: parent; text: Ui.plural(Math.max(1, Math.round(face.slide.plays * face.at(1.7, 1.1))), qsTr("раз"), qsTr("раза"), qsTr("раз")); color: Qt.darker(face.b, 1.7); font.pixelSize: 26; font.weight: Font.Black } } } } }
        }
    }
    Component {
        id: songs
        Item {
            Layer { depth: 0.3; Rise { x: 40; y: 128; from: 0.05; size: 46; weight: Font.Black; text: face.slide.songs.length === 5 ? qsTr("Ваша пятёрка") : qsTr("Ваши песни") } }
            Repeater { model: face.slide.songs
                Layer {
                    id: line
                    required property var modelData
                    required property int index
                    readonly property real part: face.at(0.35 + (face.slide.songs.length - 1 - index) * 0.42, 0.85)
                    depth: 1.2 - index * 0.15
                    Item {
                        x: 34 + (1 - line.part) * (line.index % 2 ? 560 : -560); y: 226 + line.index * 124; width: 472; height: 108; opacity: line.part; rotation: (1 - line.part) * (line.index % 2 ? 9 : -9)
                        Rectangle { anchors.fill: parent; radius: 26; color: "#59000000" }
                        Rectangle { width: Math.max(108, parent.width * line.modelData.part * face.at(1.2 + (4 - line.index) * 0.42, 1.1)); height: parent.height; radius: 26; color: Qt.rgba(1, 1, 1, line.index ? 0.13 : 0.26) }
                        Cover { x: 14; y: 14; width: 80; height: 80; radius: 16; rim: 0.4; picture: Music.picture(line.modelData.image, 180) }
                        Text { x: 110; y: 21; width: 290; elide: Text.ElideRight; text: line.modelData.title; color: "#ffffff"; font.pixelSize: 24; font.weight: Font.Bold; textFormat: Text.PlainText }
                        Text { x: 110; y: 57; width: 290; elide: Text.ElideRight; text: line.modelData.artist; color: "#ccffffff"; font.pixelSize: 18; textFormat: Text.PlainText }
                        Text { anchors.right: parent.right; anchors.rightMargin: 22; anchors.verticalCenter: parent.verticalCenter; text: line.index + 1; color: "#ffffff"; opacity: line.index ? 0.75 : 1; font.pixelSize: line.index ? 38 : 54; font.weight: Font.Black }
                    }
                } }
        }
    }
    Component {
        id: hour
        Item {
            readonly property real most: Math.max(...face.slide.hours)
            id: dial
            Layer { depth: 1.2; Item {
                x: 70; y: 180; width: 400; height: 400
                ShaderEffect {
                    anchors.fill: parent
                    readonly property var hours: Array.from(face.slide.hours).map(one => one / Math.max(1, dial.most))
                    property real side: width
                    property real grow: Math.max(0, face.leap(0.35, 1.1)) * (1 + face.beat * 0.10)
                    property matrix4x4 early: Qt.matrix4x4(...hours.slice(0, 16))
                    property vector4d late_: Qt.vector4d(...hours.slice(16, 20))
                    property vector4d last_: Qt.vector4d(...hours.slice(20, 24))
                    property color a: "#ffffff"
                    property color b: "#ffd9b8"
                    property color ink: "#ffffff"
                    fragmentShader: "/shaders/hours.frag.qsb"
                }
                Repeater { model: 4; Text { required property int index; readonly property real turn: index * Math.PI / 2; x: 200 * (1 + Math.sin(turn) * 0.49) - width / 2; y: 200 * (1 - Math.cos(turn) * 0.49) - height / 2; text: index * 6; color: "#b0ffffff"; font.pixelSize: 17; font.weight: Font.DemiBold; opacity: face.at(0.6, 0.6) } }
                Text { anchors.centerIn: parent; text: (face.slide.peak < 10 ? "0" : "") + face.slide.peak + ":00"; color: "#ffffff"; font.pixelSize: 50; font.weight: Font.Bold; scale: Math.max(0, face.leap(0.9, 0.8)) } } }
            Layer { depth: 0.6; Column { x: 30; y: 640; spacing: 14
                Rise { width: 480; from: 1.0; size: 54; weight: Font.Black; text: face.slide.who }
                Rise { width: 480; from: 1.5; size: 26; weight: Font.DemiBold; color: "#e0ffffff"; text: qsTr("Больше всего музыки с ") + face.slide.peak + qsTr(" до ") + (face.slide.peak + 1) % 24 + qsTr(" часов") } } }
        }
    }
    Component {
        id: day
        Item {
            Layer { depth: 0.6; Column { x: 30; y: 130; spacing: 10
                Rise { width: 480; from: 0.1; size: 28; weight: Font.DemiBold; color: "#e0ffffff"; text: qsTr("Самый громкий день") }
                Rise { width: 480; from: 0.4; size: 70; lines: 1; weight: Font.Black; text: [qsTr("Воскресенье"), qsTr("Понедельник"), qsTr("Вторник"), qsTr("Среда"), qsTr("Четверг"), qsTr("Пятница"), qsTr("Суббота")][new Date(face.slide.date).getDay()] }
                Rise { width: 480; from: 1.5; size: 30; text: face.slide.minutes + qsTr(" мин") } } }
            Layer { depth: 1.2; Row { x: 42; y: 370; spacing: 12
                Repeater { model: face.slide.days; Item { id: bar; required property var modelData; required property int index; readonly property bool chief: modelData.part === 1; readonly property real part: face.leap(0.6 + index * 0.1 + (chief ? 0.35 : 0), 0.95); width: 54; height: 440
                    Rectangle { width: 54; radius: 18; height: Math.max(18, 390 * bar.modelData.part * Math.max(0, bar.part) * (0.94 + (bar.chief ? face.beat * 0.05 : 0))); y: 390 - height; color: "#ffffff"; opacity: bar.chief ? 1 : 0.38 }
                    Text { y: 404; anchors.horizontalCenter: parent.horizontalCenter; text: [qsTr("вс"), qsTr("пн"), qsTr("вт"), qsTr("ср"), qsTr("чт"), qsTr("пт"), qsTr("сб")][new Date(bar.modelData.date).getDay()]; color: "#ffffff"; opacity: bar.chief ? 1 : 0.7; font.pixelSize: 21; font.weight: bar.chief ? Font.Black : Font.DemiBold } } } } }
        }
    }
    Component {
        id: fresh
        Item {
            Repeater { model: face.slide.artists
                Layer { id: star; required property var modelData; required property int index
                    readonly property var spot: (face.slide.artists.length === 1 ? [[270, 360, 300]] : face.slide.artists.length === 2 ? [[170, 300, 230], [370, 440, 210]] : [[165, 260, 196], [385, 232, 164], [288, 430, 184], [96, 462, 128], [462, 414, 122], [452, 560, 112]])[index]
                    readonly property real part: face.leap(0.2 + index * 0.16, 0.9); depth: spot[2] / 130
                    Item { width: star.spot[2]; height: width; x: star.spot[0] - width / 2 + Math.sin(face.clock * 0.6 + star.index * 2.1) * 9; y: star.spot[1] - height / 2 + Math.cos(face.clock * 0.7 + star.index * 1.3) * 9 + (1 - star.part) * 320; scale: Math.max(0, star.part) * (1 + face.beat * 0.05)
                        Shade { radius: width / 2 } Cover { anchors.fill: parent; radius: width / 2; ball: 1; rim: 0.6; picture: Music.picture(star.modelData.image, 380) } } } }
            Layer { depth: 0.5; Column { x: 30; y: 638; spacing: 12
                Rise { width: 480; from: 0.9; size: 58; lines: 1; weight: Font.Black; text: Ui.plural(face.slide.count, qsTr("новое имя"), qsTr("новых имени"), qsTr("новых имён")) }
                Rise { width: 480; from: 1.4; size: 25; weight: Font.DemiBold; color: "#e0ffffff"; text: face.slide.artists.slice(0, 3).map(one => one.name).join(", ") + (face.slide.count > 3 ? qsTr(" и другие") : "") } } }
        }
    }
    Component {
        id: missed
        Item {
            Layer { depth: 0.5; Column { x: 30; y: 128; spacing: 10
                Rise { width: 480; from: 0.1; size: 48; weight: Font.Black; text: qsTr("А это вы не слушали") }
                Rise { width: 480; from: 0.7; size: 24; weight: Font.DemiBold; color: "#d9ffffff"; text: qsTr("Любимое, до которого не дошли руки") } } }
            Repeater { model: face.slide.songs
                Layer { id: lost; required property var modelData; required property int index; readonly property real part: face.at(0.9 + index * 0.24, 1.0); depth: 0.8 + index * 0.25
                    Item { width: 204; height: 254; x: 54 + (lost.index % 2) * 228; y: 322 + Math.floor(lost.index / 2) * 262 - (1 - lost.part) * 700; rotation: [-4, 3, 3.5, -3][lost.index] + (1 - lost.part) * 20 + Math.sin(face.clock * 0.7 + lost.index) * 0.8; opacity: Math.min(1, lost.part * 2)
                        Rectangle { anchors.fill: parent; radius: 12; color: "#f4f1ea" }
                        Item { x: 12; y: 12; width: 180; height: 180
                            Item { anchors.fill: parent; anchors.margins: -4; Cover { anchors.fill: parent; anchors.margins: 4; radius: 6; rim: 0; picture: Music.picture(lost.modelData.image, 360) }
                                // An old photograph gets its colours back.
                                layer.enabled: true; layer.smooth: true; layer.textureSize: Qt.size(width * 2, height * 2); layer.effect: MultiEffect { saturation: -0.9 + 0.9 * face.at(2.6 + lost.index * 0.3, 1.4) } } }
                        Text { x: 12; y: 200; width: 180; elide: Text.ElideRight; text: lost.modelData.title; color: "#1b181c"; font.pixelSize: 17; font.weight: Font.Bold; textFormat: Text.PlainText }
                        Text { x: 12; y: 223; width: 180; elide: Text.ElideRight; text: lost.modelData.artist; color: "#6b656d"; font.pixelSize: 14; textFormat: Text.PlainText } } } }
        }
    }
    Component {
        id: summary
        Item {
            Layer { depth: 0.4; Rise { x: 30; y: 118; width: 480; from: 0.05; size: 46; lines: 1; weight: Font.Black; text: face.days === 365 ? qsTr("Мой год") : face.days === 30 ? qsTr("Мой месяц") : qsTr("Моя неделя") } }
            Layer { depth: 0.3; Rise { x: 30; y: 178; width: 480; from: 0.25; size: 22; weight: Font.DemiBold; color: "#d9ffffff"; text: face.span() } }
            Layer { depth: 1.4; Item { x: 155; y: 228; width: 230; height: 230; readonly property real part: face.leap(0.3, 0.9); scale: Math.max(0, part) * (1 + face.beat * 0.04); rotation: -4 * part; Shade { radius: 22 } Cover { anchors.fill: parent; radius: 20; rim: 0.6; picture: Music.picture(face.slide.image, 480) } } }
            Layer { depth: 0.7; Grid { x: 34; y: 488; columns: 2; spacing: 12
                Repeater { model: [[face.big(face.slide.minutes), qsTr("мин музыки")], [face.slide.count, Ui.plural(face.slide.count, qsTr("песня"), qsTr("песни"), qsTr("песен")).replace(/^\S+\s/, "")], [face.slide.artists, Ui.plural(face.slide.artists, qsTr("артист"), qsTr("артиста"), qsTr("артистов")).replace(/^\S+\s/, "")], [face.slide.artist, qsTr("артист номер один")]]
                    Item { id: box; required property var modelData; required property int index; readonly property real part: face.leap(0.8 + index * 0.14, 0.7); width: 230; height: 92; scale: Math.max(0, part); opacity: Math.min(1, part * 2)
                        Rectangle { anchors.fill: parent; radius: 22; color: "#59000000" }
                        Text { x: 18; y: 12; width: 194; height: 44; verticalAlignment: Text.AlignVCenter; text: box.modelData[0]; color: "#ffffff"; font.pixelSize: 36; font.weight: Font.Black; fontSizeMode: Text.Fit; minimumPixelSize: 17; elide: Text.ElideRight; textFormat: Text.PlainText }
                        Text { x: 18; y: 60; text: box.modelData[1]; color: "#ccffffff"; font.pixelSize: 16 } } } } }
            Layer { depth: 0.5; Column { x: 40; y: 700; spacing: 7
                Repeater { model: face.slide.songs; Rise { id: said; required property var modelData; required property int index; from: 1.5 + index * 0.18; size: 20; lines: 1; weight: Font.DemiBold; text: (index + 1) + ".  " + modelData.title + (modelData.artist ? " · " + modelData.artist : "") } } } }
        }
    }
    // Bars of the whole story, and whose it is.
    Row {
        x: 22; y: 20; spacing: 6; visible: !face.clean; opacity: face.near
        Repeater { model: face.count; Rectangle { required property int index; width: (496 - (face.count - 1) * 6) / face.count; height: 4; radius: 2; color: "#59ffffff"
            Rectangle { height: 4; radius: 2; color: "#ffffff"; width: parent.width * (index < face.number ? 1 : index === face.number ? Math.min(1, face.t / face.slide.seconds) : 0) } } }
    }
    Text { x: 24; y: face.clean ? 34 : 44; opacity: face.clean ? 0.8 : face.near * 0.9; text: "DevilMusic"; color: "#ffffff"; font.pixelSize: 19; font.weight: Font.Bold }
}
