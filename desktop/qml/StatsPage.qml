import QtQuick
import "stats.mjs" as Stats
import "halls.mjs" as Halls
// What was heard: the week, the month, the year.
Flickable {
    id: root
    contentHeight: body.height + 200; boundsBehavior: Flickable.StopAtBounds
    property int days: 7
    readonly property var data_: Stats.recap(Music.history, days)
    readonly property real most: Math.max(1, ...data_.days.map(day => day.seconds))
    readonly property real peak: Math.max(1, ...data_.hours)
    Column {
        id: body
        y: Ui.head; width: root.width - 24; spacing: 24
        Item {
            width: parent.width; height: 62
            Title { width: parent.width - keys.width - 24; text: qsTr("Ваша музыка"); note: {
                const all = Halls.heard(Music.history, root.days, Date.now()), gap = Math.round((all.now - all.before) / 60), much = Math.abs(gap) >= 60 ? Math.round(Math.abs(gap) / 60) + qsTr(" ч") : Math.abs(gap) + qsTr(" мин")
                if (!root.data_.plays) return ""
                if (!all.known || all.before < 600 || Math.abs(gap) < 5) return qsTr("Что вы слушали, когда и кого")
                const than = root.days === 7 ? qsTr(", чем неделей раньше") : root.days === 30 ? qsTr(", чем месяцем раньше") : qsTr(", чем годом раньше")
                return (gap > 0 ? qsTr("На ") + much + qsTr(" больше") : qsTr("На ") + much + qsTr(" меньше")) + than } }
            Row { id: keys; anchors.right: parent.right; spacing: 10
                Pill { visible: root.data_.artists.length > 2; name: "map"; label: qsTr("Карта вкуса"); onClicked: Ui.open("map") }
                Chips { readonly property var all: [7, 30, 365]; side: 40; labels: [qsTr("Неделя"), qsTr("Месяц"), qsTr("Год")]; at: all.indexOf(root.days); onPicked: index => root.days = all[index] } }
        }
        Row {
            spacing: 20; visible: root.data_.plays > 0
            Item {
                width: (body.width - 40) / 3; height: 250
                HoverHandler { id: h1 } Gem { anchors.fill: parent; radius: 14; body: 0.7; chosen: true; hand: h1 }
                StoryRing { visible: root.data_.plays > 0; anchors.right: parent.right; anchors.rightMargin: 20; anchors.bottom: parent.bottom; anchors.bottomMargin: 18; side: 64; days: root.days; picture: Music.picture(root.data_.songs[0]?.image, 130) }
                Column { x: 24; y: 22; width: parent.width - 48; spacing: 2
                    Text { text: root.data_.minutes >= 600 ? Math.round(root.data_.minutes / 60) : root.data_.minutes; color: Ui.ink; font.pixelSize: 72; font.weight: Font.DemiBold; font.letterSpacing: -2 }
                    Text { text: root.data_.minutes >= 600 ? qsTr("часов музыки") : qsTr("минут музыки"); color: Ui.ink; font.pixelSize: 16 }
                    Text { text: Ui.plural(root.data_.plays, qsTr("песня"), qsTr("песни"), qsTr("песен")) + " · " + Ui.plural(root.data_.artists.length, qsTr("артист"), qsTr("артиста"), qsTr("артистов")); color: Ui.soft; font.pixelSize: 13 } }
                Pill { x: 22; anchors.bottom: parent.bottom; anchors.bottomMargin: 20; name: "play"; label: qsTr("Смотреть сторис"); enabled: root.data_.plays > 0; onClicked: Ui.tell(root.days) }
            }
            Item {
                width: (body.width - 40) / 3; height: 250
                HoverHandler { id: h2 } Gem { anchors.fill: parent; radius: 14; body: 0.7; hand: h2 }
                Text { x: 22; y: 18; text: qsTr("По дням"); color: Ui.soft; font.pixelSize: 13; font.weight: Font.Medium }
                Row {
                    x: 22; y: 52; spacing: (parent.width - 44 - 7 * 26) / 6
                    Repeater {
                        model: root.data_.days
                        Item {
                            id: bar
                            required property var modelData
                            required property int index
                            width: 26; height: 178
                            Rectangle { width: 26; radius: 6; height: Math.max(6, 140 * bar.modelData.seconds / root.most); y: 148 - height; Behavior on height { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }
color: !bar.modelData.seconds ? Ui.wash(0.10) : bar.modelData.seconds === root.most ? Ui.red : Ui.wash(0.34) }
                            Text { y: 156; anchors.horizontalCenter: parent.horizontalCenter; text: [qsTr("вс"), qsTr("пн"), qsTr("вт"), qsTr("ср"), qsTr("чт"), qsTr("пт"), qsTr("сб")][new Date(bar.modelData.date).getDay()]; color: bar.index === 6 ? Ui.ink : Ui.soft; font.pixelSize: 12 }
                        }
                    }
                }
            }
            Item {
                width: (body.width - 40) / 3; height: 250
                HoverHandler { id: h3 } Gem { anchors.fill: parent; radius: 14; body: 0.7; hand: h3 }
                Text { x: 22; y: 18; text: qsTr("Ваш час"); color: Ui.soft; font.pixelSize: 13; font.weight: Font.Medium }
                Item {
                    id: day
                    readonly property var hours: Array.from(root.data_.hours).map(one => one / root.peak)
                    readonly property int best: root.data_.plays ? hours.indexOf(Math.max(...hours)) : -1
                    anchors.horizontalCenter: parent.horizontalCenter; y: 26; width: 218; height: 218
                    ShaderEffect {
                        anchors.fill: parent
                        property real side: width
                        property real grow: 0; NumberAnimation on grow { from: 0; to: 1; duration: 900; easing.type: Easing.OutCubic }
                        property matrix4x4 early: Qt.matrix4x4(...day.hours.slice(0, 16))
                        property vector4d late_: Qt.vector4d(...day.hours.slice(16, 20))
                        property vector4d last_: Qt.vector4d(...day.hours.slice(20, 24))
                        property color a: Ui.red
                        property color b: Qt.tint(Ui.panel, Ui.wash(0.42))
                        property color ink: Ui.soft
                        fragmentShader: "/shaders/hours.frag.qsb"
                    }
                    Repeater { model: 4; Text { required property int index; readonly property real turn: index * Math.PI / 2; x: day.width / 2 * (1 + Math.sin(turn) * 0.47) - width / 2; y: day.height / 2 * (1 - Math.cos(turn) * 0.47) - height / 2; text: index * 6; color: Ui.soft; opacity: 0.8; font.pixelSize: 12 } }
                    Column { anchors.centerIn: parent; spacing: 0
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: day.best < 0 ? "—" : (day.best < 10 ? "0" : "") + day.best + ":00"; color: Ui.ink; font.pixelSize: 24 }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; visible: day.best >= 0; text: qsTr("чаще всего"); color: Ui.soft; font.pixelSize: 12 } }
                }
            }
        }
        Item { visible: !root.data_.plays; width: parent.width; height: 420; Blank { anchors.centerIn: parent; name: "stats"; note: qsTr("Пока пусто. Включите что-нибудь, и здесь появятся итоги."); Pill { name: "search"; label: qsTr("Найти музыку"); onClicked: Ui.search() } } }
        // As many of them as fill the line to its end.
        Row {
            id: crowd
            readonly property var fit: Ui.fit(body.width)
            readonly property int many: fit.many
            spacing: fit.gap; visible: root.data_.artists.length > 0
            Repeater { model: root.data_.artists.slice(0, crowd.many)
                Column { id: star; required property var modelData; required property int index; spacing: 8; width: crowd.fit.side
                    Cover { name: star.modelData.name; width: parent.width; height: width; radius: width / 2; rim: 0; picture: Music.picture(star.modelData.image, 260); HoverHandler { cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: Ui.open("search", { text: star.modelData.name, filter: "artists" }) } }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: star.modelData.name; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: Math.max(1, Math.round(star.modelData.seconds / 60)) + qsTr(" мин"); color: Ui.soft; font.pixelSize: 12 } } }
        }
        Column {
            width: parent.width; visible: root.data_.songs.length > 0
            Item { width: parent.width; height: 50
                Text { y: 8; text: qsTr("Чаще всего"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold }
                Row { anchors.right: parent.right; spacing: 8
                    Pill { name: "play"; label: qsTr("Слушать"); onClicked: { if (Music.shuffled) Music.shuffled = false; Music.play(root.data_.songs.slice(0, 50).map(song => song.item), 0) } }
                    Pill { name: "shuffle"; label: qsTr("Вперемешку"); onClicked: { const all = root.data_.songs.slice(0, 50).map(song => song.item); Music.shuffled = true; Music.play(all, Math.floor(Math.random() * all.length)) } } } }
            Repeater { model: root.data_.songs.slice(0, 10); TrackRow { required property var modelData; required property int index; width: body.width; item: modelData.item; onChosen: Music.play(root.data_.songs.map(song => song.item), index) } }
        }
    }
}
