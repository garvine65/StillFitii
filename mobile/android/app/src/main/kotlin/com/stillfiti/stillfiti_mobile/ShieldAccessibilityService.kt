package com.stillfiti.stillfiti_mobile

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.widget.Toast

class ShieldAccessibilityService : AccessibilityService() {

    private val gamblingApps = listOf(
        "com.bet365",
        "com.fanduel.casino",
        "com.draftkings.casino",
        "com.pokerstars.casino"
    )

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (event.eventType == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            val packageName = event.packageName?.toString() ?: return
            
            Log.d("ShieldService", "Opened app: $packageName")

            if (gamblingApps.contains(packageName)) {
                // Wild Intervention: Show a message and redirect to StillFiti
                Toast.makeText(this, "Wait! Take a breath. You deserve better.", Toast.LENGTH_LONG).show()
                
                // Optional: Bring StillFiti to front
                val intent = packageManager.getLaunchIntentForPackage(this.packageName)
                intent?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(intent)
            }
        }
    }

    override fun onInterrupt() {
        // Handle interruptions
    }
}
