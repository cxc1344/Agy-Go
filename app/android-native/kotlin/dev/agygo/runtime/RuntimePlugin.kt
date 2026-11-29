package dev.agygo.runtime

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Registers `agy/runtime` and `agy/runtime/events` channels (modeled on DSH-Go RuntimePlugin.kt).
 */
class RuntimePlugin(
    private val context: Context,
    messenger: BinaryMessenger
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val process = AgyProcess(context)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private var remoteControlActive = false

    init {
        MethodChannel(messenger, "agy/runtime").setMethodCallHandler(this)
        EventChannel(messenger, "agy/runtime/events").setStreamHandler(this)
    }

    private fun currentStatus(): Map<String, Any> = mapOf(
        "phase" to when {
            !process.isInstalled() -> "notInstalled"
            process.isRunning() -> "running"
            else -> "stopped"
        },
        "bridgeUrl" to "http://127.0.0.1:4080",
        "remoteControlActive" to remoteControlActive,
        "message" to ""
    )

    private fun emit(event: Map<String, Any>) {
        mainHandler.post { eventSink?.success(event) }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(currentStatus())
            "start", "restart" -> {
                val rc = call.argument<Boolean>("remoteControl") ?: true
                remoteControlActive = rc
                if (call.method == "restart") process.stop()
                val svc = Intent(context, AgyForegroundService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(svc)
                } else {
                    context.startService(svc)
                }
                try {
                    process.start(enableRemoteControl = rc) { line ->
                        emit(mapOf("type" to "log", "line" to line))
                    }
                    emit(mapOf("type" to "status", "status" to currentStatus()))
                    result.success(null)
                } catch (e: Exception) {
                    result.error("START_FAILED", e.message, null)
                }
            }
            "stop" -> {
                process.stop()
                context.stopService(Intent(context, AgyForegroundService::class.java))
                emit(mapOf("type" to "status", "status" to currentStatus()))
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        emit(mapOf("type" to "status", "status" to currentStatus()))
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }
}
