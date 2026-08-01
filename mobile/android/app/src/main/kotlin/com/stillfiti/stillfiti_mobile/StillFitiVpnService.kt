package com.stillfiti.stillfiti_mobile

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Log
import androidx.core.app.NotificationCompat
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.DatagramSocket
import java.util.concurrent.atomic.AtomicBoolean

/**
 * LAYER 2 — Website Blocking (Local VPN)
 *
 * StillFitiVpnService: Android VpnService that captures local network DNS traffic,
 * passes packets to DnsPacketFilter, and runs as a persistent Foreground Service.
 *
 * Disallows StillFitii itself (addDisallowedApplication) to ensure app API traffic
 * is never intercepted or impacted.
 */
class StillFitiVpnService : VpnService(), Runnable {

    companion object {
        private const val TAG = "StillFitiVpnService"
        const val ACTION_START = "com.stillfiti.stillfiti_mobile.START_VPN"
        const val ACTION_STOP = "com.stillfiti.stillfiti_mobile.STOP_VPN"

        private const val NOTIFICATION_CHANNEL_ID = "stillfiti_vpn_channel"
        private const val NOTIFICATION_ID = 1001
        private const val PREFS_NAME = "FlutterSharedPreferences"
        private const val KEY_BLOCKED_DOMAINS = "flutter.blockedDomains"

        var isRunning = false
            private set
    }

    private var vpnInterface: ParcelFileDescriptor? = null
    private var vpnThread: Thread? = null
    private val isStopping = AtomicBoolean(false)
    private val filter = DnsPacketFilter()
    private var upstreamSocket: DatagramSocket? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: ACTION_START
        Log.i(TAG, "onStartCommand action: $action")

        if (action == ACTION_STOP) {
            stopVpn()
            return START_NOT_STICKY
        }

        if (!isRunning) {
            startForegroundServiceNotification()
            startVpn()
        }

        return START_STICKY
    }

    private fun startVpn() {
        try {
            isStopping.set(false)
            val builder = Builder()
                .addAddress("10.0.0.2", 32)
                // Our virtual DNS server — the device will send ALL DNS queries here
                .addDnsServer("10.0.0.1")
                // KEY FIX: Only route traffic TO our virtual DNS server through the TUN.
                // This means ONLY DNS queries (UDP port 53 → 10.0.0.1) enter our TUN interface.
                // All other internet traffic (HTTPS, TCP, etc.) bypasses TUN entirely
                // and hits the real network — so non-DNS apps are unaffected.
                .addRoute("10.0.0.1", 32)
                .setMtu(1500)
                .setSession("StillFitii Shield")
                .setBlocking(false)

            // Exclude StillFitii itself from VPN so our own API traffic is never affected
            try {
                builder.addDisallowedApplication(packageName)
            } catch (e: Exception) {
                Log.w(TAG, "Could not disallow own package: ${e.message}")
            }

            vpnInterface = builder.establish()
            if (vpnInterface == null) {
                Log.e(TAG, "Failed to establish VPN interface — VPN permission not granted?")
                return
            }

            // Protected socket: forwards allowed DNS queries to real upstream DNS (1.1.1.1)
            // protect() ensures this socket bypasses our own TUN (no infinite loop)
            upstreamSocket = DatagramSocket()
            protect(upstreamSocket)

            isRunning = true
            vpnThread = Thread(this, "StillFitiVpnThread").apply { start() }
            Log.i(TAG, "VPN started — only DNS traffic (→10.0.0.1:53) enters TUN, all other traffic is unaffected")
        } catch (e: Exception) {
            Log.e(TAG, "Error starting VPN: ${e.message}")
            stopVpn()
        }
    }


    override fun run() {
        val pfd = vpnInterface ?: return
        val inputStream = FileInputStream(pfd.fileDescriptor)
        val outputStream = FileOutputStream(pfd.fileDescriptor)

        val packetBuffer = ByteArray(32767)

        Log.i(TAG, "VPN packet processing loop running")

        while (!isStopping.get()) {
            try {
                val length = inputStream.read(packetBuffer)
                if (length > 0) {
                    val blockedDomains = getBlockedDomains()
                    val responseBytes = filter.processPacket(
                        packetBuffer,
                        length,
                        blockedDomains,
                        upstreamSocket
                    )

                    if (responseBytes != null && responseBytes.isNotEmpty()) {
                        outputStream.write(responseBytes)
                        outputStream.flush()
                    }
                } else if (length == 0 || length == -1) {
                    // Non-blocking: no data available yet — avoid busy-spin
                    Thread.sleep(10)
                }
            } catch (e: InterruptedException) {
                break // Graceful shutdown
            } catch (e: Exception) {
                if (!isStopping.get()) {
                    Log.w(TAG, "Exception in VPN packet loop: ${e.message}")
                    Thread.sleep(50) // Back off on error
                }
            }
        }
        Log.i(TAG, "VPN packet processing loop stopped")
    }


    private fun stopVpn() {
        Log.i(TAG, "Stopping VPN service")
        isStopping.set(true)
        isRunning = false

        try {
            upstreamSocket?.close()
            upstreamSocket = null
        } catch (e: Exception) {
            Log.w(TAG, "Error closing upstream socket: ${e.message}")
        }

        try {
            vpnInterface?.close()
            vpnInterface = null
        } catch (e: Exception) {
            Log.w(TAG, "Error closing VPN interface: ${e.message}")
        }

        vpnThread?.interrupt()
        vpnThread = null

        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun getBlockedDomains(): Set<String> {
        val prefs: SharedPreferences = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return FlutterPreferences.decodeStringList(
            prefs.getString(KEY_BLOCKED_DOMAINS, null)
        )
    }

    private fun startForegroundServiceNotification() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                NOTIFICATION_CHANNEL_ID,
                "StillFitii Web Shield",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Active website protection"
            }
            manager.createNotificationChannel(channel)
        }

        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val pendingIntent = PendingIntent.getActivity(
            this, 0, launchIntent, PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(this, NOTIFICATION_CHANNEL_ID)
            .setContentTitle("StillFitii Shield Active")
            .setContentText("Protecting your recovery — website filter running")
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .build()

        startForeground(NOTIFICATION_ID, notification)
    }

    override fun onDestroy() {
        super.onDestroy()
        stopVpn()
    }

    override fun onRevoke() {
        super.onRevoke()
        Log.w(TAG, "VPN permission revoked by user in settings")
        stopVpn()
    }
}
