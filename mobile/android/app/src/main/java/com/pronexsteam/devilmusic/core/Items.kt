package com.pronexsteam.devilmusic.core

import com.pronexsteam.devilmusic.t
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

/** The core's card or row. Media3 has a MediaItem of its own, so the app says Track. */
typealias Track = MediaItem

/** A Spotify song from a synced list: found on YouTube Music when it is played. */
val Track.needsMatch get() = id.startsWith("spotify:")

/** A YouTube song the core can stream or save. */
val Track.isStreamable get() = kind == ItemKind.SONG && id.length == 11

/** One of the listener's own files on this phone. */
val Track.isLocal get() = kind == ItemKind.SONG && id.startsWith("local:")
val Track.isPlayable get() = kind == ItemKind.SONG && (id.length == 11 || needsMatch || isLocal)

/** What can stand in a playlist. */
val Track.canFile get() = isStreamable || isLocal

/** Where its cover is: an address, or the id of a file on this phone. */
val Track.picture get() = if (isLocal) id else artworkUrl

/** The artist line for rows and the player: the linked artists, else the subtitle's first part. */
val Track.artistLine: String
    get() = if (artists.isNotEmpty()) artists.joinToString(", ") else subtitle.substringBefore(" · ").substringBefore(" \u2022 ")

/** The album named in a search result's subtitle ("Artists • Album • 3:05 · plays"). */
val Track.albumName: String?
    get() {
        val parts = subtitle.substringBefore(" · ").split(" \u2022 ")
        return if (kind == ItemKind.SONG && parts.size == 3 && ":" in parts[2] && parts[1].isNotEmpty() && parts[1] != title) parts[1] else null
    }

val Track.shareUrl: String?
    get() = when {
        kind == ItemKind.SONG && id.length == 11 -> "https://music.youtube.com/watch?v=$id"
        kind == ItemKind.ARTIST -> "https://music.youtube.com/channel/$id"
        kind == ItemKind.ALBUM -> "https://music.youtube.com/browse/$id"
        kind == ItemKind.PLAYLIST && id.startsWith("VL") -> "https://music.youtube.com/playlist?list=${id.drop(2)}"
        kind == ItemKind.MIX -> "https://music.youtube.com/playlist?list=$id"
        else -> null
    }

/** The same item with a cover, for album tracks that come without their own. */
fun Track.withArtwork(url: String?): Track = if (artworkUrl.isEmpty() && !url.isNullOrEmpty()) copy(artworkUrl = url) else this

val Track.kindName: String
    get() = when (kind) {
        ItemKind.ALBUM -> t("Album")
        ItemKind.ARTIST -> t("Artist")
        ItemKind.PLAYLIST -> t("Playlist")
        ItemKind.MIX -> t("Mix")
        ItemKind.CATEGORY -> t("Genre")
        ItemKind.SONG -> t("Song")
        ItemKind.UNKNOWN -> ""
    }

val Shelf.songsOnly get() = items.isNotEmpty() && items.all { it.kind == ItemKind.SONG }

/** "3:05" for a song length or a playback position. */
fun timeText(seconds: Double): String {
    if (!seconds.isFinite() || seconds < 0) return "0:00"
    val total = seconds.toLong()
    val hours = total / 3600; val minutes = total % 3600 / 60; val rest = total % 60
    return if (hours > 0) String.format(Locale.ROOT, "%d:%02d:%02d", hours, minutes, rest) else String.format(Locale.ROOT, "%d:%02d", minutes, rest)
}

/** The queue as it is kept between starts of the app. */
fun Track.toJson(): JSONObject = JSONObject()
    .put("id", id).put("kind", kind.name).put("title", title).put("subtitle", subtitle).put("artists", JSONArray(artists))
    .put("art", artworkUrl).put("seconds", durationSeconds?.toLong() ?: JSONObject.NULL).put("video", videoId ?: JSONObject.NULL)

fun trackFrom(json: JSONObject): Track? {
    val id = json.optString("id").ifEmpty { return null }
    val names = json.optJSONArray("artists")
    return Track(
        id = id,
        kind = ItemKind.entries.firstOrNull { it.name == json.optString("kind") } ?: ItemKind.SONG,
        title = json.optString("title"),
        subtitle = json.optString("subtitle"),
        artists = (0 until (names?.length() ?: 0)).map { names!!.getString(it) },
        artworkUrl = json.optString("art"),
        durationSeconds = if (json.isNull("seconds")) null else json.optLong("seconds").toUInt(),
        videoId = if (json.isNull("video")) null else json.optString("video"),
    )
}
