package com.pronexsteam.devilmusic

import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performClick
import com.pronexsteam.devilmusic.core.*
import com.pronexsteam.devilmusic.data.Ear
import com.pronexsteam.devilmusic.data.Library
import com.pronexsteam.devilmusic.data.LinkDownloads
import com.pronexsteam.devilmusic.data.LinkJob
import com.pronexsteam.devilmusic.data.LinkPreview
import com.pronexsteam.devilmusic.data.LinkState
import com.pronexsteam.devilmusic.data.LocalFiles
import com.pronexsteam.devilmusic.data.Look
import com.pronexsteam.devilmusic.data.Looks
import com.pronexsteam.devilmusic.player.Clip
import com.pronexsteam.devilmusic.player.Playback
import com.pronexsteam.devilmusic.ui.Nav
import com.pronexsteam.devilmusic.ui.Over
import com.pronexsteam.devilmusic.ui.Place
import com.pronexsteam.devilmusic.ui.Menu
import com.pronexsteam.devilmusic.ui.Tab
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowDialog
import org.robolectric.shadows.ShadowLooper
import java.io.File

/** Pictures of the real app with the real core, on this computer: `CORE_FOLDER=... SHOTS=... gradle testDebugUnitTest --tests '*ScreensTest*'`. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "ru-w412dp-h892dp-420dpi")
open class ScreensTest {
    /** Goes before the names of the pictures. */
    protected open val device = ""
    @get:Rule val rule = createAndroidComposeRule<MainActivity>()
    private val folder = File(System.getProperty("shots") ?: "build/shots").apply { mkdirs() }

    /** Lets real work (the core's network, covers) finish while the page's own clock goes on. */
    private fun pass(seconds: Double, until: () -> Boolean = { false }) {
        val end = System.currentTimeMillis() + (seconds * 1000).toLong()
        rule.mainClock.autoAdvance = false
        while (System.currentTimeMillis() < end && !until()) { ShadowLooper.idleMainLooper(); rule.mainClock.advanceTimeBy(64); Thread.sleep(16) }
        repeat(20) { ShadowLooper.idleMainLooper(); rule.mainClock.advanceTimeBy(64) }
    }

    private fun shot(name: String) {
        val view = rule.activity.window.decorView
        val picture = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
        rule.runOnUiThread {
            val canvas = Canvas(picture)
            view.draw(canvas)
            // A sheet is a window of its own over the app.
            ShadowDialog.getLatestDialog()?.takeIf { it.isShowing }?.window?.decorView?.draw(canvas)
        }
        File(folder, "$device$name.png").outputStream().use { picture.compress(Bitmap.CompressFormat.PNG, 100, it) }
        println("$name ${view.width}x${view.height}")
    }

    @Test fun screens() {
        println("start: ${DevilApp.startFailure}")
        rule.runOnUiThread { Nav.choose(Tab.HOME) }      // the tests before it leave their tab behind
        pass(1.0); shot("01-start")
        pass(14.0); shot("02-home")
        rule.runOnUiThread { Nav.choose(Tab.LIBRARY) }; pass(0.8); shot("03-library")
        rule.runOnUiThread { Nav.open(Place.Options) }; pass(0.8); shot("04-settings")
        rule.runOnUiThread { Nav.choose(Tab.SEARCH) }; pass(5.0); shot("05-search")
        rule.runOnUiThread { Nav.choose(Tab.HOME); Nav.open(Place.Lookup(ItemKind.ARTIST, "Daft Punk", "Daft Punk")) }; pass(12.0); shot("06-artist")
    }

    /** Downloads by link: empty, with a link's card, and with a list of made-up files. */
    @Test fun links() {
        fun job(id: String, title: String, state: LinkState, soundOnly: Boolean = false, part: Float = 0f) = LinkJob(id, "https://youtu.be/$id", id, soundOnly, title = title, site = "YouTube",
            picture = "https://i.ytimg.com/vi/$id/hqdefault.jpg", state = state, part = part, received = (part * 66_500_000).toLong(), total = 66_500_000, speed = if (part > 0) 3_400_000.0 else 0.0,
            size = 54_200_000, height = 1080, error = if (state == LinkState.FAILED) "This video is private or was removed." else null, place = if (state == LinkState.FINISHED) "content://a/1" else null, name = "$title.mp4")
        rule.runOnUiThread { LinkDownloads.jobs.clear(); Nav.choose(Tab.LINKS) }; pass(1.0); shot("21-links-empty")
        rule.runOnUiThread {
            LinkDownloads.preview = LinkPreview("https://youtu.be/21X5lGlDOfg", "21X5lGlDOfg", "NASA Live: Earth from the International Space Station", "NASA", "YouTube", 634.0,
                "https://i.ytimg.com/vi/21X5lGlDOfg/hqdefault.jpg", listOf(1080, 720, 480, 360), true)
        }
        pass(4.0); shot("22-links-card")
        rule.runOnUiThread {
            LinkDownloads.preview = null
            LinkDownloads.jobs += listOf(job("21X5lGlDOfg", "Earth from the International Space Station", LinkState.RUNNING, part = 0.62f), job("jNQXAC9IVRw", "Me at the zoo", LinkState.QUEUED, true),
                job("aBr2kKAHN6M", "A rocket goes up in the morning, the whole launch in one take", LinkState.FINISHED), job("xx", "A private video", LinkState.FAILED))
        }
        pass(4.0); shot("23-links-list")
        rule.runOnUiThread { Nav.job = "aBr2kKAHN6M" }; pass(1.5); shot("24-links-menu")
        rule.runOnUiThread { Nav.job = null; LinkDownloads.jobs.clear() }
    }

    /** The player with a real song and its sheets. There is no sound on this computer, only what is drawn. */
    @Test fun player() {
        val songs = kotlinx.coroutines.runBlocking { Core.page(Core.genres[5]) }.shelves.flatMap { it.items }.filter { it.kind == ItemKind.SONG }
        println("songs ${songs.size}")
        check(songs.size > 5)
        // There is no service here to bind to: the shade is not drawn on a computer.
        org.robolectric.Shadows.shadowOf(rule.activity.application).declareComponentUnbindable(android.content.ComponentName(rule.activity, com.pronexsteam.devilmusic.player.PlaybackService::class.java))
        rule.runOnUiThread { Playback.play(songs, songs[1]) }
        pass(5.0); shot("11-mini")
        rule.runOnUiThread { Nav.player = true }; pass(3.0); shot("12-player")
        press("Up Next"); pass(1.5); shot("13-queue")
        press("Lyrics"); pass(5.0); shot("14-words")
        rule.runOnUiThread { Nav.menu = Menu(songs[1]) }; pass(1.5); shot("15-menu")
        rule.runOnUiThread { Nav.menu = null; Nav.sound = true }; pass(1.5); shot("16-sound")
        rule.runOnUiThread { Nav.sound = false; Nav.player = false; Nav.open(Place.Page(Core.genres[1])) }; pass(8.0); shot("17-genre")
    }

    /** Looks, the line now and the card. The words are made up: no real song's words are kept here. */
    @Test fun looks() {
        val songs = songs(5)
        rule.runOnUiThread { Playback.play(songs, songs[1]) }
        pass(20.0) { Playback.cover != null }
        val lines = listOf("The lamp is on, the room is warm", "A quiet line for a quiet test", "Three little words go by", "And one more, long enough to reach the second row", "The end of made up words").mapIndexed { n, text ->
            LyricLine(start = n * 4.0, end = n * 4.0 + 3.6, text = text, words = emptyList()) }
        val made = Playback.Words.Loaded(Lyrics(lines, null, false))
        // The song's own words may still arrive: ours are put in their place again, and a picture with other words is never kept.
        fun take(name: String) { rule.runOnUiThread { Playback.words = made }; pass(1.2); check(Playback.words === made) { "$name: other words" }; shot(name) }
        rule.runOnUiThread { Nav.player = true }
        pass(25.0) { Clip.has != null && Playback.words !is Playback.Words.Loading && Playback.words != Playback.Words.Idle }; pass(4.0)
        println("video: ${Clip.has}, hint ${Clip.hint}")
        take("31-chip")
        for ((name, look) in listOf("32-karaoke" to Look.presets[3], "33-liner" to Look.presets[4], "34-clean" to Look.presets[1])) { rule.runOnUiThread { Looks.choose(look) }; pass(1.0); take(name) }
        press("Lyrics"); take("35-words")
        rule.runOnUiThread { Looks.choose(Look.presets[3]); Nav.looks = true }; pass(2.0); shot("36-looks")
        rule.runOnUiThread { Nav.looks = false; Looks.choose(Look.standard); Nav.card = lines[3].text }; pass(3.0); shot("37-card")
        rule.runOnUiThread { Nav.card = null; Nav.player = false; Playback.words = Playback.Words.Idle }
    }

    /** Wrapped with made-up numbers and real covers. */
    @Test fun wrapped() {
        val songs = songs(1)
        val days = listOf(24, 61, 38, 95, 47, 132, 80).mapIndexed { n, m -> StatDay("2026-12-${14 + n}", m * 60.0) }
        val names = songs.mapNotNull { it.artists.firstOrNull() }.distinct()
        val stats = ListeningStats(StatsPeriod.WEEK, "2026-12-14", "2026-12-20", 477u, 139u, songs.take(8).mapIndexed { n, song -> StatSong(song, (20 - n).toUInt(), 4000.0 - n * 350) }, names.take(6).mapIndexed { n, name -> StatArtist(name, (30 - n * 3).toUInt(), 7200.0 - n * 900) }, days, 74u, 31u)
        rule.runOnUiThread { Nav.over = Over.Wrapped(stats) }
        // Each page is a few seconds of the page's own clock: a picture in the middle of each.
        rule.mainClock.autoAdvance = false
        fun run(steps: Int) = repeat(steps) { ShadowLooper.idleMainLooper(); rule.mainClock.advanceTimeBy(50); Thread.sleep(12) }
        for (page in 1..7) { run(60); shot("4$page-wrapped"); run(32) }
        rule.runOnUiThread { Nav.over = null }
    }

    /** Playlists in folders, their order, own files, the pages over everything. */
    @Test fun shelves() {
        val songs = songs(3)
        rule.runOnUiThread {
            Library.make("Evening", songs.take(6)); Library.make("Road", songs.drop(6).take(5)); Library.make("Work", songs.drop(2).take(9)); Library.make("One song", songs.take(1))
        }
        pass(2.0) { Library.snapshot.playlists.size >= 4 }
        val lists = Library.snapshot.playlists.associateBy { it.name }
        rule.runOnUiThread { Library.file(lists.getValue("Evening").id, "Moods"); Library.file(lists.getValue("Work").id, "Moods"); Library.pin(lists.getValue("Road").id, true) }
        pass(1.0)
        check(Library.groups().first.single().lists.size == 2)
        rule.runOnUiThread { Nav.choose(Tab.LIBRARY); Nav.open(Place.Playlists) }; pass(5.0); shot("51-playlists")
        rule.runOnUiThread { Nav.list = lists.getValue("Work").id }; pass(1.5); shot("52-list-menu")
        rule.runOnUiThread { Nav.list = null; Nav.open(Place.Playlist(lists.getValue("Work").id)) }; pass(3.0); shot("53-playlist")
        rule.runOnUiThread { Nav.open(Place.Order(lists.getValue("Work").id)) }; pass(2.0); shot("54-order")
        rule.runOnUiThread { Nav.open(Place.Local) }; pass(1.0); shot("55-local")
        rule.runOnUiThread { Nav.over = Over.Scan("devilmusic://sync?host=192.168.1.20:51234&token=${"a".repeat(64)}") }; pass(1.0); shot("56-sync")
        rule.runOnUiThread { Ear.state = Ear.State.Listening; Nav.over = Over.Listen }; pass(1.5); shot("57-listen")
        rule.runOnUiThread { Ear.state = Ear.State.Found(HeardSong(songs[0].title, songs[0].artists.first(), "", songs[0].artworkUrl)) }; pass(4.0); shot("58-found")
        rule.runOnUiThread { Nav.over = null; for (list in lists.values) Library.delete(list.id) }; pass(0.5)
    }

    /** The pictures of the README. DEMO is a folder with a few own files: made-up songs with made-up words and NASA's pictures as covers. */
    @Test fun readme() {
        val demo = System.getenv("DEMO"); org.junit.Assume.assumeTrue(demo != null && "en" in device)
        val pop = songs(0); val rock = songs(1)
        LocalFiles.load(File(demo!!))
        val own = LocalFiles.songs.map { it.item }
        val made = Playback.Words.Loaded(Lyrics(listOf("Lightning under the window", "Somebody left the city on", "I count the seconds in the dark", "and wait until the thunder's gone", "Turn the whole sky down to a whisper", "Leave me the colour and the rain", "Morning is ninety minutes away").mapIndexed { n, text ->
            LyricLine(start = n * 4.0 - 8.0, end = n * 4.0 - 4.4, text = text, words = emptyList()) }, null, false))
        fun act(block: () -> Unit) = rule.runOnUiThread(block)
        fun take(name: String) { act { Playback.words = made }; pass(1.4); check(Playback.words === made) { "$name: other words" }; shot(name) }
        act { Playback.play(own, own[0]) }; pass(15.0) { Playback.phase == Playback.Phase.Ready && Playback.cover != null }
        act { Nav.choose(Tab.HOME) }; pass(14.0); shot("r1-home")
        act { Nav.player = true }; pass(2.0); take("r2-player")
        press("Lyrics"); pass(1.0); take("r3-words")
        press("Up Next"); pass(1.5); shot("r3-queue"); press("Up Next"); pass(1.0)
        act { Playback.play(own, own[2]); Looks.choose(Look.presets[3]) }; pass(6.0); take("r6-karaoke")
        act { Nav.looks = true }; pass(1.5); shot("r6-looks")
        act { Nav.looks = false; Nav.card = "Leave me the colour and the rain" }; pass(3.0); shot("r7-card")
        act { Nav.card = null; Looks.choose(Look.standard); Nav.player = false; Nav.open(Place.Lookup(ItemKind.ARTIST, "Daft Punk", "Daft Punk")) }; pass(10.0); shot("r4-artist")
        fun job(id: String, title: String, state: LinkState, part: Float = 0f, size: Long, soundOnly: Boolean = false) = LinkJob(id, "https://youtu.be/$id", id, soundOnly, title = title, site = "YouTube", picture = "https://i.ytimg.com/vi/$id/hqdefault.jpg",
            state = state, part = part, received = (part * size).toLong(), total = size, speed = if (part > 0) 9_400_000.0 else 0.0, size = size, height = 1080, place = if (state == LinkState.FINISHED) "content://a/1" else null, name = "$title.mp4")
        act {
            LinkDownloads.jobs.clear(); Nav.choose(Tab.LINKS)
            LinkDownloads.preview = LinkPreview("https://youtu.be/4czjS9h4Fpg", "4czjS9h4Fpg", "Perseverance Rover\u2019s Descent and Touchdown on Mars", "NASA", "YouTube", 205.0, "https://i.ytimg.com/vi/4czjS9h4Fpg/hqdefault.jpg", listOf(1080, 720, 480, 360), true)
            LinkDownloads.jobs += listOf(job("21X5lGlDOfg", "Earth from the International Space Station", LinkState.RUNNING, 0.62f, 66_500_000), job("aBr2kKAHN6M", "Apollo 11 launch", LinkState.FINISHED, size = 54_200_000))
        }
        pass(5.0); shot("r5-links")
        act { LinkDownloads.preview = null; LinkDownloads.jobs.clear(); Nav.choose(Tab.LIBRARY) }
        val names = pop.mapNotNull { it.artists.firstOrNull() }.distinct()
        val days = listOf(24, 61, 38, 95, 47, 132, 80).mapIndexed { n, m -> StatDay("2026-12-${14 + n}", m * 60.0) }
        val stats = ListeningStats(StatsPeriod.WEEK, "2026-12-14", "2026-12-20", 477u, 139u, pop.take(8).mapIndexed { n, song -> StatSong(song, (20 - n).toUInt(), 4000.0 - n * 350) }, names.take(6).mapIndexed { n, name -> StatArtist(name, (30 - n * 3).toUInt(), 7200.0 - n * 900) }, days, 74u, 31u)
        act { Nav.over = Over.Wrapped(stats) }
        fun run(steps: Int) = repeat(steps) { ShadowLooper.idleMainLooper(); rule.mainClock.advanceTimeBy(50); Thread.sleep(18) }
        for (page in 1..6) { run(80); shot("r8-wrapped$page"); run(12) }
        act { Ear.state = Ear.State.Found(HeardSong(rock[0].title, rock[0].artists.first(), "", rock[0].artworkUrl)); Nav.over = Over.Listen }; pass(5.0); shot("r9-found")
        act { Nav.over = null; Library.make("Late night", pop.take(8)); Library.make("Long road", rock.take(8)); Library.make("Focus", songs(10).take(8)); Library.make("Running", songs(3).take(8)) }
        pass(12.0) { Library.snapshot.playlists.size >= 4 }
        val lists = Library.snapshot.playlists.associateBy { it.name }
        act { Library.pin(lists.getValue("Late night").id, true); Nav.open(Place.Playlist(lists.getValue("Late night").id)) }; pass(5.0); shot("r10-playlist")
        act { for (list in lists.values) Library.delete(list.id); Nav.back() }; pass(0.5)
    }

    private fun songs(genre: Int): List<Track> {
        org.robolectric.Shadows.shadowOf(rule.activity.application).declareComponentUnbindable(android.content.ComponentName(rule.activity, com.pronexsteam.devilmusic.player.PlaybackService::class.java))
        return kotlinx.coroutines.runBlocking { Core.page(Core.genres[genre]) }.shelves.flatMap { it.items }.filter { it.kind == ItemKind.SONG }.also { check(it.size > 5) }
    }

    private fun press(name: String) { rule.onAllNodesWithContentDescription(t(name)).onFirst().performClick() }
}

/** An 11-inch tablet (1200x1920 at 240 dpi), upright and on its side. */
@Config(sdk = [35], qualifiers = "ru-w800dp-h1280dp-port-hdpi") class ScreensTestTablet : ScreensTest() { override val device = "tablet-" }
@Config(sdk = [35], qualifiers = "ru-w1280dp-h800dp-land-hdpi") class ScreensTestTabletWide : ScreensTest() { override val device = "wide-" }

/** The README's pictures are in English. */
@Config(sdk = [35], qualifiers = "en-w412dp-h892dp-420dpi") class ScreensTestEnglish : ScreensTest() { override val device = "en-" }
@Config(sdk = [35], qualifiers = "en-w1280dp-h800dp-land-xhdpi") class ScreensTestEnglishWide : ScreensTest() { override val device = "en-wide-" }
