package com.pronexsteam.devilmusic.update

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings as SystemSettings
import android.util.Log
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.edit
import com.pronexsteam.devilmusic.BuildConfig
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/** A version number as the releases are tagged: "1.2.0", with "-something" for an early one. */
data class Version(val major: Int, val minor: Int, val patch: Int, val early: Boolean) : Comparable<Version> {
    override fun compareTo(other: Version) = compareValuesBy(this, other, { it.major }, { it.minor }, { it.patch }, { !it.early })

    companion object {
        private val SHAPE = Regex("^v?(\\d{1,5})\\.(\\d{1,5})\\.(\\d{1,5})(-[0-9A-Za-z.-]+)?$")
        fun parse(text: String): Version? = SHAPE.matchEntire(text.trim())?.destructured?.let { (a, b, c, tail) -> Version(a.toInt(), b.toInt(), c.toInt(), tail.isNotEmpty()) }
    }
}

data class Release(val version: Version, val name: String, val notes: String, val address: String, val size: Long, val sha256: String) {
    companion object {
        private const val PLACE = "https://github.com/Pronexsteam/DevilMusic/releases/download/"

        /** The newest release above `installed`. Drafts, foreign addresses and files without a checksum are left out. */
        fun newest(json: String, installed: Version): Release? {
            val list = JSONArray(json)
            return (0 until list.length()).mapNotNull { place ->
                val row = list.getJSONObject(place)
                if (row.optBoolean("draft", true)) return@mapNotNull null
                val tag = row.optString("tag_name")
                val parsed = Version.parse(tag) ?: return@mapNotNull null
                val version = parsed.copy(early = parsed.early || row.optBoolean("prerelease"))
                if (version <= installed || (version.early && !installed.early)) return@mapNotNull null
                val files = row.optJSONArray("assets") ?: return@mapNotNull null
                (0 until files.length()).map { files.getJSONObject(it) }.firstNotNullOfOrNull { file ->
                    val address = file.optString("browser_download_url")
                    val sum = file.optString("digest").removePrefix("sha256:")
                    val size = file.optLong("size")
                    if (address.startsWith("$PLACE$tag/") && address.endsWith(".apk") && sum.length == 64 && size in 1..MAX_APK) Release(version, tag.removePrefix("v"), row.optString("body").take(8000), address, size, sum) else null
                }
            }.maxByOrNull { it.version }
        }

        const val MAX_APK = 200L * 1024 * 1024
    }
}

/**
 * Updates inside the app: when it is opened, but not more often than every half hour, it asks GitHub for the newest release. The listener taps Update,
 * the new version is downloaded here, its checksum, package and signature are compared, and the system's installer
 * takes over. Nothing is installed without the listener.
 */
object Updates {
    sealed interface State {
        data object None : State
        data object Checking : State
        data class Found(val release: Release) : State
        data class Loading(val release: Release, val part: Float) : State
        data class Installing(val release: Release) : State
        data class Failed(val release: Release?, val message: String) : State
    }

    var state by mutableStateOf<State>(State.None); private set
    /** The listener put the card away; the settings still show the update. */
    var hidden by mutableStateOf(false)

    private const val FEED = "https://api.github.com/repos/Pronexsteam/DevilMusic/releases?per_page=20"
    private const val RECENT = 30 * 60 * 1000L      // a new version is seen at the next look at the app, GitHub is not asked more often
    private const val MAX_FEED = 1024 * 1024
    private val app get() = DevilApp.app
    private val kept by lazy { app.getSharedPreferences("updates", Context.MODE_PRIVATE) }
    private val installed get() = Version.parse(BuildConfig.VERSION_NAME) ?: Version(0, 0, 0, true)
    private var job: Job? = null

    /** `manual`: the listener asked, so the answer is always fresh and a failure is said aloud. */
    fun check(manual: Boolean) {
        if (state is State.Loading || state is State.Installing || state == State.Checking) return
        val now = System.currentTimeMillis()
        val fresh = now - kept.getLong("checked", 0) in 0 until RECENT
        DevilApp.scope.launch {
            val before = state
            if (manual) state = State.Checking
            try {
                val json = if (!manual && fresh) kept.getString("feed", null) ?: "[]" else withContext(Dispatchers.IO) { fetch() }.also { kept.edit { putString("feed", it); putLong("checked", now) } }
                val release = withContext(Dispatchers.Default) { Release.newest(json, installed) }
                state = if (release != null) State.Found(release) else State.None
                if (manual) hidden = false
            } catch (error: Exception) {
                if (error is CancellationException) throw error
                Log.i(DevilApp.TAG, "update check: ${error.message}")
                state = if (manual) State.Failed(null, t("Could not check for updates")) else before
            }
        }
    }

