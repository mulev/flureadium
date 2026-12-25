package dev.mulev.flureadium.testing

import android.os.Build
import kotlinx.coroutines.test.runTest
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [Build.VERSION_CODES.P], manifest = Config.NONE)
internal class MediaBrowserClientTest {

    private val app = RuntimeEnvironment.getApplication()

    @Test
    fun connect_withoutBrowserService_failsNamingThePackage() = runTest {
        val error = assertFailsWith<CarProbeError> { MediaBrowserClient(app).connect() }
        assertEquals("connect-failed", error.code)
        assertTrue(error.message!!.contains(app.packageName))
    }

    @Test
    fun everyRead_beforeConnect_isNotConnected() = runTest {
        val client = MediaBrowserClient(app)
        val calls: List<suspend () -> Unit> = listOf(
            { client.rootItems() },
            { client.playbackState() },
            { client.metadata() },
            { client.playFromMediaId("x") },
            { client.children("library") },
            { client.search("q") },
        )
        for (call in calls) {
            assertEquals("not-connected", assertFailsWith<CarProbeError> { call() }.code)
        }
    }

    @Test
    fun disconnect_isRepeatableAndLeavesTheClientUnconnected() {
        val client = MediaBrowserClient(app)
        client.disconnect()
        client.disconnect()
        assertEquals("not-connected", assertFailsWith<CarProbeError> { client.rootItems() }.code)
    }
}
