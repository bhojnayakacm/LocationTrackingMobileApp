import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Battery Optimization Helper
///
/// Provides methods to request battery optimization exemption
/// and open battery settings on Android devices.
///
/// This is CRITICAL for keeping the app alive in the background.
class BatteryOptimizationHelper {
  static const MethodChannel _channel =
      MethodChannel('com.exectracker/battery_optimization');

  /// Request exemption from battery optimization
  /// This shows a system dialog asking the user to allow the app
  /// to run unrestricted in the background.
  static Future<void> requestExemption() async {
    try {
      final isDisabled = await isBatteryOptimizationDisabled();
      if (!isDisabled) {
        await _channel.invokeMethod('requestBatteryOptimizationExemption');
        debugPrint('BatteryOptimization: Requested exemption');
      } else {
        debugPrint('BatteryOptimization: Already exempt');
      }
    } catch (e) {
      debugPrint('BatteryOptimization: Request failed: $e');
    }
  }

  /// Check if battery optimization is disabled for this app
  static Future<bool> isBatteryOptimizationDisabled() async {
    try {
      final result =
          await _channel.invokeMethod<bool>('isBatteryOptimizationDisabled');
      return result ?? false;
    } catch (e) {
      debugPrint('BatteryOptimization: Check failed: $e');
      return false;
    }
  }

  /// Open battery settings for manual configuration
  static Future<void> openSettings() async {
    try {
      await _channel.invokeMethod('openBatterySettings');
      debugPrint('BatteryOptimization: Opened settings');
    } catch (e) {
      debugPrint('BatteryOptimization: Failed to open settings: $e');
    }
  }
}
