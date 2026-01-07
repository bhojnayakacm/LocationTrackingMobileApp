import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_background_service_android/flutter_background_service_android.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/salesforce_config.dart';
import '../database/database_helper.dart';
import '../models/location_record.dart';
import 'auth_service.dart';
import 'sync_service.dart';

/// Location Service - The "Always-On" Background Engine
///
/// SAFE INITIALIZATION: This service uses lazy initialization.
/// The background service is ONLY configured when startTracking() is called,
/// NOT on app startup. This prevents the ForegroundServiceDidNotStartInTimeException.
///
/// PERMISSIONS: Requests both Location AND Notification permissions before starting.
///
/// NOTIFICATION: Uses flutter_local_notifications to create the channel with
/// a guaranteed-valid icon (@mipmap/ic_launcher) before starting the service.
class LocationService {
  static final LocationService instance = LocationService._init();
  LocationService._init();

  // Notification channel constants - MUST match what the service uses
  static const String notificationChannelId = 'exec_tracker_channel';
  static const String notificationChannelName = 'Location Tracking';
  static const String notificationChannelDesc = 'Shows when location tracking is active';
  static const int notificationId = 888;

  static const String _prefsKeyTrackingEnabled = 'tracking_enabled';
  static const String _prefsKeyUserId = 'tracking_user_id';
  static const String _prefsKeyLastLocation = 'last_location';
  static const String _prefsKeyLastError = 'last_service_error';
  static const String _prefsKeyErrorTime = 'last_error_time';
  static const String _prefsKeyLastCaptureTime = 'last_capture_time';

  // ============================================
  // SAFETY GUARDS - Prevent record flooding
  // ============================================
  static const Duration _minimumCaptureInterval = Duration(seconds: 5); // Debounce
  static const Duration _minimumTimerInterval = Duration(seconds: 10);  // Timer floor

  // Tracking configuration (from SalesforceConfig) with SAFETY FLOOR
  static Duration get locationInterval {
    final configured = Duration(minutes: SalesforceConfig.locationIntervalMinutes);
    // SAFETY: Never allow interval less than 10 seconds
    return configured < _minimumTimerInterval ? _minimumTimerInterval : configured;
  }

  static Duration get syncInterval {
    final configured = Duration(minutes: SalesforceConfig.syncIntervalMinutes);
    // SAFETY: Never allow sync interval less than 30 seconds
    const minSync = Duration(seconds: 30);
    return configured < minSync ? minSync : configured;
  }

  static double minimumDistanceMeters = SalesforceConfig.minimumDistanceMeters;

  bool _isInitialized = false;
  bool _channelCreated = false;

  // Flutter Local Notifications plugin
  final FlutterLocalNotificationsPlugin _flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  /// Check if service is initialized (for UI status)
  bool get isInitialized => _isInitialized;

  /// Create the notification channel BEFORE starting the service
  /// This is CRITICAL for Android 8.0+ and especially Android 14+
  Future<void> _createNotificationChannel() async {
    if (_channelCreated) return;

    debugPrint('LocationService: Creating notification channel...');

    try {
      // Initialize the plugin with Android settings
      // IMPORTANT: Use @mipmap/ic_launcher which is GUARANTEED to exist
      const AndroidInitializationSettings androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');

      const InitializationSettings initSettings = InitializationSettings(
        android: androidSettings,
      );

      await _flutterLocalNotificationsPlugin.initialize(initSettings);

      // Create the notification channel
      const AndroidNotificationChannel channel = AndroidNotificationChannel(
        notificationChannelId,
        notificationChannelName,
        description: notificationChannelDesc,
        importance: Importance.low, // Low importance = no sound, minimal interruption
        enableVibration: false,
        enableLights: false,
        showBadge: false,
      );

      // Create the channel on Android
      final androidPlugin = _flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

      if (androidPlugin != null) {
        await androidPlugin.createNotificationChannel(channel);
        debugPrint('LocationService: Notification channel created successfully');
      }

      _channelCreated = true;
    } catch (e) {
      debugPrint('LocationService: Failed to create notification channel: $e');
      // Continue anyway - the service might still work
    }
  }

