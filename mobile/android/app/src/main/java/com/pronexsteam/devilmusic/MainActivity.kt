package com.pronexsteam.devilmusic

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.lifecycle.lifecycleScope
import com.pronexsteam.devilmusic.data.LinkDownloads
import com.pronexsteam.devilmusic.player.Clip
import com.pronexsteam.devilmusic.player.Motion
import com.pronexsteam.devilmusic.player.Playback
import com.pronexsteam.devilmusic.ui.Nav
import com.pronexsteam.devilmusic.ui.Over
import com.pronexsteam.devilmusic.ui.Root
import com.pronexsteam.devilmusic.ui.Tab
import com.pronexsteam.devilmusic.update.Updates
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val ask = registerForActivityResult(ActivityResultContracts.RequestPermission()) {}

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(SystemBarStyle.dark(Color.TRANSPARENT), SystemBarStyle.dark(Color.TRANSPARENT))
        if (Build.VERSION.SDK_INT >= 29) window.isNavigationBarContrastEnforced = false
        // A screen that is built again was opened before: its link was already read.
        if (savedInstanceState == null) opened(intent)
        setContent { Root() }
        // The shade needs a yes since Android 13. It is asked for with the first song or download, not at the start.
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) lifecycleScope.launch {
            androidx.compose.runtime.snapshotFlow { Playback.isPlaying || LinkDownloads.busy }.first { it }
            ask.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
    }

    override fun onStart() { super.onStart(); onScreen = true; Clip.see(); Motion.see(); if (DevilApp.startFailure == null) LinkDownloads.resume() }
    override fun onStop() { onScreen = false; Clip.see(); Motion.see(); super.onStop() }
    override fun onResume() { super.onResume(); Updates.check(manual = false) }
    override fun onNewIntent(intent: Intent) { super.onNewIntent(intent); opened(intent) }
    private fun opened(intent: Intent) {
        if (intent.getBooleanExtra(OPEN_PLAYER, false) && Playback.current != null) Nav.player = true
        if (intent.getBooleanExtra(OPEN_LINKS, false)) links()
        // The computer's code, read by the phone's own camera app.
        intent.data?.takeIf { it.scheme == "devilmusic" && it.host == "sync" && DevilApp.startFailure == null }?.let { Nav.player = false; Nav.over = Over.Scan(it.toString().take(2000)) }
        // "Share, Deviload" in another app: the link becomes a card, and nothing loads before the listener chooses.
        if (intent.action == Intent.ACTION_SEND && DevilApp.startFailure == null) intent.getStringExtra(Intent.EXTRA_TEXT)?.let { links(); LinkDownloads.read(it.take(4000)) }
    }

    private fun links() { Nav.player = false; Nav.menu = null; Nav.tab = Tab.LINKS }

    companion object {
        const val OPEN_PLAYER = "player"
        const val OPEN_LINKS = "links"
        var onScreen = false
            private set
    }
}
