package com.pronexsteam.devilmusic

import com.pronexsteam.devilmusic.core.start
import com.pronexsteam.devilmusic.core.stream
import kotlinx.coroutines.runBlocking
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.net.HttpURLConnection
import java.net.URL

/** The whole way of a song's sound on this computer: YouTube, the core, its relay. Asks YouTube, so only when wanted: SOUND=1. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = android.app.Application::class)
class SoundTest {
    @get:Rule val folder = TemporaryFolder()

    @Test fun aSongIsHeardThroughTheRelay() {
        assumeTrue(System.getenv("SOUND") != null && System.getenv("CORE_FOLDER") != null)
        start(folder.root.path)
        val begun = System.currentTimeMillis()
        val found = runBlocking { stream("J7p4bzqLvCw", false) }
        println("SOUND opened in ${System.currentTimeMillis() - begun} ms, length ${found.durationMs}, ${found.url.substringBefore("/", found.url).take(40)}")
        val connection = URL(found.url).openConnection() as HttpURLConnection
        connection.setRequestProperty("Range", "bytes=0-65535")
        val bytes = connection.inputStream.use { it.readBytes() }
        println("SOUND ${connection.responseCode} ${connection.contentType} ${bytes.size} bytes, ${String(bytes, 4, 8, Charsets.US_ASCII)}, after ${System.currentTimeMillis() - begun} ms")
        check(bytes.size == 65536)
    }
}
