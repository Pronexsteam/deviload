import QtQuick
import "stats.mjs" as Stats
// What was heard: the week, the month, the year.
Flickable {
    id: root
    contentHeight: body.height + 240; boundsBehavior: Flickable.StopAtBounds
    property int days: 7
    readonly property var data_: Stats.recap(Music.history, days)
    readonly property real most: Math.max(1, ...data_.days.map(day => day.seconds))
    readonly property real peak: Math.max(1, ...data_.hours)
    Column {
        id: body
        y: 104; width: root.width - 24; spacing: 24
        Item {
            width: parent.width; height: 52
            Text { text: qsTr("Ваша музыка"); color: Ui.ink; font.pixelSize: 40; font.weight: Font.Light }
            Row { anchors.right: parent.right; y: 6; spacing: 8
                Chips { readonly property var all: [7, 30, 365]; side: 40; labels: [qsTr("Неделя"), qsTr("Месяц"), qsTr("Год")]; at: all.indexOf(root.days); onPicked: index => root.days = all[index] } }
        }
        Row {
            spacing: 20
            Item {
                width: (body.width - 40) / 3; height: 250
                HoverHandler { id: h1 } Gem { anchors.fill: parent; radius: 26; body: 0.7; chosen: true; hand: h1 }
                StoryRing { visible: root.data_.plays > 0; anchors.right: parent.right; anchors.rightMargin: 20; anchors.bottom: parent.bottom; anchors.bottomMargin: 18; side: 64; days: root.days; picture: Music.picture(root.data_.songs[0]?.image, 130) }
                Column { x: 24; y: 22; width: parent.width - 48; spacing: 2
                    Text { text: root.data_.minutes >= 600 ? Math.round(root.data_.minutes / 60) : root.data_.minutes; color: Ui.ink; font.pixelSize: 78; font.weight: Font.Bold }
                    Text { text: root.data_.minutes >= 600 ? qsTr("часов музыки") : qsTr("минут музыки"); color: Ui.ink; font.pixelSize: 17 }
                    Text { text: Ui.plural(root.data_.plays, qsTr("песня"), qsTr("песни"), qsTr("песен")) + " · " + Ui.plural(root.data_.artists.length, qsTr("артист"), qsTr("артиста"), qsTr("артистов")); color: Ui.soft; font.pixelSize: 13 } }
                Pill { x: 22; anchors.bottom: parent.bottom; anchors.bottomMargin: 20; name: "play"; label: qsTr("Смотреть сторис"); enabled: root.data_.plays > 0; onClicked: Ui.tell(root.days) }
            }
            Item {
                width: (body.width - 40) / 3; height: 250
                HoverHandler { id: h2 } Gem { anchors.fill: parent; radius: 26; body: 0.7; hand: h2 }
                Text { x: 22; y: 18; text: qsTr("По дням"); color: Ui.soft; font.pixelSize: 13; font.weight: Font.DemiBold }
                Row {
                    x: 22; y: 52; spacing: (parent.width - 44 - 7 * 26) / 6
                    Repeater {
                        model: root.data_.days
                        Item {
                            id: bar
                            required property var modelData
                            required property int index
                            width: 26; height: 178
                            Rectangle { width: 26; radius: 9; height: Math.max(8, 140 * bar.modelData.seconds / root.most); y: 148 - height; Behavior on height { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }
                                gradient: Gradient { GradientStop { position: 0; color: bar.modelData.seconds ? Ui.high : Ui.wash(0.15) } GradientStop { position: 1; color: bar.modelData.seconds ? Ui.deep : Ui.wash(0.15) } } }
                            Text { y: 156; anchors.horizontalCenter: parent.horizontalCenter; text: [qsTr("вс"), qsTr("пн"), qsTr("вт"), qsTr("ср"), qsTr("чт"), qsTr("пт"), qsTr("сб")][new Date(bar.modelData.date).getDay()]; color: bar.index === 6 ? Ui.red : Ui.soft; font.pixelSize: 12 }
                        }
                    }
                }
            }
            Item {
                width: (body.width - 40) / 3; height: 250
                HoverHandler { id: h3 } Gem { anchors.fill: parent; radius: 26; body: 0.7; hand: h3 }
                Text { x: 22; y: 18; text: qsTr("Ваш час"); color: Ui.soft; font.pixelSize: 13; font.weight: Font.DemiBold }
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
                        property color a: Ui.high
                        property color b: Ui.deep
                        property color ink: Ui.soft
                        fragmentShader: "/shaders/hours.frag.qsb"
                    }
                    Repeater { model: 4; Text { required property int index; readonly property real turn: index * Math.PI / 2; x: day.width / 2 * (1 + Math.sin(turn) * 0.47) - width / 2; y: day.height / 2 * (1 - Math.cos(turn) * 0.47) - height / 2; text: index * 6; color: Ui.soft; opacity: 0.8; font.pixelSize: 10 } }
                    Column { anchors.centerIn: parent; spacing: 0
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: day.best < 0 ? "—" : (day.best < 10 ? "0" : "") + day.best + ":00"; color: Ui.ink; font.pixelSize: 23 }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; visible: day.best >= 0; text: qsTr("чаще всего"); color: Ui.soft; font.pixelSize: 11 } }
                }
            }
        }
        Text { visible: !root.data_.plays; text: qsTr("Пока пусто. Включите что-нибудь, и здесь появятся итоги."); color: Ui.soft; font.pixelSize: 15 }
        Row {
            spacing: 28; visible: root.data_.artists.length > 0
            Repeater { model: root.data_.artists.slice(0, 6)
                Column { id: star; required property var modelData; required property int index; spacing: 8; width: 130
                    Cover { width: 130; height: 130; radius: 65; ball: 1; picture: Music.picture(star.modelData.image, 260); HoverHandler { cursorShape: Qt.PointingHandCursor } TapHandler { onTapped: Ui.open("search", { text: star.modelData.name, filter: "artists" }) } }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: star.modelData.name; color: Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold; textFormat: Text.PlainText }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; text: Math.max(1, Math.round(star.modelData.seconds / 60)) + qsTr(" мин"); color: Ui.soft; font.pixelSize: 12 } } }
        }
        Column {
            width: parent.width; visible: root.data_.songs.length > 0
            Text { bottomPadding: 10; text: qsTr("Чаще всего"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.Bold }
            Repeater { model: root.data_.songs.slice(0, 10); TrackRow { required property var modelData; required property int index; width: body.width; item: modelData.item; onChosen: Music.play(root.data_.songs.map(song => song.item), index) } }
        }
    }
}
