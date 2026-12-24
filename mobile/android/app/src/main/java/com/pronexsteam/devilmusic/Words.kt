package com.pronexsteam.devilmusic

import android.content.Context
import org.json.JSONObject
import java.util.Locale

/** The app's words. The English text is the key, as in the iPhone app, and the translations are shared with it. */
object Words {
    /** "en", "ru" or "es": the languages of the app and of the catalog. */
    var language = "en"
        internal set
    private var words: Map<String, String> = emptyMap()

    fun load(context: Context) {
        val code = context.resources.configuration.locales[0].language
        language = if (code == "ru" || code == "es") code else "en"
        words = if (language == "en") emptyMap() else runCatching {
            val json = JSONObject(context.assets.open("l10n-$language.json").bufferedReader().use { it.readText() })
            json.keys().asSequence().associateWith { json.getString(it) }
        }.getOrDefault(emptyMap())
    }

    fun find(text: String): String = words[text] ?: text
}

/** `text` in the listener's language; `%lld` and `%@` in it are filled in order. */
fun t(text: String, vararg values: Any): String {
    val found = Words.find(text)
    if (values.isEmpty()) return found
    return String.format(Locale.getDefault(), PLACES.replace(found, "%s"), *values)
}

private val PLACES = Regex("%(?:\\d\\$)?(?:lld|ld|d|@)")