    private fun fetch(): String {
        val connection = URL(FEED).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 8000; connection.readTimeout = 10000
            connection.setRequestProperty("Accept", "application/vnd.github+json")
            connection.setRequestProperty("User-Agent", "DevilMusic-Android")
            check(connection.responseCode == 200) { "HTTP ${connection.responseCode}" }
            val data = connection.inputStream.use { it.readNBytesUpTo(MAX_FEED + 1) }
            check(data.size <= MAX_FEED) { "the answer is too long" }
            return data.toString(Charsets.UTF_8)
        } finally { connection.disconnect() }
    }

    fun install(release: Release) {
        if (job?.isActive == true) return
        if (!app.packageManager.canRequestPackageInstalls()) {
            // Android asks once whether this app may bring its own updates.
            app.startActivity(Intent(SystemSettings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${app.packageName}")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            return
        }
        state = State.Loading(release, 0f)
        job = DevilApp.scope.launch {
            try {
                val file = withContext(Dispatchers.IO) { download(release) }
                state = State.Installing(release)
                withContext(Dispatchers.IO) { verify(file, release); hand(file) }
            } catch (error: Exception) {
                if (error is CancellationException) { state = State.Found(release); throw error }
                Log.w(DevilApp.TAG, "update", error)
                state = State.Failed(release, t("The update could not be installed"))
            }
        }
    }

    fun cancel() { job?.cancel() }

    private suspend fun download(release: Release): File {
        val folder = File(app.cacheDir, "update").apply { deleteRecursively(); mkdirs() }
        val file = File(folder, "update.apk")
        val connection = URL(release.address).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 10000; connection.readTimeout = 20000
            check(connection.responseCode == 200) { "HTTP ${connection.responseCode}" }
            val sum = MessageDigest.getInstance("SHA-256")
            var got = 0L; var shown = 0f
            connection.inputStream.use { input -> file.outputStream().use { output ->
                val buffer = ByteArray(64 * 1024)
                while (true) {
                    kotlin.coroutines.coroutineContext.ensureActive()
                    val count = input.read(buffer); if (count < 0) break
                    got += count
                    check(got <= release.size) { "the file is longer than announced" }
                    sum.update(buffer, 0, count); output.write(buffer, 0, count)
                    val part = got.toFloat() / release.size
                    if (part - shown >= 0.01f) { shown = part; withContext(Dispatchers.Main) { state = State.Loading(release, part) } }
                }
            } }
            check(got == release.size) { "the file is shorter than announced" }
            check(sum.digest().joinToString("") { "%02x".format(it) } == release.sha256.lowercase()) { "the checksum differs" }
            return file
        } finally { connection.disconnect() }
    }

    /** The file has to be this app, newer, and signed by the same key as the one installed. */
    private fun verify(file: File, release: Release) {
        val manager = app.packageManager
        val flags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else @Suppress("DEPRECATION") PackageManager.GET_SIGNATURES
        val new = manager.getPackageArchiveInfo(file.path, flags) ?: error("not an app")
        val own = manager.getPackageInfo(app.packageName, flags)
        check(new.packageName == app.packageName) { "another app: ${new.packageName}" }
        check(Version.parse(new.versionName.orEmpty())?.let { it.copy(early = release.version.early) } == release.version) { "another version: ${new.versionName}" }
        fun signers(info: android.content.pm.PackageInfo) = (if (Build.VERSION.SDK_INT >= 28) info.signingInfo?.apkContentsSigners else @Suppress("DEPRECATION") info.signatures).orEmpty().map { it.toCharsString() }.toSet()
        check(signers(new).isNotEmpty() && signers(new) == signers(own)) { "another signature" }
    }

    private fun hand(file: File) {
        val installer = app.packageManager.packageInstaller
        val parameters = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(app.packageName); setSize(file.length())
            if (Build.VERSION.SDK_INT >= 31) setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(parameters)
        installer.openSession(id).use { session ->
            session.openWrite("base.apk", 0, file.length()).use { output -> file.inputStream().use { it.copyTo(output) }; session.fsync(output) }
            val answer = PendingIntent.getBroadcast(app, id, Intent(app, InstallReceiver::class.java), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE)
            session.commit(answer.intentSender)
        }
    }

    internal fun answered(status: Int, message: String?) {
        val release = (state as? State.Installing)?.release
        state = when (status) {
            PackageInstaller.STATUS_SUCCESS -> State.None
            PackageInstaller.STATUS_FAILURE_ABORTED -> if (release != null) State.Found(release) else State.None
            else -> { Log.w(DevilApp.TAG, "installer: $status $message"); State.Failed(release, t("The update could not be installed")) }
        }
    }
}

private fun java.io.InputStream.readNBytesUpTo(limit: Int): ByteArray {
    val out = java.io.ByteArrayOutputStream(); val buffer = ByteArray(16 * 1024)
    while (out.size() < limit) { val count = read(buffer, 0, minOf(buffer.size, limit - out.size())); if (count < 0) break; out.write(buffer, 0, count) }
    return out.toByteArray()
}

/** The system installer's answers: it wants the listener's yes, it is done, or it failed. */
class InstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            val ask = if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java) else @Suppress("DEPRECATION") intent.getParcelableExtra(Intent.EXTRA_INTENT)
            ask?.let { context.startActivity(it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
        } else Updates.answered(status, intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE))
    }
}
