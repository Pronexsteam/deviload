package com.pronexsteam.devilmusic

import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performClick
import com.pronexsteam.devilmusic.core.*
import com.pronexsteam.devilmusic.data.Library
import com.pronexsteam.devilmusic.player.Playback
import com.pronexsteam.devilmusic.ui.Nav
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
        pass(1.0); shot("01-start")
        pass(14.0); shot("02-home")
        rule.runOnUiThread { Nav.choose(Tab.LIBRARY) }; pass(0.8); shot("03-library")
        rule.runOnUiThread { Nav.open(Place.Options) }; pass(0.8); shot("04-settings")
        rule.runOnUiThread { Nav.choose(Tab.SEARCH) }; pass(5.0); shot("05-search")
        rule.runOnUiThread { Nav.choose(Tab.HOME); Nav.open(Place.Lookup(ItemKind.ARTIST, "Daft Punk", "Daft Punk")) }; pass(12.0); shot("06-artist")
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

    private fun press(name: String) { rule.onAllNodesWithContentDescription(t(name)).onFirst().performClick() }
}

/** An 11-inch tablet (1200x1920 at 240 dpi), upright and on its side. */
@Config(sdk = [35], qualifiers = "ru-w800dp-h1280dp-port-hdpi") class ScreensTestTablet : ScreensTest() { override val device = "tablet-" }
@Config(sdk = [35], qualifiers = "ru-w1280dp-h800dp-land-hdpi") class ScreensTestTabletWide : ScreensTest() { override val device = "wide-" }