  /// Initialize the background service configuration
  /// IMPORTANT: This is now called ONLY when starting tracking, not on app startup
  Future<void> _ensureInitialized() async {
    if (_isInitialized) return;

    debugPrint('LocationService: Configuring background service...');

    // CRITICAL: Create notification channel FIRST
    await _createNotificationChannel();

    final service = FlutterBackgroundService();

    await service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: onStart,
        autoStart: false, // CRITICAL: Never auto-start
        isForegroundMode: true, // Foreground service for reliability
        autoStartOnBoot: false, // DISABLED: No auto-start on boot
        notificationChannelId: notificationChannelId, // Use our channel
        initialNotificationTitle: 'ExecTracker',
        initialNotificationContent: 'Starting location tracking...',
        foregroundServiceNotificationId: notificationId,
        foregroundServiceTypes: [AndroidForegroundType.location],
      ),
      iosConfiguration: IosConfiguration(
        autoStart: false,
        onForeground: onStart,
        onBackground: onIosBackground,
      ),
    );

    _isInitialized = true;
    debugPrint('LocationService: Configuration complete');
  }

  /// Start location tracking
  /// This is the ONLY place where the service gets initialized and started
  Future<bool> startTracking(String userId) async {
    debugPrint('LocationService: startTracking called for user: $userId');

    // Step 1: Check and request ALL required permissions
    final hasAllPermissions = await _checkAndRequestAllPermissions();
    if (!hasAllPermissions) {
      debugPrint('LocationService: Required permissions denied - cannot start');
      return false;
    }

    debugPrint('LocationService: All permissions granted');

    // Step 2: NOW initialize the service (lazy initialization)
    // This includes creating the notification channel
    await _ensureInitialized();

    // Step 3: Save user ID for background service
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKeyUserId, userId);
    await prefs.setBool(_prefsKeyTrackingEnabled, true);
    // Clear any previous error
    await prefs.remove(_prefsKeyLastError);

    // Step 4: Start the background service
    final service = FlutterBackgroundService();
    final isRunning = await service.isRunning();

    if (!isRunning) {
      debugPrint('LocationService: Starting background service...');
      await service.startService();
      debugPrint('LocationService: Background service started successfully');
    } else {
      debugPrint('LocationService: Background service already running');
    }

    return true;
  }

  /// Stop location tracking
  Future<void> stopTracking() async {
    debugPrint('LocationService: Stopping tracking...');

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsKeyTrackingEnabled, false);

    // Only try to stop if initialized
    if (_isInitialized) {
      final service = FlutterBackgroundService();
      final isRunning = await service.isRunning();
      if (isRunning) {
        service.invoke('stop');
        debugPrint('LocationService: Stop command sent');
      }
    }

    debugPrint('LocationService: Tracking stopped');
  }

  /// Check if tracking is currently active
  Future<bool> isTracking() async {
    // If not initialized, service can't be running
    if (!_isInitialized) {
      // But check SharedPreferences for persisted state
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_prefsKeyTrackingEnabled) ?? false;
    }

    final service = FlutterBackgroundService();
    return await service.isRunning();
  }

  /// Get last error from background service (for debugging)
  Future<String?> getLastError() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefsKeyLastError);
  }

  /// Get last known location (doesn't require service to be running)
  Future<Position?> getLastLocation() async {
    try {
      // Check if we have location permission first
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }
      return await Geolocator.getLastKnownPosition();
    } catch (e) {
      debugPrint('LocationService: Failed to get last location: $e');
      return null;
    }
  }

  /// Check and request ALL required permissions (Location + Notification)
  Future<bool> _checkAndRequestAllPermissions() async {
    debugPrint('LocationService: Checking all required permissions...');

    // ============================================
    // STEP 1: Check Notification Permission (Android 13+)
    // ============================================
    if (Platform.isAndroid) {
      final notificationStatus = await Permission.notification.status;
      debugPrint('LocationService: Notification permission status: $notificationStatus');

      if (notificationStatus.isDenied) {
        debugPrint('LocationService: Requesting notification permission...');
        final result = await Permission.notification.request();
        debugPrint('LocationService: Notification permission result: $result');

        if (result.isDenied || result.isPermanentlyDenied) {
          debugPrint('LocationService: Notification permission DENIED - cannot start foreground service');
          return false;
        }
      } else if (notificationStatus.isPermanentlyDenied) {
        debugPrint('LocationService: Notification permission permanently denied');
        // Open app settings so user can enable manually
        await openAppSettings();
        return false;
      }
    }

    // ============================================
    // STEP 2: Check Location Services Enabled
    // ============================================
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      debugPrint('LocationService: Location services disabled');
      return false;
    }

    // ============================================
    // STEP 3: Check Location Permission
    // ============================================
    LocationPermission permission = await Geolocator.checkPermission();
    debugPrint('LocationService: Current location permission status: $permission');

    if (permission == LocationPermission.denied) {
      debugPrint('LocationService: Requesting location permission...');
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        debugPrint('LocationService: Location permission denied by user');
        return false;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      debugPrint('LocationService: Location permission permanently denied');
      return false;
    }

    // ============================================
    // STEP 4: Request Background Location (for "Allow all the time")
    // ============================================
    if (permission == LocationPermission.whileInUse) {
      debugPrint('LocationService: Have "while in use", requesting background permission...');
      // On Android 10+, need to request background location separately
      if (Platform.isAndroid) {
        final bgStatus = await Permission.locationAlways.status;
        if (bgStatus.isDenied) {
          final bgResult = await Permission.locationAlways.request();
          debugPrint('LocationService: Background location result: $bgResult');
          // We can proceed with whileInUse, but background tracking might be limited
        }
      }
    }

    debugPrint('LocationService: All permissions granted: $permission');
    return true;
  }

  /// Request background location permission specifically
  Future<bool> requestBackgroundPermission() async {
    final permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.whileInUse) {
      // Open app settings for user to grant "Allow all the time"
      await Geolocator.openAppSettings();
      return false; // User needs to manually enable
    }
    return permission == LocationPermission.always;
  }

  /// Check if we have the required permissions (without requesting)
  Future<bool> hasRequiredPermissions() async {
    // Check notification permission
    if (Platform.isAndroid) {
      final notificationStatus = await Permission.notification.status;
      if (!notificationStatus.isGranted) return false;
    }

    // Check location services
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return false;

    // Check location permission
    final permission = await Geolocator.checkPermission();
    return permission == LocationPermission.always ||
        permission == LocationPermission.whileInUse;
  }
}

