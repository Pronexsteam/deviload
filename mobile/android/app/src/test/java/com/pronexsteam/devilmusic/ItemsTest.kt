package com.pronexsteam.devilmusic

import com.pronexsteam.devilmusic.core.*
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

@org.junit.runner.RunWith(org.robolectric.RobolectricTestRunner::class)
@org.robolectric.annotation.Config(sdk = [35], application = android.app.Application::class)
class ItemsTest {
    private fun song(id: String = "abcdefghijk", subtitle: String = "", artists: List<String> = emptyList()) =
        Track(id, ItemKind.SONG, "Title", subtitle, artists, "https://i.ytimg.com/vi/x/hqdefault.jpg", 185u, null)

    @Test fun timeIsReadable() {
        assertEquals("3:05", timeText(185.9)); assertEquals("0:00", timeText(-1.0)); assertEquals("0:00", timeText(Double.NaN)); assertEquals("1:01:01", timeText(3661.0))
    }
    @Test fun aSongSurvivesBeingKept() {
        val one = song(artists = listOf("A", "B"))
        assertEquals(one, trackFrom(one.toJson())); assertEquals(one.copy(durationSeconds = null, videoId = "zzz"), trackFrom(one.copy(durationSeconds = null, videoId = "zzz").toJson()))
        assertNull(trackFrom(org.json.JSONObject("{}")))
    }
    @Test fun artistsAndAlbumsComeFromTheSubtitle() {
        assertEquals("A, B", song(artists = listOf("A", "B"), subtitle = "x").artistLine)
        assertEquals("Someone", song(subtitle = "Someone \u2022 Record \u2022 3:05").artistLine)
        assertEquals("Record", song(subtitle = "Someone \u2022 Record \u2022 3:05").albumName)
        assertNull(song(subtitle = "Someone \u2022 3:05").albumName)
    }
    @Test fun onlySongsOfYoutubeAreStreamed() {
        assertTrue(song().isStreamable); assertFalse(song("spotify:1").isStreamable); assertTrue(song("spotify:1").isPlayable); assertFalse(song("short").isPlayable)
    }
    @Test fun placesAreFilledInAnyLanguage() { assertEquals("Songs: 3", t("Songs: %lld", 3)); assertEquals("Nothing found for \u201Cx\u201D.", t("Nothing found for \u201C%@\u201D.", "x")) }
}
