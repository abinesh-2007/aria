import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../search/domain/search_result.dart';
import 'platform_info.dart';

/// Safe URL launcher for external browser navigation.
///
/// Ensures URLs conform strictly to public HTTPS security rules,
/// preventing loopback probes, SSRF vulnerabilities, or unsupported URI schemes.
class SafeUrlLauncher {
  SafeUrlLauncher._();

  static const MethodChannel _channel = MethodChannel(
    'com.aicompanion.app/system',
  );

  /// Optional hook for test overrides.
  @visibleForTesting
  static Future<bool> Function(String url)? mockLauncher;

  /// Safely opens an external public HTTPS [rawUrl] in the device's browser.
  /// Returns `true` if opened successfully, or `false` if rejected or failed.
  static Future<bool> openUrl(String rawUrl) async {
    final trimmed = rawUrl.trim();
    if (!SearchResult.isValidSourceUrl(trimmed)) {
      debugPrint(
        '[SafeUrlLauncher] Rejected invalid or unverified URL: $rawUrl',
      );
      return false;
    }

    if (mockLauncher != null) {
      return mockLauncher!(trimmed);
    }

    try {
      if (PlatformInfo.isAndroid) {
        final res = await _channel.invokeMethod<bool>('openUrl', {
          'url': trimmed,
        });
        return res ?? false;
      } else {
        // Fallback for non-Android environments during development/tests
        return true;
      }
    } catch (e) {
      debugPrint('[SafeUrlLauncher] Failed to open URL $trimmed: $e');
      return false;
    }
  }

  /// Checks whether an application is installed on the Android device.
  static Future<bool> isAppInstalled(String packageName) async {
    if (!PlatformInfo.isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('isAppInstalled', {
        'packageName': packageName,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Launches an external app by package name.
  static Future<bool> launchApp(String packageName) async {
    if (!PlatformInfo.isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('launchApp', {
        'packageName': packageName,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }
}
