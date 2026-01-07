import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import '../database/database_helper.dart';
import '../services/auth_service.dart';
import '../services/location_service.dart';
import '../services/sync_service.dart';

/// App State Provider - Central state management for the UI
///
/// SAFE INITIALIZATION: This provider does NOT start the background service
/// on app startup. The service is only started when the user explicitly
/// enables tracking after logging in.
class AppStateProvider extends ChangeNotifier {
  final AuthService _authService = AuthService.instance;
  final LocationService _locationService = LocationService.instance;
  final SyncService _syncService = SyncService.instance;
  final DatabaseHelper _db = DatabaseHelper.instance;

  // State
  bool _isLoading = true;
  bool _isAuthenticated = false;
  bool _isTracking = false;
  bool _isSyncing = false;
  String? _userName;
  String? _userId;

  // Statistics
  int _unsyncedCount = 0;
  int _totalRecords = 0;
  double? _lastLatitude;
  double? _lastLongitude;
  DateTime? _lastLocationTime;

  // Stream subscription for background service updates
  StreamSubscription? _serviceSubscription;

  // Getters
  bool get isLoading => _isLoading;
  bool get isAuthenticated => _isAuthenticated;
  bool get isTracking => _isTracking;
  bool get isSyncing => _isSyncing;
  String? get userName => _userName;
  String? get userId => _userId;
  int get unsyncedCount => _unsyncedCount;
  int get totalRecords => _totalRecords;
  double? get lastLatitude => _lastLatitude;
  double? get lastLongitude => _lastLongitude;
  DateTime? get lastLocationTime => _lastLocationTime;

