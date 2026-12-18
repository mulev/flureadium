package dev.mulev.flureadium.car

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Receives the host's `reportCarLibraryEmpty` hint and stores it in
 * [CarRootMemory], so the next media service start can show the empty-library
 * message before the car engine answers.
 */
internal class CarLibraryHintHandler(private val memory: CarRootMemory) : MethodChannel.MethodCallHandler {

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "setLibraryEmpty") return result.notImplemented()
        memory.setHostLibraryEmpty(call.arguments as Boolean)
        result.success(null)
    }

    companion object {
        const val CHANNEL = "dev.mulev.flureadium/car_library"
    }
}
