package com.pronexsteam.devilmusic.data

import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * What the app before 1.0 kept on this phone. It had the same package, so its files are still here after the update:
 * likes, playlists, the history, pinned albums and downloaded songs come over at the first start. Its own small files
 * stay where they are. A file that cannot be read is left out and the others still come.
 */
object OldLibrary {
    private const val FILE_LIMIT = 64L * 1024 * 1024
    private val VIDEO = Regex("[A-Za-z0-9_-]{11}")

    fun isHere(files: File) = File(files, "music-state").isDirectory || File(files, "music-downloads").isDirectory

    /** The old library as a profile the core imports, null when there is nothing in it. `listName`: the name for songs that were only added to the library. */
    fun profile(files: File, listName: String): String? {
        val state = File(files, "music-state")
        val favorites = read(File(state, "favorites.json"))
        val desktop = lists(read(File(state, "desktop-library.json")), "collections")
        val hidden = favorites?.optJSONArray("hidden").strings().mapTo(HashSet()) { songId(it) }
        val liked = unique(songs(favorites, "tracks") + desktop.filter { it.id == "desktop:favorites" }.flatMap { it.songs }).filter { it.getString("id") !in hidden }

        val playlists = LinkedHashMap<String, OldList>()
        for (list in lists(read(File(state, "playlists.json")), "playlists") + desktop.filter { it.id != "desktop:favorites" }) {
            val id = list.id.removePrefix("desktop:playlist:").removePrefix("desktop:").replace(Regex("[^A-Za-z0-9_-]"), "-").take(64)
            if (id.isEmpty() || list.name.isBlank()) continue
            // A list brought from the PC and then changed on the phone was kept twice under one id: nothing of either is lost.
            val before = playlists[id]
            playlists[id] = OldList(id, before?.name ?: list.name, unique(before?.songs.orEmpty() + list.songs))
        }
        val known = (liked + playlists.values.flatMap { it.songs }).mapTo(HashSet()) { it.getString("id") }
        val loose = unique(songs(read(File(state, "library.json")), "tracks")).filter { it.getString("id") !in known }
        if (loose.isNotEmpty()) playlists["old-library"] = OldList("old-library", listName, loose)

        val recent = unique(songs(read(File(state, "recent.json")), "tracks"))
        val pins = read(File(state, "pins.json"))?.optJSONArray("albums").objects().mapNotNull(::pin)
        if (liked.isEmpty() && playlists.isEmpty() && recent.isEmpty() && pins.isEmpty()) return null
        return JSONObject().put("format", "devil-music-profile").put("version", 3).put("taste", JSONObject()).put("saved", JSONObject()
            .put("favorites", JSONArray(liked)).put("recent", JSONArray(recent)).put("collections", JSONArray(pins))
            .put("playlists", JSONArray(playlists.values.map { JSONObject().put("id", it.id).put("name", it.name).put("items", JSONArray(it.songs)) }))).toString()
    }

    /**
     * Moves the downloaded songs into the core's folder and writes them into its list. Runs before the core starts,
     * so nobody else writes that list. A song counts only when its whole file is there. Returns how many came.
     */
    fun takeDownloads(files: File, offline: File): Int {
        val old = File(files, "music-downloads")
        val notes = old.listFiles { file -> file.extension == "json" && file.length() <= 8192 }.orEmpty().sortedBy { it.lastModified() }
        if (notes.isEmpty()) return 0
        offline.mkdirs()
        val index = File(offline, "index.json")
        val kept = read(index)?.optJSONArray("songs").objects().toMutableList()
        val known = kept.mapTo(HashSet()) { it.optString("id") }
        var came = 0
        for (note in notes) {
            val about = read(note) ?: continue
            val id = songId(about.optString("id"))
            val sound = File(old, "$id.audio")
            if (!VIDEO.matches(id) || id in known || !sound.isFile || sound.length() == 0L || sound.length() != about.optLong("bytes", -1)) continue
            val size = sound.length()
            val added = note.lastModified() / 1000
            if (!sound.renameTo(File(offline, "$id.m4a"))) continue
            val cover = File(old, "$id.jpg").let { it.isFile && it.renameTo(File(offline, "$id.jpg")) }
            kept.add(0, JSONObject().put("id", id).put("title", about.text("title").ifEmpty { id }).put("artists", JSONArray(listOf(about.text("artist")).filter { it.isNotEmpty() }))
                .put("artwork", about.text("artwork")).put("size", size).put("cover", cover).put("added", added))
            known += id
            came++
            // Written after every song: a start that is cut short loses none that has already moved.
            write(index, JSONObject().put("version", 1).put("songs", JSONArray(kept)))
        }
        return came
    }

    private class OldList(val id: String, val name: String, val songs: List<JSONObject>)

    /** "youtube:<id>" and "download:<id>" are one song. Files of the phone ("content://...") have no such id. */
    private fun songId(id: String) = id.removePrefix("youtube:").removePrefix("download:")

    private fun song(old: JSONObject): JSONObject? {
        val id = songId(old.optString("id"))
        if (!VIDEO.matches(id)) return null
        val artist = old.text("artist")
        return JSONObject().put("id", id).put("kind", "song").put("title", old.text("title").ifEmpty { id }).put("subtitle", artist)
            .put("artists", JSONArray(listOf(artist).filter { it.isNotEmpty() })).put("image", old.text("artwork"))
    }

    private fun pin(old: JSONObject): JSONObject? {
        val kind = old.optString("kind", "album").takeIf { it == "album" || it == "playlist" } ?: return null
        val id = old.optString("id").ifEmpty { return null }
        return JSONObject().put("id", if (kind == "playlist" && !id.startsWith("VL")) "VL$id" else id).put("kind", kind).put("title", old.text("title"))
            .put("subtitle", old.text("subtitle")).put("artists", JSONArray()).put("image", old.text("artwork"))
    }

    private fun lists(from: JSONObject?, key: String) = from?.optJSONArray(key).objects().map { OldList(it.optString("id"), it.text("title"), songs(it, "tracks")) }
    private fun songs(from: JSONObject?, key: String) = from?.optJSONArray(key).objects().mapNotNull(::song)
    private fun unique(songs: List<JSONObject>) = songs.distinctBy { it.getString("id") }

    private fun JSONObject.text(key: String) = if (isNull(key)) "" else optString(key)
    private fun JSONArray?.objects(): List<JSONObject> = if (this == null) emptyList() else (0 until length()).mapNotNull { optJSONObject(it) }
    private fun JSONArray?.strings(): List<String> = if (this == null) emptyList() else (0 until length()).map { optString(it) }

    private fun read(file: File): JSONObject? = runCatching { if (file.isFile && file.length() <= FILE_LIMIT) JSONObject(file.readText()) else null }.getOrNull()

    private fun write(file: File, value: JSONObject) {
        val part = File(file.parentFile, file.name + ".tmp")
        part.writeText(value.toString())
        check(part.renameTo(file)) { "the list of saved songs was not written" }
    }
}
