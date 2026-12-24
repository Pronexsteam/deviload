package com.pronexsteam.devilmusic.data

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.SystemClock
import android.provider.MediaStore
import android.util.Log
import android.view.textclassifier.TextClassifier
import android.webkit.MimeTypeMap
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.FileProvider
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.core.*
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.RandomAccessFile
import java.util.UUID

/** The card shown after a link is pasted. */
data class LinkPreview(
    val url: String, val videoId: String, val title: String, val uploader: String, val site: String,
    val seconds: Double?, val picture: String, val heights: List<Int>, val hasSound: Boolean, val hasVideo: Boolean = heights.isNotEmpty(),
)

enum class LinkState { QUEUED, RUNNING, FAILED, FINISHED, CANCELLED }

/** One download by link. `wanted` is the height asked for, 0 is the best there is. */
data class LinkJob(
    val id: String, val url: String, val videoId: String, val soundOnly: Boolean, val wanted: Int = 0,
    val title: String = "", val uploader: String = "", val site: String = "", val picture: String = "", val seconds: Double? = null,
    val state: LinkState = LinkState.QUEUED, val part: Float = 0f, val received: Long = 0, val total: Long = 0,
    val speed: Double = 0.0, val step: String? = null,
    val place: String? = null, val name: String = "", val size: Long = 0, val height: Int = 0, val error: String? = null,
) {
    val isActive get() = state == LinkState.QUEUED || state == LinkState.RUNNING
    /** Seconds left at the speed of now. */
    val left get() = if (speed > 0 && total > received) (total - received) / speed else null
}

/**
 * Downloads by link: a link in, its card, then the queue, one at a time. The core brings YouTube's picture and sound,
 * yt-dlp (PythonEngine) those of every other site; they are joined here and land in Download/Deviload, where every
 * app of the phone sees them.
 */
object LinkDownloads {
    val jobs = mutableStateListOf<LinkJob>()
    var link by mutableStateOf("")
    var preview by mutableStateOf<LinkPreview?>(null)
        internal set
    var probing by mutableStateOf(false)
        private set
    var problem by mutableStateOf<String?>(null)
        private set
    var quality by mutableStateOf(0)
    /** A web address is on the clipboard: seen without reading it. */
    var offered by mutableStateOf(false)
        private set
    val busy get() = jobs.any { it.isActive }

    private val app get() = DevilApp.app
    private val home by lazy { File(app.filesDir, "DevilMusic") }
    private val list get() = File(home, "link-downloads.json")
    private val disk = Dispatchers.IO.limitedParallelism(1)
    private fun work(id: String) = File(home, "link-work/$id")
    private var running: String? = null
    private var probe: Job? = null
    private var asked = ""
    private var clip = 0L
    private var sampleTime = 0L
    private var sampleBytes = 0L

    fun begin() {
        setMediaObserver(object : MediaObserver {
            @Volatile private var last = 0L
            override fun progress(job: String, received: ULong, total: ULong) {
                val now = SystemClock.elapsedRealtime()
                if (now - last < 150 && received < total) return
                last = now
                DevilApp.scope.launch { told(job, received.toLong(), total.toLong(), now) }
            }
        })
        runCatching { if (list.exists()) take(JSONArray(list.readText())) }.onFailure { Log.w(DevilApp.TAG, "the list of links", it) }
    }

    /** The app is on the screen: what its end had cut off goes on. Android allows the start of such work only now. */
    fun resume() = next()

    // region The card

    fun read(text: String) {
        val wanted = text.trim()
        probe?.cancel()
        preview = null; problem = null; offered = false
        link = wanted; asked = wanted
        probing = wanted.isNotEmpty()
        if (wanted.isEmpty()) return
        probe = DevilApp.scope.launch {
            try {
                preview = look(wanted)
            } catch (error: Exception) {
                if (error is CancellationException) throw error
                problem = Core.words(error)
            }
            probing = false
        }
    }

    /** The field was changed by hand and holds a link that was not read yet. */
    fun isNew(text: String) = text.trim() != asked && runCatching { linkRoute(text) !is LinkRoute.Invalid }.getOrDefault(false)

