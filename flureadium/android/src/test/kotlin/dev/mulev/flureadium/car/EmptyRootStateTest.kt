package dev.mulev.flureadium.car

import android.os.Build
import android.os.Looper
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.UnstableApi
import com.google.common.util.concurrent.Futures
import dev.mulev.flureadium.IdleBrowsePlayer
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.mockito.Mockito.never
import org.mockito.Mockito.verify
import org.mockito.Mockito.`when`
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/**
 * Covers [EmptyRootState]: the empty-library error sits on the browse player,
 * every clear path drops it, and root outcomes land in [CarRootMemory] so the
 * next service start can restore them.
 */
@UnstableApi
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [Build.VERSION_CODES.P])
internal class EmptyRootStateTest {

    private val message = "When it's safe, add books on your phone."
    private val player = IdleBrowsePlayer(Looper.getMainLooper())
    private val memory = CarRootMemory(RuntimeEnvironment.getApplication())
    private val state = EmptyRootState(player, memory)

    private fun assertErrorSet() {
        assertEquals(PlaybackException.ERROR_CODE_SETUP_REQUIRED, player.playerError?.errorCode)
        assertEquals(message, player.playerError?.message)
    }

    private fun sourceWithTabs(tabs: List<CarTab>): CarContentSource =
        mock(CarContentSource::class.java).also {
            `when`(it.rootTabs()).thenReturn(Futures.immediateFuture(tabs))
        }

    @Test
    fun report_setsSetupRequiredWithMessage_andRemembersIt() {
        state.report(message)

        assertErrorSet()
        assertEquals(message, memory.startupMessage())
    }

    @Test
    fun clear_dropsError_andLeavesMemory() {
        state.report(message)
        state.clear()

        assertNull(player.playerError)
        assertEquals(message, memory.startupMessage())
    }

    @Test
    fun onTabs_dropsError_andRemembersContent() {
        state.report(message)
        state.onTabs()

        assertNull(player.playerError)
        assertNull(memory.startupMessage())
    }

    @Test
    fun restore_appliesRememberedEmptyRoot() {
        memory.recordEmpty(message)

        EmptyRootState(player, memory).restore()

        assertErrorSet()
    }

    @Test
    fun restore_withRememberedContent_setsNothing() {
        memory.recordContent()

        EmptyRootState(player, memory).restore()

        assertNull(player.playerError)
    }

    @Test
    fun clearWhenTabs_withNoErrorOrAfterClear_neverCallsSource() {
        val source = sourceWithTabs(listOf(CarTab("library", "Library", null)))

        state.clearWhenTabs(source) { true }
        state.report(message)
        state.clear()
        state.clearWhenTabs(source) { true }

        verify(source, never()).rootTabs()
    }

    @Test
    fun clearWhenTabs_withTabs_clearsAndRemembersContent() {
        state.report(message)
        state.clearWhenTabs(sourceWithTabs(listOf(CarTab("library", "Library", null)))) { true }

        assertNull(player.playerError)
        assertNull(memory.startupMessage())
    }

    @Test
    fun clearWhenTabs_afterRestore_asksSourceAndClears() {
        // A restored error was never reported in this process, yet it is set.
        memory.recordEmpty(message)
        state.restore()

        state.clearWhenTabs(sourceWithTabs(listOf(CarTab("library", "Library", null)))) { true }

        assertNull(player.playerError)
    }

    @Test
    fun clearWhenTabs_withNoTabs_keepsError() {
        state.report(message)
        state.clearWhenTabs(sourceWithTabs(emptyList())) { true }

        assertErrorSet()
    }

    @Test
    fun clearWhenTabs_onInactiveSession_keepsError() {
        state.report(message)
        state.clearWhenTabs(sourceWithTabs(listOf(CarTab("library", "Library", null)))) { false }

        assertErrorSet()
    }

    @Test
    fun clearWhenTabs_whenTabsFail_keepsError() {
        state.report(message)
        val source = mock(CarContentSource::class.java)
        `when`(source.rootTabs()).thenReturn(Futures.immediateFailedFuture(IllegalStateException("channel down")))

        state.clearWhenTabs(source) { true }

        assertErrorSet()
    }
}
