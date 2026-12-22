package dev.mulev.flureadium.testing

import android.os.SystemClock
import android.support.v4.media.MediaBrowserCompat
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.PlaybackStateCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Answers the car probe channel from what [client] reads off the app's media
 * browser service. Replies are the plain maps the Dart CarScreen, CarRow and
 * CarPlayback decode. Main looper only.
 */
class CarHeadUnitProbe(private val client: MediaBrowserClient) : MethodChannel.MethodCallHandler {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        scope.launch {
            try {
                when (call.method) {
                    "connect" -> {
                        client.connect()
                        result.success(null)
                    }
                    "screen" -> result.success(screenMap(client.rootItems(), client.playbackState()))
                    "items" -> result.success(client.children(call.argument<String>("id")!!).map(::rowMap))
                    "search" -> result.success(client.search(call.argument<String>("query")!!).map(::rowMap))
                    "play" -> {
                        client.playFromMediaId(call.argument<String>("id")!!)
                        result.success(null)
                    }
                    "playback" -> result.success(
                        playbackMap(client.playbackState(), client.metadata(), SystemClock.elapsedRealtime()),
                    )
                    "disconnect" -> {
                        client.disconnect()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: CarProbeError) {
                result.error(e.code, e.message, null)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // Anything else would reach the main thread's uncaught handler,
                // kill the app under test and leave the Dart call hanging.
                result.error("probe-failed", e.toString(), null)
            }
        }
    }

    /** Cancels calls in flight and drops the connection: the engine is going away. */
    fun close() {
        scope.cancel()
        client.disconnect()
    }

    internal companion object {
        private val ACTIVE_STATES = setOf(
            PlaybackStateCompat.STATE_PLAYING,
            PlaybackStateCompat.STATE_PAUSED,
            PlaybackStateCompat.STATE_BUFFERING,
        )

        /** One browse or search row. */
        fun rowMap(item: MediaBrowserCompat.MediaItem): Map<String, Any?> = mapOf(
            "id" to item.mediaId,
            "title" to item.description.title?.toString().orEmpty(),
            "subtitle" to item.description.subtitle?.toString(),
            "playable" to item.isPlayable,
        )

        /** Android Auto draws no app title; its full-screen message is the session's error message. */
        fun screenMap(root: List<MediaBrowserCompat.MediaItem>, state: PlaybackStateCompat?): Map<String, Any?> = mapOf(
            "title" to null,
            "message" to state?.takeIf { it.state == PlaybackStateCompat.STATE_ERROR }?.errorMessage?.toString(),
            "tabs" to root.map { it.description.title?.toString().orEmpty() },
        )

        /** The position runs on from the last update while playing, as a head unit's clock does. */
        fun playbackMap(state: PlaybackStateCompat?, metadata: MediaMetadataCompat?, nowElapsedMs: Long): Map<String, Any?> {
            val playing = state?.state == PlaybackStateCompat.STATE_PLAYING
            val position = when {
                state == null -> 0L
                playing -> state.position + ((nowElapsedMs - state.lastPositionUpdateTime) * state.playbackSpeed).toLong()
                else -> state.position
            }.coerceAtLeast(0L)
            val title = metadata?.getString(MediaMetadataCompat.METADATA_KEY_TITLE)
            return mapOf(
                "playing" to playing,
                "positionMs" to position,
                "title" to title,
                "nowPlayingShown" to (title != null && state?.state in ACTIVE_STATES),
            )
        }
    }
}
