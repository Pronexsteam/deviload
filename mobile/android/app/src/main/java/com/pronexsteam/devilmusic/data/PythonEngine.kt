package com.pronexsteam.devilmusic.data

import android.system.Os
import android.util.Log
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.core.Core
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.zip.ZipInputStream
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/**
 * yt-dlp inside the app, for every site but YouTube: one embedded Python running the same deviload_bridge.py as the
 * iPhone app. Calls hold a thread of their own for as long as Python works; it lets others in while it waits for the
 * network. The yt-dlp that "Update yt-dlp" brought is used instead of the one in the app when it is newer.
 */
object PythonEngine {
    class Cancelled : Exception()

    /** Where Python lies: the folder with lib/python3.13, and the one with yt-dlp and the bridge. */
    internal class Place(val home: File, val app: File)

    /** For tests on a computer, which has a Python of its own. */
    internal var elsewhere: Place? = null
    internal var load: () -> Unit = { System.loadLibrary("deviload_python") }

    /** "2026.11.23": the yt-dlp at work, once Python has answered. */
    var version by mutableStateOf<String?>(null)
        private set
    var updating by mutableStateOf(false)
        private set
    /** What the last "Update yt-dlp" came to. */
    var told by mutableStateOf<String?>(null)
        private set

    private val app get() = DevilApp.app
    private val root get() = File(app.noBackupFilesDir, "python")
    private val updates get() = File(app.noBackupFilesDir, "yt-dlp")
    private val lock = Any()
    private var started = false
    private var failure: String? = null
    private var configured: String? = null

    private external fun start(home: String, app: String, cache: String): String?
    private external fun run(name: String, argument: String): String

    /** Gets Python ready before the first link needs it. */
    fun warm() {
        if (version != null) return
        DevilApp.scope.launch { runCatching { configure() }.onFailure { if (it is CancellationException) throw it; Log.w(DevilApp.TAG, "python", it) } }
    }

    private suspend fun configure() { version = call("configure", JSONObject()).optString("version").ifEmpty { null } }

    /** Runs one function of the bridge. Its answer, or an exception with the words yt-dlp had. */
    suspend fun call(name: String, argument: JSONObject): JSONObject = suspendCancellableCoroutine { waiting ->
        // The parser of Python goes deep: the usual thread of the app is too small for it.
        Thread(null, {
            val answer = runCatching { now(name, argument) }
            answer.fold({ waiting.resume(it) }, { waiting.resumeWithException(it) })
        }, "python-$name", 8L * 1024 * 1024).start()
    }

    private fun now(name: String, argument: JSONObject): JSONObject {
        val place: Place
        synchronized(lock) {
            failure?.let { error(it) }
            place = elsewhere ?: unpacked()
            if (!started) begin(place)
            val newer = newest()
            val wanted = newer?.name.orEmpty()
            if (configured != wanted || name == "configure") {
                val given = JSONObject().put("bundled", place.app.path).put("cache", File(app.cacheDir, "yt-dlp").path).put("streams", true)
                val answer = try { ask("configure", if (newer != null) JSONObject(given.toString()).put("updated", newer.path) else given) } catch (error: IllegalStateException) {
                    // An update that does not run here goes, and the yt-dlp of the app works on.
                    if (newer == null) throw error
                    Log.w(DevilApp.TAG, "yt-dlp ${newer.name}: ${error.message}")
                    newer.deleteRecursively()
                    ask("configure", given)
                }
                configured = newest()?.name.orEmpty()
                if (name == "configure") return answer
            }
        }
        return ask(name, argument)
    }

    private fun begin(place: Place) {
        val cache = File(app.cacheDir, "python").apply { mkdirs() }
        // Python asks for these two; an Android app starts without them.
        runCatching { Os.setenv("HOME", app.filesDir.path, true); Os.setenv("TMPDIR", app.cacheDir.path, true) }
        val problem = try { load(); start(place.home.path, place.app.path, cache.path) } catch (error: UnsatisfiedLinkError) { error.message ?: "no library" }
        if (problem != null) {
            Log.w(DevilApp.TAG, "Python did not start: $problem")
            failure = t("yt-dlp could not start: %@", problem)
            error(failure!!)
        }
        started = true
    }

    private fun ask(name: String, argument: JSONObject): JSONObject {
        val answer = JSONObject(run(name, plain(argument.toString())))
        if (answer.optBoolean("ok")) return answer
        if (answer.optBoolean("cancelled")) throw Cancelled()
        val words = answer.optString("error")
        Log.i(DevilApp.TAG, "yt-dlp: $words")
        error(human(words))
    }

    /** What yt-dlp says is meant for its command line: the usual reasons in plain words, the rest without its trimmings. */
    internal fun human(words: String): String {
        fun has(vararg parts: String) = parts.any { words.contains(it, ignoreCase = true) }
        return when {
            has("Unsupported URL") -> t("There is nothing to download on this page, or this site is not supported.")
            has("--cookies", "login required", "log in", "logged-in", "logged in", "sign in", "registered users") -> t("This site shows it only to people who are signed in.")
            has("DRM") -> t("This video is protected and can't be downloaded.")
            has("HTTP Error 404", "HTTP Error 410") -> t("There is nothing at this link any more.")
            has("getaddrinfo", "Failed to resolve", "timed out", "Network is unreachable", "Connection refused", "Connection reset") -> t("The site did not answer. Check the internet and try again.")
            else -> words.replace(Regex("^\\[[^\\]]+] ([^ :]+: )?"), "").substringBefore("; please report this issue").substringBefore(" (caused by").trim().ifEmpty { t("Could not download") }
        }
    }

