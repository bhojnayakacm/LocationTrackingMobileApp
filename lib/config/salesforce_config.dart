import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Salesforce Configuration
///
/// Reads all configuration from .env file for security.
/// See .env.example for setup instructions.
///
/// IMPORTANT: The .env file is loaded in main.dart before the app starts.
class SalesforceConfig {
  // ============================================
  // SALESFORCE CONNECTED APP CREDENTIALS
  // ============================================

  /// Consumer Key from Connected App
  static String get clientId =>
      dotenv.env['SALESFORCE_CLIENT_ID'] ?? _throwMissing('SALESFORCE_CLIENT_ID');

  /// Consumer Secret from Connected App
  static String get clientSecret =>
      dotenv.env['SALESFORCE_CLIENT_SECRET'] ?? _throwMissing('SALESFORCE_CLIENT_SECRET');

  /// OAuth Callback URL (must match Connected App settings)
  static String get redirectUri =>
      dotenv.env['SALESFORCE_REDIRECT_URI'] ?? 'exectracker://oauth-callback';

  /// Salesforce Login URL
  static String get loginUrl =>
      dotenv.env['SALESFORCE_LOGIN_URL'] ?? 'https://login.salesforce.com';

  /// Helper getter to construct the full Authorization URL
  static String get authUrl => '$loginUrl/services/oauth2/authorize';

  /// Helper getter to construct the full Token URL
  static String get tokenUrl => '$loginUrl/services/oauth2/token';

  /// API Endpoint for location data
  static String get locationApiEndpoint =>
      dotenv.env['SALESFORCE_LOCATION_ENDPOINT'] ?? '/services/apexrest/execLocations/';

  // ============================================
  // TRACKING CONFIGURATION
  // ============================================

  /// How often to capture GPS location (in minutes)
  static int get locationIntervalMinutes =>
      int.tryParse(dotenv.env['LOCATION_INTERVAL_MINUTES'] ?? '1') ?? 1;

  /// How often to sync with Salesforce (in minutes)
  static int get syncIntervalMinutes =>
      int.tryParse(dotenv.env['SYNC_INTERVAL_MINUTES'] ?? '5') ?? 5;

  /// Minimum distance (meters) to record a new location
  static double get minimumDistanceMeters =>
      double.tryParse(dotenv.env['MINIMUM_DISTANCE_METERS'] ?? '10.0') ?? 10.0;

  /// Maximum records to sync in a single batch
  static int get syncBatchSize =>
      int.tryParse(dotenv.env['SYNC_BATCH_SIZE'] ?? '50') ?? 50;

  /// Days to keep synced records before cleanup
  static int get retentionDays =>
      int.tryParse(dotenv.env['RETENTION_DAYS'] ?? '7') ?? 7;

  /// Maximum retry attempts before giving up
  static int get maxRetries =>
      int.tryParse(dotenv.env['MAX_RETRIES'] ?? '5') ?? 5;

  // ============================================
  // VALIDATION
  // ============================================

  /// Check if all required credentials are configured
  static bool get isConfigured {
    final id = dotenv.env['SALESFORCE_CLIENT_ID'];
    final secret = dotenv.env['SALESFORCE_CLIENT_SECRET'];
    return id != null &&
        id.isNotEmpty &&
        id != 'YOUR_CONSUMER_KEY_HERE' &&
        secret != null &&
        secret.isNotEmpty &&
        secret != 'YOUR_CONSUMER_SECRET_HERE';
  }

  /// Validate configuration and return list of missing fields
  static List<String> validateConfig() {
    final missing = <String>[];

    if (dotenv.env['SALESFORCE_CLIENT_ID'] == null ||
        dotenv.env['SALESFORCE_CLIENT_ID']!.isEmpty ||
        dotenv.env['SALESFORCE_CLIENT_ID'] == 'YOUR_CONSUMER_KEY_HERE') {
      missing.add('SALESFORCE_CLIENT_ID');
    }

    if (dotenv.env['SALESFORCE_CLIENT_SECRET'] == null ||
        dotenv.env['SALESFORCE_CLIENT_SECRET']!.isEmpty ||
        dotenv.env['SALESFORCE_CLIENT_SECRET'] == 'YOUR_CONSUMER_SECRET_HERE') {
      missing.add('SALESFORCE_CLIENT_SECRET');
    }

    return missing;
  }

  /// Helper to throw clear error for missing required config
  static String _throwMissing(String key) {
    throw Exception(
      'Missing required environment variable: $key\n'
      'Please check your .env file. See .env.example for reference.',
    );
  }
}
