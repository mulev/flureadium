package dev.mulev.flureadium.car

import android.os.Build
import android.os.Bundle
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The host's "library is empty" channel writes through to [CarRootMemory]. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [Build.VERSION_CODES.P])
internal class CarLibraryHintHandlerTest {

    private val app = RuntimeEnvironment.getApplication()
    private val memory = CarRootMemory(app)
    private val handler = CarLibraryHintHandler(memory)

    private class Recorder : MethodChannel.Result {
        var succeeded = false
        var notImplemented = false
        override fun success(result: Any?) { succeeded = true }
        override fun error(code: String, message: String?, details: Any?) = Unit
        override fun notImplemented() { notImplemented = true }
    }

    private fun call(method: String, arguments: Any?) =
        Recorder().also { handler.onMethodCall(MethodCall(method, arguments), it) }

    /** An updated app (no fresh-install fallback) that declares the host message. */
    private fun declareUpdatedHostWithFallback() {
        shadowOf(app.packageManager).getInternalMutablePackageInfo(app.packageName).apply {
            lastUpdateTime = firstInstallTime + 1
            applicationInfo!!.metaData = Bundle().apply {
                putInt(CarRootMemory.FALLBACK_MESSAGE_KEY, android.R.string.ok)
            }
        }
    }

    @Test
    fun setLibraryEmpty_true_makesTheStartupMessageTheFallback() {
        declareUpdatedHostWithFallback()

        val result = call("setLibraryEmpty", true)

        assertTrue(result.succeeded)
        assertEquals(app.getString(android.R.string.ok), memory.startupMessage())
    }

    @Test
    fun setLibraryEmpty_false_clearsIt() {
        declareUpdatedHostWithFallback()
        memory.recordContent()
        memory.markStale()
        call("setLibraryEmpty", true)

        val result = call("setLibraryEmpty", false)

        assertTrue(result.succeeded)
        assertNull(memory.startupMessage())
    }

    @Test
    fun otherMethods_areNotImplemented() {
        assertTrue(call("refreshCarContent", null).notImplemented)
    }
}
