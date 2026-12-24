package com.pronexsteam.devilmusic.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.core.*
import kotlinx.coroutines.launch
import java.io.File

/** Songs saved on the phone. The core downloads them one at a time and reports here; the rings on rows follow. */
object Downloads {
    /** Songs waiting (0) or downloading (0 to 1). */
    val active = mutableStateMapOf<String, Float>()
    var saved by mutableStateOf<List<DownloadedSong>>(emptyList())
        private set
    private var files by mutableStateOf<Map<String, DownloadedSong>>(emptyMap())

    fun begin() {
        setDownloadObserver(object : DownloadObserver {
            override fun progress(id: String, received: ULong, total: ULong) {
                val part = if (total > 0u) (received.toDouble() / total.toDouble()).toFloat().coerceIn(0f, 1f) else 0f
                DevilApp.scope.launch {
                    val old = active[id]
                    // Every row that shows a download redraws on a change: steps of 3% are smooth enough.
                    if (old == null || part - old >= 0.03f || part >= 1f) active[id] = part
                }
            }

            override fun finished(id: String, error: String?) {
                DevilApp.scope.launch {
                    active.remove(id)
                    if (error != null && error != "Cancelled") Library.message = error
                    reload()
                }
            }
        })
        DevilApp.scope.launch { reload() }
    }

    fun isSaved(id: String) = id in files
    fun file(id: String): File? = files[id]?.let { File(it.filePath) }?.takeIf { it.exists() }
    fun seconds(id: String): Double? = files[id]?.durationMs?.let { it.toDouble() / 1000 }
    fun cover(id: String): File? = files[id]?.coverPath?.let(::File)

    fun save(item: Track) {
        if (!item.isStreamable || isSaved(item.id) || item.id in active) return
        active[item.id] = 0f
        DevilApp.scope.launch {
            try {
                if (!download(item)) { active.remove(item.id); reload() }
            } catch (error: Exception) {
                active.remove(item.id)
                Library.message = Core.words(error)
            }
        }
    }

    /** Stops a waiting or downloading song, or deletes a saved one. */
    fun delete(id: String) {
        active.remove(id)
        DevilApp.scope.launch {
            runCatching { removeDownload(id) }
            reload()
        }
    }

    private suspend fun reload() {
        val list = runCatching { downloads() }.getOrNull() ?: return
        saved = list
        files = list.associateBy { it.item.id }
    }
}
