package dev.mulev.flureadium

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Looper
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.SimpleBasePlayer
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.LibraryResult
import androidx.media3.session.MediaBrowser
import androidx.media3.session.MediaController
import androidx.media3.session.MediaLibraryService.LibraryParams
import androidx.media3.session.MediaLibraryService.MediaLibrarySession
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionError
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import dev.mulev.flureadium.car.CarBrowseNode
import dev.mulev.flureadium.car.CarContentSource
import dev.mulev.flureadium.car.CarContentStrings
import dev.mulev.flureadium.car.CarTab
import dev.mulev.flureadium.car.FlureadiumCarEngine
import dev.mulev.flureadium.car.NodeBrowseTree
import kotlinx.coroutines.ExperimentalCoroutinesApi
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.mockito.Mockito.`when`
import org.readium.navigator.media.common.Media3Adapter
import org.readium.navigator.media.common.MediaNavigator
import org.readium.r2.shared.ExperimentalReadiumApi
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ServiceController
import org.robolectric.annotation.Config
import org.robolectric.annotation.LooperMode
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * Runs the Android Auto empty-library error through the real [PluginMediaService]
 * session, a media3 browser and a media notification controller: the error is
 * held until that controller connects, refresh (with or without subscribers)
 * and opening a publication clear it, and it is never set while a publication
 * is open, so the open book stays resumable. Closing the book re-notifies the
 * subscribed root, so an empty library shows its message again; switching books
 * does not, because a book stays open. With no error set and no car subscribed,
 * neither a refresh nor a close calls the host's source.
 */
@UnstableApi
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [Build.VERSION_CODES.P])
@LooperMode(LooperMode.Mode.PAUSED)
@OptIn(ExperimentalCoroutinesApi::class, ExperimentalReadiumApi::class)
internal class PluginMediaServiceEmptyRootTest {

    /** What `Binder.openSession` needs: a Readium media navigator with a media3 player. */
    interface TestNavigator :
        MediaNavigator<MediaNavigator.Location, MediaNavigator.Playback, MediaNavigator.ReadingOrder>,
        Media3Adapter

    /** A ready, paused one-item player that offers play/pause. */
    private class FakePlayer : SimpleBasePlayer(Looper.getMainLooper()) {
        override fun getState(): State =
            State.Builder()
                .setAvailableCommands(Player.Commands.Builder().add(Player.COMMAND_PLAY_PAUSE).build())
                .setPlaylist(listOf(MediaItemData.Builder("track0").build()))
                .setPlaybackState(Player.STATE_READY)
                .build()
    }

    private class MutableCarContentSource(var tabs: List<CarTab> = emptyList()) : CarContentSource {
        var rootTabsCalls = 0

        override fun rootTabs(): ListenableFuture<List<CarTab>> {
            rootTabsCalls++
            return Futures.immediateFuture(tabs)
        }

        override fun children(nodeId: String): ListenableFuture<List<CarBrowseNode>> =
            Futures.immediateFuture(emptyList())

        override fun search(query: String): ListenableFuture<List<CarBrowseNode>> =
            Futures.immediateFuture(emptyList())

        override fun strings(): ListenableFuture<CarContentStrings?> =
            Futures.immediateFuture(
                CarContentStrings(
                    emptyRootTitle = "Nothing to play yet",
                    emptyRootSubtitle = "Add books to see them here",
                    voiceUnavailable = "This voice is not installed",
                    offline = "This book needs a connection",
                ),
            )

        override fun play(nodeId: String) {}

        override fun addBookmark() {}
    }

    private val message = "Nothing to play yet\nAdd books to see them here"
    private val source = MutableCarContentSource()
    private val controllers = mutableListOf<MediaController>()
    /** Parent ids every browser was told changed, in order. */
    private val childrenChanged = mutableListOf<String>()
    private var destroyed = false
    private lateinit var serviceController: ServiceController<PluginMediaService>
    private lateinit var service: PluginMediaService
    private lateinit var session: MediaLibrarySession

    @BeforeTest
    fun setUp() {
        FlureadiumCarEngine.source = source
        serviceController = Robolectric.buildService(PluginMediaService::class.java).create()
        service = serviceController.get()
        session = service.onGetSession(mock(MediaSession.ControllerInfo::class.java))
    }

    @AfterTest
    fun tearDown() {
        controllers.forEach { it.release() }
        idle()
        if (!destroyed) serviceController.destroy()
        FlureadiumCarEngine.source = null
    }

    private fun idle() = shadowOf(Looper.getMainLooper()).idle()

    private fun <T> ListenableFuture<T>.await(): T {
        idle()
        return get()
    }

    private fun browser(): MediaBrowser =
        MediaBrowser.Builder(RuntimeEnvironment.getApplication(), session.token)
            .setListener(
                object : MediaBrowser.Listener {
                    override fun onChildrenChanged(
                        browser: MediaBrowser,
                        parentId: String,
                        itemCount: Int,
                        params: LibraryParams?,
                    ) {
                        childrenChanged += parentId
                    }
                },
            )
            .buildAsync()
            .await()
            .also { controllers += it }

    private fun notificationController(): MediaController =
        MediaController.Builder(RuntimeEnvironment.getApplication(), session.token)
            .setConnectionHints(
                Bundle().apply { putBoolean(MediaController.KEY_MEDIA_NOTIFICATION_CONTROLLER_FLAG, true) },
            )
            .buildAsync()
            .await()
            .also { controllers += it }

    private fun binder(): PluginMediaService.Binder =
        service.onBind(Intent(PluginMediaService.SERVICE_INTERFACE)) as PluginMediaService.Binder

