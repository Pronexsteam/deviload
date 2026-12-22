import QtQuick
import "loads.mjs" as Sums
// One download: its picture fills with colour as the file comes, and light runs along the line below.
Item {
    id: root
    required property var model
    required property ListView list
    readonly property bool running: model.status === "running"
    readonly property bool done: model.group === "done"
    readonly property bool bad: model.group === "bad"
    height: 96
    property real part: done ? 1 : Math.max(0, Math.min(1, model.percent / 100))
    Behavior on part { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
    Accessible.role: Accessible.ListItem; Accessible.name: model.title
    Gem { anchors.fill: parent; radius: 22; body: 0.7; hand: over }
    HoverHandler { id: over }
    TapHandler { enabled: root.done; onDoubleTapped: Loads.play(root.model) }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: point => root.ask(root.mapToItem(null, point.position)) }
    // The whole card is filled from the left with a breath of the accent.
    Rectangle { visible: opacity > 0; opacity: root.done || root.bad ? 0 : 1; Behavior on opacity { NumberAnimation { duration: 500 } } x: 1; y: 1; width: (parent.width - 2) * root.part; height: parent.height - 2; radius: 21
        gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Ui.glow(0.02) } GradientStop { position: 1; color: Ui.glow(root.running ? 0.32 : 0.12) } } }
    Item {
        x: 10; y: 10; width: 135; height: 76
        Rectangle { visible: !root.model.image; anchors.fill: parent; radius: 15; color: Ui.wash(0.07) }
        Cover { visible: !!root.model.image; anchors.fill: parent; radius: 15; picture: root.model.image; opacity: root.done ? 1 : 0.42; Behavior on opacity { NumberAnimation { duration: 500 } } }
        Item { visible: !root.done && !!root.model.image; width: parent.width * root.part; height: parent.height; clip: true; Cover { width: 135; height: 76; radius: 15; picture: root.model.image } }
        Rectangle { visible: root.model.length > 0 && !root.model.list; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 6; width: clocked.implicitWidth + 10; height: 18; radius: 7; color: "#b0000000"; Text { id: clocked; anchors.centerIn: parent; text: Sums.clock(root.model.length); color: "white"; font.pixelSize: 11; font.weight: Font.DemiBold } }
        Icon { anchors.centerIn: parent; visible: !root.model.image; name: root.model.list ? "list" : root.model.audio ? "note" : "film"; ink: "soft"; side: 30 }
    }
    Column {
        x: 162; width: tail.x - x - 14; anchors.verticalCenter: parent.verticalCenter; spacing: 6
        Text { width: parent.width; elide: Text.ElideRight; text: root.model.title; color: Ui.ink; font.pixelSize: 16; font.weight: Font.DemiBold; textFormat: Text.PlainText }
        Text { width: parent.width; elide: Text.ElideRight; color: root.bad && root.model.wrong ? Ui.high : Ui.soft; font.pixelSize: 13; textFormat: Text.PlainText
            text: root.running ? root.model.live ? qsTr("Записываю эфир") + (root.model.since ? ": " + Sums.clock(Ui.time * 0 + Date.now() / 1000 - root.model.since) : "") : [Math.floor(root.model.percent) + "%", root.model.speed, Sums.left(root.model.eta), root.model.percent >= 100 ? qsTr("собираю файл") : ""].filter(one => one).join(" · ")
                : { queued: root.model.scheduled > Date.now() / 1000 ? qsTr("Начну ") + Qt.formatDateTime(new Date(root.model.scheduled * 1000), qsTr("d MMMM в HH:mm")) : qsTr("Ждёт очереди"), paused: qsTr("На паузе · ") + Math.floor(root.model.percent) + "%", pausing: qsTr("Ставлю на паузу…"), cancelling: qsTr("Останавливаю…"), cancelled: qsTr("Отменено"), interrupted: qsTr("Прервано. Можно продолжить с того же места"), error: root.model.wrong, skipped: qsTr("Уже было скачано"),
                    done: [root.model.by, root.model.list ? Ui.plural(root.model.files, qsTr("файл"), qsTr("файла"), qsTr("файлов")) : Sums.bytes(root.model.bytes), root.model.audio ? root.model.quality.toUpperCase() : (/\.([^.]+)$/.exec(root.model.name)?.[1] ?? "").toUpperCase()].filter(one => one).join(" · ") }[root.model.status] ?? "" }
        Item {
            visible: !root.done && !root.bad; width: parent.width; height: 6
            Rectangle { anchors.fill: parent; radius: 3; color: Ui.wash(0.1) }
            Rectangle { width: Math.max(6, parent.width * root.part); height: 6; radius: 3; clip: true
                gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Ui.deep } GradientStop { position: 1; color: root.running ? Ui.high : Ui.red } }
                Rectangle { visible: root.running; width: 70; height: 6; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: "#00ffffff" } GradientStop { position: 0.7; color: "#b0ffffff" } GradientStop { position: 1; color: "#00ffffff" } }
                    NumberAnimation on x { running: root.running && root.visible; loops: Animation.Infinite; from: -80; to: 760; duration: 1700 } } }
        }
    }
    Row {
        id: tail
        anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; spacing: 6
        Pill { visible: root.done && !!root.model.file; implicitHeight: 38; name: root.model.list ? "folder" : "play"; label: root.model.list ? qsTr("Папка") : root.model.audio ? qsTr("Слушать") : qsTr("Смотреть"); onClicked: root.model.list ? System.reveal(root.model.file) : Loads.play(root.model) }
        Press { visible: root.done && !!root.model.file && !root.model.list; anchors.verticalCenter: parent.verticalCenter; name: "folder"; tip: qsTr("Показать в папке"); onClicked: System.reveal(root.model.file) }
        Pill { visible: root.bad && root.model.sign && !!Loads.siteOf(root.model.url); implicitHeight: 38; main: true; name: "person"; label: qsTr("Войти"); onClicked: Loads.enter(root.model.task, root.model.url) }
        Pill { visible: root.bad; implicitHeight: 38; name: "loop"; label: root.model.status === "interrupted" ? qsTr("Продолжить") : qsTr("Ещё раз"); onClicked: Loads.act(root.model.task, "retry") }
        Press { visible: root.running && !root.model.live || root.model.status === "queued"; anchors.verticalCenter: parent.verticalCenter; name: "pause"; tip: qsTr("Пауза"); onClicked: Loads.act(root.model.task, "pause") }
        Press { visible: root.model.status === "paused"; anchors.verticalCenter: parent.verticalCenter; name: "play"; tip: qsTr("Продолжить"); onClicked: Loads.act(root.model.task, "resume") }
        Pill { visible: root.running && root.model.live; implicitHeight: 38; label: qsTr("Закончить запись"); main: true; onClicked: Loads.act(root.model.task, "stop") }
        Press { visible: root.model.group === "now"; anchors.verticalCenter: parent.verticalCenter; name: "close"; tip: qsTr("Отменить"); onClicked: Loads.act(root.model.task, "cancel") }
        Press { id: dots; anchors.verticalCenter: parent.verticalCenter; name: "dots"; tip: qsTr("Ещё"); onClicked: root.ask(dots.mapToItem(null, 0, dots.height)) }
    }
    function ask(at) {
        const row = { task: model.task, url: model.url, file: model.file }, waits = model.status === "queued" || model.status === "paused"
        Ui.menu(null, { choices: () => [["link", qsTr("Скопировать ссылку"), () => { System.copyText(row.url); Music.said(qsTr("Ссылка скопирована")) }], ["globe", qsTr("Открыть страницу"), () => Qt.openUrlExternally(row.url)]]
            .concat(root.done && row.file ? [["folder", qsTr("Показать в папке"), () => System.reveal(row.file)]] : [], waits ? [["after", qsTr("Раньше в очереди"), () => Loads.move(row.task, "up")], ["list", qsTr("Позже в очереди"), () => Loads.move(row.task, "down")]] : [],
                root.done && root.model.again ? [["loop", qsTr("Скачать ещё раз"), () => Loads.act(row.task, "again")]] : [], [["words", qsTr("Журнал"), () => Core.call("loadsLog", { id: row.task }, log => { System.copyText(Array.from(log ?? []).join("\n")); Music.said(qsTr("Журнал скопирован в буфер")) })]],
                root.done || root.bad ? [["close", qsTr("Убрать из списка"), () => Loads.drop(row.task, false)]] : [], root.done && row.file ? [["trash", qsTr("Удалить файл"), () => Loads.drop(row.task, true)]] : []) }, at)
    }
}
