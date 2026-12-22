pragma Singleton
import QtQuick
import "qr.mjs" as Code
// The phone as a remote: a page on the home network, opened by a code on the screen.
Item {
    id: root
    property string url: ""
    property bool on: false
    property bool busy: false
    property bool near: false          // a phone is looking right now
    property string trouble: ""
    readonly property var code: url ? Code.qr(url) : []
    function hex(color) { return "#" + String(color).slice(-6) }
    function state_() {
        const song = Music.song, line = Verse.lines[Verse.lineAt(Music.position + 0.1, -1)]
        return {
            player: { title: song?.title ?? "", artist: Music.byline(song), image: Music.picture(song?.image, 1024), theme: "ambient", id: song?.id ?? "", artists: Array.from(song?.artists ?? []), active: !!song, playing: Music.playing, previousEnabled: !!song && !Music.led, nextEnabled: !!song && !Music.led, position: Music.position, duration: Music.duration, volume: Music.muted ? 0 : Music.volume, rate: Math.max(0.5, Math.min(2, Music.pace)), repeat: Music.repeat, shuffle: Music.shuffled,
                queue: Music.queue.slice(Music.index + 1, Music.index + 31).map(one => ({ id: one.id, title: one.title, artist: Music.byline(one) })) },
            lang: Ui.language, lyric: { id: song?.id ?? "", line: line && Music.position < line.end + 3 ? { text: line.text, at: line.at, end: line.end } : {}, position: Music.position, playing: Music.playing, rate: Music.pace },
            labels: { red: hex(Ui.red), high: hex(Ui.high), deep: hex(Ui.deep), ink: hex(Ui.ink), soft: hex(Ui.soft), back: hex(Ui.panel), light: Ui.light ? "1" : "", liked: Music.isLiked(song) ? "1" : "", smart: Music.smart ? "1" : "" }
        }
    }
    function start() {
        if (busy || on) return
        busy = true; trouble = ""
        Core.call("phoneStart", state_(), (data, error) => {
            busy = false
            if (!data) { trouble = /No local network/.test(error) ? qsTr("Компьютер не в сети. Подключите его к тому же Wi-Fi, что и телефон.") : qsTr("Пульт не запустился. Попробуйте ещё раз."); return }
            url = data.url; near = data.connected; on = true
        })
    }
    function stop() { on = near = false; url = ""; Core.call("phoneStop", {}) }
    onOnChanged: Verse.readers += on ? 1 : -1
    property bool telling: false
    function tell() { if (!on || telling) return; telling = true; Core.call("phoneTell", state_(), (data, error) => { telling = false; if (!on || error) return; if (data) near = data.connected; else { on = near = false; url = ""; Music.said(qsTr("Пульт давно не нужен и выключился")) } }) }
    Timer { running: root.on; interval: root.near ? 500 : 1500; repeat: true; onTriggered: root.tell() }
    Connections { target: Core; function onEvent(name, data) { if (name === "phone" && root.on) { root.act(data.action, data.value ?? 0); Qt.callLater(root.tell) } } }
    function act(what, value) {
        if (what === "play") Music.toggle(); else if (what === "next") Music.next(); else if (what === "previous") Music.back()
        else if (what === "shuffle") Music.shuffle(); else if (what === "repeat") Music.turnRepeat(); else if (what === "mute") Music.muted = !Music.muted
        else if (what === "like") Music.like(Music.song); else if (what === "jump") Music.jump(Music.index + 1 + value)
        else if (what === "volume") { Music.muted = false; Music.volume = value } else if (what === "seek") Music.seek(value * Music.duration)
    }
}
