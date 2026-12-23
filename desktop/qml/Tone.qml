pragma Singleton
import QtQuick
// How the music sounds: six bands, moods, and what the listener saved.
Item {
    id: root
    readonly property var places: [60, 170, 350, 1000, 3500, 10000]
    readonly property var presets: [["flat", qsTr("Ровно"), [0, 0, 0, 0, 0, 0]], ["bass", qsTr("Бас"), [5, 3, 0, -1, 0, 1]], ["voice", qsTr("Голос"), [-3, -2, 1, 3, 2, 0]], ["night", qsTr("Ночь"), [-2, -1, 0, 1, -1, -3]], ["air", qsTr("Воздух"), [1, 0, -1, 0, 3, 5]], ["club", qsTr("Клуб"), [6, 4, -1, -1, 2, 4]]]
    readonly property var moods: [["", qsTr("Как есть"), qsTr("Без изменений"), 1, 0, 0], ["slowed", "Slowed", qsTr("Медленно и гулко"), 0.85, 0.5, 0], ["nightcore", "Nightcore", qsTr("Быстро и высоко"), 1.25, 0, 0], ["8d", "8D", qsTr("Звук вокруг головы"), 1, 0.22, 8]]
    property var bands: { const kept = Array.from(Store.get("bands") ?? []); return places.map((_, n) => Math.max(-12, Math.min(12, Number(kept[n]) || 0))) }
    property string mood: moods.some(one => one[0] === Store.get("mood")) ? Store.get("mood") : ""
    property var own: Array.from(Store.get("sounds") ?? [])
    property bool bypass: false        // to compare with how it was
    property bool quick: Store.get("quick") === true
    onQuickChanged: Store.set("quick", quick)
    readonly property bool flat: bands.every(one => !one)
    // In a friend's room the mood is the leader's; one's own stays kept and comes back afterwards. The bands are always one's own.
    property var lent: null
    readonly property bool visiting: lent !== null
    readonly property string worn: visiting ? lent : mood
    readonly property var feel: moods.find(one => one[0] === worn) ?? moods[0]
    // In a room nobody hurries through silence, and with somebody there who cannot take over a speed the song goes at its own.
    property bool together: false
    property bool steady: false
    // A TV takes the song as it is.
    readonly property real shift: steady || !visiting && (bypass || Music.away) ? 1 : feel[3]
    readonly property bool active: !flat || !!worn
    readonly property string now: { const same = one => one[2].every((value, n) => value === bands[n]), found = presets.find(same); return found ? found[0] : own.find(one => one.bands.every((value, n) => value === bands[n]))?.name ?? "" }
    readonly property string name: { const parts = []; if (!flat) parts.push(presets.find(one => one[0] === now)?.[1] ?? (now || qsTr("Свой звук"))); if (worn) parts.push(feel[1]); return parts.join(" + ") || qsTr("Как есть") }
    function set_(values) { bands = values; keep.restart(); bypass = false }
    function lift(n, value) { const next = bands.slice(); next[n] = Math.max(-12, Math.min(12, Math.round(value * 2) / 2)); set_(next) }
    function feelAs(id) { if (visiting) return Music.lead_(); mood = id; bypass = false; Store.set("mood", id) }
    function save() { if (flat || now) return; let n = 1; while (own.some(one => one.name === "Мой звук " + n)) n++; own = own.concat([{ name: qsTr("Мой звук ") + n, bands: bands.slice() }]).slice(-12); Store.set("sounds", own); Music.said(qsTr("Сохранено: «Мой звук ") + n + "»") }
    function drop(name) { own = own.filter(one => one.name !== name); Store.set("sounds", own) }
    Timer { id: keep; interval: 400; onTriggered: Store.set("bands", root.bands) }
    readonly property var whole: [bands, bypass, worn]
    onWholeChanged: tell()
    Component.onCompleted: tell()
    function tell() { const plain = bypass && !visiting; Sound.shape(bypass ? [] : bands, plain ? 0 : feel[4], plain ? 0 : feel[5]) }
}
