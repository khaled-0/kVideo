package dev.khaled.kvideo_example

import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kvideo_example/pip")
            .setMethodCallHandler { call, result ->
                if (call.method != "capability") {
                    result.notImplemented()
                } else {
                    result.success(
                        when {
                            !packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE) -> 0
                            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> 2
                            else -> 1
                        }
                    )
                }
            }
    }
}
