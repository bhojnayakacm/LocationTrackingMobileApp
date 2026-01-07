import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:connectivity_plus/connectivity_plus.dart';
import '../database/database_helper.dart';
import '../models/location_record.dart';
import 'auth_service.dart';

/// Sync Service - Handles batch upload of location records to Salesforce
///
/// Key Features:
/// - Batch uploads (up to 50 records at a time)
/// - Automatic retry on failure
/// - Connectivity checking
/// - Token refresh handling
/// - Only deletes records after successful 200/201 response
class SyncService {
  static final SyncService instance = SyncService._init();
  SyncService._init();

  final DatabaseHelper _db = DatabaseHelper.instance;
  final AuthService _auth = AuthService.instance;
  final Connectivity _connectivity = Connectivity();

  // Sync configuration
  static const int batchSize = 50;
  static const int maxRetries = 5;
  static const Duration retryDelay = Duration(seconds: 30);

  // Salesforce API endpoint
  static const String apiEndpoint = '/services/apexrest/execLocations/';

  bool _isSyncing = false;

  /// Check if currently syncing
  bool get isSyncing => _isSyncing;

  // ============================================
  // Main Sync Logic
  // ============================================

  /// Perform a sync operation
  /// Returns the number of successfully synced records
  Future<SyncResult> sync() async {
    if (_isSyncing) {
      debugPrint('SyncService: Sync already in progress, skipping');
      return SyncResult(synced: 0, failed: 0, skipped: true);
    }

    _isSyncing = true;
    int totalSynced = 0;
    int totalFailed = 0;

    try {
      // Check connectivity
      final connectivityResult = await _connectivity.checkConnectivity();
      if (connectivityResult == ConnectivityResult.none) {
        debugPrint('SyncService: No network connection, skipping sync');
        return SyncResult(synced: 0, failed: 0, noConnection: true);
      }

      // Check authentication
      if (!_auth.isAuthenticated) {
        debugPrint('SyncService: Not authenticated, skipping sync');
        return SyncResult(synced: 0, failed: 0, notAuthenticated: true);
      }

      // Get unsynced records in batches
      List<LocationRecord> records;
      do {
        records = await _db.getUnsyncedLocations(limit: batchSize);

        if (records.isEmpty) {
          debugPrint('SyncService: No unsynced records found');
          break;
        }

        debugPrint('SyncService: Processing batch of ${records.length} records');

        final result = await _syncBatch(records);
        totalSynced += result.synced;
        totalFailed += result.failed;

        // Small delay between batches to avoid rate limiting
        if (records.length == batchSize) {
          await Future.delayed(const Duration(milliseconds: 500));
        }
      } while (records.length == batchSize);

      // Cleanup old synced records (keep last 7 days)
      await _db.deleteOldSyncedRecords(olderThanDays: 7);

      debugPrint('SyncService: Sync complete - Synced: $totalSynced, Failed: $totalFailed');
      return SyncResult(synced: totalSynced, failed: totalFailed);
    } catch (e) {
      debugPrint('SyncService: Sync error: $e');
      return SyncResult(synced: totalSynced, failed: totalFailed, error: e.toString());
    } finally {
      _isSyncing = false;
    }
  }

  /// Sync a batch of records to Salesforce
  Future<SyncResult> _syncBatch(List<LocationRecord> records) async {
    try {
      // Get valid access token (refreshes if needed)
      final token = await _auth.getValidAccessToken();
      if (token == null) {
        debugPrint('SyncService: Failed to get valid access token');
        return SyncResult(synced: 0, failed: records.length, notAuthenticated: true);
      }

      // Build API URL
      final url = '${_auth.instanceUrl}$apiEndpoint';

      // Convert records to Salesforce JSON format
      final payload = records.map((r) => r.toSalesforceJson()).toList();

      debugPrint('SyncService: Posting ${records.length} records to $url');
      debugPrint('SyncService: Payload: ${json.encode(payload)}');

      // Make API request
      final response = await http.post(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode(payload),
      );

      debugPrint('SyncService: Response status: ${response.statusCode}');
      debugPrint('SyncService: Response body: ${response.body}');

      // Handle response
      if (response.statusCode == 200 || response.statusCode == 201) {
        // SUCCESS - Mark records as synced
        final ids = records.map((r) => r.id!).toList();
        await _db.markAsSynced(ids);
        debugPrint('SyncService: Marked ${ids.length} records as synced');
        return SyncResult(synced: records.length, failed: 0);
      } else if (response.statusCode == 401) {
        // Token expired - try to refresh
        debugPrint('SyncService: Token expired, attempting refresh');
        final refreshed = await _auth.refreshAccessToken();
        if (refreshed) {
          // Retry the sync
          return await _syncBatch(records);
        } else {
          // Refresh failed - increment retry count
          await _handleSyncFailure(records, 'Authentication failed');
          return SyncResult(synced: 0, failed: records.length, notAuthenticated: true);
        }
      } else {
        // API error - increment retry count
        final errorMsg = 'API error: ${response.statusCode} - ${response.body}';
        await _handleSyncFailure(records, errorMsg);
        return SyncResult(synced: 0, failed: records.length, error: errorMsg);
      }
    } catch (e) {
      // Network or other error
      debugPrint('SyncService: Batch sync error: $e');
      await _handleSyncFailure(records, e.toString());
      return SyncResult(synced: 0, failed: records.length, error: e.toString());
    }
  }

