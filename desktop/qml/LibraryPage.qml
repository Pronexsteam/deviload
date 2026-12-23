import QtQuick
import QtQuick.Controls.Basic
Flickable {
    id: root
    property bool later: false
    Component.onCompleted: { Files.ask(); gather.restart() }
    // The playlists stand at once; the shelves are built when the page has come to rest, one in a frame, so nothing halts on the way in.
    property int built: 0
    Timer { interval: root.built ? 16 : 300; repeat: true; running: root.built < 4; onTriggered: root.built++ }
    // What the listener has, read out of the favourites and the playlists: whose songs, from which albums, what came last.
    property string kind: ""          // "", "lists", "artists", "albums": what the page shows
    property var artists: []
    property var albums: []
    readonly property var lately: Music.liked.slice(0, 20)
    Connections { target: Music; function onLikedChanged() { gather.restart() } function onListsChanged() { gather.restart() } }
    Connections { target: Follow; function onArtistsChanged() { gather.restart() } }
    Timer { id: gather; interval: 340; onTriggered: root.read() }
    function read() {
        const by = new Map(), from = new Map(), seen = new Set(), many = n => Ui.plural(n, qsTr("песня"), qsTr("песни"), qsTr("песен"))
        const take = list => { for (const song of list) {
            if (song.kind !== "song" || seen.has(song.id)) continue
            seen.add(song.id); const name = song.artists?.[0] ?? "", album = Music.release(song)
            if (name) { const one = by.get(name.toLowerCase()); if (one) one.n++; else by.set(name.toLowerCase(), { id: "of:" + name, kind: "artist", title: name, image: song.image, n: 1, find: name }) }
            if (album) { const key = album + "|" + name, one = from.get(key); if (one) one.n++; else from.set(key, { id: "from:" + key, kind: "album", title: album, by: name, image: song.image, n: 1, find: (name + " " + album).trim() }) }
        } }
        take(Music.liked); for (const list of Music.lists) take(list.songs)
        // Those who are followed come first, with their own faces.
        const known = Follow.artists.map(one => { by.delete(one.title.toLowerCase()); return one })
        artists = known.concat(Array.from(by.values()).sort((a, b) => b.n - a.n).map(one => Object.assign(one, { subtitle: many(one.n) }))).slice(0, 60)
        albums = Array.from(from.values()).sort((a, b) => b.n - a.n).map(one => Object.assign(one, { subtitle: one.by ? one.by + " · " + many(one.n) : many(one.n) })).slice(0, 60)
    }
    contentHeight: body.height + 240; boundsBehavior: Flickable.StopAtBounds
    readonly property var cards: [{ id: "liked", kind: "liked", title: qsTr("Избранное"), subtitle: Ui.plural(Music.liked.length, qsTr("песня"), qsTr("песни"), qsTr("песен")), image: Music.liked[0]?.image ?? "", images: Music.faces(Music.liked) }]
        .concat(Music.lists.map(list => ({ id: list.id, kind: "own", title: list.title, subtitle: Ui.plural(list.songs.length, qsTr("песня"), qsTr("песни"), qsTr("песен")), image: Music.faces(list.songs)[0] ?? "", images: Music.faces(list.songs) })))
    Column {
        id: body
        y: Ui.head; width: root.width - 24; spacing: 24
        Text { text: qsTr("Библиотека"); color: Ui.ink; font.pixelSize: 32; font.weight: Font.DemiBold; font.letterSpacing: -0.7; bottomPadding: -8 }
        Flow { width: parent.width; spacing: 10
            Chips { side: 40; readonly property var all: ["", "lists", "artists", "albums"]; labels: [qsTr("Всё"), qsTr("Плейлисты"), qsTr("Артисты"), qsTr("Альбомы")]; at: all.indexOf(root.kind); onPicked: index => { root.kind = all[index]; root.contentY = 0 } }
            Item { width: 6; height: 1 }
            Pill { name: "plus"; label: qsTr("Новый плейлист"); onClicked: Ui.begin() }
            Pill { name: "link"; label: Bring.running ? qsTr("Переношу ") + Bring.done + qsTr(" из ") + Bring.total : qsTr("Перенос музыки"); onClicked: Ui.open("bring") }
            Pill { name: "phone"; label: qsTr("Синхронизация с iPhone"); onClicked: Ui.aside("sync") } }
        Item {
            visible: !!Files.waiting && (Files.waiting.songs > 0 || Files.waiting.lists.length > 0) && !root.later
            width: Math.min(parent.width, 860); height: 92
            Gem { anchors.fill: parent; radius: 20; body: 0.8; accent: Ui.red }
            Icon { x: 24; anchors.verticalCenter: parent.verticalCenter; name: "heart"; ink: "red"; side: 28 }
            Column { x: 70; width: parent.width - 330; anchors.verticalCenter: parent.verticalCenter; spacing: 3
                Text { text: qsTr("Ваша музыка из Deviload"); color: Ui.ink; font.pixelSize: 16; font.weight: Font.DemiBold }
                Text { width: parent.width; elide: Text.ElideRight; color: Ui.soft; font.pixelSize: 13; text: Files.waiting ? [Files.waiting.liked.length ? Ui.plural(Files.waiting.liked.length, qsTr("лайк"), qsTr("лайка"), qsTr("лайков")) : "", Files.waiting.lists.length ? Ui.plural(Files.waiting.lists.length, qsTr("плейлист"), qsTr("плейлиста"), qsTr("плейлистов")) : ""].filter(one => one).join(qsTr(" и ")) + qsTr(", копия от ") + new Date(Files.there.at * 1000).toLocaleDateString(Qt.locale(), "d MMMM") : "" } }
            Row { anchors.right: parent.right; anchors.rightMargin: 20; anchors.verticalCenter: parent.verticalCenter; spacing: 10
                Pill { name: "load"; label: qsTr("Перенести"); main: true; onClicked: { const got = Files.adopt(Files.there.profile); Music.said(qsTr("Перенесено песен: ") + got.songs) } }
                Press { name: "close"; tip: qsTr("Не сейчас"); anchors.verticalCenter: parent.verticalCenter; onClicked: root.later = true } }
        }
        // A wall of one kind is built when it is asked for, and holds whole cards from line to line like a shelf.
        component Wall: Flow {
            id: wall
            property var items: []
            readonly property var fit: Ui.fit(width)
            width: parent?.width ?? 0; spacing: fit.gap
            Repeater { model: wall.items; Card { required property var modelData; side: wall.fit.side; item: modelData; onChosen: item.kind === "liked" ? Ui.open("liked") : Ui.go(item) } }
        }
        Wall { visible: root.kind === "" || root.kind === "lists"; items: root.cards }
        Shelf { visible: root.kind === "" && items.length > 0; port: root; above: body.y; width: parent.width; section: ({ title: qsTr("Добавлено недавно"), items: root.built > 0 ? root.lately : [] }) }
        Shelf { visible: root.kind === "" && items.length > 0; port: root; above: body.y; width: parent.width; section: ({ title: qsTr("Ваши артисты"), items: root.built > 1 ? root.artists : [] }) }
        Shelf { visible: root.kind === "" && items.length > 0; port: root; above: body.y; width: parent.width; section: ({ title: qsTr("Ваши альбомы"), items: root.built > 2 ? root.albums : [] }) }
        Shelf { visible: root.kind === "" && items.length > 0; port: root; above: body.y; width: parent.width; section: ({ title: qsTr("Новое у ваших артистов"), items: root.built > 3 ? Follow.fresh : [] }) }
        Loader { width: parent.width; active: root.kind === "artists"; visible: active; sourceComponent: Wall { items: root.artists } }
        Loader { width: parent.width; active: root.kind === "albums"; visible: active; sourceComponent: Wall { items: root.albums } }
        Blank { visible: (root.kind === "artists" && !root.artists.length) || (root.kind === "albums" && !root.albums.length); anchors.horizontalCenter: parent.horizontalCenter; name: "heart"; note: qsTr("Здесь соберётся то, что вы отметите сердцем или положите в плейлист"); Pill { name: "search"; label: qsTr("Найти музыку"); onClicked: Ui.search() } }
    }
}
