package dev.mulev.flureadium

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest

/**
 * The reader sends each new locator from its own coroutine. One stuck on a page
 * swapped out mid-load now gives up after the navigator's script timeout and
 * sends its locator then, after a newer one may already have reached Dart. The
 * position Dart keeps (and saves) would go back to the old page. Starting a send
 * must cancel the one before it.
 */
internal class LatestJobTest {

    private fun TestScope.scope() =
        CoroutineScope(SupervisorJob() + StandardTestDispatcher(testScheduler))

    @Test
    fun aReplacedSendThatAnswersLateIsNeverDelivered() = runTest {
        val navigator = scope()
        val sends = LatestJob(scope())
        val sent = mutableListOf<String>()

        sends.launch {
            withScopeTimeout(navigator, 5.seconds) { awaitCancellation() }
            sent += "old page"
        }
        runCurrent()
        sends.launch { sent += "new page" }
        advanceTimeBy(6.seconds)
        runCurrent()

        assertEquals(listOf("new page"), sent)
    }

    @Test
    fun aSendNothingReplacesIsDelivered() = runTest {
        val sends = LatestJob(scope())
        val sent = mutableListOf<String>()

        sends.launch { sent += "page" }
        runCurrent()

        assertEquals(listOf("page"), sent)
    }
}
