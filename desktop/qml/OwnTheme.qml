import QtQuick
// One's own theme: what is behind, where the colours come from, the ring round the song. It lies on a ground of its own: the
// picture round it stays as bright as it is, for it is what is being set here.
Item {
    id: root
    signal picking()
    height: body.height + 36
    Rectangle { anchors.fill: parent; radius: 22; color: Qt.alpha(Ui.floor, Ui.light ? 0.88 : 0.80); border.width: 1; border.color: Ui.wash(0.07) }
    Column {
    id: body
    x: 10; y: 22; width: parent.width - 20; spacing: 4
    component Pick: Pill { implicitHeight: 34 }
    Text { text: qsTr("Своя тема"); color: Ui.ink; font.pixelSize: 32; font.weight: Font.DemiBold; font.letterSpacing: -0.7; leftPadding: 14; bottomPadding: 12 }
    SettingRow {
        icon: "theme"; label: qsTr("Фон"); plain: true
        note: Ui.ownFile ? decodeURIComponent(Ui.ownFile.split("/").pop()) : qsTr("Без файла: переливы из цветов темы")
        Pick { visible: !!Ui.ownFile; label: qsTr("Убрать"); onClicked: Ui.behind("") }
        Pick { label: Ui.ownFile ? qsTr("Другой файл") : qsTr("Фото или видео"); main: !Ui.ownFile; onClicked: root.picking() }
    }
    SettingRow {
        visible: !!Ui.ownFile; icon: "moon"; label: qsTr("Затемнение"); note: qsTr("Чтобы текст читался поверх фона"); plain: true
        Text { text: Math.round(Ui.shade * 100) + "%"; color: Ui.soft; font.pixelSize: 13; width: 40; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter }
        Slide { width: 220; anchors.verticalCenter: parent.verticalCenter; value: Ui.shade / 0.9; onDragChanged: if (held) { Ui.trying = true; Ui.ownDim = drag * 0.9; Ui.dimmed = true } onMoved: value => { Ui.trying = false; Ui.dim(value * 0.9) } onWheel: by => Ui.dim(Math.max(0, Math.min(0.9, Ui.shade + by * 0.05))) }
        Pick { label: qsTr("Само"); main: !Ui.dimmed; onClicked: Ui.choose("dimmed", false) }
    }
    SettingRow {
        icon: "disc"; label: qsTr("Кольцо вокруг песни"); note: qsTr("Дышит под бас"); plain: true
        Chips { readonly property var all: ["live", "eclipse", "polar", "rain", "deep", "magnet"]; labels: [qsTr("Живое"), qsTr("Корона"), qsTr("Сияние"), qsTr("Дождь"), qsTr("Пузырь"), qsTr("Ртуть")]; at: all.indexOf(Ui.ownHalo); onPicked: index => Ui.choose("ownHalo", all[index]) }
    }
    SettingRow {
        icon: "theme"; label: qsTr("Палитра"); plain: true
        note: Ui.ownFrom === "hand" ? qsTr("Ваши цвета") : Ui.ownFrom === "file" ? (Ui.ownFilm ? qsTr("Меняется вместе с видео") : qsTr("Цвета вашего фото")) : qsTr("Меняется с каждой песней")
        Row { spacing: -8; anchors.verticalCenter: parent.verticalCenter
            Repeater { model: 3; Rectangle { required property int index; width: 26; height: 26; radius: 13; border.width: 2; border.color: Ui.panel; color: [Ui.red, Ui.b, Ui.c][index] } } }
        Chips { readonly property var all: Ui.ownFile ? ["cover", "file", "hand"] : ["cover", "hand"]; labels: all.map(one => one === "cover" ? qsTr("С обложки") : one === "hand" ? qsTr("Свои цвета") : Ui.ownFilm ? qsTr("Из видео") : qsTr("Из фото")); at: all.indexOf(Ui.ownFrom); onPicked: index => Ui.choose("ownFrom", all[index]) }
    }
    Paints { visible: Ui.ownFrom === "hand"; width: parent.width }
    }
}
