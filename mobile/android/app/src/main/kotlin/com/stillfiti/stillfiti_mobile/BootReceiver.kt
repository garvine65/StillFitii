package com.stillfiti.stillfiti_mobile

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.util.Log

/**
 * LAYER 1 — App Blocking (also bridges to Layer 2)
 *
 * BootReceiver: Listens for device reboot and restarts StillFitii protection
 * services automatically, so blocking persists across reboots without the
 * user needing to manually reopen the app.
 *
 * Registered in AndroidManifest.xml with RECEIVE_BOOT_COMPLETED permission.
 */
class BootReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "BootReceiver"
        private const val PREFS_NAME = "FlutterSharedPreferences"
        private const val KEY_BLOCKED_APPS = "flutter.blockedApps"
        private const val KEY_BLOCKED_DOMAINS = "flutter.blockedDomains"
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED &&
            intent.action != "android.intent.action.QUICKBOOT_POWERON" // HTC/OPPO devices
        ) return

        Log.i(TAG, "Device booted — checking if StillFitii Shield should restart")

        val prefs: SharedPreferences =
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

        // --- Layer 1: App blocking ---
        // The AccessibilityService is managed by the OS and restarts automatically
        // if the user has granted it. We just log here to confirm intent.
        val blockedApps = readStringList(prefs, KEY_BLOCKED_APPS)
        if (blockedApps.isNotEmpty()) {
            Log.i(TAG, "App block list has ${blockedApps.size} entries — " +
                    "AccessibilityService will resume automatically if enabled.")
        }

        // --- Layer 2: Website blocking via VPN ---
        // VPN services do NOT auto-restart after reboot. We must restart manually.
        val blockedDomains = readStringList(prefs, KEY_BLOCKED_DOMAINS)
        if (blockedDomains.isNotEmpty()) {
            Log.i(TAG, "Domain block list has ${blockedDomains.size} entries — " +
                    "restarting VPN service")
            restartVpnService(context)
        } else {
            Log.i(TAG, "No blocked domains — VPN not restarted")
        }
    }

    /**
     * Starts StillFitiVpnService as a foreground service after reboot.
     * The VPN service itself handles the VpnService.prepare() permission check
     * (if the user already approved it, Android re-grants it automatically).
     */
    private fun restartVpnService(context: Context) {
        try {
            val serviceIntent = Intent().apply {
                setClassName(context, "com.stillfiti.stillfiti_mobile.StillFitiVpnService")
                action = "com.stillfiti.stillfiti_mobile.START_VPN"
            }
            context.startForegroundService(serviceIntent)
            Log.i(TAG, "VPN service start intent sent")
        } catch (e: Exception) {
            Log.e(TAG, "Failed to restart VPN service on boot: ${e.message}")
        }
    }

    /**
     * Reads a JSON string list from SharedPreferences.
     * Format stored by Flutter: ["value1", "value2"]
     */
    private fun readStringList(prefs: SharedPreferences, key: String): Set<String> {
        return FlutterPreferences.decodeStringList(prefs.getString(key, null))
    }
}
