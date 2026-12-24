import QtQuick
import QtQuick.Controls.Basic
import "cut.mjs" as Sums
import "vault.mjs" as Vaults
// The first page of the video editor: the last project as a film on a table, ways to begin a new one that do the work by
// themselves, the listener's own videos to begin with, and the older projects.
Flickable {
    id: root
    required property var stage
    readonly property real wide: width - 2 * Ui.margin
    readonly property var last: Cut.list[0] ?? null
    readonly property var films: Vault.items.filter(one => one.kind === "video" && !one.gone).slice(0, 18)
    contentHeight: page.height + 120; boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: Scroll {}
    Component.onCompleted: if (Ui.section === "cut") Cut.open()
    onEnabledChanged: if (enabled) Cut.open()
    Column {
        id: page
        x: Ui.margin; y: Ui.browY; width: root.wide; spacing: 28
        Item { width: starts.width; height: starts.height; Spot { name: "cut-new"; round: Ui.brow / 2 }
            Row { id: starts; spacing: 10; Pill { height: Ui.brow; main: true; name: "plus"; label: qsTr("Новый проект"); onClicked: Cut.fresh() } Pill { height: Ui.brow; name: "folder"; label: qsTr("Начать с файлов"); onClicked: Ui.pick("cutFiles") } } }
        Title { visible: !root.last; width: parent.width; text: qsTr("Соберите своё видео"); note: qsTr("Склейте видео, положите под них песню, и склейки сами встанут под её удары.") }
        CutLast { visible: !!root.last; width: parent.width; entry: root.last }
        Column { width: parent.width; spacing: 14
            Item { width: parent.width; height: 28
                Text { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Начать с готового приёма"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold }
                Text { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; visible: !!Cut.wish && root.films.length > 0; text: qsTr("Теперь выберите видео"); color: Ui.soft; font.pixelSize: 13 } }
            Recipes { width: parent.width; spot: "cut-ways"; items: Cut.wishes; at: Cut.wishes.findIndex(one => one.id === Cut.wish)
                onPicked: index => { const id = Cut.wishes[index].id; Cut.wish = Cut.wish === id ? "" : id; if (Cut.wish && !root.films.length) Ui.pick("cutFiles") } } }
        Strip { width: parent.width; title: Cut.wish ? Cut.wishes.find(one => one.id === Cut.wish).name + qsTr(": какое видео?") : qsTr("Ваши видео"); items: root.films
            delegate: Later { id: reel_; sourceComponent: Still { readonly property var modelData: reel_.modelData; side: reel_.width; picture: Vault.face(modelData); title: modelData.title; note: [modelData.channel, Vaults.bytes(modelData.bytes)].filter(one => one).join(" · "); badge: modelData.duration > 0 ? Sums.clock(modelData.duration) : ""
                deed: Cut.wishes.find(one => one.id === Cut.wish)?.sign ?? "cut"; onChosen: Cut.fresh([modelData.key]) } } }
        Strip { width: parent.width; title: qsTr("Другие проекты"); items: Cut.list.slice(1)
            delegate: Later { id: work_; sourceComponent: Still { readonly property var modelData: work_.modelData; side: work_.width; readonly property var project: modelData.data
                picture: Vault.face(Vault.map.get(project.clips[0].key) ?? null); title: project.name || qsTr("Без названия"); note: Cut.about(modelData); badge: Sums.clock(Sums.total(Sums.layout(project.clips)))
                deed: "cut"; aside: modelData.theirs ? "" : "trash"; tip: qsTr("Удалить проект"); onChosen: Cut.edit(modelData.id); onOther: Cut.forget(modelData.id) } } }
    }
}
