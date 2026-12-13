import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/voice/voice_state_models.dart';
import '../data/companion_repository.dart';
import '../domain/companion_state.dart';
import '../presentation/controllers/companion_controller.dart';

enum ActiveAudioRoute { phone, robot }

class AudioRouteResolution {
  final ActiveAudioRoute route;
  final String? fallbackNotice;
  final String? failureReason;

  const AudioRouteResolution({
    required this.route,
    this.fallbackNotice,
    this.failureReason,
  });

  bool get isValid => failureReason == null;
}

final voiceLinkAudioRouterProvider = Provider<VoiceLinkAudioRouter>((ref) {
  final router = VoiceLinkAudioRouter(ref);
  ref.onDispose(router.dispose);
  return router;
});

/// Routes microphone input and TTS speaker output between Phone and Robot
/// according to user preferences, connection state, and half-duplex safety.
class VoiceLinkAudioRouter {
  final Ref _ref;
  StreamSubscription<Map<Object?, Object?>>? _vlSub;
  int _activeMicSessionId = 0;
  int _activeSpkSessionId = 0;
  Completer<void>? _spkDoneCompleter;

  void Function(int durationMs, double rms, bool speechDetected)? onRobotMicProgress;
  void Function(String wavPath, int durationMs, int fileSizeBytes)? onRobotMicCompleted;
  void Function(int sessionId)? onRobotSpkAckStart;
  void Function(int sessionId)? onRobotSpkAckDone;

  VoiceLinkAudioRouter(this._ref);

  void _ensureSubscribed() {
    if (_vlSub != null) return;
    try {
      final repo = _ref.read(companionRepositoryProvider);
      _vlSub = repo.watchVoiceLinkEvents().listen(
        _handleEvent,
        onError: (_) {},
      );
    } catch (_) {}
  }

  CompanionRepository get _repo => _ref.read(companionRepositoryProvider);

  bool get _isUnmockedFlutterTest =>
      Platform.environment.containsKey('FLUTTER_TEST') &&
      _repo is NativeCompanionRepository;

  CompanionState get _companion => _ref.read(companionControllerProvider);

  AudioRouteResolution resolveInputRoute() {
    if (_isUnmockedFlutterTest) {
      return const AudioRouteResolution(route: ActiveAudioRoute.phone);
    }
    final st = _companion;
    final pref = st.voiceLink.micSource;
    final robotReady =
        st.voiceLink.enabled && st.isConnected && st.voiceLink.audioWifiConnected;

    switch (pref) {
      case AudioRoutePreference.phone:
        return const AudioRouteResolution(route: ActiveAudioRoute.phone);
      case AudioRoutePreference.robot:
        if (!robotReady) {
          return const AudioRouteResolution(
            route: ActiveAudioRoute.robot,
            failureReason:
                'Robot microphone selected, but VoiceLink Wi-Fi audio is not connected.',
          );
        }
        if (st.voiceLink.micMuted) {
          return const AudioRouteResolution(
            route: ActiveAudioRoute.robot,
            failureReason: 'Robot microphone is muted.',
          );
        }
        return const AudioRouteResolution(route: ActiveAudioRoute.robot);
      case AudioRoutePreference.auto:
        if (robotReady && !st.voiceLink.micMuted) {
          return const AudioRouteResolution(route: ActiveAudioRoute.robot);
        }
        return const AudioRouteResolution(route: ActiveAudioRoute.phone);
    }
  }

  AudioRouteResolution resolveOutputRoute({bool? allowFallbackOverride}) {
    if (_isUnmockedFlutterTest) {
      return const AudioRouteResolution(route: ActiveAudioRoute.phone);
    }
    final st = _companion;
    final pref = st.voiceLink.speakerSource;
    final robotReady =
        st.voiceLink.enabled && st.isConnected && st.voiceLink.audioWifiConnected;
    final allowFallback = allowFallbackOverride ?? st.voiceLink.autoFallback;

    switch (pref) {
      case AudioRoutePreference.phone:
        return const AudioRouteResolution(route: ActiveAudioRoute.phone);
      case AudioRoutePreference.robot:
        if (robotReady && !st.voiceLink.spkMuted) {
          return const AudioRouteResolution(route: ActiveAudioRoute.robot);
        }
        if (allowFallback) {
          return const AudioRouteResolution(
            route: ActiveAudioRoute.phone,
            fallbackNotice:
                'Robot speaker unavailable; fell back to phone speaker.',
          );
        }
        return AudioRouteResolution(
          route: ActiveAudioRoute.robot,
          failureReason: st.voiceLink.spkMuted
              ? 'Robot speaker is muted.'
              : 'Robot speaker selected, but VoiceLink Wi-Fi audio is not connected.',
        );
      case AudioRoutePreference.auto:
        if (robotReady && !st.voiceLink.spkMuted) {
          return const AudioRouteResolution(route: ActiveAudioRoute.robot);
        }
        return const AudioRouteResolution(route: ActiveAudioRoute.phone);
    }
  }

