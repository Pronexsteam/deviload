package com.pronexsteam.devilmusic.data

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.edit
import com.pronexsteam.devilmusic.t
import org.json.JSONArray
import org.json.JSONObject

/**
 * How the full player and the words are drawn: a font, a background, a layout, the size and the side of the words.
 * Looks are kept by name and shared as a small file, the same one the iPhone app reads and writes.
 */
data class Look(val name: String, val font: Face = Face.standard, val background: Back = Back.ambient, val layout: Layout = Layout.large, val scale: Double = 1.0, val side: Side = Side.leading) {
    // The names are the file's words.
    @Suppress("EnumEntryName") enum class Face { standard, rounded, serif, mono }
    @Suppress("EnumEntryName") enum class Back { ambient, blurredCover, solid, canvas }
    @Suppress("EnumEntryName") enum class Layout { large, compact }
    @Suppress("EnumEntryName") enum class Side { leading, center }

    fun json(): JSONObject = JSONObject().put("name", name).put("font", font.name).put("background", background.name).put("layout", layout.name).put("lyricScale", scale).put("lyricAlignment", side.name)
    fun file(): String = JSONObject().put("format", FORMAT).put("version", 1).put("look", json()).toString(2)

    companion object {
        const val FORMAT = "devil-music-look"
        val standard = Look("Devil Music")
        val presets = listOf(
            standard,
            Look("Clean", Face.rounded, Back.solid),
            Look("Cinema", background = Back.canvas, scale = 1.1),
            Look("Karaoke", Face.rounded, Back.blurredCover, Layout.compact, 1.25, Side.center),
            Look("Liner Notes", Face.serif, Back.blurredCover, scale = 0.9),
        )

        /** Unknown words fall back, sizes stay in range. */
        fun from(json: JSONObject): Look {
            fun <T : Enum<T>> pick(all: List<T>, key: String) = all.firstOrNull { it.name == json.optString(key) } ?: all.first()
            return Look(
                json.optString("name").trim().take(40).ifEmpty { t("Imported Look") }, pick(Face.entries, "font"), pick(Back.entries, "background"), pick(Layout.entries, "layout"),
                json.optDouble("lyricScale", 1.0).takeIf { it.isFinite() }?.coerceIn(0.8, 1.4) ?: 1.0, pick(Side.entries, "lyricAlignment"),
            )
        }

        fun read(text: String): Look? = runCatching { JSONObject(text) }.getOrNull()?.takeIf { it.optString("format") == FORMAT }?.optJSONObject("look")?.let(::from)
    }
}

object Looks {
    private lateinit var store: SharedPreferences
    var now by mutableStateOf(Look.standard)
        private set
    var saved by mutableStateOf<List<Look>>(emptyList())
        private set

    fun load(context: Context) {
        store = context.getSharedPreferences("looks", Context.MODE_PRIVATE)
        now = runCatching { Look.from(JSONObject(store.getString("now", null)!!)) }.getOrDefault(Look.standard)
        saved = runCatching { JSONArray(store.getString("saved", null)!!).let { list -> (0 until list.length()).map { Look.from(list.getJSONObject(it)) } } }.getOrDefault(emptyList())
    }

    fun choose(look: Look) { now = look; keep() }

    /** Kept under its name; one with the same name is replaced. */
    fun add(look: Look) { saved = listOf(look) + saved.filter { it.name != look.name }; choose(look) }
    fun remove(look: Look) { saved = saved.filter { it.name != look.name }; keep() }

    private fun keep() = store.edit { putString("now", now.json().toString()); putString("saved", JSONArray(saved.map { it.json() }).toString()) }
}
