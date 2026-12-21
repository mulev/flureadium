package dev.mulev.flureadium.testing

import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel

/**
 * Debug builds only (src/debug). Registers the car probe channel on every
 * engine flureadium attaches to, so an integration test can drive the app's car
 * surface the way a head unit does. FlureadiumPlugin finds this class by name;
 * no other build type compiles it. Needs a public no-argument constructor.
 */
class CarProbePlugin : FlutterPlugin {

    private var channel: MethodChannel? = null
    private var probe: CarHeadUnitProbe? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val probe = CarHeadUnitProbe(MediaBrowserClient(binding.applicationContext))
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).apply { setMethodCallHandler(probe) }
        this.probe = probe
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        probe?.close()
        channel = null
        probe = null
    }

    companion object {
        const val CHANNEL = "dev.mulev.flureadium/car_probe"
    }
}