// ============================================
// BACKGROUND SERVICE ENTRY POINTS
// ============================================

/// Helper to log errors to SharedPreferences for debugging
Future<void> _logError(String error) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(LocationService._prefsKeyLastError, error);
    await prefs.setString(LocationService._prefsKeyErrorTime, DateTime.now().toIso8601String());
    debugPrint('BackgroundService ERROR: $error');
  } catch (e) {
    debugPrint('BackgroundService: Failed to log error: $e');
  }
}

/// Show a notification using flutter_local_notifications
/// This is a FALLBACK in case the service notification fails
Future<void> _showNotification(String title, String body) async {
  try {
    final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
        FlutterLocalNotificationsPlugin();

    // IMPORTANT: Use 'ic_launcher' (NOT '@mipmap/ic_launcher' for icon property)
    const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      LocationService.notificationChannelId,
      LocationService.notificationChannelName,
      channelDescription: LocationService.notificationChannelDesc,
      importance: Importance.low,
      priority: Priority.low,
      ongoing: true,
      autoCancel: false,
      icon: 'ic_launcher', // Just the name, no @mipmap/ prefix
      showWhen: false,
    );

    const NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
    );

    await flutterLocalNotificationsPlugin.show(
      LocationService.notificationId,
      title,
      body,
      notificationDetails,
    );
  } catch (e) {
    debugPrint('BackgroundService: Failed to show notification: $e');
  }
}

