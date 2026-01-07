package com.exectracker.app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.net.Uri
import android.os.PowerManager
import android.util.Log

class MainActivity: FlutterActivity() {
    private val CHANNEL = "com.exectracker/battery_optimization"
    private val TAG = "ExecTrackerMain"

    // MUST match the values in location_service.dart
    private val NOTIFICATION_CHANNEL_ID = "exec_tracker_channel"
    private val NOTIFICATION_CHANNEL_NAME = "Location Tracking"
    private val NOTIFICATION_CHANNEL_DESC = "Shows when location tracking is active"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestBatteryOptimizationExemption" -> {
                    requestBatteryOptimizationExemption()
                    result.success(true)
                }
                "isBatteryOptimizationDisabled" -> {
                    result.success(isBatteryOptimizationDisabled())
                }
                "openBatterySettings" -> {
                    openBatterySettings()
                    result.success(true)
                }
                "createNotificationChannel" -> {
                    createNotificationChannel()
                    result.success(true)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        Log.d(TAG, "onCreate called")

        // CRITICAL: Create notification channel IMMEDIATELY on app start
        // This ensures the channel exists before any foreground service tries to use it
        createNotificationChannel()

        // Check if started from boot receiver
        val fromBoot = intent.getBooleanExtra("fromBoot", false)
        if (fromBoot) {
            Log.d(TAG, "Started from boot, moving to background")
            moveTaskToBack(true)
        }
    }

    /**
     * Create the notification channel for the foreground service
     * CRITICAL: This must be called BEFORE starting any foreground service
     * on Android 8.0 (API 26) and higher
     */
    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Log.d(TAG, "Creating notification channel: $NOTIFICATION_CHANNEL_ID")

            val importance = NotificationManager.IMPORTANCE_LOW // Low = no sound
            val channel = NotificationChannel(
                NOTIFICATION_CHANNEL_ID,
                NOTIFICATION_CHANNEL_NAME,
                importance
            ).apply {
                description = NOTIFICATION_CHANNEL_DESC
                setShowBadge(false)
                enableVibration(false)
                enableLights(false)
            }

            // Register the channel with the system
            val notificationManager: NotificationManager =
                getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notificationManager.createNotificationChannel(channel)

            Log.d(TAG, "Notification channel created successfully")
        } else {
            Log.d(TAG, "Notification channel not needed (Android < 8.0)")
        }
    }

    /**
     * Request exemption from battery optimization
     * This is CRITICAL for keeping the app alive
     */
    private fun requestBatteryOptimizationExemption() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val packageName = packageName
            val pm = getSystemService(POWER_SERVICE) as PowerManager

            if (!pm.isIgnoringBatteryOptimizations(packageName)) {
                Log.d(TAG, "Requesting battery optimization exemption")
                val intent = Intent().apply {
                    action = Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS
                    data = Uri.parse("package:$packageName")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(intent)
            } else {
                Log.d(TAG, "Already exempt from battery optimization")
            }
        }
    }

    /**
     * Check if battery optimization is disabled for this app
     */
    private fun isBatteryOptimizationDisabled(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val pm = getSystemService(POWER_SERVICE) as PowerManager
            return pm.isIgnoringBatteryOptimizations(packageName)
        }
        return true // Pre-M devices don't have this restriction
    }

    /**
     * Open battery settings for manual configuration
     */
    private fun openBatterySettings() {
        Log.d(TAG, "Opening battery settings")
        val intent = Intent().apply {
            action = Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
    }
}