    fun clear() {
        probe?.cancel()
        preview = null; problem = null; probing = false
        link = ""; asked = ""
    }

    private suspend fun look(text: String): LinkPreview = when (val route = linkRoute(text)) {
        is LinkRoute.YouTube -> {
            val info = mediaInfo(route.videoId)
            LinkPreview(route.url, route.videoId, info.title, info.uploader, "YouTube", info.durationSeconds?.toDouble(), info.thumbnailUrl, info.heights.map { it.toInt() }, info.hasSound)
        }
        is LinkRoute.YouTubeOther -> error(t("YouTube playlists and channels can't be downloaded yet. Share a single video."))
        is LinkRoute.Site -> {
            val found = PythonEngine.call("probe", JSONObject().put("url", route.url))
            val heights = found.optJSONArray("heights")?.let { list -> (0 until list.length()).map(list::getInt) }.orEmpty()
            val video = found.optJSONObject("video")
            LinkPreview(
                route.url, "", found.text("title"), found.text("uploader"), found.text("site"), found.optDouble("duration").takeIf { it > 0 }, found.text("thumbnail"),
                heights, hasSound = found.optJSONObject("audio") != null, hasVideo = video != null && video.text("ext") !in SOUNDS,
            )
        }
        else -> error(t("There is no link in this text."))
    }

    /** Looks whether the clipboard holds a web address. Since Android 12 the system says so itself, without the text being read. */
    fun checkClipboard() {
        val board = app.getSystemService(ClipboardManager::class.java) ?: return
        val about = runCatching { board.primaryClipDescription }.getOrNull()
        if (about == null) { offered = false; return }
        if (about.timestamp == clip) return
        clip = about.timestamp
        offered = runCatching {
            if (Build.VERSION.SDK_INT >= 31) about.classificationStatus == ClipDescription.CLASSIFICATION_COMPLETE && about.getConfidenceScore(TextClassifier.TYPE_URL) > 0.5f
            else linkRoute(copied()) !is LinkRoute.Invalid
        }.getOrDefault(false)
    }

    fun paste() {
        offered = false
        val text = copied()
        if (text.isEmpty()) problem = t("The clipboard is empty.") else read(text)
    }

    private fun copied(): String = runCatching {
        app.getSystemService(ClipboardManager::class.java)?.primaryClip?.getItemAt(0)?.coerceToText(app)?.toString()
    }.getOrNull().orEmpty().trim().take(4000)

    // endregion
    // region The queue

    fun download(soundOnly: Boolean) {
        val card = preview ?: return
        jobs.add(0, LinkJob(UUID.randomUUID().toString(), card.url, card.videoId, soundOnly, if (soundOnly) 0 else quality, card.title, card.uploader, card.site, card.picture, card.seconds))
        clear(); save(); next()
    }

    fun cancel(id: String) {
        if (find(id)?.isActive != true) return
        change(id) { it.copy(state = LinkState.CANCELLED, step = null, speed = 0.0) }
        if (running == id) { runCatching { mediaCancel(id) }; DevilApp.scope.launch(disk) { runCatching { File(work(id), "cancel").createNewFile() } } } else DevilApp.scope.launch(disk) { work(id).deleteRecursively() }
        save()
    }

    fun retry(id: String) {
        if (find(id)?.isActive != false) return
        change(id) { it.copy(state = LinkState.QUEUED, error = null, part = 0f, received = 0, total = 0) }
        save(); next()
    }

    /** Takes a download off the list. Its file stays on the phone unless `file` is set. */
    fun remove(id: String, file: Boolean) {
        val job = find(id) ?: return
        cancel(id)
        jobs.removeAll { it.id == id }
        save()
        val place = job.place?.takeIf { file }?.let(Uri::parse) ?: return
        DevilApp.scope.launch {
            val gone = withContext(Dispatchers.IO) { runCatching { app.contentResolver.delete(place, null, null) } }
            if (gone.isFailure) Library.message = t("The file could not be deleted.")
        }
    }

    fun clearFinished() { jobs.removeAll { !it.isActive }; save() }

