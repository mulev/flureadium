package dev.mulev.flureadium.car

import android.app.Application
import android.content.pm.PackageInfo
import android.os.Build
import android.os.Bundle
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/**
 * Covers [CarRootMemory.startupMessage]: a recorded empty root returns its
 * message until a library change marks it stale; recorded content returns
 * nothing; with nothing recorded only a fresh install falls back to the host's
 * meta-data string resource.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [Build.VERSION_CODES.P])
internal class CarRootMemoryTest {

    private val app: Application = RuntimeEnvironment.getApplication()
    private val memory = CarRootMemory(app)

    /** A framework string resource stands in for the host's message. */
    private val fallbackRes = android.R.string.ok

    private fun packageInfo(): PackageInfo =
        shadowOf(app.packageManager).getInternalMutablePackageInfo(app.packageName)

    private fun declareFallback() {
        val info = packageInfo()
        info.applicationInfo!!.metaData = Bundle().apply {
            putInt(CarRootMemory.FALLBACK_MESSAGE_KEY, fallbackRes)
        }
    }

    private fun installedAt(first: Long, last: Long) {
        val info = packageInfo()
        info.firstInstallTime = first
        info.lastUpdateTime = last
    }

    @BeforeTest
    fun setUp() {
        installedAt(first = 1_000L, last = 1_000L)
    }

    @Test
    fun recordedEmpty_returnsItsMessage() {
        memory.recordEmpty("Add books on your phone.")

        assertEquals("Add books on your phone.", memory.startupMessage())
    }

    @Test
    fun recordedEmpty_survivesANewInstance() {
        memory.recordEmpty("Add books on your phone.")

        assertEquals("Add books on your phone.", CarRootMemory(app).startupMessage())
    }

    @Test
    fun recordedEmpty_markedStale_returnsNothing() {
        memory.recordEmpty("Add books on your phone.")
        memory.markStale()

        assertNull(memory.startupMessage())
    }

    @Test
    fun staleRecord_isTrustedAgainAfterTheNextOutcome() {
        memory.recordEmpty("old")
        memory.markStale()
        memory.recordEmpty("new")

        assertEquals("new", memory.startupMessage())
    }

    @Test
    fun recordedContent_returnsNothing_evenOnAFreshInstallWithAFallback() {
        declareFallback()
        memory.recordContent()

        assertNull(memory.startupMessage())
    }

    @Test
    fun nothingRecorded_freshInstall_returnsFallbackResource() {
        declareFallback()

        assertEquals(app.getString(fallbackRes), memory.startupMessage())
    }

    @Test
    fun nothingRecorded_freshInstall_withoutMetaData_returnsNothing() {
        assertNull(memory.startupMessage())
    }

    @Test
    fun nothingRecorded_afterAnUpdate_returnsNothing() {
        declareFallback()
        installedAt(first = 1_000L, last = 2_000L)

        assertNull(memory.startupMessage())
    }

    @Test
    fun nothingRecorded_libraryChanged_returnsNothing() {
        declareFallback()
        memory.markStale()

        assertNull(memory.startupMessage())
    }

    @Test
    fun hostSaysEmpty_afterAnUpdateAndAChange_returnsFallbackResource() {
        declareFallback()
        installedAt(first = 1_000L, last = 2_000L)
        memory.recordContent()
        memory.markStale()

        memory.setHostLibraryEmpty(true)

        assertEquals(app.getString(fallbackRes), memory.startupMessage())
    }

    @Test
    fun hostSaysEmpty_withoutMetaData_returnsTheLastRecordedMessage() {
        memory.recordEmpty("Add books on your phone.")
        memory.markStale()

        memory.setHostLibraryEmpty(true)

        assertEquals("Add books on your phone.", memory.startupMessage())
    }

    @Test
    fun hostSaysEmpty_beforeOrAfterTheChangeMarksStale_stillCounts() {
        declareFallback()
        memory.setHostLibraryEmpty(true)
        memory.markStale()

        assertEquals(app.getString(fallbackRes), memory.startupMessage())
    }

    @Test
    fun hostSaysEmpty_thenTheCarRootHasTabs_theCarAnswerWins() {
        declareFallback()
        memory.setHostLibraryEmpty(true)

        memory.recordContent()

        assertNull(memory.startupMessage())
    }

    @Test
    fun hostSaysNotEmpty_clearsAnEarlierEmpty() {
        declareFallback()
        installedAt(first = 1_000L, last = 2_000L)
        memory.recordContent()
        memory.markStale()
        memory.setHostLibraryEmpty(true)

        memory.setHostLibraryEmpty(false)

        assertNull(memory.startupMessage())
    }
}
