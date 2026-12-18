package dev.mulev.flureadium

import android.os.Build
import android.os.Bundle
import androidx.media3.common.util.UnstableApi
import dev.mulev.flureadium.EmptyRootServiceRig.Companion.MESSAGE
import dev.mulev.flureadium.car.CarRootMemory
import dev.mulev.flureadium.car.CarTab
import dev.mulev.flureadium.car.NodeBrowseTree
import kotlinx.coroutines.ExperimentalCoroutinesApi
import org.junit.runner.RunWith
import org.readium.r2.shared.ExperimentalReadiumApi
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.LooperMode
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/**
 * The empty-library error at service start. Android Auto picks its first screen
 * from the session state it reads on connect, before the host's car engine can
 * answer, so a newly started [PluginMediaService] must already be in
 * `STATE_ERROR` when [CarRootMemory] says the library is empty, and must not be
 * when it says otherwise. Each test restarts the service the way a new car
 * connection does.
 */
@UnstableApi
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [Build.VERSION_CODES.P])
@LooperMode(LooperMode.Mode.PAUSED)
@OptIn(ExperimentalCoroutinesApi::class, ExperimentalReadiumApi::class)
internal class PluginMediaServiceStartupErrorTest {

    private val rig = EmptyRootServiceRig()
    private val app = RuntimeEnvironment.getApplication()

    @BeforeTest
    fun setUp() = rig.start()

    @AfterTest
    fun tearDown() = rig.tearDown()

    @Test
    fun rememberedEmptyRoot_isOnThePlatformSessionBeforeAnyBrowse() = with(rig) {
        CarRootMemory(app).recordEmpty(MESSAGE)

        restartService()
        idle()

        assertErrorSet()
        assertEquals(0, source.rootTabsCalls)
    }

    @Test
    fun emptyRootQueried_isRestoredOnTheNextStart() = with(rig) {
        queryEmptyRoot(browser())

        restartService()
        idle()

        assertErrorSet()
    }

    @Test
    fun rememberedEmptyRoot_tabsOnTheFirstBrowseClearIt() = with(rig) {
        CarRootMemory(app).recordEmpty(MESSAGE)
        restartService()
        source.tabs = listOf(CarTab("library", "Library", null))

        val children = browser().getChildren(NodeBrowseTree.ROOT_ID, 0, 100, null).await().value!!

        assertEquals(listOf("library"), children.map { it.mediaId })
        assertErrorCleared()
        assertNull(CarRootMemory(app).startupMessage())
    }

    @Test
    fun rememberedEmptyRoot_newMessageFromTheCarEngineReplacesIt() = with(rig) {
        // A message remembered in another language, then the engine answers.
        CarRootMemory(app).recordEmpty("Ajoutez des livres")
        restartService()

        queryEmptyRoot(browser())

        assertErrorSet(MESSAGE)
    }

    @Test
    fun freshInstallWithNothingRecorded_usesTheHostsFallbackMessage() = with(rig) {
        val info = shadowOf(app.packageManager).getInternalMutablePackageInfo(app.packageName)
        info.firstInstallTime = 1_000L
        info.lastUpdateTime = 1_000L
        info.applicationInfo!!.metaData = Bundle().apply {
            putInt(CarRootMemory.FALLBACK_MESSAGE_KEY, android.R.string.ok)
        }

        restartService()
        idle()

        assertErrorSet(app.getString(android.R.string.ok))
        assertEquals(0, source.rootTabsCalls)
    }

    @Test
    fun rememberedContent_setsNothing() = with(rig) {
        CarRootMemory(app).recordContent()

        restartService()
        idle()

        assertErrorCleared()
    }

    @Test
    fun libraryEmptiedOnThePhone_hostSaysEmpty_startsInError() = with(rig) {
        shadowOf(app.packageManager).getInternalMutablePackageInfo(app.packageName)
            .applicationInfo!!.metaData = Bundle().apply {
                putInt(CarRootMemory.FALLBACK_MESSAGE_KEY, android.R.string.ok)
            }
        CarRootMemory(app).recordContent()
        PluginMediaService.refreshCarSurface(app)
        CarRootMemory(app).setHostLibraryEmpty(true)

        restartService()
        idle()

        assertErrorSet(app.getString(android.R.string.ok))
        assertEquals(0, source.rootTabsCalls)
    }

    @Test
    fun libraryChangedSinceTheEmptyRoot_setsNothing() = with(rig) {
        CarRootMemory(app).recordEmpty(MESSAGE)
        PluginMediaService.refreshCarSurface(app)

        restartService()
        idle()

        assertErrorCleared()
    }
}
