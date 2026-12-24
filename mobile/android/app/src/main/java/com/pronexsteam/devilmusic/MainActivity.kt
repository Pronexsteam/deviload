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
import com.pronexsteam.devilmusic.player.Playback
import com.pronexsteam.devilmusic.ui.Nav
import com.pronexsteam.devilmusic.ui.Root
import com.pronexsteam.devilmusic.update.Updates
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val ask = registerForActivityResult(ActivityResultContracts.RequestPermission()) {}

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(SystemBarStyle.dark(Color.TRANSPARENT), SystemBarStyle.dark(Color.TRANSPARENT))
        if (Build.VERSION.SDK_INT >= 29) window.isNavigationBarContrastEnforced = false
        opened(intent)
        setContent { Root() }
        // The shade needs a yes since Android 13. It is asked for when the first song plays, not at the start.
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) lifecycleScope.launch {
            androidx.compose.runtime.snapshotFlow { Playback.isPlaying }.first { it }
            ask.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
    }

    override fun onResume() { super.onResume(); Updates.check(manual = false) }
    override fun onNewIntent(intent: Intent) { super.onNewIntent(intent); opened(intent) }
    private fun opened(intent: Intent) { if (intent.getBooleanExtra(OPEN_PLAYER, false) && Playback.current != null) Nav.player = true }

    companion object { const val OPEN_PLAYER = "player" }
}