    /** For another app, to open the file or to share it. Null when the file is no longer there. */
    suspend fun intent(job: LinkJob, share: Boolean): Intent? {
        val place = job.place?.let(Uri::parse) ?: return null
        val here = withContext(Dispatchers.IO) { runCatching { app.contentResolver.openFileDescriptor(place, "r")!!.close() }.isSuccess }
        if (!here) return null
        val kind = if (job.soundOnly) "audio/*" else "video/*"
        val intent = if (share) Intent(Intent.ACTION_SEND).setType(kind).putExtra(Intent.EXTRA_STREAM, place) else Intent(Intent.ACTION_VIEW).setDataAndType(place, kind)
        intent.clipData = ClipData.newRawUri(null, place)
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        return if (share) Intent.createChooser(intent, null) else intent
    }

    private fun find(id: String) = jobs.firstOrNull { it.id == id }

    private fun change(id: String, how: (LinkJob) -> LinkJob) {
        val place = jobs.indexOfFirst { it.id == id }
        if (place >= 0) jobs[place] = how(jobs[place])
    }

    private fun next() {
        if (running != null) return
        val job = jobs.lastOrNull { it.state == LinkState.QUEUED } ?: return
        running = job.id
        sampleTime = 0; sampleBytes = 0
        change(job.id) { it.copy(state = LinkState.RUNNING, error = null) }
        LinkService.start(app)
        DevilApp.scope.launch {
            run(job)
            running = null
            save(); next()
        }
    }

    private suspend fun run(job: LinkJob) {
        val id = job.id
        val folder = work(id)
        fun stopped() = find(id)?.state != LinkState.RUNNING
        try {
            withContext(Dispatchers.IO) { folder.mkdirs(); File(folder, "cancel").delete() }
            val (ready, height) = if (job.videoId.isEmpty()) fromSite(job, folder, ::stopped) else fromYouTube(job, folder, ::stopped)
            if (stopped()) throw CoreException.Cancelled()
            change(id) { it.copy(step = t("Saving the file"), part = 1f) }
            val (place, name) = withContext(Dispatchers.IO) { keep(ready, find(id)?.title ?: job.title, job.soundOnly) }
            val size = ready.length()
            change(id) { it.copy(state = LinkState.FINISHED, place = place.toString(), name = name, size = size, height = height, part = 1f, step = null, speed = 0.0) }
            find(id)?.let { LinkService.finished(app, it) }
        } catch (error: Exception) {
            if (error is CancellationException) throw error
            val cancelled = error is CoreException.Cancelled || error is PythonEngine.Cancelled
            if (!cancelled) Log.w(DevilApp.TAG, "link", error)
            // Stopped by the listener, or already asked for again: the state they chose stays.
            if (!stopped()) change(id) {
                it.copy(state = if (cancelled) LinkState.CANCELLED else LinkState.FAILED, error = Core.words(error), step = null, speed = 0.0)
            }
        }
        // A failed one keeps its parts, so that another try goes on from them.
        val state = find(id)?.state
        if (state != LinkState.FAILED && state != LinkState.QUEUED) withContext(Dispatchers.IO) { folder.deleteRecursively() }
    }

    /** YouTube, through the core: the finished file and the height of its picture. */
    private suspend fun fromYouTube(job: LinkJob, folder: File, stopped: () -> Boolean): Pair<File, Int> {
        val files = mediaDownload(job.id, job.videoId, job.soundOnly, job.wanted.toUInt(), folder.path)
        val picture = files.videoPath?.let(::File)
        val sound = files.audioPath?.let(::File)
        val ready = when {
            job.soundOnly -> sound
            picture == null || sound == null || files.muxed -> picture
            else -> joined(job.id, picture, sound, folder, stopped)
        }
        return (ready ?: error(t("Could not download"))) to files.height.toInt()
    }