    /** JSON in ASCII: Java and Python do not agree on the bytes of an emoji. */
    internal fun plain(json: String) = buildString(json.length) {
        for (letter in json) if (letter.code in 0x20..0x7E) append(letter) else append("\\u%04x".format(letter.code))
    }

    /** Python and yt-dlp from the app's own zip, laid out once for every new version of it. */
    private fun unpacked(): Place {
        val name = app.assets.open("python.txt").use { it.readBytes() }.decodeToString().trim()
        val ready = File(root, name)
        if (!ready.isDirectory) {
            root.deleteRecursively()
            val part = File(root, "$name.part").apply { mkdirs() }
            unpack(ZipInputStream(app.assets.open("python.zip").buffered(256 * 1024)), part)
            File(app.cacheDir, "python").deleteRecursively()
            check(part.renameTo(ready)) { t("The file could not be saved.") }
        }
        return Place(ready, File(ready, "app"))
    }

    internal fun unpack(zip: ZipInputStream, target: File) = zip.use {
        val inside = target.canonicalPath + File.separator
        while (true) {
            val entry = it.nextEntry ?: break
            val file = File(target, entry.name)
            check(file.canonicalPath.startsWith(inside)) { "a wrong name in the archive" }
            if (entry.isDirectory) { file.mkdirs(); continue }
            file.parentFile!!.mkdirs()
            file.outputStream().use { output -> it.copyTo(output, 64 * 1024) }
            // Code that is loaded must not be open for writing.
            if (file.extension == "so") file.setReadOnly()
        }
    }

    // region Update yt-dlp

    private val dated = Regex("^[0-9][0-9A-Za-z.\\-]*$")

    /** The installed update, unless the app itself has brought the same or a newer one since. */
    private fun newest(): File? {
        val found = updates.listFiles()?.filter { dated.matches(it.name) && File(it, "yt_dlp/__init__.py").isFile }?.maxByOrNull { it.name } ?: return null
        return found.takeIf { it.name > shipped }
    }

    /** The yt-dlp in the app, as in tools/python.sh. */
    private const val shipped = "2026.11.23"
    private const val LATEST = "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest"
    private const val FILES = "https://github.com/yt-dlp/yt-dlp/releases/download/"
    private const val MOST = 32 * 1024 * 1024

    fun update() {
        if (updating) return
        updating = true; told = null
        DevilApp.scope.launch {
            told = try {
                if (version == null) configure()
                val got = install(version)
                if (got == null) t("yt-dlp is up to date.") else { configure(); t("yt-dlp %@ is installed.", got) }
            } catch (error: Exception) {
                if (error is CancellationException) throw error
                Log.w(DevilApp.TAG, "yt-dlp update", error)
                Core.words(error)
            } finally { updating = false }
        }
    }

    /** Brings the newest release after checking it against the release's own checksums. Null: there is nothing newer. */
    private suspend fun install(current: String?): String? = withContext(Dispatchers.IO) {
        val release = JSONObject(fetch(LATEST, 4 * 1024 * 1024).decodeToString())
        val name = release.getString("tag_name")
        if (current != null && name <= current) return@withContext null
        val files = release.getJSONArray("assets").let { list -> (0 until list.length()).map { list.getJSONObject(it) } }.associate { it.getString("name") to it.getString("browser_download_url") }
        val program = files["yt-dlp"]; val sums = files["SHA2-256SUMS"]
        check(dated.matches(name) && program != null && sums != null && program.startsWith(FILES) && sums.startsWith(FILES)) { t("This yt-dlp release has no file for this app.") }
        val wanted = sum(fetch(sums, 1024 * 1024).decodeToString()) ?: error(t("This yt-dlp release has no file for this app."))
        val data = fetch(program, MOST)
        check(MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) } == wanted) { t("The downloaded yt-dlp did not match its checksum and was not installed.") }
        updates.mkdirs()
        val archive = File(updates, "yt-dlp.zip")
        try {
            archive.writeBytes(data)
            call("install_update", JSONObject().put("zip", archive.path).put("target", File(updates, name).path))
        } finally { archive.delete() }
        for (old in updates.listFiles().orEmpty()) if (old.name != name) old.deleteRecursively()
        name
    }

    /** The line of the file "yt-dlp" in SHA2-256SUMS. */
    internal fun sum(text: String) = text.lineSequence().map { it.trim().split(Regex("\\s+")) }
        .firstOrNull { it.size == 2 && it[1].trimStart('*') == "yt-dlp" }?.get(0)?.lowercase()?.takeIf { it.length == 64 }

    private fun fetch(address: String, most: Int): ByteArray {
        val connection = URL(address).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 10000; connection.readTimeout = 20000
            connection.setRequestProperty("User-Agent", "DevilMusic-Android")
            check(connection.responseCode == 200) { t("GitHub did not answer. Try again later.") }
            val output = java.io.ByteArrayOutputStream()
            connection.inputStream.use { input ->
                val buffer = ByteArray(64 * 1024)
                while (true) {
                    val count = input.read(buffer); if (count < 0) break
                    check(output.size() + count <= most) { "the answer is too long" }
                    output.write(buffer, 0, count)
                }
            }
            return output.toByteArray()
        } finally { connection.disconnect() }
    }

    // endregion
}