  /// Initialize the provider - SAFE startup without starting background service
  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    try {
      debugPrint('AppStateProvider: Starting safe initialization...');

      // Step 1: Load stored auth tokens (check if already logged in)
      _isAuthenticated = await _authService.loadStoredTokens();
      _userName = _authService.userName;
      _userId = _authService.userId;

      debugPrint('AppStateProvider: Auth status: $_isAuthenticated, User: $_userName');

      // Step 2: Check tracking status from SharedPreferences (NOT service status)
      // This is safe because it doesn't touch the background service
      _isTracking = await _locationService.isTracking();

      // Step 3: Load database statistics (safe, no service needed)
      await _refreshStats();

      // Step 4: ONLY set up service listeners if already tracking
      // This prevents premature service initialization
      if (_isTracking && _isAuthenticated) {
        debugPrint('AppStateProvider: User was tracking, setting up listeners...');
        _listenToBackgroundService();
      }

      debugPrint('AppStateProvider: Initialization complete');
    } catch (e) {
      debugPrint('AppStateProvider: Initialization error: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Listen to updates from the background service
  /// Only call this when service is actually running
  void _listenToBackgroundService() {
    final service = FlutterBackgroundService();

    _serviceSubscription?.cancel();
    _serviceSubscription = service.on('update').listen((event) {
      if (event != null) {
        _lastLatitude = event['latitude'] as double?;
        _lastLongitude = event['longitude'] as double?;
        final timestampStr = event['timestamp'] as String?;
        if (timestampStr != null) {
          _lastLocationTime = DateTime.tryParse(timestampStr);
        }
        _refreshStats();
        notifyListeners();
      }
    });

    service.on('syncComplete').listen((event) {
      _refreshStats();
      notifyListeners();
    });

    debugPrint('AppStateProvider: Background service listeners attached');
  }

  /// Refresh statistics from database
  Future<void> _refreshStats() async {
    try {
      final stats = await _db.getStats();
      _unsyncedCount = stats['unsynced'] as int? ?? 0;
      _totalRecords = stats['total'] as int? ?? 0;

      final latestRecord = stats['latestRecord'] as Map<String, dynamic>?;
      if (latestRecord != null) {
        _lastLatitude = latestRecord['latitude'] as double?;
        _lastLongitude = latestRecord['longitude'] as double?;
        final timestampStr = latestRecord['timestamp'] as String?;
        if (timestampStr != null) {
          _lastLocationTime = DateTime.tryParse(timestampStr);
        }
      }
    } catch (e) {
      debugPrint('AppStateProvider: Failed to refresh stats: $e');
    }
  }

  // ============================================
  // Authentication Actions
  // ============================================

  /// Login with Salesforce
  Future<bool> login() async {
    _isLoading = true;
    notifyListeners();

    try {
      debugPrint('AppStateProvider: Starting Salesforce login...');
      final success = await _authService.login();
      if (success) {
        _isAuthenticated = true;
        _userName = _authService.userName;
        _userId = _authService.userId;
        debugPrint('AppStateProvider: Login successful - User: $_userName');
      } else {
        debugPrint('AppStateProvider: Login failed');
      }
      return success;
    } catch (e) {
      debugPrint('AppStateProvider: Login error: $e');
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Logout
  Future<void> logout() async {
    _isLoading = true;
    notifyListeners();

    try {
      debugPrint('AppStateProvider: Logging out...');

      // Stop tracking first (if active)
      if (_isTracking) {
        await stopTracking();
      }

      await _authService.logout();
      _isAuthenticated = false;
      _userName = null;
      _userId = null;

      debugPrint('AppStateProvider: Logout complete');
    } catch (e) {
      debugPrint('AppStateProvider: Logout error: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // ============================================
  // Tracking Actions
  // ============================================

  /// Start location tracking - This is where the service gets initialized
  Future<bool> startTracking() async {
    if (!_isAuthenticated || _userId == null) {
      debugPrint('AppStateProvider: Cannot start tracking - not authenticated');
      return false;
    }

    _isLoading = true;
    notifyListeners();

    try {
      debugPrint('AppStateProvider: Starting location tracking...');

      // This will initialize the service AND start tracking
      final success = await _locationService.startTracking(_userId!);

      if (success) {
        _isTracking = true;
        // NOW set up service listeners since service is running
        _listenToBackgroundService();
        debugPrint('AppStateProvider: Tracking started successfully');
      } else {
        debugPrint('AppStateProvider: Failed to start tracking (permission denied?)');
      }

      return success;
    } catch (e) {
      debugPrint('AppStateProvider: Start tracking error: $e');
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Stop location tracking
  Future<void> stopTracking() async {
    _isLoading = true;
    notifyListeners();

    try {
      debugPrint('AppStateProvider: Stopping tracking...');
      await _locationService.stopTracking();
      _isTracking = false;

      // Cancel service listeners
      _serviceSubscription?.cancel();
      _serviceSubscription = null;

      debugPrint('AppStateProvider: Tracking stopped');
    } catch (e) {
      debugPrint('AppStateProvider: Stop tracking error: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Toggle tracking on/off
  Future<bool> toggleTracking() async {
    if (_isTracking) {
      await stopTracking();
      return true;
    } else {
      return await startTracking();
    }
  }

  // ============================================
  // Sync Actions
  // ============================================

  /// Manually trigger sync
  Future<SyncResult> syncNow() async {
    if (_isSyncing) {
      return SyncResult(synced: 0, failed: 0, skipped: true);
    }

    _isSyncing = true;
    notifyListeners();

    try {
      debugPrint('AppStateProvider: Manual sync triggered...');
      final result = await _syncService.sync();
      await _refreshStats();
      debugPrint('AppStateProvider: Sync complete - ${result.synced} synced, ${result.failed} failed');
      return result;
    } catch (e) {
      debugPrint('AppStateProvider: Sync error: $e');
      return SyncResult(synced: 0, failed: 0, error: e.toString());
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  /// Refresh statistics and tracking status
  Future<void> refresh() async {
    _isTracking = await _locationService.isTracking();
    await _refreshStats();
    notifyListeners();
  }

  @override
  void dispose() {
    _serviceSubscription?.cancel();
    super.dispose();
  }
}
