package dev.mulev.flureadium

import android.os.Build
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.LibraryResult
import dev.mulev.flureadium.car.CarTab
import dev.mulev.flureadium.car.NodeBrowseTree
import kotlinx.coroutines.ExperimentalCoroutinesApi
import org.junit.runner.RunWith
import org.readium.r2.shared.ExperimentalReadiumApi
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.LooperMode
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * Runs the live Android Auto empty-library error through the real
 * [PluginMediaService] session and reads it the way Android Auto does
 * ([EmptyRootServiceRig.platformState]). Refresh (with or without subscribers)
 * and opening a publication clear the error, and it is never set while a
 * publication is open, so the open book stays resumable. Closing the book
 * re-notifies the subscribed root, so an empty library shows its message again;
 * switching books does not, because a book stays open. With no error set and no
 * car subscribed, neither a refresh nor a close calls the host's source. The
 * error at service start lives in [PluginMediaServiceStartupErrorTest].
 */
@UnstableApi
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [Build.VERSION_CODES.P])
@LooperMode(LooperMode.Mode.PAUSED)
@OptIn(ExperimentalCoroutinesApi::class, ExperimentalReadiumApi::class)
internal class PluginMediaServiceEmptyRootTest {

    private val rig = EmptyRootServiceRig()

    @BeforeTest
    fun setUp() = rig.start()

    @AfterTest
    fun tearDown() = rig.tearDown()

    @Test
    fun refreshWithTabs_clearsErrorAndRestoresCommands() = with(rig) {
        val notification = notificationController()
        val browser = browser()
        val commandsBefore = notification.availableCommands
        browser.subscribe(NodeBrowseTree.ROOT_ID, null).await()
        queryEmptyRoot(browser)
        assertErrorSet()

        source.tabs = listOf(CarTab("library", "Library", null))
        service.refreshBrowse()
        idle()

        assertErrorCleared()
        assertEquals(commandsBefore, notification.availableCommands)
        val children = browser.getChildren(NodeBrowseTree.ROOT_ID, 0, 100, null).await().value!!
        assertEquals(listOf("library"), children.map { it.mediaId })
    }

    @Test
    fun refreshWithTabs_afterAndroidAutoDisconnects_clearsError() = with(rig) {
        val browser = browser()
        browser.subscribe(NodeBrowseTree.ROOT_ID, null).await()
        queryEmptyRoot(browser)
        assertErrorSet()
        browser.release()
        idle()

        source.tabs = listOf(CarTab("library", "Library", null))
        service.refreshBrowse()
        idle()

        assertErrorCleared()
    }

    @Test
    fun emptyRoot_reachesThePlatformSession_withNoNotificationController() = with(rig) {
        queryEmptyRoot(browser())

        assertNull(session.mediaNotificationControllerInfo)
        assertErrorSet()
    }

    @Test
    fun openSession_clearsError() = with(rig) {
        queryEmptyRoot(browser())
        assertErrorSet()

        binder().openSession(navigator())
        idle()

        assertErrorCleared()
    }

    @Test
    fun emptyRoot_withPublicationOpenAndPaused_listsNothingAndKeepsPlayPause() = with(rig) {
        val browser = browser()
        binder().openSession(navigator())
        idle()

        // A null root would make Android Auto show its full-screen error over a
        // book the user can still resume, so the root lists nothing instead.
        val result = browser.getChildren(NodeBrowseTree.ROOT_ID, 0, 100, null).await()

        assertEquals(LibraryResult.RESULT_SUCCESS, result.resultCode)
        assertTrue(result.value!!.isEmpty())
        assertErrorCleared()
    }

    @Test
    fun closeSession_reNotifiesSubscribedRoot_soEmptyLibraryReportsAgain() = with(rig) {
        val browser = browser()
        val binder = binder()
        browser.subscribe(NodeBrowseTree.ROOT_ID, null).await()
        queryEmptyRoot(browser)
        binder.openSession(navigator())
        idle()
        assertErrorCleared()

        // A head unit never re-queries by itself, so the close must tell it to.
        binder.closeSession()
        idle()

        assertEquals(listOf(NodeBrowseTree.ROOT_ID), childrenChanged)
        assertErrorSet()
        queryEmptyRoot(browser)
    }

    @Test
    fun replaceSession_postsNoRootReNotify() = with(rig) {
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
    fun refreshBrowse_withNoErrorAndNoSubscribers_neverCallsSource() = with(rig) {
        service.refreshBrowse()
        idle()

        assertEquals(0, source.rootTabsCalls)
    }

    @Test
    fun closeSession_withNoErrorAndNoSubscribers_neverCallsSource() = with(rig) {
        val binder = binder()
        binder.openSession(navigator())
        binder.closeSession()
        idle()

        assertEquals(0, source.rootTabsCalls)
    }

    @Test
    fun destroy_withOpenBookAndSubscribedRoot_touchesNothingAfterRelease() = with(rig) {
        val browser = browser()
        browser.subscribe(NodeBrowseTree.ROOT_ID, null).await()
        binder().openSession(navigator())
        idle()
        val fetchesBefore = source.rootTabsCalls

        destroy()

        // No tab fetch, so nothing can notify, report or clear.
        assertEquals(fetchesBefore, source.rootTabsCalls)
    }
}
