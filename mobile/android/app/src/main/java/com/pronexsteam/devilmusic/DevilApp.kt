package com.pronexsteam.devilmusic

import android.app.Application
import android.os.Build
import android.util.Log
import com.pronexsteam.devilmusic.core.start
import com.pronexsteam.devilmusic.data.Covers
import com.pronexsteam.devilmusic.data.Downloads
import com.pronexsteam.devilmusic.data.Library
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
        Covers.load(this)
        startFailure = runCatching {
            // The screen tests run on a computer, where the core needs no certificate store of Android's.
            if (Build.FINGERPRINT != "robolectric") NativeCore.attach(this)
            start(File(filesDir, "DevilMusic").path)
        }.exceptionOrNull()?.also { Log.e(TAG, "the core did not start", it) }?.let { it.message ?: it.javaClass.simpleName }
        if (startFailure == null) {
            Library.load()
            Downloads.begin()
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