/// Main entry point for the background service (Android)
/// This function MUST be a top-level function (not inside a class)
@pragma('vm:entry-point')
Future<void> onStart(ServiceInstance service) async {
  // ============================================
  // CRITICAL: Wrap EVERYTHING in try-catch
  // ============================================
  try {
    // Ensure Flutter bindings are initialized
    DartPluginRegistrant.ensureInitialized();

    debugPrint('BackgroundService: ========== STARTING ==========');

    // ============================================
    // CRITICAL: Set as foreground service IMMEDIATELY
    // This MUST happen within 5 seconds or Android kills the app
    // This is the VERY FIRST thing we do!
    // ============================================
    if (service is AndroidServiceInstance) {
      debugPrint('BackgroundService: Setting as foreground service IMMEDIATELY...');

      try {
        // Set as foreground FIRST - this is the most critical line
        await service.setAsForegroundService();
        debugPrint('BackgroundService: setAsForegroundService() succeeded');

        // Then update notification with proper content
        await service.setForegroundNotificationInfo(
          title: 'ExecTracker Active',
          content: 'Location tracking is running',
        );
        debugPrint('BackgroundService: Notification info set successfully');
      } catch (e) {
        debugPrint('BackgroundService: Primary notification failed: $e');
        await _logError('Primary notification failed: $e');

        // FALLBACK: Try using flutter_local_notifications directly
        try {
          debugPrint('BackgroundService: Trying fallback notification...');
          await _showNotification('ExecTracker Active', 'Location tracking is running');
          debugPrint('BackgroundService: Fallback notification succeeded');
        } catch (e2) {
          await _logError('Fallback notification also failed: $e2');
        }
      }

      // Listen for foreground/background toggle commands
      service.on('setAsForeground').listen((event) {
        try {
          service.setAsForegroundService();
        } catch (e) {
          debugPrint('BackgroundService: setAsForeground error: $e');
        }
      });

      service.on('setAsBackground').listen((event) {
        try {
          service.setAsBackgroundService();
        } catch (e) {
          debugPrint('BackgroundService: setAsBackground error: $e');
        }
      });
    }

    // Initialize services with error handling
    SharedPreferences prefs;
    DatabaseHelper dbHelper;

    try {
      prefs = await SharedPreferences.getInstance();
      dbHelper = DatabaseHelper.instance;
      debugPrint('BackgroundService: Services initialized');
    } catch (e) {
      await _logError('Failed to initialize services: $e');
      return; // Can't continue without these
    }

    // ============================================
    // TIMER REFERENCES - Must be stored to cancel on stop
    // ============================================
    Timer? locationTimer;
    Timer? syncTimer;

    // Handle stop command - MUST cancel timers to prevent zombie service
    service.on('stop').listen((event) async {
      debugPrint('BackgroundService: Stop command received');
      try {
        // CRITICAL: Cancel timers FIRST to stop all activity
        debugPrint('BackgroundService: Cancelling timers...');
        locationTimer?.cancel();
        syncTimer?.cancel();
        debugPrint('BackgroundService: Timers cancelled');

        // Cancel the notification
        final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
            FlutterLocalNotificationsPlugin();
        await flutterLocalNotificationsPlugin.cancel(LocationService.notificationId);

        await service.stopSelf();
        debugPrint('BackgroundService: Service stopped');
      } catch (e) {
        debugPrint('BackgroundService: stopSelf error: $e');
      }
    });

    // ============================================
    // LOCATION TIMER - With safety interval floor
    // ============================================
    final locationIntervalSafe = LocationService.locationInterval;
    debugPrint('BackgroundService: Starting location timer with interval: ${locationIntervalSafe.inSeconds}s');

    locationTimer = Timer.periodic(locationIntervalSafe, (timer) async {
      try {
        final trackingEnabled = prefs.getBool(LocationService._prefsKeyTrackingEnabled) ?? false;
        if (!trackingEnabled) {
          debugPrint('BackgroundService: Tracking disabled, cancelling timer');
          timer.cancel();
          return;
        }

        await _captureLocation(prefs, dbHelper, service);
      } catch (e) {
        await _logError('Location timer error: $e');
      }
    });

    // ============================================
    // SYNC TIMER - With safety interval floor
    // ============================================
    final syncIntervalSafe = LocationService.syncInterval;
    debugPrint('BackgroundService: Starting sync timer with interval: ${syncIntervalSafe.inSeconds}s');

    syncTimer = Timer.periodic(syncIntervalSafe, (timer) async {
      try {
        final trackingEnabled = prefs.getBool(LocationService._prefsKeyTrackingEnabled) ?? false;
        if (!trackingEnabled) {
          timer.cancel();
          return;
        }

        await _performSync(service);
      } catch (e) {
        await _logError('Sync timer error: $e');
      }
    });

    // Capture initial location
    try {
      final trackingEnabled = prefs.getBool(LocationService._prefsKeyTrackingEnabled) ?? false;
      if (trackingEnabled) {
        debugPrint('BackgroundService: Capturing initial location...');
        await _captureLocation(prefs, dbHelper, service);
      }
    } catch (e) {
      await _logError('Initial location capture error: $e');
    }

    debugPrint('BackgroundService: ========== STARTED SUCCESSFULLY ==========');

  } catch (e, stackTrace) {
    // Catch ANY error during startup
    await _logError('FATAL onStart error: $e\nStack: $stackTrace');
  }
}

