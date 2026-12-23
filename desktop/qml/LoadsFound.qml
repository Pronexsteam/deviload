import QtQuick
import "loads.mjs" as Sums
import "halls.mjs" as Halls
// What was found by the words in the slot: films, lists and channels. A press opens the choice, the key on the picture brings it
// at once the way it was brought last time.
Column {
    id: root
    spacing: 18
    readonly property var fit: Halls.frames(width, 236)
    Text { visible: root.blank || Loads.found.length > 0; text: qsTr("На YouTube"); color: Ui.ink; font.pixelSize: 20; font.weight: Font.DemiBold; font.letterSpacing: -0.3 }
    // Looking: quiet places where the films will be, so the page does not jump.
    readonly property bool blank: Loads.searching && !Loads.found.length
    Text { visible: !!Loads.lost; text: Loads.lost; color: Ui.soft; font.pixelSize: 14; topPadding: 6 }
    Grid {
        columns: root.fit.many; columnSpacing: root.fit.gap; rowSpacing: 22
        Repeater {
            model: root.blank ? root.fit.many * 2 : 0
            Column { spacing: 9
                Rectangle { width: root.fit.side; height: Math.round(width * 9 / 16); radius: 10; color: Ui.wash(0.06) }
                Rectangle { width: root.fit.side * 0.72; height: 12; radius: 6; color: Ui.wash(0.06) }
                Rectangle { width: root.fit.side * 0.4; height: 10; radius: 5; color: Ui.wash(0.04) } }
        }
        Repeater {
            model: Loads.found
            Later { id: place; width: root.fit.side; height: Math.round(width * 9 / 16) + 48
                sourceComponent: Still {
                    readonly property var one: place.modelData
                    side: root.fit.side; picture: one.image ?? ""; title: one.title; sign: one.kind === "channel" ? "person" : one.kind === "list" ? "list" : "film"
                    note: one.kind === "channel" ? qsTr("Канал") + (one.followers ? " · " + one.followers : "") : one.kind === "list" ? qsTr("Плейлист") + (one.channel ? " · " + one.channel : "") : one.channel ?? ""
                    badge: one.live ? qsTr("В эфире") : one.seconds ? Sums.clock(one.seconds) : one.kind === "list" ? one.count ?? "" : ""
                    deed: "tone"; aside: one.kind === "video" ? "load" : ""; tip: qsTr("Скачать сразу")
                    onChosen: Loads.pick(one)
                    onOther: Loads.bring(Loads.address(one)) } }
        }
    }
    Pill { visible: !!Loads.further && Loads.found.length > 0; anchors.horizontalCenter: parent.horizontalCenter; name: "more"; label: Loads.searching ? qsTr("Ищу…") : qsTr("Ещё"); onClicked: if (!Loads.searching) Loads.search(true) }
}
