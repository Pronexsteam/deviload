pragma Singleton
import QtQuick
// New versions. The helper asks Deviload's own feed and checks the signature of what it brings; here is only when to
// ask, and what to show.
Item {
    id: root
    readonly property string own: Qt.application.version
    property bool can: System.installed          // a copy from the installer; a folder copy is only told about news
    property bool calm: Store.get("updates") === false     // the listener turned the question off
    onCalmChanged: Store.set("updates", !calm)
    property string version: ""
    property string notes: ""
    property bool asking: false
    property bool bringing: false
    property real part: 0
    property string file: ""
    property string trouble: ""
    property real asked: 0
    property real tried: 0
    property bool missed: false
    readonly property bool quiet: calm || startArgs.indexOf("--data") >= 0
    // The card is said once a day for a version. What it brings is always shown, and so is what went wrong.
    property string put_: Store.get("newerLater") ?? ""
    readonly property bool due: version !== "" && !(put_.split(" ")[0] === version && Date.now() - Number(put_.split(" ")[1]) < 24 * 3600 * 1000)
    function later() { put_ = version + " " + Date.now(); Store.set("newerLater", put_) }
    /// Asks when the last answer is older than so many minutes; after a failure sooner.
    function maybe(minutes) { if (!quiet && tried && Date.now() - tried > (missed ? Math.min(15, minutes) : minutes) * 60000) ask(false) }
    readonly property string line: trouble ? trouble : bringing ? qsTr("Скачиваю ") + version + ": " + Math.round(part * 100) + " %" : file ? qsTr("Версия ") + version + qsTr(" готова. Плеер перезапустится сам") : version ? qsTr("Вышла версия ") + version : asking ? qsTr("Проверяю…") : asked ? qsTr("Стоит последняя версия ") + own : qsTr("Сейчас ") + own
    function ask(loud) {
        if (asking || bringing || file) return
        asking = true; trouble = ""; tried = Date.now()
        Core.call("updateCheck", { own: own }, (found, error) => {
            asking = false; missed = !!error
            if (error) { if (loud) trouble = qsTr("Не получилось проверить. Попробуйте позже"); return }
            asked = Date.now(); version = found?.version ?? ""; notes = found?.notes ?? ""
        })
    }
    /// The one button: brings it, then puts it in.
    function go() {
        if (file) return put()
        if (!version) return ask(true)
        if (!can) { Qt.openUrlExternally(notes || "https://github.com/Pronexsteam/deviload/releases/latest"); return }
        if (bringing) return
        bringing = true; part = 0; trouble = ""
        Core.call("updateFetch", { own: own }, (got, error) => {
            bringing = false
            if (!got) { trouble = /signature/.test(error) ? qsTr("Файл обновления не прошёл проверку подписи, ставить его не буду") : qsTr("Не получилось скачать обновление"); return }
            file = got
            // Nothing is cut short for it: with music or work under way it waits for a press.
            if (!Music.playing && !Cut.saving && !Morph.busy && !Loads.running) put()
        })
    }
    function put() { if (System.install(file)) Ui.quit(); else { trouble = qsTr("Установщик не запустился"); file = "" } }
    Connections { target: Core; function onEvent(name, data) { if (name === "update") root.part = data } }
    // After an update the news are told once. Someone who opens the program for the first time gets the guide instead.
    Timer { interval: 2200; running: startArgs.indexOf("--do") < 0 && startArgs.indexOf("--watch") < 0
        onTriggered: { const met = Store.get("newsMet"); if (met === root.own) return; Store.set("newsMet", root.own); if (met) Ui.news() } }
    Timer { interval: 12000; running: !root.quiet; onTriggered: root.ask(false) }
    // Every ten minutes, and when somebody comes back to the window: a release is seen soon after it is out. Also right after the computer slept.
    Timer { interval: 300000; repeat: true; running: !root.quiet; onTriggered: root.maybe(9) }
    Connections { target: Qt.application; function onStateChanged() { if (Qt.application.state === Qt.ApplicationActive) root.maybe(5) } }
}
