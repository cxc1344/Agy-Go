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

/** Thin Flutter bridge. No install/process operation is owned by this plugin. */
class RuntimePlugin(context: Context, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private val app = context.applicationContext
    private val controller = AgyRuntimeController.get(app)
    private val main = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private val sink = AgyRuntimeController.Sink { event -> main.post { eventSink?.success(event) } }

    init {
        MethodChannel(messenger, "agy/runtime").setMethodCallHandler(this)
        EventChannel(messenger, "agy/runtime/events").setStreamHandler(this)
        controller.addSink(sink)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(controller.status())
            "install" -> controller.install(completion(result, "INSTALL_FAILED"))
            "start" -> {
                startService()
                controller.start(completion(result, "START_FAILED"))
            }
            "restart" -> {
                startService()
                controller.restart(completion(result, "RESTART_FAILED"))
            }
            "stop" -> controller.stop { error ->
                app.stopService(Intent(app, AgyForegroundService::class.java))
                if (error == null) result.success(null) else result.error("STOP_FAILED", error.message, null)
            }
            else -> result.notImplemented()
        }
    }

    private fun completion(result: MethodChannel.Result, code: String) = AgyRuntimeController.Done { error ->
        if (error == null) result.success(null) else result.error(code, error.message, null)
    }

    private fun startService() {
        val intent = Intent(app, AgyForegroundService::class.java).setAction(AgyForegroundService.ACTION_START)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) app.startForegroundService(intent) else app.startService(intent)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        main.post { eventSink?.success(mapOf("type" to "status", "status" to controller.status())) }
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }
}