    private fun navigator(): TestNavigator =
        mock(TestNavigator::class.java).also { `when`(it.asMedia3Player()).thenReturn(FakePlayer()) }

    private fun queryEmptyRoot(browser: MediaBrowser) {
        val result = browser.getChildren(NodeBrowseTree.ROOT_ID, 0, 100, null).await()
        assertEquals(SessionError.ERROR_SESSION_SETUP_REQUIRED, result.resultCode)
    }

    private fun assertErrorSet(notification: MediaController) {
        assertEquals(PlaybackException.ERROR_CODE_SETUP_REQUIRED, notification.playerError?.errorCode)
        assertEquals(message, notification.playerError?.message)
        assertFalse(notification.isCommandAvailable(Player.COMMAND_PLAY_PAUSE))
    }

    private fun assertErrorCleared(notification: MediaController) {
        assertNull(notification.playerError)
        assertTrue(notification.isCommandAvailable(Player.COMMAND_PLAY_PAUSE))
    }

    @Test
    fun refreshWithTabs_clearsErrorAndRestoresCommands() {
        val notification = notificationController()
        val browser = browser()
        val commandsBefore = notification.availableCommands
        browser.subscribe(NodeBrowseTree.ROOT_ID, null).await()
        queryEmptyRoot(browser)
        assertErrorSet(notification)

        source.tabs = listOf(CarTab("library", "Library", null))
        service.refreshBrowse()
        idle()

        assertNull(notification.playerError)
        assertEquals(commandsBefore, notification.availableCommands)
        val children = browser.getChildren(NodeBrowseTree.ROOT_ID, 0, 100, null).await().value!!
        assertEquals(listOf("library"), children.map { it.mediaId })
    }

    @Test
    fun refreshWithTabs_afterAndroidAutoDisconnects_clearsError() {
        val notification = notificationController()
        val browser = browser()
        browser.subscribe(NodeBrowseTree.ROOT_ID, null).await()
        queryEmptyRoot(browser)
        assertErrorSet(notification)
        browser.release()
        idle()

        source.tabs = listOf(CarTab("library", "Library", null))
        service.refreshBrowse()
        idle()

        assertErrorCleared(notification)
    }

    @Test
    fun openSession_clearsError() {
        val notification = notificationController()
        queryEmptyRoot(browser())
        assertErrorSet(notification)

        binder().openSession(navigator())
        idle()

        assertErrorCleared(notification)
    }

    @Test
    fun emptyRoot_withPublicationOpenAndPaused_listsNothingAndKeepsPlayPause() {
        val notification = notificationController()
        val browser = browser()
        binder().openSession(navigator())
        idle()

        // A null root would make Android Auto show its full-screen error over a
        // book the user can still resume, so the root lists nothing instead.
        val result = browser.getChildren(NodeBrowseTree.ROOT_ID, 0, 100, null).await()

        assertEquals(LibraryResult.RESULT_SUCCESS, result.resultCode)
        assertTrue(result.value!!.isEmpty())
        assertErrorCleared(notification)
    }

    @Test
    fun closeSession_reNotifiesSubscribedRoot_soEmptyLibraryReportsAgain() {
        val notification = notificationController()
        val browser = browser()
        val binder = binder()
        browser.subscribe(NodeBrowseTree.ROOT_ID, null).await()
        queryEmptyRoot(browser)
        binder.openSession(navigator())
        idle()
        assertErrorCleared(notification)

        // A head unit never re-queries by itself, so the close must tell it to.
        binder.closeSession()
        idle()

        assertEquals(listOf(NodeBrowseTree.ROOT_ID), childrenChanged)
        assertErrorSet(notification)
        queryEmptyRoot(browser)
    }

    @Test
    fun replaceSession_postsNoRootReNotify() {
        val browser = browser()
        val binder = binder()
        browser.subscribe(NodeBrowseTree.ROOT_ID, null).await()
        binder.openSession(navigator())
        idle()

        // A different navigator replaces the open book; the root cannot change.
        binder.openSession(navigator())
        idle()

        assertEquals(emptyList(), childrenChanged)
    }

    @Test
    fun refreshBrowse_withNoErrorAndNoSubscribers_neverCallsSource() {
        service.refreshBrowse()
        idle()

        assertEquals(0, source.rootTabsCalls)
    }

    @Test
    fun closeSession_withNoErrorAndNoSubscribers_neverCallsSource() {
        val binder = binder()
        binder.openSession(navigator())
        binder.closeSession()
        idle()

        assertEquals(0, source.rootTabsCalls)
    }

    @Test
    fun destroy_withOpenBookAndSubscribedRoot_touchesNothingAfterRelease() {
        val browser = browser()
        browser.subscribe(NodeBrowseTree.ROOT_ID, null).await()
        binder().openSession(navigator())
        idle()
        val fetchesBefore = source.rootTabsCalls

        serviceController.destroy()
        destroyed = true
        idle()

        // No tab fetch, so nothing can notify, report or clear.
        assertEquals(fetchesBefore, source.rootTabsCalls)
    }

    @Test
    fun pendingError_isDroppedWhenPublicationOpensBeforeNotificationControllerConnects() {
        queryEmptyRoot(browser())
        binder().openSession(navigator())
        idle()

        val notification = notificationController()

        assertErrorCleared(notification)
    }

    @Test
    fun emptyRoot_beforeNotificationControllerConnects_isAppliedOnConnect() {
        queryEmptyRoot(browser())
        assertNull(session.mediaNotificationControllerInfo)

        val notification = notificationController()

        assertErrorSet(notification)
    }
}
