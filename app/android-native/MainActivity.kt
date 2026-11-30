package dev.agygo.agy_go

import dev.agygo.runtime.RuntimePlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    // Keep a reference: RuntimePlugin is a plain MethodChannel/EventChannel bridge,
    // not a FlutterPlugin, so it must not go through flutterEngine.plugins.add(...).
    private var runtimePlugin: RuntimePlugin? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        runtimePlugin = RuntimePlugin(this, flutterEngine.dartExecutor.binaryMessenger)
    }
}
