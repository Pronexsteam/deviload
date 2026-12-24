package com.pronexsteam.devilmusic

import android.content.Context

/** Loads the Rust core and hands it the app's context once: its HTTPS checks certificates with the system's store. */
object NativeCore {
    init { System.loadLibrary("devil_music_core") }

    @JvmStatic
    external fun attach(context: Context)
}
