import QtQuick
import "loads.mjs" as Sums
// One that has come: a press plays it, the dots tell what else can be done.
Still {
    id: root
    required property var modelData
    picture: modelData.image; title: modelData.title; note: Loads.about(modelData)
    badge: modelData.length > 0 && !modelData.list ? Sums.clock(modelData.length) : ""; sign: modelData.list ? "list" : "film"
    sound: modelData.audio && !modelData.list && !modelData.image; song: sound ? Vault.items.find(one => one.file === modelData.file)?.key ?? "" : ""
    deed: modelData.list ? "folder" : "play"; aside: "dots"; tip: qsTr("Ещё")
    onChosen: Loads.play(modelData)
    onOther: Loads.ask(modelData, root.mapToItem(null, width - 30, height))
    onAsked: at => Loads.ask(modelData, at)
}
