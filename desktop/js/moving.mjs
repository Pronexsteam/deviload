// What Deviload's window remembered, turned into the player's own memory.
const parse = text => { try { return JSON.parse(text ?? "null") } catch (error) { return null } }
const songs = list => (Array.isArray(list) ? list : []).filter(one => one && one.kind === "song" && typeof one.id === "string" && one.id && typeof one.title === "string" && one.title)
const LOOKS = { ambient: "live", aurora: "polar", "glass-light": "noon", light: "noon" }

/// `state` is the raw entries by name; what is damaged or missing is simply left out.
export function moved(state) {
    const saved = parse(state?.["deviload-music-v1"]), taste = parse(state?.["deviload-music-taste-v1"]), played = parse(state?.["deviload-music-session-v1"])
    const out = { profile: null, history: [], last: null, shifts: {}, theme: "", language: "", volume: null, dj: null, discord: false }
    if (saved && typeof saved === "object") {
        out.profile = { saved: { favorites: songs(saved.favorites), playlists: (Array.isArray(saved.playlists) ? saved.playlists : []).filter(one => one && one.id && one.name), collections: (Array.isArray(saved.collections) ? saved.collections : []).filter(one => one && one.kind === "artist" && one.id && one.title) }, taste: { hiddenSongs: taste?.hiddenSongs ?? [], blockedArtists: taste?.blockedArtists ?? [] } }
        if (typeof saved.volume === "number" && saved.volume >= 0 && saved.volume <= 1) out.volume = saved.volume
        // The taste knows when a song was last played; the short list of the last ones only their order.
        const when = {}, all = []
        for (const one of Object.values(taste?.entries ?? {})) if (one?.lastPlayed > 0 && songs([one.item]).length) { when[one.item.id] = one.lastPlayed; all.push(Object.assign({}, one.item, { when: one.lastPlayed })) }
        songs(saved.recent).forEach((one, n) => { if (!when[one.id]) all.push(Object.assign({}, one, { when: (saved.recentAt ?? 0) - n })) })
        out.history = all.filter(one => one.when > 0).sort((a, b) => b.when - a.when).slice(0, 1000)
    }
    const queue = songs(played?.queue), at = queue.findIndex(one => one.id === played?.id)
    if (queue.length) { const from = Math.max(0, at - 50); out.last = { queue: queue.slice(from, from + 200), index: Math.max(0, at) - from, at: at >= 0 && played.position > 0 ? played.position : 0 } }
    const rows = parse(state?.["deviload-lyrics-offsets-v1"])
    if (Array.isArray(rows)) for (const row of rows) if (Array.isArray(row) && typeof row[0] === "string" && typeof row[1] === "number" && row[1]) out.shifts[row[0]] = Math.max(-10, Math.min(10, row[1]))
    out.theme = LOOKS[state?.["deviload-theme"]] ?? ""
    out.language = ["en", "ru", "es"].includes(state?.["deviload-lang"]) ? state["deviload-lang"] : ""
    const dj = parse(state?.["deviload-music-voice-dj"]); if (dj && typeof dj === "object") out.dj = { on: dj.enabled === true, often: ["rare", "sometimes", "often"].includes(dj.frequency) ? dj.frequency : "sometimes" }
    out.discord = state?.["deviload-discord-presence"] === "true"
    return out
}
