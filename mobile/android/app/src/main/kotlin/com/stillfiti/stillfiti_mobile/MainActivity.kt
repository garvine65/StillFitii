package com.stillfiti.stillfiti_mobile

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.accessibilityservice.AccessibilityServiceInfo
import android.net.VpnService
import android.provider.Settings
import android.view.accessibility.AccessibilityManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * LAYER 3 — Flutter ↔ Native Bridge
 *
 * MainActivity handles MethodChannel calls on channel "stillfiti/blocker":
 * - startVpn / stopVpn / isVpnRunning
 * - isAccessibilityEnabled / openAccessibilitySettings
 * - getInstalledApps (lists apps for App Block UI)
 */
class MainActivity : FlutterActivity() {

    private val CHANNEL = "stillfiti/blocker"
    private val VPN_REQUEST_CODE = 2001
    private var pendingVpnResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startVpn" -> {
                    val intent = VpnService.prepare(this)
                    if (intent != null) {
                        pendingVpnResult = result
                        startActivityForResult(intent, VPN_REQUEST_CODE)
                    } else {
                        startVpnServiceInternal()
                        result.success(true)
                    }
                }
                "stopVpn" -> {
                    val intent = Intent(this, StillFitiVpnService::class.java).apply {
                        action = StillFitiVpnService.ACTION_STOP
                    }
                    startService(intent)
                    result.success(true)
                }
                "isVpnRunning" -> {
                    result.success(StillFitiVpnService.isRunning)
                }
                "isAccessibilityEnabled" -> {
                    result.success(isAccessibilityServiceEnabled())
                }
                "openAccessibilitySettings" -> {
                    val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK
                    }
                    startActivity(intent)
                    result.success(true)
                }
                "getInstalledApps" -> {
                    val apps = getInstalledUserApps()
                    result.success(apps)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun startVpnServiceInternal() {
        val intent = Intent(this, StillFitiVpnService::class.java).apply {
            action = StillFitiVpnService.ACTION_START
        }
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == VPN_REQUEST_CODE) {
            if (resultCode == RESULT_OK) {
                startVpnServiceInternal()
                pendingVpnResult?.success(true)
            } else {
                pendingVpnResult?.success(false)
            }
            pendingVpnResult = null
        }
    }

    private fun isAccessibilityServiceEnabled(): Boolean {
        val accessibilityManager =
            getSystemService(Context.ACCESSIBILITY_SERVICE) as AccessibilityManager

        return accessibilityManager
            .getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK)
            .any { serviceInfo ->
                serviceInfo.resolveInfo.serviceInfo.packageName == packageName &&
                        serviceInfo.resolveInfo.serviceInfo.name ==
                        ShieldAccessibilityService::class.java.name
            }
    }

    private fun getInstalledUserApps(): List<Map<String, String>> {
        val pm = packageManager
        val packages = pm.getInstalledApplications(0)
        val result = mutableListOf<Map<String, String>>()

        for (app in packages) {
            // Include non-system apps or apps with launcher intent
            val isSystemApp = (app.flags and ApplicationInfo.FLAG_SYSTEM) != 0
            val launchIntent = pm.getLaunchIntentForPackage(app.packageName)

            if (!isSystemApp || launchIntent != null) {
                if (app.packageName != packageName) { // Skip StillFitii itself
                    val name = pm.getApplicationLabel(app).toString()
                    result.add(
                        mapOf(
                            "name" to name,
                            "packageName" to app.packageName
                        )
                    )
                }
            }
        }
        return result.sortedBy { it["name"]?.lowercase() }
    }
}
