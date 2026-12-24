package com.pronexsteam.devilmusic

import com.pronexsteam.devilmusic.core.downloads
import com.pronexsteam.devilmusic.core.importLibrary
import com.pronexsteam.devilmusic.core.start
import com.pronexsteam.devilmusic.data.OldLibrary
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.io.File

/** The files as the 0.0.18 app wrote them. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = android.app.Application::class)
class OldLibraryTest {
    @get:Rule val folder = TemporaryFolder()
    private val files get() = folder.root
    private fun put(name: String, text: String) = File(files, name).apply { parentFile!!.mkdirs(); writeText(text) }
    private fun row(id: String, title: String) = """{"id":"$id","title":"$title","artist":"Someone","artwork":"https://i.ytimg.com/vi/x/hqdefault.jpg"}"""
    private fun song(id: String, bytes: Int, said: Int = bytes) {
        put("music-downloads/$id.audio", "s".repeat(bytes)); put("music-downloads/$id.jpg", "cover")
        put("music-downloads/$id.json", """{"id":"download:$id","title":"Saved $id","artist":"Someone","artwork":null,"bytes":$said}""")
    }

    private fun old() {
        put("music-state/favorites.json", """{"version":1,"hidden":["youtube:hiddenhidde"],"tracks":[${row("youtube:aaaaaaaaaaa", "A")},${row("download:bbbbbbbbbbb", "B")},${row("content://media/1", "File")}]}""")
        put("music-state/desktop-library.json", """{"version":1,"collections":[{"id":"desktop:favorites","title":"Liked","tracks":[${row("youtube:aaaaaaaaaaa", "A")},${row("youtube:hiddenhidde", "H")},${row("youtube:ccccccccccc", "C")}]},{"id":"desktop:playlist:road-1","title":"Road","tracks":[${row("youtube:ccccccccccc", "C")}]}]}""")
        put("music-state/playlists.json", """{"version":1,"playlists":[{"id":"android-1b4e28ba-2fa1-11d2-883f-0016d3cca427","title":"Мой","tracks":[${row("youtube:ddddddddddd", "D")}]},{"id":"desktop:playlist:road-1","title":"Road","tracks":[${row("youtube:eeeeeeeeeee", "E")}]}]}""")
        put("music-state/library.json", """{"tracks":[${row("youtube:aaaaaaaaaaa", "A")},${row("youtube:fffffffffff", "F")}]}""")
        put("music-state/recent.json", """{"tracks":[${row("youtube:ggggggggggg", "G")}]}""")
        put("music-state/pins.json", """{"albums":[{"id":"MPREb_abc","kind":"album","title":"Album","subtitle":"Someone","artwork":""},{"id":"PLabc","kind":"playlist","title":"List","subtitle":"","artwork":""}]}""")
    }

    @Test fun everythingBecomesOneProfile() {
        old()
        val saved = JSONObject(OldLibrary.profile(files, "Library")!!).getJSONObject("saved")
        fun ids(key: String, from: JSONObject = saved) = from.getJSONArray(key).let { list -> (0 until list.length()).map { list.getJSONObject(it).getString("id") } }
        assertEquals(listOf("aaaaaaaaaaa", "bbbbbbbbbbb", "ccccccccccc"), ids("favorites"))
        assertEquals(listOf("android-1b4e28ba-2fa1-11d2-883f-0016d3cca427", "road-1", "old-library"), ids("playlists"))
        assertEquals(listOf("eeeeeeeeeee", "ccccccccccc"), ids("items", saved.getJSONArray("playlists").getJSONObject(1)))
        assertEquals(listOf("fffffffffff"), ids("items", saved.getJSONArray("playlists").getJSONObject(2)))
        assertEquals(listOf("ggggggggggg"), ids("recent"))
        assertEquals(listOf("MPREb_abc", "VLPLabc"), ids("collections"))
    }

    @Test fun anEmptyOrBrokenLibraryIsNotAnError() {
        assertFalse(OldLibrary.isHere(files))
        put("music-state/favorites.json", "{broken")
        assertTrue(OldLibrary.isHere(files))
        assertNull(OldLibrary.profile(files, "Library"))
        put("music-state/recent.json", """{"tracks":[${row("youtube:ggggggggggg", "G")}]}""")
        assertNotNull(OldLibrary.profile(files, "Library"))
    }

    @Test fun downloadsMoveOnlyWhole() {
        song("aaaaaaaaaaa", 30); song("bbbbbbbbbbb", 20, said = 50)
        val offline = File(files, "DevilMusic/offline")
        assertEquals(1, OldLibrary.takeDownloads(files, offline))
        assertEquals(30L, File(offline, "aaaaaaaaaaa.m4a").length())
        assertTrue(File(files, "music-downloads/bbbbbbbbbbb.audio").exists())
        // A second start finds nothing new and loses nothing.
        assertEquals(0, OldLibrary.takeDownloads(files, offline))
        assertEquals(1, JSONObject(File(offline, "index.json").readText()).getJSONArray("songs").length())
    }

    /** The real core reads both, on this computer only. */
    @Test fun theCoreTakesIt() {
        assumeTrue(System.getenv("CORE_FOLDER") != null)
        old(); song("aaaaaaaaaaa", 30)
        val home = File(files, "DevilMusic")
        OldLibrary.takeDownloads(files, File(home, "offline"))
        start(home.path)
        val taken = importLibrary(OldLibrary.profile(files, "Library")!!, false)
        assertEquals(3u, taken.liked); assertEquals(3u, taken.playlists); assertEquals(2u, taken.collections)
        assertEquals(listOf("A", "B", "C"), taken.snapshot.liked.map { it.title })
        assertEquals(listOf("G"), taken.snapshot.recent.map { it.title })
        val kept = runBlocking { downloads() }
        assertEquals(listOf("Saved aaaaaaaaaaa"), kept.map { it.item.title })
        assertNotNull(kept[0].coverPath)
    }
}
