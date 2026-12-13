import 'dart:io';

/// Platform utility helper for Android-first companion runtime detection.
class PlatformInfo {
  PlatformInfo._();

  static bool get isAndroid => Platform.isAndroid;
  static bool get isWindows => Platform.isWindows;
  static bool get isIOS => Platform.isIOS;
}
