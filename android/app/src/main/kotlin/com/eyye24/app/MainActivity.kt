package com.eyye24.app

import android.content.Context
import android.content.pm.PackageManager
import android.os.BatteryManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Small device facts the live-location feature needs, without adding
        // a plugin dependency. Read by lib/features/location/data/
        // device_info_channel.dart. Nothing here is persisted or logged.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "batteryLevel" -> result.success(batteryLevel())
                    "hasMapsApiKey" -> result.success(hasMapsApiKey())
                    else -> result.notImplemented()
                }
            }
        // Screen Time (Usage Access). See ScreenTimeChannel.kt.
        ScreenTimeChannel(applicationContext).register(flutterEngine.dartExecutor.binaryMessenger)
    }

    /** 0-100, or null when the system does not report it. */
    private fun batteryLevel(): Int? {
        val manager = getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
            ?: return null
        val level = manager.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
        return if (level in 0..100) level else null
    }

    /**
     * Whether a non-blank com.google.android.geo.API_KEY was built into the
     * manifest. The Maps SDK crashes when a map is created without one, so the
     * Dart side checks first. The key itself never leaves this method.
     */
    private fun hasMapsApiKey(): Boolean = try {
        val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getApplicationInfo(
                packageName,
                PackageManager.ApplicationInfoFlags.of(PackageManager.GET_META_DATA.toLong()),
            )
        } else {
            @Suppress("DEPRECATION")
            packageManager.getApplicationInfo(packageName, PackageManager.GET_META_DATA)
        }
        !info.metaData?.getString("com.google.android.geo.API_KEY").isNullOrBlank()
    } catch (_: Exception) {
        false
    }

    private companion object {
        const val CHANNEL = "com.eyye24.app/device_info"
    }
}