    /** Every other site, through yt-dlp. */
    private suspend fun fromSite(job: LinkJob, folder: File, stopped: () -> Boolean): Pair<File, Int> {
        val lines = File(folder, "progress.jsonl")
        withContext(Dispatchers.IO) { lines.delete() }
        val argument = JSONObject().put("job", "file").put("url", job.url).put("mode", if (job.soundOnly) "audio" else "video").put("dir", folder.path)
            .put("progress", lines.path).put("cancel", File(folder, "cancel").path)
        if (!job.soundOnly && job.wanted > 0) argument.put("height", job.wanted)
        val follower = DevilApp.scope.launch { follow(lines, job.id) }
        val done = try { PythonEngine.call("download", argument) } finally { follower.cancel() }
        if (stopped()) throw CoreException.Cancelled()
        change(job.id) { it.copy(title = it.title.ifEmpty { done.text("title") }, uploader = it.uploader.ifEmpty { done.text("uploader") }) }
        val files = done.optJSONArray("files")?.let { list -> (0 until list.length()).map { File(list.getString(it)) } }.orEmpty()
        val plan = done.optJSONObject("plan")
        val first = files.firstOrNull() ?: error(t("The download did not finish."))
        val ready = when {
            plan?.text("kind") == "pair" && files.size > 1 -> joined(job.id, first, files[1], folder, stopped)
            plan?.text("kind") == "extract" -> {
                change(job.id) { it.copy(step = t("Taking out the sound"), part = 1f) }
                joined(job.id, null, first, folder, stopped)
            }
            withContext(Dispatchers.IO) { MediaJoiner.isStream(first) } -> try { joined(job.id, first.takeIf { !job.soundOnly }, first, folder, stopped) } catch (error: IllegalStateException) {
                // Not every stream fits into an MP4: then it is kept as it came.
                Log.w(DevilApp.TAG, "stream", error); first
            }
            else -> first
        }
        return ready to (plan?.optInt("height") ?: 0)
    }

    private suspend fun joined(id: String, picture: File?, sound: File, folder: File, stopped: () -> Boolean): File {
        if (picture != null) change(id) { it.copy(step = t("Joining picture and sound"), part = 1f) }
        val output = File(folder, if (picture == null) "sound.m4a" else "joined.mp4")
        if (!withContext(Dispatchers.IO) { MediaJoiner.join(app, picture, sound, output, stopped) }) throw CoreException.Cancelled()
        return output
    }

    /** Reads the lines yt-dlp writes about its way until the download ends. */
    private suspend fun follow(lines: File, id: String) {
        var place = 0L
        while (true) {
            delay(400)
            val last = withContext(Dispatchers.IO) {
                runCatching {
                    RandomAccessFile(lines, "r").use { file ->
                        file.seek(place)
                        val fresh = ByteArray((file.length() - place).toInt()).also(file::readFully)
                        // Half a line waits for its other half.
                        val whole = fresh.lastIndexOf('\n'.code.toByte()) + 1
                        place += whole
                        fresh.decodeToString(0, whole).lines().lastOrNull { it.contains("\"downloading\"") }?.let(::JSONObject)
                    }
                }.getOrNull()
            } ?: continue
            val total = last.optDouble("total", 0.0)
            val received = last.optDouble("downloaded", 0.0)
            val parts = last.optInt("parts", 1).coerceAtLeast(1)
            val within = if (total > 0) (received / total).coerceIn(0.0, 1.0) else 0.0
            change(id) {
                if (it.state != LinkState.RUNNING) it
                else it.copy(received = received.toLong(), total = total.toLong(), speed = last.optDouble("speed", 0.0).takeIf { speed -> speed > 0 } ?: 0.0, part = ((last.optInt("part") + within) / parts).toFloat())
            }
        }
    }

    /** A word of an answer; JSON's null is no word. */
    private fun JSONObject.text(name: String) = if (isNull(name)) "" else optString(name)

    private val SOUNDS = setOf("mp3", "m4a", "aac", "ogg", "oga", "opus", "wav", "flac", "weba")

    private fun told(id: String, received: Long, total: Long, now: Long) {
        val job = find(id)?.takeIf { it.state == LinkState.RUNNING } ?: return
        var speed = job.speed
        if (sampleTime == 0L || received < sampleBytes) { sampleTime = now; sampleBytes = received }
        else if (now - sampleTime >= 500) {
            val fresh = (received - sampleBytes) * 1000.0 / (now - sampleTime)
            speed = if (speed > 0) speed * 0.7 + fresh * 0.3 else fresh
            sampleTime = now; sampleBytes = received
        }
        val part = if (total > 0) (received.toDouble() / total).toFloat().coerceIn(0f, 1f) else 0f
        change(id) { it.copy(received = received, total = total, part = part, speed = speed) }
    }

