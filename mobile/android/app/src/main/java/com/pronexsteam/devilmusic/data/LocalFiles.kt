package com.pronexsteam.devilmusic.data

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.OpenableColumns
import android.util.Log
import android.webkit.MimeTypeMap
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.core.ItemKind
import com.pronexsteam.devilmusic.core.Track
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.security.MessageDigest

/**
 * The listener's own music files. They are copied into the app and play as they are, without conversion. A file's id is
 * "local:" and the SHA-256 of its bytes, as on the computer and on the iPhone, so these songs can join playlists. The
 * files themselves never leave the phone.
 */
object LocalFiles {
    data class Song(val id: String, val file: String, val title: String, val artists: List<String>, val album: String?, val seconds: Double?, val cover: String?) {
        val item get() = Track(id, ItemKind.SONG, title, listOfNotNull(artists.joinToString(", ").ifEmpty { null }, album).joinToString(" \u00B7 "), artists, "", seconds?.let { it.toUInt() }, null)
        val format get() = file.substringAfterLast('.', "").uppercase()
    }

    val TYPES = arrayOf("audio/*", "application/ogg", "application/x-flac")

    var songs by mutableStateOf<List<Song>>(emptyList())
        private set
    /** How many files are still being copied in. */
    var adding by mutableIntStateOf(0)
        private set
    private lateinit var folder: File
    private val index get() = File(folder, "index.json")

    fun load(home: File) {
        folder = File(home, "local").apply { mkdirs() }
        songs = runCatching { JSONArray(index.readText()) }.getOrNull()?.let { list -> (0 until list.length()).mapNotNull { read(list.getJSONObject(it)) } }.orEmpty().filter { File(folder, it.file).exists() }
    }

    fun song(id: String) = songs.firstOrNull { it.id == id }
    fun file(id: String): File? = song(id)?.let { File(folder, it.file) }?.takeIf { it.exists() }
    fun cover(id: String): File? = song(id)?.cover?.let { File(folder, it) }?.takeIf { it.exists() }

    fun add(places: List<Uri>) {
        if (places.isEmpty()) return
        adding += places.size
        DevilApp.scope.launch {
            var failed = 0
            for (place in places) {
                try {
                    val song = withContext(Dispatchers.IO) { copyIn(place) }
                    if (song(song.id) == null) songs = listOf(song) + songs
                } catch (error: Exception) {
                    if (error is CancellationException) throw error
                    failed++
                    Log.w(DevilApp.TAG, "a file was not added: ${error.message}")
                }
                adding--
            }
            save()
            if (failed > 0) Library.message = t("Some files could not be added.")
        }
    }

    fun delete(id: String) {
        val song = song(id) ?: return
        songs = songs.filter { it.id != id }
        DevilApp.scope.launch {
            withContext(Dispatchers.IO) { File(folder, song.file).delete(); song.cover?.let { File(folder, it).delete() } }
            save()
        }
    }

    private suspend fun save() {
        val list = JSONArray(songs.map { song ->
            JSONObject().put("id", song.id).put("file", song.file).put("title", song.title).put("artists", JSONArray(song.artists))
                .put("album", song.album ?: JSONObject.NULL).put("seconds", song.seconds ?: JSONObject.NULL).put("cover", song.cover ?: JSONObject.NULL)
        }).toString()
        withContext(Dispatchers.IO) { runCatching { val part = File(folder, "index.part"); part.writeText(list); part.renameTo(index) } }
    }

    private fun read(json: JSONObject): Song? {
        val id = json.optString("id").takeIf { it.startsWith("local:") } ?: return null
        val names = json.optJSONArray("artists")
        fun text(key: String) = if (json.isNull(key)) null else json.optString(key).ifEmpty { null }
        return Song(id, json.optString("file"), json.optString("title"), (0 until (names?.length() ?: 0)).map { names!!.getString(it) }, text("album"), json.optDouble("seconds").takeIf { it.isFinite() }, text("cover"))
    }

    private fun copyIn(place: Uri): Song {
        val files = DevilApp.app.contentResolver
        val name = files.query(place, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null } ?: place.lastPathSegment?.substringAfterLast('/') ?: "audio"
        val end = name.substringAfterLast('.', "").lowercase().takeIf { it.length in 1..5 && it.all(Char::isLetterOrDigit) } ?: MimeTypeMap.getSingleton().getExtensionFromMimeType(files.getType(place)) ?: "audio"
        val part = File.createTempFile("in", ".part", folder)
        try {
            val sum = MessageDigest.getInstance("SHA-256")
            (files.openInputStream(place) ?: throw IOException("no stream")).use { from ->
                part.outputStream().use { to ->
                    val block = ByteArray(1 shl 18)
                    while (true) { val got = from.read(block); if (got < 0) break; sum.update(block, 0, got); to.write(block, 0, got) }
                }
            }
            val hash = sum.digest().joinToString("") { "%02x".format(it) }
            song("local:$hash")?.let { return it }
            val tags = MediaMetadataRetriever()
            try {
                tags.setDataSource(part.path)
                fun tag(key: Int) = tags.extractMetadata(key)?.trim()?.ifEmpty { null }
                if (tag(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) != "yes") throw IOException("no sound in it")
                val cover = tags.embeddedPicture?.let { data -> picture(data)?.let { image -> "$hash.jpg".also { file -> File(folder, file).outputStream().use { image.compress(Bitmap.CompressFormat.JPEG, 88, it) } } } }
                val file = File(folder, "$hash.$end")
                if (!part.renameTo(file)) throw IOException("could not keep it")
                return Song("local:$hash", file.name, tag(MediaMetadataRetriever.METADATA_KEY_TITLE) ?: name.substringBeforeLast('.'),
                    listOfNotNull(tag(MediaMetadataRetriever.METADATA_KEY_ARTIST)), tag(MediaMetadataRetriever.METADATA_KEY_ALBUM), tag(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toDoubleOrNull()?.div(1000), cover)
            } finally { tags.release() }
        } finally { part.delete() }
    }

    /** The cover inside a file, at most 1200 points wide. */
    private fun picture(data: ByteArray): Bitmap? {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(data, 0, data.size, size)
        var step = 1
        while (minOf(size.outWidth, size.outHeight) / (step * 2) >= 1000) step *= 2
        return BitmapFactory.decodeByteArray(data, 0, data.size, BitmapFactory.Options().apply { inSampleSize = step })
    }
}
