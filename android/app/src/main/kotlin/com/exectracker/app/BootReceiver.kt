package com.exectracker.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log

/**
 * Boot Receiver - Automatically restarts location tracking after device reboot
 *
 * This receiver is triggered by:
 * - BOOT_COMPLETED: Normal boot
 * - QUICKBOOT_POWERON: Quick reboot (some OEMs)
 * - LOCKED_BOOT_COMPLETED: Direct boot (Android 7+)
 */
class BootReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "ExecTrackerBoot"
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        Log.d(TAG, "Boot receiver triggered: $action")

        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == "android.intent.action.QUICKBOOT_POWERON" ||
            action == Intent.ACTION_LOCKED_BOOT_COMPLETED) {

            Log.d(TAG, "Device booted - Starting background location service...")

            // Start the Flutter background service
            val serviceIntent = Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                putExtra("fromBoot", true)
            }

            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    // For Android 8+, we need to start as foreground service
                    context.startForegroundService(
                        Intent(context, id.flutter.flutter_background_service.BackgroundService::class.java)
                    )
                } else {
                    context.startService(
                        Intent(context, id.flutter.flutter_background_service.BackgroundService::class.java)
                    )
                }
                Log.d(TAG, "Background service started successfully after boot")
            } catch (e: Exception) {
                Log.e(TAG, "Failed to start background service: ${e.message}")
                // Fallback: Start the main activity which will initialize the service
                context.startActivity(serviceIntent)
            }
        }
    }
}
