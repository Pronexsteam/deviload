package com.pronexsteam.devilmusic

import com.google.zxing.BarcodeFormat
import com.google.zxing.DecodeHintType
import com.google.zxing.MultiFormatReader
import com.google.zxing.qrcode.QRCodeWriter
import com.pronexsteam.devilmusic.core.*
import com.pronexsteam.devilmusic.data.LocalFiles
import com.pronexsteam.devilmusic.data.Look
import com.pronexsteam.devilmusic.data.Share
import com.pronexsteam.devilmusic.ui.Dates
import com.pronexsteam.devilmusic.ui.codeIn
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** Looks, the computer's code, own files, the card, the days of the stats: without the core and the network. */
@org.junit.runner.RunWith(org.robolectric.RobolectricTestRunner::class)
@org.robolectric.annotation.Config(sdk = [35], application = android.app.Application::class)
class ExtrasTest {
    @get:Rule val folder = TemporaryFolder()

    @Test fun aLookSurvivesItsFile() { for (look in Look.presets) assertEquals(look, Look.read(look.file())) }

    @Test fun aStrangeLookFallsBack() {
        assertNull(Look.read("not a look")); assertNull(Look.read("{\"format\":\"other\",\"look\":{}}"))
        val look = Look.read("""{"format":"devil-music-look","version":9,"look":{"name":"  Mine ","font":"comic","background":"canvas","lyricScale":40}}""")!!
        assertEquals(Look("Mine", background = Look.Back.canvas, scale = 1.4), look)
    }

    /** The computer's code as a camera gives it: grey, off the middle, with rows longer than the picture, also light on dark. */
    @Test fun theComputersCodeIsRead() {
        val link = "devilmusic://sync?host=192.168.1.20:51234&token=" + "0123456789abcdef".repeat(4)
        val code = QRCodeWriter().encode(link, BarcodeFormat.QR_CODE, 420, 420)
        val reader = MultiFormatReader().apply { setHints(mapOf(DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.QR_CODE))) }
        for (dark in listOf(false, true)) {
            val row = 1344; val wide = 1280; val high = 720
            val grey = ByteArray(row * high) { if (dark) 25 else 200.toByte() }
            for (y in 0 until 420) for (x in 0 until 420) grey[(y + 160) * row + x + 500] = (if (code[x, y] != dark) 25 else 215).toByte()
            assertEquals(link, codeIn(grey, row, wide, high, reader))
        }
        assertNull(codeIn(ByteArray(640 * 480) { (it % 251).toByte() }, 640, 640, 480, reader))
    }

    @Test fun ownFilesComeBackFromTheirList() {
        val home = File(folder.root, "local").apply { mkdirs() }
        File(home, "aa.flac").writeText("x")
        File(home, "index.json").writeText("""[{"id":"local:aa","file":"aa.flac","title":"Mine","artists":["Me"],"album":null,"seconds":61.4,"cover":null},{"id":"local:bb","file":"gone.mp3","title":"Gone","artists":[]},{"id":"bad","file":"aa.flac"}]""")
        LocalFiles.load(folder.root)
        val song = LocalFiles.songs.single()
        assertEquals("FLAC", song.format); assertEquals("Me", song.item.artistLine); assertEquals(61u, song.item.durationSeconds)
        assertTrue(song.item.isPlayable); assertTrue(song.item.isLocal); assertTrue(song.item.canFile); assertEquals("local:aa", song.item.picture)
        assertNotNull(LocalFiles.file("local:aa")); assertNull(LocalFiles.file("local:bb"))
    }

    @Test fun daysAreNamedInTheListenersLanguage() {
        val before = Words.language
        try {
            Words.language = "ru"
            assertEquals("Суббота", Dates.long("2026-12-19", StatsPeriod.WEEK)); assertEquals("сб", Dates.short("2026-12-19", StatsPeriod.WEEK))
            assertEquals("19 декабря", Dates.long("2026-12-19", StatsPeriod.MONTH)); assertEquals("Декабрь", Dates.long("2026-12", StatsPeriod.YEAR))
        } finally { Words.language = before }
    }
}
