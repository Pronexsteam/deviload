pragma Singleton
import QtQuick
// How the listener's own files sound, for the covers drawn from it: one file at a time is listened to, the one asked for last first.
QtObject {
    id: root
    property var known: ({})
    property var line: []
    property bool busy: false
    function ask(key) { if (!key || known[key] || line.includes(key)) return; line.push(key); turn.restart() }
    property Timer turn: Timer { interval: 200; onTriggered: root.next() }
    function next() {
        if (busy || !line.length) return
        const key = line.pop()
        busy = true
        Core.call("cutWave", { key: key }, data => { const now = Object.assign({}, known); now[key] = data?.bins ? data : { bins: 0 }; known = now; busy = false; next() })
    }
}
