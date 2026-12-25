package dev.mulev.flureadium

import android.os.Build
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.FlutterPlugin.FlutterPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.FlutterException
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import io.flutter.plugin.platform.PlatformViewRegistry
import kotlinx.coroutines.ExperimentalCoroutinesApi
import org.junit.runner.RunWith
import org.mockito.ArgumentCaptor
import org.mockito.ArgumentMatchers.any
import org.mockito.ArgumentMatchers.eq
import org.mockito.ArgumentMatchers.isNull
import org.mockito.Mockito.mock
import org.mockito.Mockito.verify
import org.mockito.Mockito.`when`
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.lang.reflect.InvocationTargetException
import java.nio.ByteBuffer
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertNull

private const val PROBE_CHANNEL = "dev.mulev.flureadium/car_probe"

/** Fails construction, to prove a broken probe is a loud defect, not "absent". */
class ThrowingProbePlugin : FlutterPlugin {
    init {
        error("boom")
    }

    override fun onAttachedToEngine(binding: FlutterPluginBinding) = Unit

    override fun onDetachedFromEngine(binding: FlutterPluginBinding) = Unit
}

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [Build.VERSION_CODES.P], manifest = Config.NONE)
@OptIn(ExperimentalCoroutinesApi::class)
internal class FlureadiumPluginCarProbeTest {

    private val messenger = mock(BinaryMessenger::class.java)

    @BeforeTest
    fun setUp() = clearApplicationRef()

    @AfterTest
    fun tearDown() = clearApplicationRef()

    @Test
    fun attach_registersTheProbeChannel() {
        FlureadiumPlugin().onAttachedToEngine(engineBinding())
        val handler = ArgumentCaptor.forClass(BinaryMessenger.BinaryMessageHandler::class.java)
        verify(messenger).setMessageHandler(eq(PROBE_CHANNEL), handler.capture())

        var reply: ByteBuffer? = null
        val call = StandardMethodCodec.INSTANCE.encodeMethodCall(MethodCall("screen", null)).also { it.rewind() }
        handler.value.onMessage(call) { reply = it }
        shadowOf(Looper.getMainLooper()).idle()

        val envelope = assertNotNull(reply).also { it.rewind() }
        val error = assertFailsWith<FlutterException> { StandardMethodCodec.INSTANCE.decodeEnvelope(envelope) }
        assertEquals("not-connected", error.code)
    }

    @Test
    fun detach_unregistersTheProbeChannel() {
        val plugin = FlureadiumPlugin()
        val binding = engineBinding()
        plugin.onAttachedToEngine(binding)
        plugin.onDetachedFromEngine(binding)
        verify(messenger).setMessageHandler(eq(PROBE_CHANNEL), isNull())
    }

    @Test
    fun optionalPlugin_missingClass_isNull() {
        assertNull(optionalPlugin("dev.mulev.flureadium.testing.NoSuchPlugin"))
    }

    @Test
    fun optionalPlugin_throwingConstructor_propagates() {
        assertFailsWith<InvocationTargetException> { optionalPlugin(ThrowingProbePlugin::class.java.name) }
    }

    @Test
    fun optionalPlugin_notAPlugin_propagates() {
        assertFailsWith<ClassCastException> { optionalPlugin("java.lang.Object") }
    }

    private fun engineBinding(): FlutterPluginBinding =
        mock(FlutterPluginBinding::class.java).also { binding ->
            `when`(binding.applicationContext).thenReturn(RuntimeEnvironment.getApplication())
            `when`(binding.binaryMessenger).thenReturn(messenger)
            `when`(binding.platformViewRegistry).thenReturn(mock(PlatformViewRegistry::class.java))
        }

    private fun clearApplicationRef() {
        val field = ReadiumReader::class.java.getDeclaredField("appRef")
        field.isAccessible = true
        field.set(ReadiumReader, null)
    }
}
