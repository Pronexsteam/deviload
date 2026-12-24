package com.pronexsteam.devilmusic.player

import android.app.PendingIntent
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Bundle
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem as MediaSource
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.SimpleBasePlayer
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.CommandButton
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import androidx.media3.session.SessionCommand
import androidx.media3.session.SessionResult
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import com.pronexsteam.devilmusic.MainActivity
import com.pronexsteam.devilmusic.R
import com.pronexsteam.devilmusic.core.Track
import com.pronexsteam.devilmusic.core.artistLine
import com.pronexsteam.devilmusic.data.Library
import com.pronexsteam.devilmusic.t
import java.io.ByteArrayOutputStream

/** Keeps the sound alive in the background and puts it in the shade, on the lock screen and on the headphones. */
@OptIn(UnstableApi::class)
class PlaybackService : MediaSessionService() {
    private var session: MediaSession? = null
    private lateinit var player: SessionPlayer
    private var heart: Boolean? = null

    override fun onCreate() {
        super.onCreate()
        player = SessionPlayer()
        setMediaNotificationProvider(DefaultMediaNotificationProvider.Builder(this).build().apply { setSmallIcon(R.drawable.ic_note) })
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java).putExtra(MainActivity.OPEN_PLAYER, true), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        session = MediaSession.Builder(this, player).setSessionActivity(open).setCallback(Callback()).build()
        Playback.onChange = { player.refresh(); refreshHeart() }
        refreshHeart()
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

    /** Swiping the app away stops it when nothing plays; music that plays goes on. */
    override fun onTaskRemoved(rootIntent: Intent?) { if (!Playback.isPlaying) stopSelf() }

    override fun onDestroy() {
        Playback.onChange = {}
        Playback.pause()
        session?.release()
        session = null
        super.onDestroy()
    }

    private fun refreshHeart() {
        val song = Playback.current ?: return
        val liked = Library.isLiked(song)
        if (liked == heart) return
        heart = liked
        session?.setMediaButtonPreferences(listOf(
            CommandButton.Builder(if (liked) CommandButton.ICON_HEART_FILLED else CommandButton.ICON_HEART_UNFILLED)
                .setDisplayName(if (liked) t("Remove from Liked") else t("Like"))
                .setSessionCommand(LIKE).build(),
        ))
    }

    private inner class Callback : MediaSession.Callback {
        override fun onConnect(session: MediaSession, controller: MediaSession.ControllerInfo): MediaSession.ConnectionResult =
            MediaSession.ConnectionResult.AcceptedResultBuilder(session)
                .setAvailableSessionCommands(MediaSession.ConnectionResult.DEFAULT_SESSION_COMMANDS.buildUpon().add(LIKE).build())
                .build()

        override fun onCustomCommand(session: MediaSession, controller: MediaSession.ControllerInfo, command: SessionCommand, args: Bundle): ListenableFuture<SessionResult> {
            if (command.customAction == LIKE.customAction) { Playback.current?.let(Library::toggleLike); refreshHeart() }
            return Futures.immediateFuture(SessionResult(SessionResult.RESULT_SUCCESS))
        }

        /** Play on the headphones after the app was closed: the kept queue goes on. */
        override fun onPlaybackResumption(session: MediaSession, controller: MediaSession.ControllerInfo, isForPlayback: Boolean): ListenableFuture<MediaSession.MediaItemsWithStartPosition> {
            val items = Playback.queue.mapIndexed { place, song -> player.source(song, place) }
            if (items.isEmpty()) return Futures.immediateFailedFuture(UnsupportedOperationException())
            return Futures.immediateFuture(MediaSession.MediaItemsWithStartPosition(items, Playback.index, (Playback.position * 1000).toLong()))
        }
    }

    private companion object { val LIKE = SessionCommand("com.pronexsteam.devilmusic.LIKE", Bundle.EMPTY) }
}

/** The app's queue as the system sees it: one player, whichever deck is sounding. */
@OptIn(UnstableApi::class)
class SessionPlayer : SimpleBasePlayer(Looper.getMainLooper()) {
    private var picture: Bitmap? = null
    private var pictureBytes: ByteArray? = null
    private var shown: Triple<List<Track>, Int, Bitmap?>? = null
    private var playlist: List<MediaItemData> = emptyList()

    fun refresh() = invalidateState()

    fun source(song: Track, place: Int, art: ByteArray? = null): MediaSource = MediaSource.Builder()
        .setMediaId("$place:${song.id}")
        .setMediaMetadata(MediaMetadata.Builder().setTitle(song.title).setArtist(song.artistLine).setIsPlayable(true).setIsBrowsable(false)
            .setMediaType(MediaMetadata.MEDIA_TYPE_MUSIC)
            .apply { if (art != null) setArtworkData(art, MediaMetadata.PICTURE_TYPE_FRONT_COVER) else song.artworkUrl.takeIf { it.startsWith("https://") }?.let { setArtworkUri(Uri.parse(it)) } }
            .build())
        .build()

