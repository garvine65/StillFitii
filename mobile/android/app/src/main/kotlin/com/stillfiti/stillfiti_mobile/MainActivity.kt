package com.stillfiti.stillfiti_mobile

import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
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
    private val ADMIN_REQUEST_CODE = 2002
    private var pendingVpnResult: MethodChannel.Result? = null
    private var pendingAdminResult: MethodChannel.Result? = null

    private val adminComponent: ComponentName
        get() = ComponentName(this, StillFitiDeviceAdminReceiver::class.java)

    private val devicePolicyManager: DevicePolicyManager
        get() = getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager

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
                "isDeviceAdminActive" -> {
                    result.success(devicePolicyManager.isAdminActive(adminComponent))
                }
                "requestDeviceAdmin" -> {
                    if (devicePolicyManager.isAdminActive(adminComponent)) {
                        result.success(true)
                    } else {
                        pendingAdminResult = result
                        val intent = Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN).apply {
                            putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, adminComponent)
                            putExtra(
                                DevicePolicyManager.EXTRA_ADD_EXPLANATION,
                                "Prevents accidental or impulsive 1-tap uninstallation of StillFiti during an urge. You can deactivate this anytime inside StillFiti."
                            )
                        }
                        startActivityForResult(intent, ADMIN_REQUEST_CODE)
                    }
                }
                "removeDeviceAdmin" -> {
                    if (devicePolicyManager.isAdminActive(adminComponent)) {
                        devicePolicyManager.removeActiveAdmin(adminComponent)
                    }
                    result.success(true)
                }
                "openVpnSettings" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_VPN_SETTINGS).apply {
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        })
                    } catch (e: Exception) {
                        startActivity(Intent(Settings.ACTION_SETTINGS).apply {
                            flags = Intent.FLAG_ACTIVITY_NEW_TASK
                        })
                    }
                    result.success(true)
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
        } else if (requestCode == ADMIN_REQUEST_CODE) {
            pendingAdminResult?.success(devicePolicyManager.isAdminActive(adminComponent))
            pendingAdminResult = null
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
        val appMap = mutableMapOf<String, Map<String, String>>()

        // 1. Query launcher intent activities (apps with launcher icons)
        val mainIntent = Intent(Intent.ACTION_MAIN, null).apply {
            addCategory(Intent.CATEGORY_LAUNCHER)
        }

        val resolveInfos = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(mainIntent, PackageManager.ResolveInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(mainIntent, 0)
        }

        for (resolveInfo in resolveInfos) {
            val pkg = resolveInfo.activityInfo.packageName
            if (pkg != packageName) { // Skip StillFitii itself
                val name = resolveInfo.loadLabel(pm).toString()
                appMap[pkg] = mapOf(
                    "name" to name,
                    "packageName" to pkg
                )
            }
        }

        // 2. Query all installed applications to capture user-installed apps without launcher icons
        val allApps = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
            pm.getInstalledApplications(PackageManager.ApplicationInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.getInstalledApplications(0)
        }

        for (app in allApps) {
            val pkg = app.packageName
            if (pkg != packageName && !appMap.containsKey(pkg)) {
                val isSystemApp = (app.flags and ApplicationInfo.FLAG_SYSTEM) != 0
                val isUpdatedSystemApp = (app.flags and ApplicationInfo.FLAG_UPDATED_SYSTEM_APP) != 0

                // Include all user-installed applications (downloaded from Play Store or APK)
                if (!isSystemApp || isUpdatedSystemApp) {
                    val name = pm.getApplicationLabel(app).toString()
                    appMap[pkg] = mapOf(
                        "name" to name,
                        "packageName" to pkg
                    )
                }
            }
        }

        return appMap.values.sortedBy { (it["name"] ?: "").lowercase() }
    }
}
