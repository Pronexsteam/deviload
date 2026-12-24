package com.pronexsteam.devilmusic

import com.pronexsteam.devilmusic.core.*
import kotlinx.coroutines.runBlocking
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/** A song's video and its Canvas loop, up to the first bytes of the picture. Asks YouTube, so only when wanted: SOUND=1. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = android.app.Application::class)
class ClipsTest {
    @get:Rule val folder = TemporaryFolder()

    private fun get(address: String, agent: String, range: String? = null): Pair<Int, ByteArray> {
        val connection = URL(address).openConnection() as HttpURLConnection
        connection.setRequestProperty("User-Agent", agent); range?.let { connection.setRequestProperty("Range", it) }
        return connection.responseCode to (if (connection.responseCode < 400) connection.inputStream.use { it.readBytes() } else ByteArray(0))
    }

    @Test fun aSongHasItsVideo() {
        assumeTrue(System.getenv("SOUND") != null && System.getenv("CORE_FOLDER") != null)
        start(folder.root.path)
        val song = Track("J7p4bzqLvCw", ItemKind.SONG, "Blinding Lights", "The Weeknd", listOf("The Weeknd"), "", 200u, null)
        val video = runBlocking { clipForSong(song, "en") }
        println("CLIP video $video"); check(video != null)
        val clip = runBlocking { clipStream(video!!, 720u) }
        println("CLIP hls ${clip.hlsUrl != null}, relay ${clip.url != null}, ${clip.width}")
        val list = clip.hlsUrl
        if (list != null) {
            val (code, text) = get(list, clip.userAgent)
            val lines = String(text).lines()
            println("CLIP playlist $code, ${lines.firstOrNull()}, ${lines.count { it.startsWith("#EXT-X-STREAM-INF") }} qualities")
            check(code == 200 && lines.first() == "#EXTM3U")
            val (inner, parts) = get(lines.first { it.startsWith("http") }, clip.userAgent)
            val part = String(parts).lines().first { it.startsWith("http") }
            val (third, bytes) = get(part, clip.userAgent)
            println("CLIP parts $inner, first part $third, ${bytes.size} bytes"); check(third == 200 && bytes.size > 10_000)
        } else { val (code, bytes) = get(clip.url!!, clip.userAgent, "bytes=0-65535"); println("CLIP relay $code ${bytes.size}"); check(bytes.isNotEmpty()) }
        clip.url?.let { releaseClip(it) }
        // Not every song has a loop: the first one of a genre that does.
        val songs = runBlocking { Core.page(worldGenres()[0]) }.shelves.flatMap { it.items }.take(25)
        var tried = 0
        val loop = songs.firstNotNullOfOrNull { one -> tried++; runBlocking { canvasFile(one.title, one.artists.firstOrNull().orEmpty(), one.albumName) }?.let { one.title to File(it) } }
        println("CLIP canvas ${loop?.first} ${loop?.second?.length()} bytes, song $tried of ${songs.size}")
        check(loop != null && loop.second.length() > 50_000)
    }
}
