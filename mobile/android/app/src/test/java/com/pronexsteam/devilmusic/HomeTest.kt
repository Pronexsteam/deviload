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

/** What the home shows to somebody new, shelf by shelf: nothing in it may depend on the country. Asks YouTube, so only when wanted: SOUND=1. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = android.app.Application::class)
class HomeTest {
    @get:Rule val folder = TemporaryFolder()

    @Test fun theHomeOfSomebodyNew() {
        assumeTrue(System.getenv("SOUND") != null && System.getenv("CORE_FOLDER") != null)
        start(folder.root.path)
        for (language in listOf("ru", "en")) {
            val page = runBlocking { homeWorld(language, true) }
            // YouTube's own shelves and its charts follow the country of the connection.
            check(page.shelves.none { it.kind in listOf(HomeShelfKind.SERVED, HomeShelfKind.CHART, HomeShelfKind.TOP_HITS) })
            for (shelf in page.shelves) println("HOME $language ${shelf.kind} | ${shelf.title} | ${shelf.items.take(6).joinToString("; ") { "${it.title} (${it.artists.joinToString()}${it.subtitle.take(30)})" }}")
        }
        println("GENRES " + worldGenres().joinToString { it.title })
    }
}
