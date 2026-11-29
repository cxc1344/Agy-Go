package dev.agygo.agy_go

import dev.agygo.runtime.RuntimePlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(RuntimePlugin(this, flutterEngine.dartExecutor.binaryMessenger))
    }
}
