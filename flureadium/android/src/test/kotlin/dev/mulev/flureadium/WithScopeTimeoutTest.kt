package dev.mulev.flureadium

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest

/**
 * A navigator's scope carries its own SupervisorJob, as `EpubNavigator.mainScope`
 * does. [withScope] moves a block under that Job, so a caller's timeout never
 * cancels it: Readium's `evaluateJavascript`, which awaits a page load with no
 * limit, hung the EPUB locator emit for good when the page was swapped mid-load
 * (flureadium-47s0). These pin that the bound reaches the block.
 */
internal class WithScopeTimeoutTest {

    private fun TestScope.navigatorScope() =
        CoroutineScope(SupervisorJob() + StandardTestDispatcher(testScheduler))

    @Test
    fun aBlockThatNeverAnswersGivesUpAfterTheTimeout() = runTest {
        val scope = navigatorScope()

        assertNull(withScopeTimeout(scope, 5.seconds) { awaitCancellation() })
        assertEquals(5_000, testScheduler.currentTime)
    }

    @Test
    fun theAbandonedBlockIsCancelled() = runTest {
        val scope = navigatorScope()
        var cancelled = false

        withScopeTimeout(scope, 5.seconds) {
            try {
                awaitCancellation()
            } finally {
                cancelled = true
            }
        }

        assertTrue(cancelled)
    }

    @Test
    fun anAnswerInTimeIsReturned() = runTest {
        assertEquals("ok", withScopeTimeout(navigatorScope(), 5.seconds) { "ok" })
    }
}
