import QtQuick
Flickable {
    id: root
    contentHeight: body.height + 240; boundsBehavior: Flickable.StopAtBounds
    property string at: ""
    Component.onCompleted: if (at === "diary") Qt.callLater(() => contentY = Math.max(0, Math.min(contentHeight - height, diary.mapToItem(body, 0, 0).y + body.y - 90)))
    component Pick: Pill { implicitHeight: 34 }
    function devices(list, now, name, button) { const row = one => [one.id === now ? "check" : "", one.name, () => Music[name] = one.id]; Ui.menu(null, { choices: () => [[now ? "" : "check", qsTr("Как в системе"), () => Music[name] = ""]].concat(list.map(row)) }, button.mapToItem(null, button.width - 268, button.height + 6)) }
    // Settings of one kind lie together on one card.
    component Group: Column {
        id: group
        property string title
        default property alias rows: inside.data
        width: parent.width; spacing: 10
        Text { text: group.title; color: Ui.ink; font.pixelSize: 16; font.weight: Font.DemiBold; leftPadding: 4 }
        Item { width: parent.width; height: inside.height - 1; clip: true
            Rectangle { anchors.fill: parent; radius: 18; color: Ui.light ? "#a6ffffff" : Ui.wash(0.045) }
            Column { id: inside; width: parent.width } }
    }
    Column {
        id: body
        readonly property bool wide: root.width > 1080
        readonly property real part: wide ? (Math.min(1360, root.width - 24) - 24) / 2 : Math.min(860, root.width - 24)
        y: Ui.head; width: root.width - 24; spacing: 18
        Text { text: qsTr("Настройки"); color: Ui.ink; font.pixelSize: 32; font.weight: Font.DemiBold; font.letterSpacing: -0.7 }
        Grid { columns: body.wide ? 2 : 1; columnSpacing: 24; rowSpacing: 26
            Column { width: body.part; spacing: 26
                Group { title: qsTr("Вид и язык")
                    SettingRow { icon: "theme"; label: qsTr("Тема"); note: Ui.theme.name + ": " + Ui.theme.note; plain: true; Pick { label: qsTr("Выбрать"); onClicked: Ui.side = "looks" } }
                    SettingRow { icon: "globe"; label: qsTr("Язык"); note: qsTr("Плеер перезапустится, музыка останется на том же месте"); plain: true
                        Chips { readonly property var all: ["ru", "en", "es"]; labels: ["Русский", "English", "Español"]; at: all.indexOf(Ui.language); onPicked: index => Ui.speak(all[index]) } }
                    SettingRow { icon: "grow"; label: qsTr("Размер интерфейса"); note: qsTr("Программа перезапустится, музыка останется на том же месте"); plain: true
                        Chips { readonly property var all: [0.9, 1, 1.1, 1.25]; labels: ["90 %", "100 %", "110 %", "125 %"]; at: all.findIndex(one => Math.abs(one - System.size()) < 0.01); onPicked: index => { if (index === at) return; System.setSize(all[index]); Ui.again() } } }
                    SettingRow { icon: "film"; label: qsTr("Живые обложки"); note: qsTr("Планета показывает движущуюся обложку песни или кадры её клипа"); plain: true
                        Chips { readonly property var all: ["off", "art", "clip"]; labels: [qsTr("Нет"), qsTr("Только обложки"), qsTr("И клипы")]; at: all.indexOf(Ui.living); onPicked: index => Ui.living = all[index] } }
                    SettingRow { icon: "theme"; label: qsTr("Обложка на всё окно"); note: qsTr("В теме Ambient обложка песни становится фоном всего плеера"); on: Ui.wide; onFlipped: Ui.choose("wide", !Ui.wide) }
                    SettingRow { icon: "keys"; label: qsTr("Слова латиницей"); note: qsTr("Строка латинскими буквами под японским, корейским, китайским и другими текстами"); on: Verse.letters; onFlipped: Verse.letters = !Verse.letters } }
                Group { title: qsTr("Звук")
                    SettingRow { icon: "tone"; label: qsTr("Эквалайзер и настроения"); note: qsTr("Сейчас: ") + Tone.name; plain: true; Pick { label: qsTr("Открыть"); onClicked: Ui.aside("sound") } }
                    SettingRow { icon: "blend"; label: qsTr("Плавный переход"); note: qsTr("Конец одной песни накладывается на начало следующей"); plain: true
                        Chips { readonly property var all: [0, 3, 6, 10]; labels: [qsTr("Нет"), qsTr("3 с"), qsTr("6 с"), qsTr("10 с")]; at: all.indexOf(Music.cross); onPicked: index => Music.cross = all[index] } }
                    SettingRow { icon: "after"; label: qsTr("Без пауз"); note: Music.cross ? qsTr("Сейчас работает плавный переход") : qsTr("Следующая песня начинается точно там, где кончилась эта"); on: Music.seamless && !Music.cross; onFlipped: { if (Music.cross) { Music.cross = 0; Music.seamless = true } else Music.seamless = !Music.seamless } }
                    SettingRow { icon: "wave"; label: qsTr("Диджей-микс"); note: qsTr("Следующая песня входит в такт и подстраивает темп под эту"); on: Music.mixing; onFlipped: Music.mixing = !Music.mixing }
                    SettingRow { icon: "speed"; label: qsTr("Скорость"); note: qsTr("Высота голоса не меняется"); plain: true
                        Chips { readonly property var all: [0.75, 1, 1.25, 1.5]; labels: all.map(one => one + "×"); at: all.indexOf(Music.speed); onPicked: index => Music.hurry(all[index]) } }
                    SettingRow { icon: "sound"; label: qsTr("Колонки"); note: Music.speakerName || (Music.speaker ? qsTr("Выбранное устройство отключено. Играю через обычное") : qsTr("Как в системе: ") + (Music.speakers.find(one => one.usual)?.name ?? qsTr("нет устройств"))); plain: true; Pick { id: outs; label: qsTr("Выбрать"); onClicked: root.devices(Music.speakers, Music.speaker, "speaker", outs) } }
                    SettingRow { visible: Qt.platform.os === "windows"; icon: "direct"; label: qsTr("Прямой вывод"); on: Music.direct; onFlipped: Music.direct = !Music.direct
                        note: !Music.direct ? qsTr("Мимо микшера Windows, с частотой самой песни. Другие программы в это время молчат") : Dj.on ? qsTr("Подождёт: с голосом диджея напрямую нельзя") : Sound.refusal ? qsTr("Устройство не пустило напрямую. Играю как обычно") : Sound.passes ? qsTr("Сейчас: ") + Number(Sound.rate / 1000).toLocaleString(Qt.locale(Ui.language), "f", Sound.rate % 1000 ? 1 : 0) + qsTr(" кГц, ") + Sound.depth + qsTr(" бит") : qsTr("Включится со следующей песней или после паузы") }
                    SettingRow { icon: "mic"; label: qsTr("Микрофон"); note: (Music.micName || qsTr("Как в системе: ") + (Music.mics.find(one => one.usual)?.name ?? qsTr("нет микрофона"))) + qsTr(". Нужен только для «Что играет?»"); plain: true; Pick { id: ins; label: qsTr("Выбрать"); onClicked: root.devices(Music.mics, Music.mic, "mic", ins) } }
                    SettingRow { icon: "pause"; label: qsTr("Уступать другим программам"); note: qsTr("Когда звучит видео или звонок, музыка встаёт на паузу и потом продолжается"); on: Perks.polite; onFlipped: Perks.polite = !Perks.polite } }
                Group { title: qsTr("Скачивание")
                    SettingRow { icon: "load"; label: qsTr("Формат песен"); note: Perks.kind === "m4a" ? qsTr("Звук остаётся таким, каким пришёл, без повторного сжатия") : qsTr("Открывается везде, но звук сжимается ещё раз"); plain: true
                        Chips { readonly property var all: ["m4a", "mp3"]; labels: ["M4A", "MP3"]; at: all.indexOf(Perks.kind); onPicked: index => Perks.kind = all[index] } }
                    SettingRow { icon: "load"; label: qsTr("Скачанные песни"); note: System.folder(); plain: true; Pick { visible: !!Perks.saved; label: qsTr("Показать последнюю"); onClicked: System.reveal(Perks.saved) } }
                    SettingRow { icon: "folder"; label: qsTr("Резервная копия библиотеки"); note: qsTr("Избранное, плейлисты и история одним файлом"); plain: true
                        Pick { label: qsTr("Сохранить"); onClicked: Ui.keep("devil-music-profile.json", JSON.stringify(Files.profile())) } Pick { label: qsTr("Открыть"); onClicked: Ui.pick("profile") } }
                    SettingRow { icon: "load"; label: qsTr("Загрузчик"); note: Loads.engine ? "yt-dlp " + Loads.engine : qsTr("yt-dlp обновляется сам раз в день: сайты часто меняются"); plain: true; Pick { label: Loads.renewing ? qsTr("Обновляю…") : qsTr("Обновить сейчас"); onClicked: Loads.renew(true) } } } }
            Column { width: body.part; spacing: 26
                Group { title: qsTr("Что играет дальше")
                    SettingRow { icon: "wave"; label: qsTr("Музыка без конца"); note: qsTr("Когда очередь кончится, пойдут похожие песни"); on: Music.endless; onFlipped: Music.endless = !Music.endless }
                    SettingRow { icon: "smart"; label: qsTr("Новое в умном перемешивании"); note: qsTr("Сколько незнакомых песен подмешивать к вашим"); plain: true
                        Chips { readonly property var all: [0, 0.15, 0.25, 0.5]; labels: [qsTr("Нет"), qsTr("Мало"), qsTr("Четверть"), qsTr("Половина")]; at: all.indexOf(Music.share); onPicked: index => { Music.share = all[index]; if (Music.smart) Music.enrich() } } }
                    SettingRow { icon: "hide"; label: qsTr("Не предлагать"); note: Music.hidden.size + Music.blocked.size ? [Music.hidden.size ? Ui.plural(Music.hidden.size, qsTr("песня"), qsTr("песни"), qsTr("песен")) : "", Music.blocked.size ? Ui.plural(Music.blocked.size, qsTr("артист"), qsTr("артиста"), qsTr("артистов")) : ""].filter(one => one).join(", ") : qsTr("Скрытых песен и артистов нет"); plain: true; Pick { label: qsTr("Посмотреть"); onClicked: Ui.open("hidden") } }
                    SettingRow { icon: "skip"; label: qsTr("Пропускать немузыку"); note: qsTr("Заставки, разговоры и титры в клипах. По отметкам слушателей SponsorBlock"); on: Perks.skipping; onFlipped: Perks.skipping = !Perks.skipping }
                    SettingRow { icon: "voice"; label: qsTr("Диджей"); note: qsTr("Живой голос между песнями: здоровается, шутит, подводит к следующей"); on: Dj.on; onFlipped: Dj.toggle() }
                    SettingRow { visible: Dj.on; icon: "voice"; label: qsTr("Как часто говорить"); note: qsTr("Сколько песен между репликами"); plain: true
                        Chips { readonly property var all: ["rare", "sometimes", "often"]; labels: [qsTr("Редко"), qsTr("Иногда"), qsTr("Часто")]; at: all.indexOf(Dj.often); onPicked: index => Dj.often = all[index] } }
                    SettingRow { icon: "moon"; label: qsTr("Таймер сна"); note: Perks.sleeping ? qsTr("Осталось: ") + Perks.sleeping : qsTr("Музыка сама плавно затихнет"); plain: true
                        Chips { id: nap; readonly property var all: [0, 15, 30, 60, -1]; property int last: 0; labels: [qsTr("Нет"), "15", "30", qsTr("60 мин"), qsTr("Песня")]; at: Music.stopAfter ? 4 : !Perks.sleeping ? 0 : last || -1; onPicked: index => { last = index; Perks.sleep(all[index]) } } } }
                Group { title: qsTr("С друзьями и телефоном")
                    SettingRow { icon: "room"; label: qsTr("Слушать вместе"); note: qsTr("Комната по ссылке: у друга играет та же секунда той же песни"); plain: true; Pick { label: qsTr("Открыть"); onClicked: Ui.aside("room") } }
                    SettingRow { icon: "phone"; label: qsTr("Пульт с телефона"); note: qsTr("Отсканируйте код, и музыкой управляет телефон в той же сети"); plain: true; Pick { label: qsTr("Открыть"); onClicked: Ui.aside("phone") } }
                    SettingRow { icon: "person"; label: qsTr("Показывать в Discord"); note: qsTr("Друзья увидят, что вы слушаете"); on: Perks.discord; onFlipped: Perks.discord = !Perks.discord } }
                Group { id: diary; title: qsTr("Счётчик песен и аккаунт")
                    SettingRow { icon: "stats"; label: "ListenBrainz"; note: Diary.status.listenbrainz ? qsTr("Песни идут на страницу ") + Diary.status.listenbrainz + (Diary.status.pending ? qsTr(". Ждут отправки: ") + Diary.status.pending : "") : Diary.trouble || qsTr("Открытый дневник прослушиваний. Токен есть в профиле на listenbrainz.org"); plain: true
                        Entry { id: token; visible: !Diary.status.listenbrainz; width: 210; hint: qsTr("Ваш токен"); limit: 60; secret: true; onAccepted: go.clicked() }
                        Pick { id: go; anchors.verticalCenter: parent.verticalCenter; label: Diary.status.listenbrainz ? qsTr("Отключить") : Diary.busy ? qsTr("Проверяю…") : qsTr("Подключить"); enabled: !Diary.busy; onClicked: { if (Diary.status.listenbrainz) return Diary.drop("listenbrainz"); if (!token.text.trim()) return Qt.openUrlExternally("https://listenbrainz.org/settings/"); Diary.connect_(token.text.trim()); token.clear() } } }
                    SettingRow { visible: Diary.status.lastfmAvailable === true; icon: "stats"; label: "Last.fm"; note: Diary.status.lastfm ? qsTr("Подключён: ") + Diary.status.lastfm : Diary.status.lastfmWaiting ? qsTr("Разрешите доступ в браузере и вернитесь сюда") : qsTr("Вход открывается в браузере"); plain: true
                        Pick { label: Diary.status.lastfm ? qsTr("Отключить") : Diary.status.lastfmWaiting ? qsTr("Готово") : qsTr("Подключить"); enabled: !Diary.busy; onClicked: Diary.status.lastfm ? Diary.drop("lastfm") : Diary.status.lastfmWaiting ? Diary.finish() : Diary.begin() } }
                    SettingRow { icon: "heart"; label: qsTr("Лайки из YouTube Music"); note: !Diary.account ? qsTr("Сначала войдите в YouTube") : Diary.reading ? qsTr("Читаю ваши лайки…") : qsTr("Раз в день приносит новые лайки сюда. В аккаунте ничего не меняется"); plain: !Diary.account; on: Diary.likes; onFlipped: Diary.likes = !Diary.likes } }
                Group { title: qsTr("Программа")
                    SettingRow { icon: "ear"; label: qsTr("Знакомство с программой"); note: qsTr("Покажу ещё раз, где что лежит"); plain: true; Pick { label: qsTr("Показать"); onClicked: Ui.guide("") } }
                    SettingRow { icon: "mini"; label: qsTr("Прятаться к часам"); note: qsTr("Крестик убирает окно, музыка и загрузки идут дальше. Закрыть совсем: Ctrl+Q"); on: Ui.tray; onFlipped: Ui.tray = !Ui.tray }
                    SettingRow { id: early; property bool now: System.early(); icon: "bolt"; label: qsTr("Запускаться вместе с компьютером"); note: qsTr("Тихо, без окна. Планы и новое с каналов скачаются сами"); on: now; onFlipped: { System.setEarly(!now); now = System.early() } }
                    SettingRow { id: way; property string now: ""; icon: "globe"; label: qsTr("Прокси"); note: now ? qsTr("Музыка и загрузки идут через него") : qsTr("Например socks5://127.0.0.1:1080. Пусто: напрямую"); plain: true
                        Component.onCompleted: Core.call("proxy", {}, data => { way.now = proxy.text = data ?? "" })
                        Entry { id: proxy; width: 250; hint: qsTr("Адрес прокси"); limit: 200; onAccepted: set.clicked() }
                        Pick { id: set; anchors.verticalCenter: parent.verticalCenter; label: qsTr("Сохранить"); onClicked: Core.call("proxy", { proxy: proxy.text.trim() }, (data, error) => { if (error) return Music.said(qsTr("Такой адрес прокси не подходит")); way.now = proxy.text = data; System.way(data); Music.said(data ? qsTr("Прокси включён") : qsTr("Прокси выключен")) }) } }
                    SettingRow { icon: "bolt"; label: qsTr("Обновления"); note: Fresh.line; plain: true; Pick { visible: !Fresh.bringing && !Fresh.asking; label: Fresh.file ? qsTr("Перезапустить") : Fresh.version ? (Fresh.can ? qsTr("Обновить") : qsTr("Открыть страницу")) : qsTr("Проверить"); onClicked: Fresh.go() } } }
                Group { title: qsTr("Кто помогает Deviload"); Thanks { bare: true; width: parent.width } }
                Item {
                    width: parent.width; height: 64
                    HoverHandler { onHoveredChanged: if (hovered && !sign.busy) sign.play() }
                    Pill { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; label: qsTr("Что нового"); onClicked: Ui.news() }
                    Mark { id: sign; x: 4; anchors.verticalCenter: parent.verticalCenter; side: 46 }
                    Column { x: 64; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                        Text { text: "Deviload"; color: Ui.ink; font.pixelSize: 16; font.weight: Font.DemiBold }
                        Text { text: qsTr("Версия ") + Fresh.own; color: Ui.soft; font.pixelSize: 13 } } } } }
    }
}
