package com.pronexsteam.devilmusic

import com.pronexsteam.devilmusic.update.Release
import com.pronexsteam.devilmusic.update.Version
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

@org.junit.runner.RunWith(org.robolectric.RobolectricTestRunner::class)
@org.robolectric.annotation.Config(sdk = [35], application = android.app.Application::class)
class UpdatesTest {
    private val sum = "a".repeat(64)
    private fun row(tag: String, draft: Boolean = false, early: Boolean = false, host: String = "https://github.com/Pronexsteam/DevilMusic/releases/download/$tag/", name: String = "Devil-Music.apk", digest: String = "sha256:$sum", size: Long = 5_000_000) =
        """{"tag_name":"$tag","draft":$draft,"prerelease":$early,"body":"notes","assets":[{"name":"$name","browser_download_url":"$host$name","digest":"$digest","size":$size}]}"""
    private fun newest(installed: String, vararg rows: String) = Release.newest("[${rows.joinToString(",")}]", Version.parse(installed)!!)

    @Test fun versionsAreOrdered() {
        fun v(text: String) = Version.parse(text)!!
        assertTrue(v("1.0.1") > v("1.0.0"))
        assertTrue(v("1.10.0") > v("1.9.9"))
        assertTrue(v("1.0.0") > v("1.0.0-preview"))
        assertEquals(v("v1.2.3"), v("1.2.3"))
        assertNull(Version.parse("latest"))
        assertNull(Version.parse("1.2"))
    }

    @Test fun theNewestReleaseWins() = assertEquals("1.2.0", newest("1.0.0", row("v1.1.0"), row("v1.2.0"), row("v0.0.18-preview", early = true))?.name)
    @Test fun nothingAboveTheInstalledOne() = assertNull(newest("1.2.0", row("v1.1.0"), row("v1.2.0")))
    @Test fun draftsAreNotOffered() = assertNull(newest("1.0.0", row("v2.0.0", draft = true)))
    @Test fun earlyVersionsOnlyForThoseWhoHaveOne() {
        assertNull(newest("1.0.0", row("v1.1.0", early = true)))
        assertEquals("1.1.0-preview", newest("1.0.0-preview", row("v1.1.0-preview", early = true))?.name)
    }
    @Test fun foreignAddressesAreRefused() {
        assertNull(newest("1.0.0", row("v2.0.0", host = "https://example.com/")))
        assertNull(newest("1.0.0", row("v2.0.0", host = "https://github.com/Pronexsteam/DevilMusic/releases/download/v1.0.0/")))
    }
    @Test fun aFileWithoutAChecksumIsRefused() = assertNull(newest("1.0.0", row("v2.0.0", digest = "")))
    @Test fun onlyApksOfASaneSize() {
        assertNull(newest("1.0.0", row("v2.0.0", name = "Devil-Music.zip")))
        assertNull(newest("1.0.0", row("v2.0.0", size = 900_000_000)))
    }
}
