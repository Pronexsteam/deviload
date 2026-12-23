import QtQuick
// Where one thing gives way to another: the pages, the panels. The next one is built out of sight and bit by bit while the old one
// still stands; only when it is whole do they change, and only then does anything begin to move.
Item {
    id: root
    property string key               // what is wanted; "" for nothing
    property var kind: null           // gives the component for it
    property Loader now: null         // the place that is seen
    readonly property Item item: now ? now.item : null
    property Loader next: null        // the place where something is being built
    property Component dress: null    // laid over a place whose list has been moved
    property bool calmly: true        // not at the start of the program: there is nothing yet that could stop
    signal turned()
    property real since: 0
    property int took: 0              // milliseconds from the wish to the change, for the checks
    onKeyChanged: ask()
    Component.onCompleted: ask()
    property string asked: ""
    function ask() {
        if (key === asked) return
        asked = key; idle.stop(); since = Date.now()
        if (!key) { next = null; now = null; idle.restart(); return }
        const place = now === one ? two : one
        next = null; place.active = false; place.sourceComponent = kind(key); next = place
        place.asynchronous = calmly; place.active = true
        if (place.status === Loader.Ready) turn(place)
    }
    function turn(place) {
        if (place !== next) return
        now = place; next = null; took = Date.now() - since; turned(); idle.restart()
    }
    // What has been left is taken apart when the movement is over.
    Timer { id: idle; interval: 420; onTriggered: root.clear() }
    function clear() { for (const place of [one, two]) if (place !== now && place !== next) { place.active = false; place.sourceComponent = null } }
    // "Here" and not "enabled": a menu puts everything under it out of reach, and that must not take it out of sight.
    component Place: Loader {
        anchors.fill: parent; active: false; readonly property bool here: root.now === this; opacity: here ? 1 : 0; enabled: here; visible: here || root.next === this
        onStatusChanged: if (status === Loader.Ready) root.turn(this)
        layer.enabled: !!root.dress && here && (item?.contentY ?? 0) - (item?.originY ?? 0) > 1; layer.effect: root.dress
        Component.onCompleted: if (root.dress) System.calm(this)
    }
    Place { id: one }
    Place { id: two }
}
