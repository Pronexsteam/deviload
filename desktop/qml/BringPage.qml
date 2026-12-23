import QtQuick
// Carrying one's music here: two doors to sign in by, what was found behind them, and what became of every song.
Flickable {
    id: root
    contentHeight: body.height + 240; boundsBehavior: Flickable.StopAtBounds
    readonly property bool narrow: width < 860
    readonly property var lists: Bring.shelf?.lists ?? []
    readonly property bool busy: Bring.running || !!Bring.reading
    component Say: Text { color: Ui.soft; font.pixelSize: 14; wrapMode: Text.Wrap; textFormat: Text.PlainText }

    component Door_: Item {
        id: door
        required property string service
        readonly property string state_: Bring.own[service]
        readonly property bool opening: Bring.opening === service
        readonly property bool reading: Bring.reading === service
        readonly property color dye: service === "youtube" ? "#ff0033" : "#1ed760"
        height: 72
        Gem { anchors.fill: parent; radius: 20; body: 0.7; hand: over; accent: door.dye }
        Rectangle { anchors.fill: parent; radius: 20; opacity: 0.16 + 0.10 * glow; property real glow: over.hovered ? 1 : 0; Behavior on glow { NumberAnimation { duration: 240 } } gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: door.dye } GradientStop { position: 0.6; color: "transparent" } } }
        HoverHandler { id: over }
        Brand { x: 18; anchors.verticalCenter: parent.verticalCenter; service: door.service; side: 34 }
        Column {
            x: 66; width: ends.x - x - 12; anchors.verticalCenter: parent.verticalCenter; spacing: 1
            Text { text: Bring.names[door.service]; color: Ui.ink; font.pixelSize: 16; font.weight: Font.DemiBold }
            Say { width: parent.width; font.pixelSize: 12; wrapMode: Text.NoWrap; elide: Text.ElideRight; text: door.opening ? qsTr("Войдите в открытом окне") : door.reading ? qsTr("Читаю любимые и плейлисты…") : door.state_ === "own" ? qsTr("Подключён") : door.state_ ? qsTr("Подключён через Deviload") : qsTr("Любимые песни и плейлисты") }
        }
        Row {
            id: ends
            anchors.right: parent.right; anchors.rightMargin: 16; anchors.verticalCenter: parent.verticalCenter; spacing: 8
            Item {
                visible: !door.opening && !door.reading; width: words.width + 30; height: 34; scale: press.pressed ? 0.96 : 1; Behavior on scale { NumberAnimation { duration: 140 } }
                enabled: !root.busy; opacity: enabled || Ui.covered ? 1 : 0.45
                Accessible.role: Accessible.Button; Accessible.name: words.text + " " + Bring.names[door.service]; Accessible.onPressAction: door.enter()
                Rectangle { anchors.fill: parent; radius: 14; color: hand.hovered ? Qt.lighter(door.dye, 1.12) : door.dye; Behavior on color { ColorAnimation { duration: 160 } } }
                Text { id: words; anchors.centerIn: parent; text: door.state_ ? qsTr("Моя музыка") : qsTr("Войти"); color: door.service === "youtube" ? "white" : "#0b0b0b"; font.pixelSize: 14; font.weight: Font.Medium }
                HoverHandler { id: hand; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: press; onTapped: door.enter() }
            }
            Bars { visible: door.reading; anchors.verticalCenter: parent.verticalCenter; side: 26 }
            Pill { visible: door.opening; implicitHeight: 34; label: qsTr("Отмена"); onClicked: Bring.cancel() }
            Pill { visible: door.state_ === "own" && !door.reading && !door.opening; implicitHeight: 34; enabled: !root.busy; label: qsTr("Выйти"); onClicked: Bring.leave(door.service) }
        }
        function enter() { Bring.enter(door.service) }
    }

    Column {
        id: body
        y: Ui.head; width: root.width - 24; spacing: 22
        Column { width: parent.width; spacing: 6
            Text { text: qsTr("Перенос музыки"); color: Ui.ink; font.pixelSize: 32; font.weight: Font.DemiBold; font.letterSpacing: -0.7 }
            Say { width: parent.width; text: qsTr("Вход идёт на странице самого сервиса, пароль плеер не видит. В аккаунтах ничего не меняется.") } }
        Grid {
            width: parent.width; columns: root.narrow ? 1 : 2; spacing: 18
            Repeater { model: ["youtube", "spotify"]; Door_ { required property string modelData; service: modelData; width: root.narrow ? body.width : (body.width - 18) / 2 } }
        }
        Row {
            spacing: 10
            Entry { id: link; width: Math.min(460, body.width - 190); hint: qsTr("Или ссылка на плейлист YouTube или Spotify"); limit: 400; onAccepted: go.clicked() }
            Pill { id: go; name: "link"; label: Bring.reading === "link" ? qsTr("Читаю…") : qsTr("Перенести"); enabled: !root.busy; onClicked: { if (link.text.trim()) { Bring.link(link.text); link.clear() } else link.focus_() } }
        }
        Text { visible: !!Bring.trouble; width: parent.width; text: Bring.trouble; color: Ui.high; font.pixelSize: 14; wrapMode: Text.Wrap }
        // Until something is on its way: what is going to happen, in three steps.
        Column { visible: !Bring.running && !Bring.over; width: parent.width; spacing: 14; topPadding: 12
            Text { text: qsTr("Как это будет"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold }
            Grid { width: parent.width; columns: root.narrow ? 1 : 3; spacing: 18
                Repeater { model: [[qsTr("Вы выбираете"), qsTr("Любимые песни и плейлисты из аккаунта, или один плейлист по ссылке")], [qsTr("Плеер ищет те же песни"), qsTr("По названию и артисту, песня за песней. Музыка тем временем играет")], [qsTr("Вы видите итог"), qsTr("Что нашлось, уже лежит в библиотеке. Сомнительное и ненайденное показано списком")]]
                    Item { id: step; required property var modelData; required property int index; width: root.narrow ? body.width : (body.width - 36) / 3; height: Math.max(84, told.height + 32)
                        Gem { anchors.fill: parent; radius: 20; body: 0.5 }
                        Rectangle { x: 16; y: 16; width: 32; height: 32; radius: 16; color: Ui.wash(0.08); Text { anchors.centerIn: parent; text: step.index + 1; color: Ui.ink; font.pixelSize: 14; font.weight: Font.DemiBold; font.features: Ui.digits } }
                        Column { id: told; x: 62; y: 16; width: parent.width - 80; spacing: 3
                            Text { width: parent.width; text: step.modelData[0]; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; elide: Text.ElideRight }
                            Say { width: parent.width; font.pixelSize: 13; text: step.modelData[1] } } } } } }

        // ---- On the way
        Item {
            visible: Bring.running || Bring.over; width: parent.width; height: 128
            Gem { anchors.fill: parent; radius: 20; body: 0.8; accent: Ui.red }
            Cover { x: 18; y: 18; width: 92; height: 92; radius: 14; picture: Music.picture(Bring.current?.image ?? "", 240) }
            Column {
                x: 130; width: parent.width - 130 - ends.width - 34; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                Text { width: parent.width; elide: Text.ElideRight; color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold; textFormat: Text.PlainText
                    text: Bring.running ? qsTr("Переношу: ") + Bring.done + qsTr(" из ") + Ui.plural(Bring.total, qsTr("песни"), qsTr("песен"), qsTr("песен")) : qsTr("Готово: ") + Ui.plural(Bring.taken, qsTr("песня"), qsTr("песни"), qsTr("песен")) + (Bring.taken < Bring.total ? qsTr(" из ") + Bring.total : "") }
                Rectangle { width: parent.width; height: 8; radius: 6; color: Ui.wash(0.14); Rectangle { height: 8; radius: 6; width: parent.width * (Bring.total ? Bring.done / Bring.total : 0); Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } } gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Ui.deep } GradientStop { position: 1; color: Ui.red } } } }
                Say { width: parent.width; elide: Text.ElideRight; wrapMode: Text.NoWrap; text: Bring.slow ? qsTr("YouTube просит не спешить, продолжу сам через несколько секунд") : Bring.running ? (Bring.current ? Bring.current.title + " · " + Music.byline(Bring.current) : qsTr("Ищу первую песню")) + (Bring.remains ? qsTr(" · осталось ") + Bring.remains : "")
                    : [Bring.doubts.length ? qsTr("проверить: ") + Bring.doubts.length : "", Bring.losses.length ? qsTr("не нашлось: ") + Bring.losses.length : ""].filter(Boolean).join(", ") || qsTr("Нашлись все песни") }
            }
            Row { id: ends; anchors.right: parent.right; anchors.rightMargin: 20; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                Pill { visible: Bring.running; name: "pause"; label: qsTr("Остановить"); onClicked: Bring.stop() }
                Pill { visible: Bring.over && !!Bring.job?.first; main: true; name: "right"; label: qsTr("Открыть"); onClicked: Bring.job.first === "liked" ? Ui.open("liked") : Bring.job.put > 1 ? Ui.open("library") : Ui.open("own", { id: Bring.job.first }) } }
        }
        Column {
            visible: Bring.doubts.length > 0; width: parent.width; spacing: 6
            Row { spacing: 14; Text { text: qsTr("Это те песни?"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter } Pill { implicitHeight: 34; name: "check"; label: qsTr("Да, все"); onClicked: Bring.settleAll() } }
            Say { width: parent.width; text: qsTr("Название или исполнитель совпали не до конца. Без вашего ответа они не добавятся.") }
            Repeater {
                model: Bring.doubts.slice(0, 40)
                Item { id: ask; required property var modelData; width: body.width; height: 64
                    Gem { anchors.fill: parent; radius: 12; body: 0.35; hand: near } HoverHandler { id: near }
                    Column { x: 18; width: parent.width * 0.32; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                        Text { width: parent.width; elide: Text.ElideRight; text: ask.modelData.want.title; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText }
                        Text { width: parent.width; elide: Text.ElideRight; text: Array.from(ask.modelData.want.artists ?? []).join(", "); color: Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText } }
                    Icon { x: parent.width * 0.32 + 26; anchors.verticalCenter: parent.verticalCenter; name: "right"; ink: "soft"; side: 18 }
                    Cover { x: parent.width * 0.32 + 58; y: 10; width: 44; height: 44; radius: 10; picture: Music.picture(ask.modelData.guess.image, 96) }
                    Column { x: parent.width * 0.32 + 114; width: parent.width - x - tools.width - 24; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                        Text { width: parent.width; elide: Text.ElideRight; text: ask.modelData.guess.title; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText }
                        Text { width: parent.width; elide: Text.ElideRight; text: Music.byline(ask.modelData.guess); color: Ui.soft; font.pixelSize: 12; textFormat: Text.PlainText } }
                    Row { id: tools; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                        Press { name: "play"; tip: qsTr("Послушать"); onClicked: Music.play([ask.modelData.guess], 0) }
                        Press { name: "check"; ink: "ink"; tip: qsTr("Да, это она"); onClicked: Bring.settle(ask.modelData.want, ask.modelData.guess) }
                        Press { id: more; name: "search"; tip: qsTr("Выбрать другую"); onClicked: Bring.other(ask.modelData.want, more.mapToItem(null, 0, more.height)) }
                        Press { name: "close"; tip: qsTr("Не добавлять"); onClicked: Bring.settle(ask.modelData.want, null) } }
                }
            }
            Say { visible: Bring.doubts.length > 40; text: qsTr("И ещё ") + (Bring.doubts.length - 40) }
        }
        Column {
            visible: Bring.losses.length > 0; width: parent.width; spacing: 6
            Text { text: qsTr("Не нашлось"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold }
            Repeater {
                model: Bring.losses.slice(0, 40)
                Item { id: lost; required property var modelData; width: body.width; height: 54
                    Gem { anchors.fill: parent; radius: 12; body: 0.25; hand: by } HoverHandler { id: by }
                    Text { x: 18; width: parent.width - 130; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: lost.modelData.title + " · " + Array.from(lost.modelData.artists ?? []).join(", "); color: Ui.ink; font.pixelSize: 14; textFormat: Text.PlainText }
                    Row { anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter
                        Press { id: seek; name: "search"; tip: qsTr("Поискать вручную"); onClicked: Bring.other(lost.modelData, seek.mapToItem(null, 0, seek.height)) }
                        Press { name: "close"; tip: qsTr("Пропустить"); onClicked: Bring.settle(lost.modelData, null) } }
                }
            }
            Say { visible: Bring.losses.length > 40; text: qsTr("И ещё ") + (Bring.losses.length - 40) }
        }

        // ---- What to take
        Row {
            visible: root.lists.length > 0 && !Bring.shelf.single && !Bring.running; spacing: 12
            Text { text: qsTr("Что перенести"); color: Ui.ink; font.pixelSize: 24; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
            Pill { main: true; name: "load"; label: Bring.picked ? qsTr("Перенести ") + Ui.plural(Bring.picked, qsTr("песню"), qsTr("песни"), qsTr("песен")) : qsTr("Выберите списки"); enabled: Bring.picked > 0; onClicked: { Bring.start(); root.contentY = 0 } }
            Pill { readonly property bool all: root.lists.every(list => Bring.picks[list.key]); name: all ? "close" : "check"; label: all ? qsTr("Снять всё") : qsTr("Выбрать всё"); onClicked: Bring.pickAll(!all) }
        }
        Say { visible: (Bring.shelf?.warnings.length ?? 0) > 0; width: parent.width; text: qsTr("Часть библиотеки прочитать не получилось. Можно открыть её ещё раз чуть позже.") }
        Flow {
            visible: root.lists.length > 0 && !Bring.shelf.single && !Bring.running; width: parent.width; spacing: 16
            Repeater {
                model: root.lists
                Item {
                    id: card
                    required property var modelData
                    readonly property bool on: Bring.picks[modelData.key] === true
                    width: 172; height: 232; scale: tap.pressed ? 0.97 : 1; Behavior on scale { NumberAnimation { duration: 140 } }
                    Accessible.role: Accessible.CheckBox; Accessible.name: modelData.name; Accessible.checked: on; Accessible.onPressAction: Bring.pick(modelData.key)
                    Gem { anchors.fill: parent; radius: 20; body: 0.5; chosen: card.on; hand: aim }
                    Cover { x: 12; y: 12; width: 148; height: 148; radius: 12; picture: Music.picture(card.modelData.image, 320); opacity: card.on ? 1 : 0.55; Behavior on opacity { NumberAnimation { duration: 200 } } }
                    Rectangle { x: 128; y: 18; width: 26; height: 26; radius: 8; color: card.on ? Ui.key : "#90100a0d"; border.color: card.on ? "transparent" : "#a0ffffff"; border.width: 1.5; Behavior on color { ColorAnimation { duration: 180 } }
                        Icon { anchors.centerIn: parent; name: "check"; ink: "white"; side: 16; scale: card.on ? 1 : 0; Behavior on scale { SpringAnimation { spring: 5; damping: 0.35 } } } }
                    Column { x: 14; y: 170; width: 146; spacing: 2
                        Text { width: parent.width; elide: Text.ElideRight; text: card.modelData.name; color: Ui.ink; font.pixelSize: 14; font.weight: Font.Medium; textFormat: Text.PlainText }
                        Text { width: parent.width; elide: Text.ElideRight; text: Ui.plural(card.modelData.songs.length, qsTr("песня"), qsTr("песни"), qsTr("песен")) + (Bring.memory[card.modelData.key] ? qsTr(" · обновить") : ""); color: Ui.soft; font.pixelSize: 12 } }
                    HoverHandler { id: aim; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: tap; onTapped: Bring.pick(card.modelData.key) }
                }
            }
        }
    }
}
