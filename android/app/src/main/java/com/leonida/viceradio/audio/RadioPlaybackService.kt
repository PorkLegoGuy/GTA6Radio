package com.leonida.viceradio.audio

import android.app.PendingIntent
import android.content.Intent
import androidx.annotation.OptIn
import androidx.media3.common.FlagSet
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.leonida.viceradio.MainActivity
import com.leonida.viceradio.R
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import java.util.concurrent.CopyOnWriteArraySet

class RadioPlaybackService : MediaSessionService() {
    private var mediaSession: MediaSession? = null
    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    @OptIn(UnstableApi::class)
    override fun onCreate() {
        super.onCreate()
        val notificationProvider = DefaultMediaNotificationProvider.Builder(this)
            .setChannelId("vice_radio_playback")
            .setChannelName(R.string.playback_channel_name)
            .build()
        notificationProvider.setSmallIcon(R.drawable.ic_notification_radio)
        setMediaNotificationProvider(notificationProvider)

        val controller = RadioController.getInstance(this)
        val sessionListeners = CopyOnWriteArraySet<Player.Listener>()

        val wrappedPlayer = object : ForwardingPlayer(controller.primaryPlayer) {
            override fun addListener(listener: Player.Listener) {
                sessionListeners.add(listener)
                super.addListener(listener)
            }

            override fun removeListener(listener: Player.Listener) {
                sessionListeners.remove(listener)
                super.removeListener(listener)
            }

            override fun getMediaMetadata(): MediaMetadata {
                val liveMeta = controller.sessionMediaMetadata.value
                return if (liveMeta.title != null || liveMeta.artist != null) {
                    liveMeta
                } else {
                    super.getMediaMetadata()
                }
            }

            override fun getCurrentMediaItem(): MediaItem? {
                val base = super.getCurrentMediaItem()
                val liveMeta = controller.sessionMediaMetadata.value
                if (liveMeta.title == null && liveMeta.artist == null) return base
                return (base?.buildUpon() ?: MediaItem.Builder().setMediaId("vice_radio_live"))
                    .setMediaMetadata(liveMeta)
                    .build()
            }

            override fun getAvailableCommands(): Player.Commands {
                return super.getAvailableCommands()
                    .buildUpon()
                    .addAll(
                        Player.COMMAND_PLAY_PAUSE,
                        Player.COMMAND_SEEK_TO_NEXT,
                        Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM,
                        Player.COMMAND_SEEK_TO_PREVIOUS,
                        Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM,
                        Player.COMMAND_GET_CURRENT_MEDIA_ITEM,
                        Player.COMMAND_GET_METADATA
                    )
                    .build()
            }

            override fun isCommandAvailable(command: Int): Boolean {
                return when (command) {
                    Player.COMMAND_PLAY_PAUSE,
                    Player.COMMAND_SEEK_TO_NEXT,
                    Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM,
                    Player.COMMAND_SEEK_TO_PREVIOUS,
                    Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM,
                    Player.COMMAND_GET_CURRENT_MEDIA_ITEM,
                    Player.COMMAND_GET_METADATA -> true
                    else -> super.isCommandAvailable(command)
                }
            }

            override fun hasNextMediaItem(): Boolean = true

            override fun hasPreviousMediaItem(): Boolean = true

            override fun play() {
                if (controller.state.value.isRadioMuted) controller.togglePlayPause()
                else super.play()
            }

            override fun pause() {
                if (!controller.state.value.isRadioMuted) controller.togglePlayPause()
                else super.pause()
            }

            override fun setPlayWhenReady(playWhenReady: Boolean) {
                if (playWhenReady && controller.state.value.isRadioMuted) {
                    controller.togglePlayPause()
                } else if (!playWhenReady && !controller.state.value.isRadioMuted) {
                    controller.togglePlayPause()
                } else {
                    super.setPlayWhenReady(playWhenReady)
                }
            }

            override fun seekToNext() {
                controller.stepMediaFromSystem(+1)
            }

            override fun seekToNextMediaItem() {
                controller.stepMediaFromSystem(+1)
            }

            override fun seekToPrevious() {
                controller.stepMediaFromSystem(-1)
            }

            override fun seekToPreviousMediaItem() {
                controller.stepMediaFromSystem(-1)
            }
        }

        val activityIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        mediaSession = MediaSession.Builder(this, wrappedPlayer)
            .setSessionActivity(activityIntent)
            .build()

        serviceScope.launch {
            controller.sessionMediaMetadata.drop(1).collect { meta ->
                if (meta.title == null && meta.artist == null) return@collect
                val events = Player.Events(
                    FlagSet.Builder()
                        .add(Player.EVENT_MEDIA_METADATA_CHANGED)
                        .add(Player.EVENT_MEDIA_ITEM_TRANSITION)
                        .build()
                )
                val updatedItem = wrappedPlayer.currentMediaItem
                for (listener in sessionListeners) {
                    listener.onMediaMetadataChanged(meta)
                    if (updatedItem != null) {
                        listener.onMediaItemTransition(updatedItem, Player.MEDIA_ITEM_TRANSITION_REASON_PLAYLIST_CHANGED)
                    }
                    listener.onEvents(wrappedPlayer, events)
                }
            }
        }
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = mediaSession

    override fun onTaskRemoved(rootIntent: Intent?) {
        val player = mediaSession?.player
        if (player == null || !player.playWhenReady || player.mediaItemCount == 0) {
            stopSelf()
        }
    }

    override fun onDestroy() {
        serviceScope.cancel()
        mediaSession?.run {
            release()
        }
        mediaSession = null
        super.onDestroy()
    }
}
