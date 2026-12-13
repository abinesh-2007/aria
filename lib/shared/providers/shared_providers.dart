import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/logging/app_logger.dart';
import '../models/user_profile.dart';

/// Provider holding the active companion user profile with local JSON persistence.
final currentUserProvider = NotifierProvider<CurrentUserNotifier, UserProfile?>(
  () {
    return CurrentUserNotifier();
  },
);

class CurrentUserNotifier extends Notifier<UserProfile?> {
  static const String _tag = 'CurrentUser';
  bool _hasLoadedFromDisk = false;

  @override
  UserProfile? build() {
    if (!_hasLoadedFromDisk) {
      _hasLoadedFromDisk = true;
      unawaited(_loadPersistedProfile());
    }
    return null;
  }

  void updateProfile(UserProfile? profile) {
    state = profile;
    unawaited(_persistProfile(profile));
  }

  File? _resolveStorageFile() {
    try {
      if (!Platform.isAndroid ||
          Platform.environment.containsKey('FLUTTER_TEST')) {
        return null;
      }
      final dir = Directory(
        '/data/user/0/com.aicompanion.app.ai_companion/files/settings',
      );
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      return File('${dir.path}/user_profile.json');
    } catch (e) {
      AppLogger.w('User profile persistence unavailable: $e', tag: _tag);
      return null;
    }
  }

  Future<void> _loadPersistedProfile() async {
    final file = _resolveStorageFile();
    if (file == null) return;
    try {
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && ref.mounted && state == null) {
        state = UserProfile.fromJson(decoded);
      }
    } catch (e) {
      AppLogger.w('Failed to load saved user profile: $e', tag: _tag);
    }
  }

  Future<void> _persistProfile(UserProfile? profile) async {
    final file = _resolveStorageFile();
    if (file == null) return;
    try {
      if (profile == null) {
        if (await file.exists()) {
          await file.delete();
        }
        return;
      }
      await file.writeAsString(jsonEncode(profile.toJson()));
    } catch (e) {
      AppLogger.w('Failed to persist user profile: $e', tag: _tag);
    }
  }
}
