package dev.mulev.flureadium

import android.util.Log
import dev.mulev.flureadium.car.CarLibraryHintHandler
import dev.mulev.flureadium.car.CarRootMemory
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.FlutterPlugin.FlutterPluginBinding
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import kotlinx.coroutines.ExperimentalCoroutinesApi

private const val TAG = "FlureadiumPlugin"

/** Debug builds compile the car probe (src/debug); every other build type has no such class. */
private const val CAR_PROBE_PLUGIN = "dev.mulev.flureadium.testing.CarProbePlugin"

/**
 * An instance of the plugin class [className], or null when this build does not
 * compile it. Only a missing class means "absent". Any other failure (a
 * constructor that throws, a class that is not a FlutterPlugin) is a defect and
 * propagates.
 */
internal fun optionalPlugin(className: String): FlutterPlugin? {
    val type = try {
        Class.forName(className)
    } catch (e: ClassNotFoundException) {
        return null
    }
    return type.getDeclaredConstructor().newInstance() as FlutterPlugin
}

@ExperimentalCoroutinesApi
class FlureadiumPlugin : FlutterPlugin, ActivityAware, MethodCallHandler {
    /**
      * The MethodChannel that will the communication between Flutter and native Android
      *
      * This local reference serves to register the plugin with the Flutter Engine and unregister it
      * when the Flutter Engine is detached from the Activity
      */
    private lateinit var publicationChannel: MethodChannel

    private lateinit var publicationMethodCallHandler: PublicationMethodCallHandler

    private lateinit var carLibraryChannel: MethodChannel

    private lateinit var binaryMessenger: BinaryMessenger

    /** The debug-only car probe, looked up once per plugin instance; null outside debug builds. */
    private val carProbe: FlutterPlugin? = optionalPlugin(CAR_PROBE_PLUGIN)

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPluginBinding) {
        Log.d(TAG, "onAttachedToEngine")
        binaryMessenger = flutterPluginBinding.binaryMessenger

        // Register reader view factory
        flutterPluginBinding.platformViewRegistry.registerViewFactory(
            viewTypeChannelName,
            ReadiumReaderViewFactory(binaryMessenger)
        )

        // Setup publication channel
        val applicationContext = flutterPluginBinding.applicationContext
        publicationMethodCallHandler = PublicationMethodCallHandler(
            refreshCarContent = { PluginMediaService.refreshCarSurface(applicationContext) },
        )
        publicationChannel = MethodChannel(binaryMessenger, publicationChannelName)
        publicationChannel.setMethodCallHandler(publicationMethodCallHandler)
        carLibraryChannel = MethodChannel(binaryMessenger, CarLibraryHintHandler.CHANNEL)
        carLibraryChannel.setMethodCallHandler(CarLibraryHintHandler(CarRootMemory(applicationContext)))
        carProbe?.onAttachedToEngine(flutterPluginBinding)

        // The binding's application context exists with no Activity attached, so
        // a headless engine (the Android Auto car engine, a background isolate)
        // can reach application-only Readium APIs. This runs last: an embedder
        // whose context cannot be unwrapped makes it throw, and the channels
        // above should still be registered when that happens.
        ReadiumReader.attachApplication(flutterPluginBinding.applicationContext)
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        Log.d(TAG, "onMethodCall")
        result.notImplemented()
    }

    override fun onDetachedFromEngine(binding: FlutterPluginBinding) {
        Log.d(TAG, "onDetachedFromEngine")
        ReadiumReader.detach()
        publicationChannel.setMethodCallHandler(null)
        carLibraryChannel.setMethodCallHandler(null)
        carProbe?.onDetachedFromEngine(binding)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        Log.d(TAG, "onAttachedToActivity")

        ReadiumReader.attach(binding.activity, binaryMessenger)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        Log.d(TAG, "onDetachedFromActivityForConfigChanges")
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        Log.d(TAG, "onReattachedToActivityForConfigChanges")
    }

    override fun onDetachedFromActivity() {
        Log.d(TAG, "onDetachedFromActivity")
        ReadiumReader.detach()
    }
}