/// Capture current GPS location and save to database
/// Uses a NON-BLOCKING fallback strategy to prevent ANR:
/// 1. First try getLastKnownPosition() (instant, cached)
/// 2. Only if null, try getCurrentPosition() with short timeout
///
/// SAFETY: Includes debounce to prevent record flooding
Future<void> _captureLocation(
  SharedPreferences prefs,
  DatabaseHelper dbHelper,
  ServiceInstance service,
) async {
  try {
    // ============================================
    // SAFETY DEBOUNCE: Block rapid-fire captures
    // Prevents flooding if timer interval is misconfigured
    // ============================================
    final lastCaptureStr = prefs.getString(LocationService._prefsKeyLastCaptureTime);
    if (lastCaptureStr != null) {
      final lastCapture = DateTime.tryParse(lastCaptureStr);
      if (lastCapture != null) {
        final elapsed = DateTime.now().difference(lastCapture);
        if (elapsed < LocationService._minimumCaptureInterval) {
          debugPrint('BackgroundService: Debounce - only ${elapsed.inMilliseconds}ms since last capture, skipping');
          return; // Block the flood
        }
      }
    }

    final userId = prefs.getString(LocationService._prefsKeyUserId);
    if (userId == null || userId.isEmpty) {
      debugPrint('BackgroundService: No user ID configured');
      return;
    }

    debugPrint('BackgroundService: Getting position (non-blocking strategy)...');

    // ============================================
    // STEP 1: Try cached/last known position FIRST (instant, non-blocking)
    // This works great indoors and prevents ANR
    // ============================================
    Position? position = await Geolocator.getLastKnownPosition();

    if (position != null) {
      debugPrint('BackgroundService: Using cached position: ${position.latitude}, ${position.longitude}');
    } else {
      // ============================================
      // STEP 2: No cached position, try GPS with SHORT timeout
      // Use LocationAccuracy.high (allows WiFi/Cell) not .best
      // ============================================
      debugPrint('BackgroundService: No cached position, trying GPS (5s timeout)...');

      try {
        position = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high, // Allows WiFi/Cell towers
          timeLimit: const Duration(seconds: 5),  // Short timeout to prevent ANR
        );
        debugPrint('BackgroundService: GPS fix obtained: ${position.latitude}, ${position.longitude}');
      } on TimeoutException {
        // GPS couldn't get a fix in time (common indoors)
        debugPrint('BackgroundService: GPS timeout - weak signal, will retry next cycle');
        return; // Exit gracefully, don't block
      } catch (e) {
        debugPrint('BackgroundService: GPS error: $e');
        return; // Exit gracefully
      }
    }

    // Safety check - if still null somehow, exit
    if (position == null) {
      debugPrint('BackgroundService: Could not obtain position');
      return;
    }

    debugPrint('BackgroundService: Using location: ${position.latitude}, ${position.longitude}');

    // Check minimum distance (optional - to reduce noise)
    final lastLocationStr = prefs.getString(LocationService._prefsKeyLastLocation);
    if (lastLocationStr != null) {
      final parts = lastLocationStr.split(',');
      if (parts.length == 2) {
        final lastLat = double.tryParse(parts[0]) ?? 0;
        final lastLng = double.tryParse(parts[1]) ?? 0;
        final distance = Geolocator.distanceBetween(
          lastLat,
          lastLng,
          position.latitude,
          position.longitude,
        );
        if (distance < LocationService.minimumDistanceMeters) {
          debugPrint('BackgroundService: Movement too small ($distance m), skipping');
          return;
        }
      }
    }

    // Create location record
    final record = LocationRecord(
      executiveId: userId,
      latitude: position.latitude,
      longitude: position.longitude,
      timestamp: DateTime.now(),
    );

    // ============================================
    // REAL-TIME FIRST SYNC STRATEGY
    // Try to send immediately, fallback to local DB
    // ============================================
    bool sentImmediately = false;

    try {
      // Try to send directly to Salesforce
      debugPrint('BackgroundService: Attempting immediate sync to Salesforce...');
      sentImmediately = await SyncService.instance.sendLocationImmediate(record);
    } catch (e) {
      debugPrint('BackgroundService: Immediate sync error: $e');
      sentImmediately = false;
    }

    if (sentImmediately) {
      // SUCCESS - Record sent directly to Salesforce
      debugPrint('BackgroundService: ✓ Location sent directly to Salesforce (real-time)');
    } else {
      // FALLBACK - Save to local database for later sync
      debugPrint('BackgroundService: → Saving to local DB (offline/failed)');
      await dbHelper.insertLocation(record);
      debugPrint('BackgroundService: Location saved to database (pending sync)');
    }

    // Update debounce timestamp (CRITICAL: prevents flooding)
    await prefs.setString(
      LocationService._prefsKeyLastCaptureTime,
      DateTime.now().toIso8601String(),
    );

    // Update last location
    await prefs.setString(
      LocationService._prefsKeyLastLocation,
      '${position.latitude},${position.longitude}',
    );

    // Update notification with sync status
    final unsyncedCount = await dbHelper.getUnsyncedCount();
    final notificationBody = sentImmediately
        ? 'Tracking | Last: sent ✓ | Pending: $unsyncedCount'
        : 'Tracking | Pending sync: $unsyncedCount';

    if (service is AndroidServiceInstance) {
      try {
        await service.setForegroundNotificationInfo(
          title: 'ExecTracker Active',
          content: notificationBody,
        );
      } catch (e) {
        debugPrint('BackgroundService: Failed to update service notification: $e');
        // Try fallback
        await _showNotification('ExecTracker Active', notificationBody);
      }
    }

    // Notify UI (if app is open)
    try {
      service.invoke('update', {
        'latitude': position.latitude,
        'longitude': position.longitude,
        'timestamp': DateTime.now().toIso8601String(),
        'sentImmediately': sentImmediately, // New field for UI
      });
    } catch (e) {
      debugPrint('BackgroundService: Failed to notify UI: $e');
    }

  } catch (e) {
    debugPrint('BackgroundService: Failed to capture location: $e');
    await _logError('Capture location error: $e');
  }
}

