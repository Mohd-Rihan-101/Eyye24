package com.eyye24.app

import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Screen Time on Android, read by lib/features/screen_time/data/
 * screen_time_native_api.dart (`com.eyye24.app/screen_time`).
 *
 * Uses only UsageStatsManager behind the user-granted "Usage Access" special
 * permission (PACKAGE_USAGE_STATS). It reads which app was in the foreground
 * and when — nothing else: no screen contents, notifications, messages,
 * keystrokes or browser history. No AccessibilityService, no app blocking,
 * no background service. Durations are computed in Dart from the raw
 * foreground events so the logic is unit-tested there.
 *
 * Nothing here is logged or persisted.
 */
class ScreenTimeChannel(private val context: Context) : MethodChannel.MethodCallHandler {

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "usageAccessStatus" -> result.success(usageAccessStatus())
            "openUsageAccessSettings" -> result.success(openUsageAccessSettings())
            "queryUsageEvents" -> {
                val start = call.argument<Number>("startMs")?.toLong()
                val end = call.argument<Number>("endMs")?.toLong()
                if (start == null || end == null || end <= start) {
                    result.error("BAD_ARGS", "startMs/endMs are required.", null)
                    return
                }
                if (usageAccessStatus() != "granted") {
                    result.error("PERMISSION_DENIED", "Usage Access is not granted.", null)
                    return
                }
                // Reading a week of events can take a moment: off the UI thread.
                executor.execute {
                    try {
                        val payload = queryUsageEvents(start, end)
                        mainHandler.post { result.success(payload) }
                    } catch (e: SecurityException) {
                        mainHandler.post {
                            result.error("PERMISSION_DENIED", "Usage Access was revoked.", null)
                        }
                    } catch (e: Exception) {
                        mainHandler.post {
                            result.error("UNAVAILABLE", "Usage data could not be read.", null)
                        }
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    /** "granted", "denied", or "unavailable" (no usage stats service). */
    private fun usageAccessStatus(): String {
        context.getSystemService(Context.USAGE_STATS_SERVICE) as? UsageStatsManager
            ?: return "unavailable"
        val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as? AppOpsManager
            ?: return "unavailable"
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            appOps.unsafeCheckOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                Process.myUid(),
                context.packageName,
            )
        } else {
            @Suppress("DEPRECATION")
            appOps.checkOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                Process.myUid(),
                context.packageName,
            )
        }
        val granted = when (mode) {
            AppOpsManager.MODE_ALLOWED -> true
            // MODE_DEFAULT defers to the manifest permission grant.
            AppOpsManager.MODE_DEFAULT -> context.checkCallingOrSelfPermission(
                android.Manifest.permission.PACKAGE_USAGE_STATS,
            ) == PackageManager.PERMISSION_GRANTED
            else -> false
        }
        return if (granted) "granted" else "denied"
    }

    /**
     * Opens the system Usage Access screen — the only way to grant or revoke
     * this permission. Tries EYYE24's own entry first (supported on many
     * Android 10+ devices), then the general list.
     */
    private fun openUsageAccessSettings(): Boolean {
        val direct = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
            .setData(Uri.parse("package:${context.packageName}"))
        val general = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
        for (intent in listOf(direct, general)) {
            try {
                context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return true
            } catch (_: ActivityNotFoundException) {
            } catch (_: SecurityException) {
            }
        }
        return false
    }

