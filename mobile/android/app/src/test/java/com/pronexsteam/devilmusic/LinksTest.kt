package com.pronexsteam.devilmusic

import android.app.Application
import com.pronexsteam.devilmusic.core.mediaDownload
import com.pronexsteam.devilmusic.core.mediaInfo
import com.pronexsteam.devilmusic.core.start
import com.pronexsteam.devilmusic.data.LinkDownloads
import com.pronexsteam.devilmusic.data.LinkJob
import com.pronexsteam.devilmusic.data.LinkState
import com.pronexsteam.devilmusic.data.MediaJoiner
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import java.io.File

/** Downloads by link: names, the kept list, and a real video joined on this computer (asks YouTube, so only with SOUND=1). */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = Application::class)
class LinksTest {
    @get:Rule val folder = TemporaryFolder()

    @Test fun namesAreFitForAFile() {
        assertEquals("AC DC Live 1 2", LinkDownloads.fileName("AC/DC: Live?  1|2..."))
        assertEquals("Download", LinkDownloads.fileName(" ../.. "))
        assertEquals(80, LinkDownloads.fileName("a".repeat(200)).length)
        val emoji = LinkDownloads.fileName("a".repeat(79) + "\uD83D\uDE00 end")
        assertFalse(emoji.last().isHighSurrogate())
    }

    @Test fun theListComesBack() {
        val done = LinkJob("1", "https://youtu.be/x", "x", soundOnly = false, wanted = 720, title = "Кино \"A\"", uploader = "B", site = "YouTube", seconds = 61.0,
            state = LinkState.FINISHED, place = "content://a/1", name = "Кино A.mp4", size = 5, height = 720)
        LinkDownloads.jobs.clear()
        LinkDownloads.jobs += listOf(done, done.copy(id = "2", state = LinkState.RUNNING, place = null))
        val text = LinkDownloads.write().toString()
        LinkDownloads.take(JSONArray(text))
        assertEquals(done, LinkDownloads.jobs[0])
        assertEquals(LinkState.QUEUED, LinkDownloads.jobs[1].state)
        LinkDownloads.jobs.clear()
    }

    @Test fun aVideoIsJoinedWithItsSound() {
        assumeTrue(System.getenv("SOUND") != null && System.getenv("CORE_FOLDER") != null)
        start(File(folder.root, "home").path)
        val id = System.getenv("VIDEO") ?: "jNQXAC9IVRw"
        val info = runBlocking { mediaInfo(id) }
        println("LINK heights ${info.heights}, sound ${info.hasSound}, seconds ${info.durationSeconds}")
        val work = File(folder.root, "work").apply { mkdirs() }
        val files = runBlocking { mediaDownload("job", id, false, 480u, work.path) }
        println("LINK ${files.width}x${files.height} muxed ${files.muxed} video ${files.videoPath?.let { File(it).length() }} sound ${files.audioPath?.let { File(it).length() }}")
        val out = File(System.getProperty("shots") ?: folder.root.path, "joined.mp4")
        val begun = System.currentTimeMillis()
        assertTrue(MediaJoiner.join(RuntimeEnvironment.getApplication(), File(files.videoPath!!), File(files.audioPath!!), out) { false })
        println("LINK joined in ${System.currentTimeMillis() - begun} ms, ${out.length()} bytes")
        assertFalse(MediaJoiner.join(RuntimeEnvironment.getApplication(), File(files.videoPath!!), File(files.audioPath!!), File(work, "stopped.mp4")) { true })
    }
}