    override fun getState(): State {
        val queue = Playback.queue
        val index = Playback.index
        val cover = Playback.cover
        val now = Triple(queue, index, cover)
        val length = if (Playback.length > 0) (Playback.length * 1_000_000).toLong() else C.TIME_UNSET
        if (shown == null || shown!!.first !== queue || shown!!.second != index || shown!!.third !== cover) {
            shown = now
            if (cover !== picture) {
                picture = cover
                pictureBytes = cover?.let { ByteArrayOutputStream().also { out -> Bitmap.createScaledBitmap(it, 512, 512 * it.height / it.width, true).compress(Bitmap.CompressFormat.JPEG, 88, out) }.toByteArray() }
            }
            playlist = queue.mapIndexed { place, song ->
                val source = source(song, place, if (place == index) pictureBytes else null)
                MediaItemData.Builder("$place:${song.id}").setMediaItem(source).setMediaMetadata(source.mediaMetadata).setIsSeekable(true)
                    .setDurationUs(song.durationSeconds?.let { it.toLong() * 1_000_000 } ?: C.TIME_UNSET).build()
            }
        }
        val list = playlist.mapIndexed { place, data -> if (place == index) data.buildUpon().setDurationUs(length).build() else data }
        val phase = Playback.phase
        val state = when {
            queue.isEmpty() -> Player.STATE_IDLE
            phase == Playback.Phase.Loading -> Player.STATE_BUFFERING
            phase is Playback.Phase.Failed || phase == Playback.Phase.Idle -> Player.STATE_IDLE
            else -> Player.STATE_READY
        }
        val builder = State.Builder()
            .setAvailableCommands(COMMANDS)
            .setPlaybackState(state)
            .setPlayWhenReady(Playback.isPlaying, Player.PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST)
            .setPlaybackParameters(PlaybackParameters(Playback.speed.toFloat()))
            .setRepeatMode(when (Playback.repeat) { Playback.Repeat.OFF -> Player.REPEAT_MODE_OFF; Playback.Repeat.ALL -> Player.REPEAT_MODE_ALL; Playback.Repeat.ONE -> Player.REPEAT_MODE_ONE })
            .setShuffleModeEnabled(Playback.shuffle != Playback.Shuffle.OFF)
            .setPlaylist(list)
        if (list.isNotEmpty()) builder.setCurrentMediaItemIndex(index.coerceIn(list.indices)).setContentPositionMs((Playback.position * 1000).toLong().coerceAtLeast(0))
        if (phase is Playback.Phase.Failed) builder.setPlayerError(PlaybackException(phase.message, null, PlaybackException.ERROR_CODE_UNSPECIFIED))
        return builder.build()
    }

    override fun handleSetPlayWhenReady(playWhenReady: Boolean): ListenableFuture<*> { if (playWhenReady) Playback.resume() else Playback.pause(); return done() }
    override fun handlePrepare(): ListenableFuture<*> = done()
    override fun handleStop(): ListenableFuture<*> { Playback.pause(); return done() }

    override fun handleSeek(mediaItemIndex: Int, positionMs: Long, seekCommand: Int): ListenableFuture<*> {
        when (seekCommand) {
            Player.COMMAND_SEEK_TO_NEXT, Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM -> Playback.next()
            Player.COMMAND_SEEK_TO_PREVIOUS, Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM -> Playback.previous()
            else -> {
                val seconds = if (positionMs == C.TIME_UNSET) 0.0 else positionMs / 1000.0
                if (mediaItemIndex == Playback.index || mediaItemIndex == C.INDEX_UNSET) Playback.seek(seconds) else Playback.select(mediaItemIndex, seconds)
            }
        }
        return done()
    }

    override fun handleSetRepeatMode(repeatMode: Int): ListenableFuture<*> { Playback.cycleRepeat(); return done() }
    override fun handleSetShuffleModeEnabled(shuffleModeEnabled: Boolean): ListenableFuture<*> { Playback.cycleShuffle(); return done() }
    override fun handleSetPlaybackParameters(playbackParameters: PlaybackParameters): ListenableFuture<*> { Playback.changeSpeed(playbackParameters.speed.toDouble()); return done() }

    /** Only the app's own queue comes back this way (`onPlaybackResumption`); it is already here. */
    override fun handleSetMediaItems(mediaItems: MutableList<MediaSource>, startIndex: Int, startPositionMs: Long): ListenableFuture<*> = done()

    private fun done(): ListenableFuture<*> = Futures.immediateVoidFuture()

    private companion object {
        val COMMANDS: Player.Commands = Player.Commands.Builder().addAll(
            Player.COMMAND_PLAY_PAUSE, Player.COMMAND_PREPARE, Player.COMMAND_STOP, Player.COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM, Player.COMMAND_SEEK_TO_DEFAULT_POSITION,
            Player.COMMAND_SEEK_TO_NEXT, Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM, Player.COMMAND_SEEK_TO_PREVIOUS, Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM, Player.COMMAND_SEEK_TO_MEDIA_ITEM,
            Player.COMMAND_SET_REPEAT_MODE, Player.COMMAND_SET_SHUFFLE_MODE, Player.COMMAND_SET_SPEED_AND_PITCH, Player.COMMAND_SET_MEDIA_ITEM, Player.COMMAND_CHANGE_MEDIA_ITEMS,
            Player.COMMAND_GET_CURRENT_MEDIA_ITEM, Player.COMMAND_GET_TIMELINE, Player.COMMAND_GET_METADATA,
        ).build()
    }
}
