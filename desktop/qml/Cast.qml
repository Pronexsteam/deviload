pragma Singleton
import QtQuick
// The song on a TV or speaker of the home network. Here it goes on without sound, in step with the device.
Item {
    id: root
    property var devices: []
    property bool searching: false
    property var device: null
    property string sent: ""
    property bool fresh: true
    function search() {
        if (searching) return
        searching = true
        Core.call("castDevices", {}, data => { searching = false; devices = Array.from(data ?? []) })
    }
    function start(one) { device = one; fresh = true; sent = ""; Music.away = true; put(); Music.said(qsTr("Включаю на «") + one.name + "»") }
    function stop(quiet) { if (!device) return; Core.call("castControl", { action: "stop" }); device = null; Music.away = false; if (!quiet) Music.said(qsTr("Звук снова здесь")) }
    function put() {
        if (!device || !Music.deckId || !Music.song || sent === Music.deckId) return
        sent = Music.deckId
        const args = { id: Music.song.id, url: String(Music.deck.source), title: Music.song.title, artist: Music.byline(Music.song), image: Music.picture(Music.song.image, 720), position: Music.position, playing: Music.wanted }
        if (fresh) args.device = device.id
        Core.call("castPlay", args, (data, error) => { if (error) { console.warn("Cast:", error); Music.said(qsTr("Устройство не ответило")); stop(true) } else fresh = false })
    }
    function send(action, value) { if (device && !fresh) Core.call("castControl", { action: action, value: value }) }
    Connections {
        target: Music; enabled: !!root.device
        function onDeckIdChanged() { root.put() }
        function onWantedChanged() { root.send(Music.wanted ? "play" : "pause") }
        function onSought() { if (!root.pulling) root.send("seek", Music.position) }
        function onVolumeChanged() { late.restart() }
    }
    Timer { id: late; interval: 200; onTriggered: root.send("volume", Music.volume) }
    property bool pulling: false
    // The device starts late and may be paused with its own remote: this window follows it.
    Timer {
        interval: 3000; repeat: true; running: !!root.device && !root.fresh
        onTriggered: Core.call("castStatus", {}, state => {
            if (!root.device) return
            if (!state || state.state === "gone") { root.stop(true); Music.said(qsTr("Связь с устройством пропала")); if (Music.playing) Music.toggle(); return }
            if (state.state === "playing" && state.position > 1 && Math.abs(state.position - Music.position) > 2.5) { root.pulling = true; Music.seek(state.position); root.pulling = false }
        })
    }
    readonly property var choices: (device ? [["check", device.name, () => true], ["close", qsTr("Вернуть звук сюда"), () => stop()]] : [])
        .concat(devices.filter(one => one.id !== device?.id).map(one => ["tv", one.name, () => start(one)]),
            searching ? [["search", qsTr("Ищу устройства…"), () => true]] : [["search", devices.length ? qsTr("Искать ещё") : qsTr("Ничего не нашлось. Ещё раз"), () => { search(); return true }]])
}
