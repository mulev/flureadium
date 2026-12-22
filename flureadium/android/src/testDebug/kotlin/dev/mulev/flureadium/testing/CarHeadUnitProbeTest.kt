package dev.mulev.flureadium.testing

import android.os.Build
import android.os.Looper
import android.support.v4.media.MediaBrowserCompat
import android.support.v4.media.MediaDescriptionCompat
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.PlaybackStateCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.runner.RunWith
import org.mockito.ArgumentMatchers.anyString
import org.mockito.ArgumentMatchers.eq
import org.mockito.ArgumentMatchers.isNull
import org.mockito.Mockito.mock
import org.mockito.Mockito.verify
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import kotlin.test.Test
import kotlin.test.assertEquals

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [Build.VERSION_CODES.P], manifest = Config.NONE)
internal class CarHeadUnitProbeTest {

    private fun item(id: String, title: String, subtitle: String?, flags: Int) =
        MediaBrowserCompat.MediaItem(
            MediaDescriptionCompat.Builder().setMediaId(id).setTitle(title).setSubtitle(subtitle).build(),
            flags,
        )

    private fun state(state: Int, position: Long = 0, speed: Float = 1f, updatedAt: Long = 0): PlaybackStateCompat =
        PlaybackStateCompat.Builder().setState(state, position, speed, updatedAt).build()

    private fun titled(title: String) =
        MediaMetadataCompat.Builder().putString(MediaMetadataCompat.METADATA_KEY_TITLE, title).build()

    @Test
    fun rowMap_playableAndBrowsable() {
        assertEquals(
            mapOf("id" to "book:dune", "title" to "Dune", "subtitle" to "Frank Herbert", "playable" to true),
            CarHeadUnitProbe.rowMap(item("book:dune", "Dune", "Frank Herbert", MediaBrowserCompat.MediaItem.FLAG_PLAYABLE)),
        )
        assertEquals(
            mapOf("id" to "genre:sci-fi", "title" to "Science Fiction", "subtitle" to null, "playable" to false),
            CarHeadUnitProbe.rowMap(item("genre:sci-fi", "Science Fiction", null, MediaBrowserCompat.MediaItem.FLAG_BROWSABLE)),
        )
    }

    @Test
    fun screenMap_tabsWithoutError() {
        val tabs = listOf(
            item("continue", "Continue", null, MediaBrowserCompat.MediaItem.FLAG_BROWSABLE),
            item("library", "Library", null, MediaBrowserCompat.MediaItem.FLAG_BROWSABLE),
        )
        assertEquals(
            mapOf("title" to null, "message" to null, "tabs" to listOf("Continue", "Library")),
            CarHeadUnitProbe.screenMap(tabs, state(PlaybackStateCompat.STATE_NONE)),
        )
    }

    @Test
    fun screenMap_errorCarriesMessage() {
        val error = PlaybackStateCompat.Builder()
            .setState(PlaybackStateCompat.STATE_ERROR, 0, 0f)
            .setErrorMessage(PlaybackStateCompat.ERROR_CODE_UNKNOWN_ERROR, "Add books to see them here")
            .build()
        assertEquals(
            mapOf("title" to null, "message" to "Add books to see them here", "tabs" to emptyList<String>()),
            CarHeadUnitProbe.screenMap(emptyList(), error),
        )
        assertEquals(null, CarHeadUnitProbe.screenMap(emptyList(), null)["message"])
    }

    @Test
    fun playbackMap_extrapolatesWhilePlaying() {
        val map = CarHeadUnitProbe.playbackMap(state(PlaybackStateCompat.STATE_PLAYING, 1000, 1f, 5000), null, 7000)
        assertEquals(3000L, map["positionMs"])
        assertEquals(true, map["playing"])
    }

    @Test
    fun playbackMap_pausedHoldsPosition() {
        val map = CarHeadUnitProbe.playbackMap(state(PlaybackStateCompat.STATE_PAUSED, 1000, 0f, 5000), titled("Dune"), 7000)
        assertEquals(1000L, map["positionMs"])
        assertEquals(false, map["playing"])
        assertEquals("Dune", map["title"])
        assertEquals(true, map["nowPlayingShown"])
    }

    @Test
    fun playbackMap_nowPlayingNeedsTitleAndActiveState() {
        val noTitle = CarHeadUnitProbe.playbackMap(state(PlaybackStateCompat.STATE_PAUSED), null, 0)
        assertEquals(null, noTitle["title"])
        assertEquals(false, noTitle["nowPlayingShown"])
        val error = CarHeadUnitProbe.playbackMap(state(PlaybackStateCompat.STATE_ERROR), titled("Dune"), 0)
        assertEquals(false, error["nowPlayingShown"])
        val none = CarHeadUnitProbe.playbackMap(null, null, 0)
        assertEquals(false, none["playing"])
        assertEquals(0L, none["positionMs"])
    }

    @Test
    fun onMethodCall_beforeConnect_answersNotConnected() {
        val probe = CarHeadUnitProbe(MediaBrowserClient(RuntimeEnvironment.getApplication()))
        val result = mock(MethodChannel.Result::class.java)
        probe.onMethodCall(MethodCall("screen", null), result)
        shadowOf(Looper.getMainLooper()).idle()
        verify(result).error(eq("not-connected"), anyString(), isNull())
    }

    @Test
    fun onMethodCall_unexpectedFailure_answersProbeFailed() {
        val probe = CarHeadUnitProbe(MediaBrowserClient(RuntimeEnvironment.getApplication()))
        val result = mock(MethodChannel.Result::class.java)
        // No "id": a caller bug, which must reach Dart instead of crashing the app.
        probe.onMethodCall(MethodCall("items", null), result)
        shadowOf(Looper.getMainLooper()).idle()
        verify(result).error(eq("probe-failed"), anyString(), isNull())
    }

    @Test
    fun onMethodCall_unknown_answersNotImplemented() {
        val probe = CarHeadUnitProbe(MediaBrowserClient(RuntimeEnvironment.getApplication()))
        val result = mock(MethodChannel.Result::class.java)
        probe.onMethodCall(MethodCall("nope", null), result)
        shadowOf(Looper.getMainLooper()).idle()
        verify(result).notImplemented()
    }
}
