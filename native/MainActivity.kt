package com.nada.jesi_ff

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ApplicationInfo
import android.os.BatteryManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private fun availMb(): Long {
        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mi = ActivityManager.MemoryInfo()
        am.getMemoryInfo(mi)
        return mi.availMem / 1048576
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nada/device").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "batteryTemp" -> {
                        val i = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                        val t = i?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, -1) ?: -1
                        result.success(if (t < 0) null else t / 10.0)
                    }
                    "ram" -> {
                        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                        val mi = ActivityManager.MemoryInfo()
                        am.getMemoryInfo(mi)
                        result.success(mapOf("total" to mi.totalMem / 1048576, "avail" to mi.availMem / 1048576))
                    }
                    "apps" -> {
                        val pm = packageManager
                        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
                        val list = pm.queryIntentActivities(intent, 0)
                            .map { mapOf("label" to it.loadLabel(pm).toString(), "pkg" to it.activityInfo.packageName) }
                            .filter { it["pkg"] != packageName }
                            .sortedBy { it["label"]!!.lowercase() }
                        result.success(list)
                    }
                    "launch" -> {
                        val p = call.argument<String>("pkg")
                        val i = if (p == null) null else packageManager.getLaunchIntentForPackage(p)
                        if (i != null) {
                            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(i)
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }
                    "boost" -> {
                        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                        val before = availMb()
                        var n = 0
                        for (ai in packageManager.getInstalledApplications(0)) {
                            if ((ai.flags and ApplicationInfo.FLAG_SYSTEM) == 0 && ai.packageName != packageName) {
                                am.killBackgroundProcesses(ai.packageName)
                                n++
                            }
                        }
                        Thread.sleep(700)
                        val after = availMb()
                        result.success(mapOf("killed" to n, "freed" to (after - before)))
                    }
                    "settings" -> {
                        val a = call.argument<String>("action")
                        startActivity(Intent(a).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("ERR", e.message, null)
            }
        }
    }
}
