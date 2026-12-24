package com.pronexsteam.devilmusic

import android.app.Application
import android.os.Build
import android.util.Log
import com.pronexsteam.devilmusic.core.start
import com.pronexsteam.devilmusic.data.Covers
import com.pronexsteam.devilmusic.data.Downloads
import com.pronexsteam.devilmusic.data.Library
import com.pronexsteam.devilmusic.data.LinkDownloads
import com.pronexsteam.devilmusic.data.LocalFiles
import com.pronexsteam.devilmusic.data.Looks
import com.pronexsteam.devilmusic.data.OldLibrary
import com.pronexsteam.devilmusic.data.Settings
import com.pronexsteam.devilmusic.player.Playback
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import java.io.File

class DevilApp : Application() {
    override fun onCreate() {
        super.onCreate()
        app = this
        Words.load(this)
        Settings.load(this)
        Looks.load(this)
        Covers.load(this)
        startFailure = runCatching {
            // The screen tests run on a computer, where the core needs no certificate store of Android's.
            if (Build.FINGERPRINT != "robolectric") NativeCore.attach(this)
            val home = File(filesDir, "DevilMusic")
            // The app before 1.0 kept its songs elsewhere: they move before the core reads its own list.
            if (!Settings.oldLibraryTaken && OldLibrary.isHere(filesDir)) runCatching { OldLibrary.takeDownloads(filesDir, File(home, "offline")) }.onFailure { Log.w(TAG, "old downloads", it) }
            start(home.path)
        }.exceptionOrNull()?.also { Log.e(TAG, "the core did not start", it) }?.let { it.message ?: it.javaClass.simpleName }
        if (startFailure == null) {
            LocalFiles.load(File(filesDir, "DevilMusic"))
            Library.load()
            if (!Settings.oldLibraryTaken) Library.takeOld(filesDir)
            Downloads.begin()
            LinkDownloads.begin()
        }
        Playback.load(this)
    }

    companion object {
        const val TAG = "DevilMusic"
        lateinit var app: DevilApp
            private set

        /** Why the core could not start, shown instead of the pages. */
        var startFailure: String? = null
            private set

        /** Work that outlives a screen. */
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    }
}
