import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;
import '../config/salesforce_config.dart';

/// Salesforce OAuth 2.0 Authentication Service
///
/// Handles the complete OAuth flow:
/// 1. Redirect to Salesforce login
/// 2. Handle callback with auth code
/// 3. Exchange code for access/refresh tokens
/// 4. Secure token storage
/// 5. Token refresh when expired
class AuthService {
  static final AuthService instance = AuthService._init();
  AuthService._init();

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  // ============================================
  // SALESFORCE CONNECTED APP CONFIGURATION
  // ============================================
  // Configuration loaded from lib/config/salesforce_config.dart

  static final String clientId = SalesforceConfig.clientId;
  static final String clientSecret = SalesforceConfig.clientSecret;
  static final String redirectUri = SalesforceConfig.redirectUri;
  static final String loginUrl = SalesforceConfig.loginUrl;

  // Storage keys
  static const String _keyAccessToken = 'sf_access_token';
  static const String _keyRefreshToken = 'sf_refresh_token';
  static const String _keyInstanceUrl = 'sf_instance_url';
  static const String _keyUserId = 'sf_user_id';
  static const String _keyUserName = 'sf_user_name';
  static const String _keyTokenExpiry = 'sf_token_expiry';

  // ============================================
  // Authentication State
  // ============================================

  String? _accessToken;
  String? _refreshToken;
  String? _instanceUrl;
  String? _userId;
  String? _userName;
  DateTime? _tokenExpiry;

  /// Check if user is authenticated
  bool get isAuthenticated => _accessToken != null && _instanceUrl != null;

  /// Get current access token
  String? get accessToken => _accessToken;

  /// Get Salesforce instance URL
  String? get instanceUrl => _instanceUrl;

  /// Get logged-in user's Salesforce ID (for executiveId mapping)
  String? get userId => _userId;

  /// Get logged-in user's name
  String? get userName => _userName;

  // ============================================
  // OAuth 2.0 Flow
  // ============================================

  /// Initiate Salesforce OAuth login
  Future<bool> login() async {
    try {
      // Build authorization URL
      final authUrl = Uri.parse('$loginUrl/services/oauth2/authorize').replace(
        queryParameters: {
          'response_type': 'code',
          'client_id': clientId,
          'redirect_uri': redirectUri,
          'scope': 'api refresh_token',
          'prompt': 'login consent',
        },
      );

      debugPrint('AuthService: Opening OAuth URL: $authUrl');

      // Open browser for authentication
      final result = await FlutterWebAuth2.authenticate(
        url: authUrl.toString(),
        callbackUrlScheme: 'exectracker',
        options: const FlutterWebAuth2Options(
          preferEphemeral: true,
          timeout: 120, // 2 minute timeout
        ),
      );

      debugPrint('AuthService: Received callback: $result');

      // Extract authorization code from callback URL
      final uri = Uri.parse(result);
      final code = uri.queryParameters['code'];

      if (code == null) {
        final error = uri.queryParameters['error'];
        debugPrint('AuthService: OAuth error: $error');
        return false;
      }

      // Exchange code for tokens
      return await _exchangeCodeForTokens(code);
    } catch (e) {
      debugPrint('AuthService: Login failed: $e');
      return false;
    }
  }

  /// Exchange authorization code for access/refresh tokens
  Future<bool> _exchangeCodeForTokens(String code) async {
    try {
      final response = await http.post(
        Uri.parse('$loginUrl/services/oauth2/token'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'grant_type': 'authorization_code',
          'client_id': clientId,
          'client_secret': clientSecret,
          'redirect_uri': redirectUri,
          'code': code,
        },
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        await _saveTokens(data);
        await _fetchUserInfo();
        return true;
      } else {
        debugPrint('AuthService: Token exchange failed: ${response.body}');
        return false;
      }
    } catch (e) {
      debugPrint('AuthService: Token exchange error: $e');
      return false;
    }
  }

  /// Refresh the access token using refresh token
  Future<bool> refreshAccessToken() async {
    if (_refreshToken == null) {
      debugPrint('AuthService: No refresh token available');
      return false;
    }

    try {
      final response = await http.post(
        Uri.parse('$loginUrl/services/oauth2/token'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'grant_type': 'refresh_token',
          'client_id': clientId,
          'client_secret': clientSecret,
          'refresh_token': _refreshToken,
        },
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        await _saveTokens(data);
        debugPrint('AuthService: Token refreshed successfully');
        return true;
      } else {
        debugPrint('AuthService: Token refresh failed: ${response.body}');
        return false;
      }
    } catch (e) {
      debugPrint('AuthService: Token refresh error: $e');
      return false;
    }
  }

