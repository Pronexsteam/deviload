package com.pronexsteam.devilmusic

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.net.Uri
import com.pronexsteam.devilmusic.data.LinkDownloads
import com.pronexsteam.devilmusic.data.LinkState
import com.pronexsteam.devilmusic.data.PythonEngine
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowLooper
import java.io.File
import java.util.concurrent.TimeUnit
import java.util.zip.ZipInputStream

/**
 * Downloads from other sites, the whole way from the link to the file, with this computer's Python in place of the
 * phone's: PYTHON_BRIDGE is python/bridge.c built for it, PYTHON_HOME its Python, PYTHON_APP the folder with yt_dlp,
 * SITES the links ("audio " before one takes only its sound).
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class SitesTest {
    @get:Rule val folder = TemporaryFolder()

    @Test fun pythonIsWholeInTheApp() {
        val files = RuntimeEnvironment.getApplication().assets
        val zip = runCatching { files.open("python.zip") }.getOrNull()
        assumeTrue("made by tools/python.sh", zip != null)
        val begun = System.currentTimeMillis()
        PythonEngine.unpack(ZipInputStream(zip!!.buffered()), folder.root)
        val names = folder.root.walk().filter { it.isFile }.map { it.relativeTo(folder.root).invariantSeparatorsPath }.toSet()
        println("SITE python: ${names.size} files in ${System.currentTimeMillis() - begun} ms")
        for (name in listOf("lib/python3.13/os.pyc", "lib/python3.13/lib-dynload/_ssl.cpython-313-aarch64-linux-android.so", "app/yt_dlp/__init__.py", "app/deviload_bridge.py", "app/certifi/cacert.pem")) assertTrue(name, name in names)
    }

    @Test fun wordsForPythonAreAscii() {
        assertEquals("{\"a\":\"\\u041a\\ud83d\\ude00\"}", PythonEngine.plain("{\"a\":\"\u041A\uD83D\uDE00\"}"))
        assertEquals("Video unavailable", PythonEngine.human("[TikTok] 71: Video unavailable; please report this issue on GitHub"))
        assertTrue("--cookies" !in PythonEngine.human("[vimeo] 1: The web client only works when logged-in. Use --cookies"))
        val right = "a".repeat(64)
        assertEquals(right, PythonEngine.sum("${"b".repeat(64)}  yt-dlp.exe\n$right *yt-dlp\n"))
        assertNull(PythonEngine.sum("short yt-dlp"))
    }

    @Test fun sites() {
        val bridge = System.getenv("PYTHON_BRIDGE")
        assumeTrue(bridge != null && System.getenv("CORE_FOLDER") != null)
        PythonEngine.elsewhere = PythonEngine.Place(File(System.getenv("PYTHON_HOME")!!), File(System.getenv("PYTHON_APP")!!))
        PythonEngine.load = { System.load(bridge!!) }
        val out = File(System.getProperty("shots") ?: folder.root.path)
        Shelf.folder = folder.newFolder("Download")
        Robolectric.setupContentProvider(Shelf::class.java, "media")
        fun wait(seconds: Int, until: () -> Boolean): Boolean {
            val end = System.currentTimeMillis() + seconds * 1000
            while (System.currentTimeMillis() < end) { ShadowLooper.idleMainLooper(20, TimeUnit.MILLISECONDS); if (until()) return true; Thread.sleep(20) }
            return false
        }
        val bad = ArrayList<String>()
        for ((number, line) in System.getenv("SITES").orEmpty().split('|').filter { it.isNotBlank() }.withIndex()) {
            val sound = line.startsWith("audio "); val link = line.removePrefix("audio ").trim()
            val begun = System.currentTimeMillis()
            fun time() = "%.1f s".format((System.currentTimeMillis() - begun) / 1000.0)
            LinkDownloads.read(link)
            wait(40) { !LinkDownloads.probing }
            val card = LinkDownloads.preview
            println("SITE $link\n  card in ${time()}: ${card?.let { "${it.site}, \"${it.title}\", ${it.seconds} s, ${it.heights}, video ${it.hasVideo}, sound ${it.hasSound}" } ?: LinkDownloads.problem}")
            if (card == null) { bad += link; continue }
            if (!sound) LinkDownloads.quality = 480
            LinkDownloads.download(sound)
            val id = LinkDownloads.jobs[0].id
            var most = 0f; var steps = 0
            wait(60) { val job = LinkDownloads.jobs.first { it.id == id }; if (job.part > most) { most = job.part; steps++ }; !job.isActive }
            val job = LinkDownloads.jobs.first { it.id == id }
            println("  ${job.state} in ${time()}: ${job.name}, ${job.size} bytes, ${job.height}p, seen $steps steps ${job.error.orEmpty()}")
            if (job.state != LinkState.FINISHED) { bad += link; continue }
            val file = File(Shelf.folder, "Download/Deviload/${job.name}")
            assertEquals(job.size, file.length())
            file.copyTo(File(out, "site-$number.${file.extension}"), overwrite = true)
        }
        assertTrue("not downloaded: $bad", bad.isEmpty())
    }
}

/** The phone's Download folder: takes what the app puts there. */
class Shelf : ContentProvider() {
    override fun onCreate() = true
    override fun insert(uri: Uri, values: ContentValues?): Uri {
        val place = Uri.withAppendedPath(uri, "${++last}")
        val file = File(folder, "${values!!.getAsString("relative_path")}/${values.getAsString("_display_name")}").apply { parentFile!!.mkdirs() }
        shadowOf(context!!.contentResolver).registerOutputStreamSupplier(place) { file.outputStream() }
        return place
    }
    override fun update(uri: Uri, values: ContentValues?, where: String?, words: Array<String>?) = 1
    override fun delete(uri: Uri, where: String?, words: Array<String>?) = 1
    override fun getType(uri: Uri): String? = null
    override fun query(uri: Uri, columns: Array<String>?, where: String?, words: Array<String>?, order: String?): Cursor? = null

    companion object { lateinit var folder: File; private var last = 0 }
}
