import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'voice_state_models.dart';

/// Service responsible for managing runtime microphone permissions.
class AudioPermissionService {
  static const MethodChannel _defaultChannel = MethodChannel(
    'com.aicompanion.app/audio_foundation',
  );

  final MethodChannel _channel;

  AudioPermissionService({MethodChannel? channel})
    : _channel = channel ?? _defaultChannel;

  /// Checks the current microphone permission state without requesting it.
  Future<AudioPermissionStatus> checkPermission() async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'checkPermission',
      );
      final statusStr = res?['status'] as String?;
      return AudioPermissionStatus.fromString(statusStr);
    } catch (_) {
      return AudioPermissionStatus.denied;
    }
  }

  /// Requests runtime microphone access from the user.
  Future<AudioPermissionStatus> requestPermission() async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'requestPermission',
      );
      final statusStr = res?['status'] as String?;
      return AudioPermissionStatus.fromString(statusStr);
    } catch (_) {
      return AudioPermissionStatus.denied;
    }
  }
}

final audioPermissionServiceProvider = Provider<AudioPermissionService>((ref) {
  return AudioPermissionService();
});