  /// Fetch user info after successful authentication
  Future<void> _fetchUserInfo() async {
    if (_accessToken == null || _instanceUrl == null) return;

    try {
      final response = await http.get(
        Uri.parse('$_instanceUrl/services/oauth2/userinfo'),
        headers: {'Authorization': 'Bearer $_accessToken'},
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        _userId = data['user_id'];
        _userName = data['name'] ?? data['preferred_username'];

        await _secureStorage.write(key: _keyUserId, value: _userId);
        await _secureStorage.write(key: _keyUserName, value: _userName);

        debugPrint('AuthService: User info loaded - ID: $_userId, Name: $_userName');
      }
    } catch (e) {
      debugPrint('AuthService: Failed to fetch user info: $e');
    }
  }

  // ============================================
  // Token Storage & Management
  // ============================================

  /// Save tokens to secure storage
  Future<void> _saveTokens(Map<String, dynamic> data) async {
    _accessToken = data['access_token'];
    _refreshToken = data['refresh_token'] ?? _refreshToken;
    _instanceUrl = data['instance_url'];

    // Calculate token expiry (Salesforce tokens typically expire in 2 hours)
    final issuedAt = data['issued_at'];
    if (issuedAt != null) {
      final issuedAtMs = int.tryParse(issuedAt.toString()) ?? 0;
      _tokenExpiry = DateTime.fromMillisecondsSinceEpoch(issuedAtMs)
          .add(const Duration(hours: 2));
    } else {
      _tokenExpiry = DateTime.now().add(const Duration(hours: 2));
    }

    // Persist to secure storage
    await _secureStorage.write(key: _keyAccessToken, value: _accessToken);
    if (_refreshToken != null) {
      await _secureStorage.write(key: _keyRefreshToken, value: _refreshToken);
    }
    await _secureStorage.write(key: _keyInstanceUrl, value: _instanceUrl);
    await _secureStorage.write(
      key: _keyTokenExpiry,
      value: _tokenExpiry?.toIso8601String(),
    );

    debugPrint('AuthService: Tokens saved successfully');
  }

  /// Load tokens from secure storage (call on app start)
  Future<bool> loadStoredTokens() async {
    try {
      _accessToken = await _secureStorage.read(key: _keyAccessToken);
      _refreshToken = await _secureStorage.read(key: _keyRefreshToken);
      _instanceUrl = await _secureStorage.read(key: _keyInstanceUrl);
      _userId = await _secureStorage.read(key: _keyUserId);
      _userName = await _secureStorage.read(key: _keyUserName);

      final expiryStr = await _secureStorage.read(key: _keyTokenExpiry);
      if (expiryStr != null) {
        _tokenExpiry = DateTime.tryParse(expiryStr);
      }

      if (_accessToken != null && _instanceUrl != null) {
        // Check if token is expired
        if (_tokenExpiry != null && DateTime.now().isAfter(_tokenExpiry!)) {
          debugPrint('AuthService: Token expired, refreshing...');
          return await refreshAccessToken();
        }
        debugPrint('AuthService: Loaded stored tokens successfully');
        return true;
      }

      return false;
    } catch (e) {
      debugPrint('AuthService: Failed to load tokens: $e');
      return false;
    }
  }

  /// Get a valid access token (refreshes if needed)
  Future<String?> getValidAccessToken() async {
    if (_tokenExpiry != null &&
        DateTime.now().isAfter(_tokenExpiry!.subtract(const Duration(minutes: 5)))) {
      // Refresh if expiring within 5 minutes
      final refreshed = await refreshAccessToken();
      if (!refreshed) {
        return null;
      }
    }
    return _accessToken;
  }

  /// Logout - clear all stored credentials
  Future<void> logout() async {
    // Revoke token on Salesforce (optional but recommended)
    if (_accessToken != null) {
      try {
        await http.post(
          Uri.parse('$loginUrl/services/oauth2/revoke'),
          headers: {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {'token': _accessToken},
        );
      } catch (e) {
        debugPrint('AuthService: Token revocation failed: $e');
      }
    }

    // Clear local storage
    await _secureStorage.deleteAll();

    // Clear memory
    _accessToken = null;
    _refreshToken = null;
    _instanceUrl = null;
    _userId = null;
    _userName = null;
    _tokenExpiry = null;

    debugPrint('AuthService: Logged out successfully');
  }
}