    /**
     * Foreground events in [start, end), flattened as
     * `[packageIndex, classIndex, type, timeMs]` quadruples where type is
     * 1 = activity resumed, 2 = activity paused, 3 = screen off / shutdown
     * (ends every open session; package/class index -1).
     */
    private fun queryUsageEvents(start: Long, end: Long): Map<String, Any?> {
        val usm = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        val events = usm.queryEvents(start, end)
        val packages = LinkedHashMap<String, Int>()
        val classes = LinkedHashMap<String, Int>()
        var flat = LongArray(4096)
        var size = 0
        val event = UsageEvents.Event()
        // Oldest event of ANY type in range: Android keeps events for only a
        // few days, so this marks where the retained history begins. Days
        // before it are reported to the user as "no data", never as zero.
        var firstEventMs: Long? = null
        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            if (firstEventMs == null) firstEventMs = event.timeStamp
            val type = when (event.eventType) {
                EVENT_RESUMED -> 1
                EVENT_PAUSED -> 2
                EVENT_SCREEN_NON_INTERACTIVE, EVENT_DEVICE_SHUTDOWN -> 3
                else -> continue
            }
            val pkgIndex: Int
            val classIndex: Int
            if (type == 3) {
                pkgIndex = -1
                classIndex = -1
            } else {
                val pkg = event.packageName ?: continue
                pkgIndex = packages.getOrPut(pkg) { packages.size }
                classIndex = classes.getOrPut(event.className ?: "") { classes.size }
            }
            if (size + 4 > flat.size) flat = flat.copyOf(flat.size * 2)
            flat[size++] = pkgIndex.toLong()
            flat[size++] = classIndex.toLong()
            flat[size++] = type.toLong()
            flat[size++] = event.timeStamp
        }

        val pm = context.packageManager
        val apps = HashMap<String, Map<String, String?>>()
        for (pkg in packages.keys) apps[pkg] = appInfo(pm, pkg)

        return mapOf(
            "ownPackage" to context.packageName,
            "homePackages" to homePackages(pm),
            "packages" to packages.keys.toList(),
            "classes" to classes.keys.toList(),
            "apps" to apps,
            "events" to flat.copyOf(size),
            "firstEventMs" to firstEventMs,
        )
    }

    /**
     * Display label and broad category. Apps not visible to EYYE24 under
     * Android 11+ package visibility (only launcher/home apps are queried in
     * the manifest — no QUERY_ALL_PACKAGES) return nulls; Dart then shows the
     * package name.
     */
    private fun appInfo(pm: PackageManager, pkg: String): Map<String, String?> = try {
        val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getApplicationInfo(pkg, PackageManager.ApplicationInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.getApplicationInfo(pkg, 0)
        }
        val category = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            when (info.category) {
                ApplicationInfo.CATEGORY_VIDEO -> "video"
                ApplicationInfo.CATEGORY_SOCIAL -> "social"
                ApplicationInfo.CATEGORY_GAME -> "games"
                else -> null
            }
        } else {
            null
        }
        mapOf("label" to pm.getApplicationLabel(info).toString(), "category" to category)
    } catch (_: PackageManager.NameNotFoundException) {
        mapOf("label" to null, "category" to null)
    }

    /**
     * The default home-screen app; its time is not counted as app usage.
     * Only the DEFAULT one: other packages also answer the HOME intent (e.g.
     * Settings' FallbackHome) and must still be counted. When no default is
     * set the system resolver ("android") is returned and nothing is excluded.
     */
    private fun homePackages(pm: PackageManager): List<String> {
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        val resolved = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.resolveActivity(
                intent,
                PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong()),
            )
        } else {
            @Suppress("DEPRECATION")
            pm.resolveActivity(intent, PackageManager.MATCH_DEFAULT_ONLY)
        }
        val pkg = resolved?.activityInfo?.packageName
        return if (pkg == null || pkg == "android") emptyList() else listOf(pkg)
    }

    private companion object {
        const val CHANNEL = "com.eyye24.app/screen_time"

        // UsageEvents.Event constants (ACTIVITY_RESUMED == MOVE_TO_FOREGROUND,
        // ACTIVITY_PAUSED == MOVE_TO_BACKGROUND on every API level).
        const val EVENT_RESUMED = 1
        const val EVENT_PAUSED = 2
        const val EVENT_SCREEN_NON_INTERACTIVE = 16 // API 28+
        const val EVENT_DEVICE_SHUTDOWN = 26 // API 29+
    }
}
