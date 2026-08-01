package com.stillfiti.stillfiti_mobile

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityServiceInfo
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.util.Log
import android.view.accessibility.AccessibilityEvent

/**
 * LAYER 1 — App Blocking
 *
 * ShieldAccessibilityService: Monitors which app is in the foreground.
 * When a blocked app is detected, it immediately launches FocusShieldActivity
 * as a full-screen overlay.
 *
 * Blocked app package names are read dynamically from SharedPreferences
 * (written by Flutter via MethodChannel), so the list updates in real-time
 * without restarting this service.
 *
 * Setup: User must enable this service once in Android Settings > Accessibility.
 */
class ShieldAccessibilityService : AccessibilityService() {

    companion object {
        private const val TAG = "ShieldService"
        private const val PREFS_NAME = "FlutterSharedPreferences"
        private const val KEY_BLOCKED_APPS = "flutter.blockedApps"

        // Singleton reference so BootReceiver and MainActivity can check if running
        var instance: ShieldAccessibilityService? = null
            private set
    }

    // Cache the last detected package to avoid firing the shield on every
    // sub-event within the same app (e.g. keyboard appearing in blocked app)
    private var lastInterceptedPackage: String? = null

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        Log.i(TAG, "ShieldAccessibilityService connected")

        // Configure which events we want to receive
        serviceInfo = serviceInfo.also { info ->
            info.eventTypes = AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED
            info.feedbackType = AccessibilityServiceInfo.FEEDBACK_GENERIC
            // Poll frequently enough to catch fast app switches
            info.notificationTimeout = 100
            info.flags = AccessibilityServiceInfo.FLAG_REPORT_VIEW_IDS
        }
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (event.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return

        val packageName = event.packageName?.toString() ?: return

        // Ignore StillFitii itself and the FocusShieldActivity to prevent loops
        if (packageName == this.packageName) return

        // Avoid re-launching the shield if we already intercepted this package
        // and haven't seen a different package since
        if (packageName == lastInterceptedPackage) return

        val blockedApps = getBlockedApps()

        if (blockedApps.contains(packageName)) {
            Log.i(TAG, "Blocked app detected: $packageName — launching shield")
            lastInterceptedPackage = packageName
            launchFocusShield(packageName)
        } else {
            // Reset so we can re-trigger if user comes back to blocked app later
            if (lastInterceptedPackage != null && packageName != lastInterceptedPackage) {
                lastInterceptedPackage = null
            }
        }
    }

    /**
     * Reads the blocked apps list from SharedPreferences.
     * Flutter stores it as a JSON array string under the key "flutter.blockedApps".
     * Format: ["com.instagram.android", "com.zhiliaoapp.musically"]
     */
    private fun getBlockedApps(): Set<String> {
        val prefs: SharedPreferences =
            getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return FlutterPreferences.decodeStringList(
            prefs.getString(KEY_BLOCKED_APPS, null)
        )
    }

    /**
     * Launches FocusShieldActivity over the blocked app.
     * Passes the resolved app name for display on the shield screen.
     */
    private fun launchFocusShield(packageName: String) {
        val appName = resolveAppName(packageName)
        val intent = Intent(this, FocusShieldActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra("blockedAppName", appName)
        }
        startActivity(intent)
    }

    /**
     * Resolves a package name to a human-readable app label.
     * Falls back to the package name if the app label cannot be resolved.
     */
    private fun resolveAppName(packageName: String): String {
        return try {
            val pm = packageManager
            val appInfo = pm.getApplicationInfo(packageName, 0)
            pm.getApplicationLabel(appInfo).toString()
        } catch (e: Exception) {
            // Fallback: strip prefix, e.g. "com.instagram.android" → "instagram"
            packageName.split(".").getOrNull(1)?.replaceFirstChar { it.uppercase() }
                ?: packageName
        }
    }

    override fun onInterrupt() {
        Log.w(TAG, "ShieldAccessibilityService interrupted")
    }

    override fun onDestroy() {
        super.onDestroy()
        instance = null
        Log.i(TAG, "ShieldAccessibilityService destroyed")
    }
}
