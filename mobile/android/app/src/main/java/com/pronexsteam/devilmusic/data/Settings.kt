package com.pronexsteam.devilmusic.data

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.edit
import com.pronexsteam.devilmusic.core.equalizerPresets
import kotlin.properties.ReadWriteProperty
import kotlin.reflect.KProperty

/** The listener's choices, kept on this phone. */
object Settings {
    private lateinit var store: SharedPreferences

    fun load(context: Context) { store = context.getSharedPreferences("settings", Context.MODE_PRIVATE) }

    /** Seconds two songs overlap (0: none). */
    var crossfade by number("sound.crossfade", 0)
    /** DJ mix: the next song comes in on the beat at the current tempo, when both beats are clear. */
    var dj by flag("sound.dj", false)
    var smartEnabled by flag("sound.smart", true)
    /** Smart shuffle's share of recommendations, 0 to 0.5. */
    var smartShare by decimal("sound.smartShare", 0.25)
    var speed by decimal("sound.speed", 1.0)
    /** "flat", "bass", "voice", "night", or "custom" for bands the listener moved. */
    var preset by text("sound.preset", "flat")
        private set
    private var bandText by text("sound.bands", "0,0,0,0,0,0")
    val bands: List<Double> get() = bandText.split(",").mapNotNull { it.toDoubleOrNull() }.takeIf { it.size == 6 } ?: List(6) { 0.0 }
    /** The page is lit by the cover of the song. */
    var coverLight by flag("look.coverLight", true)
    var bestQuality by flag("sound.best", true)
    /** The library of the app before 1.0 has been brought over. */
    var oldLibraryTaken by flag("old.library", false)

    fun choose(key: String) {
        val found = equalizerPresets().firstOrNull { it.key == key } ?: return
        preset = key
        bandText = found.bands.joinToString(",")
    }

    fun setBand(index: Int, gain: Double) {
        val next = bands.toMutableList().also { it[index] = gain.coerceIn(-12.0, 12.0) }
        preset = equalizerPresets().firstOrNull { it.bands == next }?.key ?: "custom"
        bandText = next.joinToString(",")
    }

    /** A setting is read from the store once, then lives as Compose state and is written back on change. */
    private class Kept<T>(val key: String, val first: T, val read: SharedPreferences.(String, T) -> T, val write: SharedPreferences.Editor.(String, T) -> Unit) : ReadWriteProperty<Settings, T> {
        private var state: MutableState<T>? = null
        private fun state() = state ?: mutableStateOf(store.read(key, first)).also { state = it }
        override fun getValue(thisRef: Settings, property: KProperty<*>): T = state().value
        override fun setValue(thisRef: Settings, property: KProperty<*>, value: T) {
            state().value = value
            store.edit { write(key, value) }
        }
    }

    private fun flag(key: String, first: Boolean) = Kept(key, first, { k, v -> getBoolean(k, v) }, { k, v -> putBoolean(k, v) })
    private fun number(key: String, first: Int) = Kept(key, first, { k, v -> getInt(k, v) }, { k, v -> putInt(k, v) })
    private fun text(key: String, first: String) = Kept(key, first, { k, v -> getString(k, v) ?: v }, { k, v -> putString(k, v) })
    private fun decimal(key: String, first: Double) = Kept(key, first, { k, v -> getFloat(k, v.toFloat()).toDouble() }, { k, v -> putFloat(k, v.toFloat()) })
}