  /// Handle sync failure - increment retry count
  Future<void> _handleSyncFailure(
    List<LocationRecord> records,
    String errorMessage,
  ) async {
    final ids = records.map((r) => r.id!).toList();
    await _db.incrementRetryCount(ids, errorMessage);
    debugPrint('SyncService: Incremented retry count for ${ids.length} records');
  }

  // ============================================
  // REAL-TIME SYNC - Send immediately without saving to DB
  // ============================================

  /// Send a single location immediately to Salesforce (Real-Time First strategy)
  /// Returns true if sent successfully, false if should fallback to local DB
  ///
  /// This is called from _captureLocation BEFORE saving to database.
  /// If this succeeds, the record doesn't need to be saved locally.
  Future<bool> sendLocationImmediate(LocationRecord record) async {
    try {
      // Check connectivity first
      final connectivityResult = await _connectivity.checkConnectivity();
      if (connectivityResult == ConnectivityResult.none) {
        debugPrint('SyncService: [Immediate] No connection - fallback to local DB');
        return false;
      }

      // Check authentication
      if (!_auth.isAuthenticated) {
        debugPrint('SyncService: [Immediate] Not authenticated - fallback to local DB');
        return false;
      }

      // Get valid access token
      final token = await _auth.getValidAccessToken();
      if (token == null) {
        debugPrint('SyncService: [Immediate] No valid token - fallback to local DB');
        return false;
      }

      // Build API URL
      final url = '${_auth.instanceUrl}$apiEndpoint';

      // Send single record (API expects array)
      final payload = [record.toSalesforceJson()];

      debugPrint('SyncService: [Immediate] Sending to $url');

      // Make API request with short timeout for real-time feel
      final response = await http.post(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: json.encode(payload),
      ).timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          throw Exception('Request timeout');
        },
      );

      debugPrint('SyncService: [Immediate] Response: ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        debugPrint('SyncService: [Immediate] SUCCESS - record sent to Salesforce');
        return true; // Success! Don't need to save to local DB
      } else if (response.statusCode == 401) {
        // Try token refresh
        debugPrint('SyncService: [Immediate] Token expired, refreshing...');
        final refreshed = await _auth.refreshAccessToken();
        if (refreshed) {
          // Retry once
          return await sendLocationImmediate(record);
        }
      }

      debugPrint('SyncService: [Immediate] API error ${response.statusCode} - fallback to local DB');
      return false;
    } catch (e) {
      debugPrint('SyncService: [Immediate] Error: $e - fallback to local DB');
      return false;
    }
  }

  /// Check if device has internet connectivity
  Future<bool> hasConnectivity() async {
    final result = await _connectivity.checkConnectivity();
    return result != ConnectivityResult.none;
  }

  // ============================================
  // Manual Sync Controls
  // ============================================

  /// Force sync a single record (for testing)
  Future<bool> syncSingleRecord(LocationRecord record) async {
    final result = await _syncBatch([record]);
    return result.synced > 0;
  }

  /// Get sync statistics
  Future<Map<String, dynamic>> getSyncStats() async {
    final dbStats = await _db.getStats();
    return {
      ...dbStats,
      'isSyncing': _isSyncing,
      'isAuthenticated': _auth.isAuthenticated,
      'userId': _auth.userId,
      'userName': _auth.userName,
    };
  }

  /// Check if there are records to sync
  Future<bool> hasUnsyncedRecords() async {
    final count = await _db.getUnsyncedCount();
    return count > 0;
  }
}

/// Result of a sync operation
class SyncResult {
  final int synced;
  final int failed;
  final bool skipped;
  final bool noConnection;
  final bool notAuthenticated;
  final String? error;

  SyncResult({
    required this.synced,
    required this.failed,
    this.skipped = false,
    this.noConnection = false,
    this.notAuthenticated = false,
    this.error,
  });

  bool get success => synced > 0 && failed == 0;
  bool get partial => synced > 0 && failed > 0;
  bool get allFailed => synced == 0 && failed > 0;

  @override
  String toString() {
    if (skipped) return 'Skipped (already syncing)';
    if (noConnection) return 'No connection';
    if (notAuthenticated) return 'Not authenticated';
    if (error != null) return 'Error: $error';
    return 'Synced: $synced, Failed: $failed';
  }
}
