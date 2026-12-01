package com.stillfiti.stillfiti_mobile

import android.app.admin.DeviceAdminReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * Optional, opt-in Device Administrator receiver.
 * When enabled by the user inside StillFiti, Android prevents accidental or
 * impulsive 1-tap uninstalls until protection is deactivated.
 */
class StillFitiDeviceAdminReceiver : DeviceAdminReceiver() {

    companion object {
        private const val TAG = "StillFitiDeviceAdmin"
    }

    override fun onEnabled(context: Context, intent: Intent) {
        super.onEnabled(context, intent)
        Log.i(TAG, "StillFiti Uninstall Protection enabled")
    }

    override fun onDisableRequested(context: Context, intent: Intent): CharSequence {
        return "Disabling StillFiti Uninstall Protection removes your recovery shield lock. Take a breath before proceeding."
    }

    override fun onDisabled(context: Context, intent: Intent) {
        super.onDisabled(context, intent)
        Log.i(TAG, "StillFiti Uninstall Protection disabled")
    }
}