/// Perform sync to Salesforce
Future<void> _performSync(ServiceInstance service) async {
  try {
    debugPrint('BackgroundService: Starting sync...');

    // Load auth tokens
    final authService = AuthService.instance;
    final isAuthenticated = await authService.loadStoredTokens();

    if (!isAuthenticated) {
      debugPrint('BackgroundService: Not authenticated, skipping sync');
      return;
    }

    // Perform sync
    final syncService = SyncService.instance;
    final result = await syncService.sync();

    debugPrint('BackgroundService: Sync result: $result');

    // Update notification
    final dbHelper = DatabaseHelper.instance;
    final unsyncedCount = await dbHelper.getUnsyncedCount();
    final notificationBody = 'Tracking | Pending sync: $unsyncedCount';

    if (service is AndroidServiceInstance) {
      try {
        await service.setForegroundNotificationInfo(
          title: 'ExecTracker Active',
          content: notificationBody,
        );
      } catch (e) {
        debugPrint('BackgroundService: Failed to update service notification: $e');
        await _showNotification('ExecTracker Active', notificationBody);
      }
    }

    // Notify UI
    try {
      service.invoke('syncComplete', {
        'synced': result.synced,
        'failed': result.failed,
      });
    } catch (e) {
      debugPrint('BackgroundService: Failed to notify UI: $e');
    }

  } catch (e) {
    debugPrint('BackgroundService: Sync error: $e');
    await _logError('Sync error: $e');
  }
}

/// iOS background handler
@pragma('vm:entry-point')
Future<bool> onIosBackground(ServiceInstance service) async {
  try {
    DartPluginRegistrant.ensureInitialized();
    return true;
  } catch (e) {
    debugPrint('iOS background error: $e');
    return false;
  }
}
