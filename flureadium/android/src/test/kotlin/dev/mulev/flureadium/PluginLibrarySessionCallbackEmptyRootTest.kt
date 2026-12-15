package dev.mulev.flureadium

import android.os.Build
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.MediaLibraryService.MediaLibrarySession
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionError
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import dev.mulev.flureadium.car.CarBrowseNode
import dev.mulev.flureadium.car.CarContentSource
import dev.mulev.flureadium.car.CarContentStrings
import dev.mulev.flureadium.car.CarTab
import dev.mulev.flureadium.car.EmptyRootState
import dev.mulev.flureadium.car.NodeBrowseTree
import kotlinx.coroutines.ExperimentalCoroutinesApi
import org.junit.runner.RunWith
import org.mockito.ArgumentCaptor
import org.mockito.ArgumentMatchers.any
import org.mockito.ArgumentMatchers.eq
import org.mockito.ArgumentMatchers.isNull
import org.mockito.Mockito.mock
import org.mockito.Mockito.never
import org.mockito.Mockito.verify
import org.mockito.Mockito.`when`
import org.readium.r2.shared.ExperimentalReadiumApi
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * Covers the empty-library root in [PluginLibrarySessionCallback]: no tabs fails
 * the root with ERROR_SESSION_SETUP_REQUIRED and reports the host's message on
 * the media notification controller (held until it connects), never while
 * playing; tabs clear it.
 */
@UnstableApi
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [Build.VERSION_CODES.P])
@OptIn(ExperimentalReadiumApi::class, ExperimentalCoroutinesApi::class)
internal class PluginLibrarySessionCallbackEmptyRootTest {

    private class StubCarContentSource(
        val tabs: List<CarTab> = emptyList(),
        val stringsValue: CarContentStrings? = null,
    ) : CarContentSource {
        override fun rootTabs(): ListenableFuture<List<CarTab>> = Futures.immediateFuture(tabs)

        override fun children(nodeId: String): ListenableFuture<List<CarBrowseNode>> =
            Futures.immediateFuture(emptyList())

        override fun search(query: String): ListenableFuture<List<CarBrowseNode>> =
            Futures.immediateFuture(emptyList())

        override fun strings(): ListenableFuture<CarContentStrings?> =
            Futures.immediateFuture(stringsValue)

        override fun play(nodeId: String) {}

        override fun addBookmark() {}
    }

    private fun strings() = CarContentStrings(
        emptyRootTitle = "Nothing to play yet",
        emptyRootSubtitle = "Add books to see them here",
        voiceUnavailable = "This voice is not installed",
        offline = "This book needs a connection",
    )

    private val message = "Nothing to play yet\nAdd books to see them here"

    private fun callback(source: CarContentSource) = PluginLibrarySessionCallback(
        sourceProvider = { source },
        publicationProvider = { null },
        emptyRootState = EmptyRootState(),
    )

    private val player = mock(Player::class.java)
    private val notification = mock(MediaSession.ControllerInfo::class.java)
    private val browser = mock(MediaSession.ControllerInfo::class.java)
    private val session = mock(MediaLibrarySession::class.java).also {
        `when`(it.player).thenReturn(player)
        `when`(it.mediaNotificationControllerInfo).thenReturn(notification)
    }

    private fun rootChildren(cb: PluginLibrarySessionCallback) =
        cb.onGetChildren(session, browser, NodeBrowseTree.ROOT_ID, 0, 100, null).get()

    private fun verifyErrorSetOnNotification(expectedMessage: String) {
        val captor = ArgumentCaptor.forClass(PlaybackException::class.java)
        verify(session).setPlaybackException(eq(notification), captor.capture())
        assertEquals(PlaybackException.ERROR_CODE_SETUP_REQUIRED, captor.value.errorCode)
        assertEquals(expectedMessage, captor.value.message)
    }

    private fun verifyNothingSet() =
        verify(session, never()).setPlaybackException(any<MediaSession.ControllerInfo>(), any<PlaybackException>())

    @Test
    fun emptyTabs_withStrings_failsRootAndReportsMessage() {
        val result = rootChildren(callback(StubCarContentSource(stringsValue = strings())))

        assertEquals(SessionError.ERROR_SESSION_SETUP_REQUIRED, result.resultCode)
        assertEquals(message, result.sessionError?.message)
        verifyErrorSetOnNotification(message)
    }

    @Test
    fun emptyTabs_whilePlaying_failsRootWithoutSettingError() {
        `when`(player.isPlaying).thenReturn(true)

        val result = rootChildren(callback(StubCarContentSource(stringsValue = strings())))

        assertEquals(SessionError.ERROR_SESSION_SETUP_REQUIRED, result.resultCode)
        verifyNothingSet()
    }

    @Test
    fun tabs_clearErrorAndReturnOneBrowsableItemPerTab() {
        val source = StubCarContentSource(
            tabs = listOf(CarTab("continue", "Continue", null), CarTab("library", "Library", null)),
        )

        val children = rootChildren(callback(source)).value!!

        verify(session).setPlaybackException(eq(notification), isNull())
        assertEquals(listOf("continue", "library"), children.map { it.mediaId })
        assertEquals(true, children[0].mediaMetadata.isBrowsable)
    }

    @Test
    fun emptyTabs_withoutStrings_failsRootWithEmptyMessage() {
        val result = rootChildren(callback(StubCarContentSource(stringsValue = null)))

        assertEquals(SessionError.ERROR_SESSION_SETUP_REQUIRED, result.resultCode)
        assertEquals("", result.sessionError?.message)
        verifyErrorSetOnNotification("")
    }

    @Test
    fun emptyTabs_withoutNotificationController_failsRootWithoutSettingError() {
        `when`(session.mediaNotificationControllerInfo).thenReturn(null)

        val result = rootChildren(callback(StubCarContentSource(stringsValue = strings())))

        assertEquals(SessionError.ERROR_SESSION_SETUP_REQUIRED, result.resultCode)
        verifyNothingSet()
    }

    @Test
    fun emptyTabs_beforeNotificationControllerConnects_isAppliedOnPostConnect() {
        `when`(session.mediaNotificationControllerInfo).thenReturn(null)
        val cb = callback(StubCarContentSource(stringsValue = strings()))
        rootChildren(cb)
        verifyNothingSet()

        `when`(session.isMediaNotificationController(notification)).thenReturn(true)
        cb.onPostConnect(session, notification)

        verifyErrorSetOnNotification(message)
    }
}
