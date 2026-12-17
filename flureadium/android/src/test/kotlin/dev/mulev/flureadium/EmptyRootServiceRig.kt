package dev.mulev.flureadium

import android.content.ComponentName
import android.content.Intent
import android.content.IntentFilter
import android.os.Bundle
import android.os.Looper
import androidx.media3.common.Player
import androidx.media3.common.SimpleBasePlayer
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.MediaBrowser
import androidx.media3.session.MediaController
import androidx.media3.session.MediaLibraryService.LibraryParams
import androidx.media3.session.MediaLibraryService.MediaLibrarySession
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionError
import androidx.media3.session.legacy.MediaBrowserCompat
import androidx.media3.session.legacy.MediaBrowserServiceCompat
import androidx.media3.session.legacy.MediaControllerCompat
import androidx.media3.session.legacy.MediaSessionCompat
import androidx.media3.session.legacy.PlaybackStateCompat
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import dev.mulev.flureadium.car.CarBrowseNode
import dev.mulev.flureadium.car.CarContentSource
import dev.mulev.flureadium.car.CarContentStrings
import dev.mulev.flureadium.car.CarTab
import dev.mulev.flureadium.car.FlureadiumCarEngine
import dev.mulev.flureadium.car.NodeBrowseTree
import kotlinx.coroutines.ExperimentalCoroutinesApi
import org.mockito.Mockito.mock
import org.mockito.Mockito.`when`
import org.readium.navigator.media.common.Media3Adapter
import org.readium.navigator.media.common.MediaNavigator
import org.readium.r2.shared.ExperimentalReadiumApi
import org.robolectric.Robolectric
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ServiceController
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * A real [PluginMediaService] with a stub car source, for the empty-library
 * tests. [platformState] reads the session the way Android Auto does, through a
 * legacy MediaBrowserCompat. Robolectric runner, paused main looper.
 */
@UnstableApi
@OptIn(ExperimentalCoroutinesApi::class, ExperimentalReadiumApi::class)
internal class EmptyRootServiceRig {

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

    class MutableCarContentSource(var tabs: List<CarTab> = emptyList()) : CarContentSource {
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
                    emptyRootSubtitle = MESSAGE,
                    voiceUnavailable = "This voice is not installed",
                    offline = "This book needs a connection",
                ),
            )

        override fun play(nodeId: String) {}

        override fun addBookmark() {}
    }

    val source = MutableCarContentSource()
    private val controllers = mutableListOf<MediaController>()

    /** Parent ids every browser was told changed, in order. */
    val childrenChanged = mutableListOf<String>()
    private var destroyed = false
    private lateinit var serviceController: ServiceController<PluginMediaService>
    lateinit var service: PluginMediaService
        private set
    lateinit var session: MediaLibrarySession
        private set

    fun start() {
        FlureadiumCarEngine.source = source
        startService()
    }

    fun tearDown() {
        controllers.forEach { it.release() }
        idle()
        if (!destroyed) serviceController.destroy()
        FlureadiumCarEngine.source = null
    }

    private fun startService() {
        serviceController = Robolectric.buildService(PluginMediaService::class.java).create()
        service = serviceController.get()
        session = service.onGetSession(mock(MediaSession.ControllerInfo::class.java))
    }

    fun destroy() {
        serviceController.destroy()
        destroyed = true
        idle()
    }

    /**
     * Stops the running service and starts a new one, as a new car connection
     * does. The app gets a launcher activity first: the session activity is a
     * PendingIntent over the launch intent, and Robolectric cannot update an
     * existing one from a null intent.
     */
    fun restartService() {
        serviceController.destroy()
        idle()
        val app = RuntimeEnvironment.getApplication()
        val launcher = ComponentName(app, "dev.mulev.flureadium.TestLauncher")
        shadowOf(app.packageManager).addActivityIfNotPresent(launcher)
        shadowOf(app.packageManager).addIntentFilterForActivity(
            launcher,
            IntentFilter(Intent.ACTION_MAIN).apply { addCategory(Intent.CATEGORY_LAUNCHER) },
        )
        startService()
    }

    fun idle() = shadowOf(Looper.getMainLooper()).idle()

    fun <T> ListenableFuture<T>.await(): T {
        idle()
        return get()
    }

    /**
     * What Android Auto reads when it connects: it binds the service as a legacy
     * MediaBrowserCompat and reads the PlaybackStateCompat through the session
     * token the root hands back.
     */
    fun platformState(): PlaybackStateCompat {
        val app = RuntimeEnvironment.getApplication()
        val component = ComponentName(app, PluginMediaService::class.java)
        val intent = Intent(MediaBrowserServiceCompat.SERVICE_INTERFACE).setComponent(component)
        shadowOf(app).setComponentNameAndServiceForBindServiceForIntent(intent, component, service.onBind(intent))
        var token: MediaSessionCompat.Token? = null
        lateinit var browser: MediaBrowserCompat
        browser = MediaBrowserCompat(
            app,
            component,
            object : MediaBrowserCompat.ConnectionCallback() {
                override fun onConnected() {
                    token = browser.sessionToken
                }
            },
            null,
        )
        browser.connect()
        idle()
        val controller = MediaControllerCompat(app, checkNotNull(token) { "legacy browser did not connect" })
        idle()
        val state = checkNotNull(controller.playbackState) { "no legacy playback state" }
        browser.disconnect()
        idle()
        return state
    }

    fun browser(): MediaBrowser =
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

    fun notificationController(): MediaController =
        MediaController.Builder(RuntimeEnvironment.getApplication(), session.token)
            .setConnectionHints(
                Bundle().apply { putBoolean(MediaController.KEY_MEDIA_NOTIFICATION_CONTROLLER_FLAG, true) },
            )
            .buildAsync()
            .await()
            .also { controllers += it }

    fun binder(): PluginMediaService.Binder =
        service.onBind(Intent(PluginMediaService.SERVICE_INTERFACE)) as PluginMediaService.Binder

    fun navigator(): TestNavigator =
        mock(TestNavigator::class.java).also { `when`(it.asMedia3Player()).thenReturn(FakePlayer()) }

    fun queryEmptyRoot(browser: MediaBrowser) {
        val result = browser.getChildren(NodeBrowseTree.ROOT_ID, 0, 100, null).await()
        assertEquals(SessionError.ERROR_SESSION_SETUP_REQUIRED, result.resultCode)
    }

    fun assertErrorSet(message: String = MESSAGE) {
        val state = platformState()
        assertEquals(PlaybackStateCompat.STATE_ERROR, state.state)
        assertEquals(message, state.errorMessage)
    }

    fun assertErrorCleared() {
        assertTrue(platformState().state != PlaybackStateCompat.STATE_ERROR)
    }

    companion object {
        /** Android Auto shows two lines at most, so the message is the subtitle alone. */
        const val MESSAGE = "Add books to see them here"
    }
}
