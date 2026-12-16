package dev.mulev.flureadium.car

import android.os.Build
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.MediaSession
import com.google.common.util.concurrent.Futures
import org.junit.runner.RunWith
import org.mockito.ArgumentCaptor
import org.mockito.ArgumentMatchers.any
import org.mockito.ArgumentMatchers.eq
import org.mockito.ArgumentMatchers.isNull
import org.mockito.Mockito.mock
import org.mockito.Mockito.never
import org.mockito.Mockito.times
import org.mockito.Mockito.verify
import org.mockito.Mockito.`when`
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * Covers [EmptyRootState]: the empty-library error goes on the media notification
 * controller only, waits for that controller when it has not connected yet, and
 * every clear path drops it.
 */
@UnstableApi
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [Build.VERSION_CODES.P])
internal class EmptyRootStateTest {

    private val message = "Nothing to play yet\nAdd books to see them here"

    private val notification = mock(MediaSession.ControllerInfo::class.java)
    private val session = mock(MediaSession::class.java).also {
        `when`(it.mediaNotificationControllerInfo).thenReturn(notification)
    }
    private val state = EmptyRootState()

    private fun verifyNothingSet() =
        verify(session, never()).setPlaybackException(any<MediaSession.ControllerInfo>(), any<PlaybackException>())

    private fun verifyErrorSetOn(controller: MediaSession.ControllerInfo) {
        val captor = ArgumentCaptor.forClass(PlaybackException::class.java)
        verify(session).setPlaybackException(eq(controller), captor.capture())
        assertEquals(PlaybackException.ERROR_CODE_SETUP_REQUIRED, captor.value.errorCode)
        assertEquals(message, captor.value.message)
    }

    private fun verifyNotCleared() =
        verify(session, never()).setPlaybackException(any<MediaSession.ControllerInfo>(), isNull())

    private fun sourceWithTabs(tabs: List<CarTab>): CarContentSource =
        mock(CarContentSource::class.java).also {
            `when`(it.rootTabs()).thenReturn(Futures.immediateFuture(tabs))
        }

    @Test
    fun report_withNotificationController_setsSetupRequiredWithMessage() {
        state.report(session, message)

        verifyErrorSetOn(notification)
    }

    @Test
    fun report_beforeNotificationControllerConnects_isAppliedOnConnect() {
        `when`(session.mediaNotificationControllerInfo).thenReturn(null)
        state.report(session, message)
        verifyNothingSet()

        `when`(session.isMediaNotificationController(notification)).thenReturn(true)
        state.onControllerConnected(session, notification)
        state.onControllerConnected(session, notification)

        verifyErrorSetOn(notification)
    }

    @Test
    fun onControllerConnected_otherController_keepsErrorPendingForNotificationController() {
        `when`(session.mediaNotificationControllerInfo).thenReturn(null)
        state.report(session, message)
        val other = mock(MediaSession.ControllerInfo::class.java)

        state.onControllerConnected(session, other)
        verifyNothingSet()

        `when`(session.isMediaNotificationController(notification)).thenReturn(true)
        state.onControllerConnected(session, notification)
        verifyErrorSetOn(notification)
    }

    @Test
    fun clear_dropsPendingError() {
        `when`(session.mediaNotificationControllerInfo).thenReturn(null)
        state.report(session, message)
        state.clear(session)

        `when`(session.isMediaNotificationController(notification)).thenReturn(true)
        state.onControllerConnected(session, notification)

        verifyNothingSet()
    }

    @Test
    fun clear_resetsNotificationControllerError() {
        state.clear(session)

        verify(session).setPlaybackException(eq(notification), isNull())
    }

    @Test
    fun clear_withoutNotificationController_setsNothing() {
        `when`(session.mediaNotificationControllerInfo).thenReturn(null)

        state.clear(session)

        verifyNothingSet()
    }

    @Test
    fun clearWhenTabs_withNoErrorOrAfterClear_neverCallsSource() {
        val source = sourceWithTabs(listOf(CarTab("library", "Library", null)))

        state.clearWhenTabs(session, source) { true }
        state.report(session, message)
        state.clear(session)
        state.clearWhenTabs(session, source) { true }

        verify(source, never()).rootTabs()
    }

    @Test
    fun clearWhenTabs_withTabs_clears() {
        state.report(session, message)
        state.clearWhenTabs(session, sourceWithTabs(listOf(CarTab("library", "Library", null)))) { true }

        verify(session).setPlaybackException(eq(notification), isNull())
    }

    @Test
    fun clearWhenTabs_withNoTabs_keepsError() {
        state.report(session, message)
        state.clearWhenTabs(session, sourceWithTabs(emptyList())) { true }

        verifyNotCleared()
    }

    @Test
    fun clearWhenTabs_onInactiveSession_keepsError() {
        state.report(session, message)
        state.clearWhenTabs(session, sourceWithTabs(listOf(CarTab("library", "Library", null)))) { false }

        verifyNotCleared()
    }

    @Test
    fun clearWhenTabs_whenTabsFail_keepsError() {
        state.report(session, message)
        val source = mock(CarContentSource::class.java)
        `when`(source.rootTabs()).thenReturn(Futures.immediateFailedFuture(IllegalStateException("channel down")))

        state.clearWhenTabs(session, source) { true }

        verify(session, times(1)).setPlaybackException(any<MediaSession.ControllerInfo>(), any<PlaybackException>())
        verifyErrorSetOn(notification)
    }
}