    // endregion
    // region Files

    /** Puts a finished file into Download/Deviload under the video's name. */
    private fun keep(file: File, title: String, sound: Boolean): Pair<Uri, String> {
        // YouTube's files come without an ending, those of other sites with their own.
        val own = file.extension.lowercase().takeIf { it.length in 2..4 && it != "part" }
        val end = if (sound && (own == null || own == "mp4")) "m4a" else own ?: "mp4"
        val base = fileName(title)
        if (Build.VERSION.SDK_INT < 29) {
            val folder = File(app.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: error(t("The file could not be saved.")), "Deviload").apply { mkdirs() }
            val target = generateSequence(1) { it + 1 }.map { File(folder, if (it == 1) "$base.$end" else "$base ($it).$end") }.first { !it.exists() }
            file.copyTo(target)
            return FileProvider.getUriForFile(app, "${app.packageName}.files", target) to target.name
        }
        val files = app.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, "$base.$end")
            // The system's own word for this ending: with another one it would add a second ending to the name.
            put(MediaStore.MediaColumns.MIME_TYPE, MimeTypeMap.getSingleton().getMimeTypeFromExtension(end) ?: if (sound) "audio/mp4" else "video/mp4")
            put(MediaStore.MediaColumns.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/Deviload")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val place = files.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: error(t("The file could not be saved."))
        try {
            val output = files.openOutputStream(place) ?: error(t("The file could not be saved."))
            output.use { file.inputStream().use { input -> input.copyTo(it, 256 * 1024) } }
            files.update(place, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (error: Exception) {
            runCatching { files.delete(place, null, null) }
            throw error
        }
        return place to "$base.$end"
    }

    /** A file name from a title: nothing a file system refuses, at most 80 characters. */
    internal fun fileName(title: String): String {
        val clean = title.map { if (it in "/\\:*?\"<>|" || it.isISOControl()) ' ' else it }.joinToString("")
            .split(' ').filter { it.isNotEmpty() }.joinToString(" ").trim('.', ' ')
        // Half of an emoji must not be left at the end.
        val short = if (clean.length <= 80) clean else clean.take(if (clean[79].isHighSurrogate()) 79 else 80).trim('.', ' ')
        return short.ifEmpty { "Download" }
    }

    // endregion
    // region The list on the disk

    private fun save() {
        val text = write().toString()
        DevilApp.scope.launch(disk) {
            runCatching { File(home, "link-downloads.part").let { it.writeText(text); it.renameTo(list) } }
        }
    }

    internal fun write() = JSONArray().apply {
        for (job in jobs) put(JSONObject().apply {
            put("id", job.id); put("url", job.url); put("video", job.videoId); put("sound", job.soundOnly); put("wanted", job.wanted)
            put("title", job.title); put("uploader", job.uploader); put("site", job.site); put("picture", job.picture); put("seconds", job.seconds ?: 0.0)
            put("state", job.state.name); put("place", job.place.orEmpty()); put("name", job.name); put("size", job.size); put("height", job.height)
            put("error", job.error.orEmpty())
        })
    }

    internal fun take(saved: JSONArray) {
        jobs.clear()
        for (place in 0 until saved.length()) {
            val one = saved.getJSONObject(place)
            val state = runCatching { LinkState.valueOf(one.getString("state")) }.getOrDefault(LinkState.FAILED)
            jobs += LinkJob(
                one.getString("id"), one.getString("url"), one.getString("video"), one.optBoolean("sound"), one.optInt("wanted"),
                one.optString("title"), one.optString("uploader"), one.optString("site"), one.optString("picture"), one.optDouble("seconds", 0.0).takeIf { it > 0 },
                // What was loading when the app ended waits for its turn again.
                state = if (state == LinkState.RUNNING) LinkState.QUEUED else state,
                place = one.optString("place").ifEmpty { null }, name = one.optString("name"), size = one.optLong("size"),
                height = one.optInt("height"), error = one.optString("error").ifEmpty { null },
            )
        }
    }

    // endregion
}