  Future<bool> startRobotMic() async {
    _ensureSubscribed();
    final sid = DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF;
    _activeMicSessionId = sid;
    return _repo.startRobotMicSession(sid);
  }

  Future<AudioRecordingResult?> stopRobotMic() async {
    final sid = _activeMicSessionId;
    _activeMicSessionId = 0;
    if (sid == 0) return null;
    final wavPath = await _repo.stopRobotMicSession(sid);
    if (wavPath == null || wavPath.isEmpty) return null;
    int fileSize = 0;
    int durationMs = 0;
    try {
      final f = File(wavPath);
      if (f.existsSync()) {
        fileSize = f.lengthSync();
        if (fileSize > 44) {
          durationMs = ((fileSize - 44) * 1000) ~/ (16000 * 2);
        }
      }
    } catch (_) {}
    return AudioRecordingResult(
      filePath: wavPath,
      durationMs: durationMs,
      fileSizeBytes: fileSize,
      sampleRate: 16000,
      channels: 1,
      format: 'wav',
    );
  }

  Future<void> cancelRobotAudio() async {
    final sid = _activeMicSessionId != 0 ? _activeMicSessionId : _activeSpkSessionId;
    _activeMicSessionId = 0;
    _activeSpkSessionId = 0;
    if (_spkDoneCompleter != null && !_spkDoneCompleter!.isCompleted) {
      _spkDoneCompleter!.complete();
    }
    await _repo.cancelRobotAudio(sessionId: sid);
  }

  Future<bool> sendRobotSpeakerPcm(Uint8List pcmBytes, int sampleRate) async {
    if (pcmBytes.isEmpty) return true;
    _ensureSubscribed();
    final sid = DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF;
    _activeSpkSessionId = sid;
    final completer = Completer<void>();
    _spkDoneCompleter = completer;

    final ok = await _repo.sendRobotSpeakerPcm(
      sid,
      pcmBytes,
      sampleRate: sampleRate,
    );
    if (!ok) {
      if (!completer.isCompleted) completer.complete();
      return false;
    }

    final expectedMs =
        ((pcmBytes.length / 2) / (sampleRate > 0 ? sampleRate : 16000) * 1000)
            .round() +
        4000;
    await completer.future.timeout(
      Duration(milliseconds: expectedMs.clamp(4000, 45000)),
      onTimeout: () {},
    );
    // Half-duplex acoustic decay guard before mic can re-arm
    await Future<void>.delayed(const Duration(milliseconds: 250));
    return true;
  }

  void _handleEvent(Map<Object?, Object?> event) {
    final type = event['type'] as String?;
    final sid = (event['sessionId'] as num?)?.toInt() ?? 0;
    switch (type) {
      case 'vlMicProgress':
        if (sid == _activeMicSessionId) {
          final dur = (event['durationMs'] as num?)?.toInt() ?? 0;
          final rms = (event['rms'] as num?)?.toDouble() ?? 0.0;
          final speech = (event['speechDetected'] as bool?) ?? false;
          onRobotMicProgress?.invokeCompat(dur, rms, speech);
        }
        break;
      case 'vlMicCompleted':
        final path = event['filePath'] as String? ?? '';
        final dur = (event['durationMs'] as num?)?.toInt() ?? 0;
        final size = (event['fileSizeBytes'] as num?)?.toInt() ?? 0;
        onRobotMicCompleted?.call(path, dur, size);
        break;
      case 'vlSpkAckStart':
        if (sid == _activeSpkSessionId || _activeSpkSessionId != 0) {
          onRobotSpkAckStart?.call(sid);
        }
        break;
      case 'vlSpkAckDone':
        if (sid == _activeSpkSessionId || _activeSpkSessionId != 0) {
          onRobotSpkAckDone?.call(sid);
          if (_spkDoneCompleter != null && !_spkDoneCompleter!.isCompleted) {
            _spkDoneCompleter!.complete();
          }
        }
        break;
    }
  }

  void dispose() {
    _vlSub?.cancel();
    _vlSub = null;
  }
}

extension _NullableProgressCall on void Function(int, double, bool)? {
  void invokeCompat(int dur, double rms, bool speech) {
    final fn = this;
    if (fn != null) fn(dur, rms, speech);
  }
}
