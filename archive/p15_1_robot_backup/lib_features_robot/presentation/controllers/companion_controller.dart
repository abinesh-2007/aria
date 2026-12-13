import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/companion_repository.dart';
import '../../domain/companion_state.dart';

final companionRepositoryProvider = Provider<CompanionRepository>((ref) {
  return NativeCompanionRepository();
});

final companionControllerProvider =
    NotifierProvider<CompanionController, CompanionState>(() {
  return CompanionController();
});

class CompanionController extends Notifier<CompanionState> {
  StreamSubscription<CompanionState>? _subscription;
  bool _initialized = false;

  CompanionRepository get _repo => ref.read(companionRepositoryProvider);

  @override
  CompanionState build() {
    ref.onDispose(() {
      _subscription?.cancel();
      _subscription = null;
    });

    if (!_initialized) {
      _initialized = true;
      Future.microtask(_init);
    }

    return const CompanionState();
  }

  Future<void> _init() async {
    _subscription?.cancel();
    _subscription = _repo.watchState().listen(
      (nextState) {
        if (!ref.mounted) return;
        state = nextState;
      },
      onError: (Object error) {
        if (!ref.mounted) return;
        state = state.copyWith(
          connectionState: CompanionConnectionState.error,
          errorMessage: error.toString(),
        );
      },
    );
    await refreshState();
  }

  Future<void> refreshState() async {
    try {
      final fetched = await _repo.getState();
      if (!ref.mounted) return;
      state = fetched;
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        connectionState: CompanionConnectionState.error,
        errorMessage: 'Failed to read companion state: $e',
      );
    }
  }

  Future<bool> requestBluetoothPermissions() async {
    final granted = await _repo.requestBluetoothPermissions();
    await refreshState();
    return granted;
  }

  Future<void> openBluetoothSettings() async {
    await _repo.openBluetoothSettings();
  }

  Future<void> openNotificationAccessSettings() async {
    await _repo.openNotificationAccessSettings();
  }

  Future<void> openAppInfoSettings() async {
    await _repo.openAppInfoSettings();
  }

  Future<void> startScan() async {
    if (!state.hasBluetoothPermissions) {
      final granted = await requestBluetoothPermissions();
      if (!granted) {
        state = state.copyWith(
          connectionState: CompanionConnectionState.error,
          errorMessage: 'Bluetooth permission is required to scan for ARIA-Orbit',
        );
        return;
      }
    }
    if (!state.bluetoothEnabled) {
      state = state.copyWith(
        connectionState: CompanionConnectionState.error,
        errorMessage: 'Please enable Bluetooth to scan for ARIA-Orbit',
      );
      return;
    }
    await _repo.startScan();
  }

  Future<void> stopScan() async {
    await _repo.stopScan();
  }

  Future<void> connect(String address, {String? name}) async {
    if (!state.hasBluetoothPermissions) {
      final granted = await requestBluetoothPermissions();
      if (!granted) return;
    }
    await _repo.connect(address, name: name);
  }

  Future<void> disconnect() async {
    await _repo.disconnect();
  }

  Future<void> setAutoReconnect(bool enabled) async {
    state = state.copyWith(autoReconnect: enabled);
    await _repo.setAutoReconnect(enabled);
  }

  Future<void> setBatterySyncEnabled(bool enabled) async {
    state = state.copyWith(batterySyncEnabled: enabled);
    await _repo.setBatterySyncEnabled(enabled);
  }

  Future<void> setMusicSyncEnabled(bool enabled) async {
    state = state.copyWith(musicSyncEnabled: enabled);
    await _repo.setMusicSyncEnabled(enabled);
  }

  Future<void> setDisplayMode(CompanionDisplayMode mode) async {
    state = state.copyWith(displayMode: mode);
    await _repo.setDisplayMode(mode);
  }

  Future<bool> sendExpression(String expression) async {
    state = state.copyWith(currentExpression: expression.toLowerCase());
    return _repo.sendExpression(expression);
  }

  Future<bool> sendExpressionWithIntensity(String expression, int intensity) async {
    state = state.copyWith(
      currentExpression: expression.toLowerCase(),
      expressionIntensity: intensity,
    );
    return _repo.sendExpressionWithIntensity(expression, intensity);
  }

  Future<bool> setTheme(String themeId) async {
    state = state.copyWith(themeId: themeId);
    return _repo.setTheme(themeId);
  }

  Future<bool> setConcept(String conceptId) async {
    state = state.copyWith(conceptId: conceptId);
    return _repo.setConcept(conceptId);
  }

  Future<bool> playSequence(String sequenceId) async {
    return _repo.playSequence(sequenceId);
  }

  Future<bool> setActivity(String activityId) async {
    return _repo.setActivity(activityId);
  }

  Future<bool> setGaze(int gx, int gy) async {
    return _repo.setGaze(gx, gy);
  }

  Future<bool> setHaloIntensity(int pct) async {
    state = state.copyWith(haloIntensity: pct);
    return _repo.setHaloIntensity(pct);
  }

  Future<bool> setBrightness(int pct) async {
    state = state.copyWith(brightnessPct: pct);
    return _repo.setBrightness(pct);
  }

  Future<bool> setReducedMotion(bool enabled) async {
    state = state.copyWith(reducedMotion: enabled);
    return _repo.setReducedMotion(enabled);
  }

  Future<bool> sendAmplitude(int pct) async {
    return _repo.sendAmplitude(pct);
  }

  Future<bool> runDemo(String cmd) async {
    return _repo.runDemo(cmd);
  }

  Future<void> setVoiceLinkEnabled(bool enabled) async {
    await _repo.setVoiceLinkEnabled(enabled);
    await refreshState();
  }

  Future<void> setMicSource(AudioRoutePreference source) async {
    await _repo.setMicSource(source);
    await refreshState();
  }

  Future<void> setSpeakerSource(AudioRoutePreference source) async {
    await _repo.setSpeakerSource(source);
    await refreshState();
  }

  Future<void> setAutoFallback(bool enabled) async {
    await _repo.setAutoFallback(enabled);
    await refreshState();
  }

  Future<bool> configureRobotWifi(String ssid, String password) =>
      _repo.configureRobotWifi(ssid, password);

  Future<bool> startRobotSoftAp() => _repo.startRobotSoftAp();

  Future<bool> connectRobotDirectWifi() => _repo.connectRobotDirectWifi();

  Future<void> disconnectRobotDirectWifi() => _repo.disconnectRobotDirectWifi();

  Future<void> setWifiConnectionMethod(String method) =>
      _repo.setWifiConnectionMethod(method);

  Future<bool> requestDiagStats() => _repo.requestDiagStats();

  Future<bool> runTftDiagnostic(String mode) => _repo.runTftDiagnostic(mode);

  Future<bool> stopRobotMicTest() => _repo.stopRobotMicTest();

  Future<void> openWifiSettings() => _repo.openWifiSettings();

  Future<bool> connectAudioWifi({String? ip, int? port}) =>
      _repo.connectAudioWifi(ip: ip, port: port);

  Future<void> disconnectAudioWifi() => _repo.disconnectAudioWifi();

  Future<bool> requestVoiceLinkStatus() => _repo.requestVoiceLinkStatus();

  Future<bool> setRobotVolume(int pct) => _repo.setRobotVolume(pct);

  Future<bool> setRobotMicMuted(bool muted) => _repo.setRobotMicMuted(muted);

  Future<bool> setRobotSpkMuted(bool muted) => _repo.setRobotSpkMuted(muted);

  Future<bool> testRobotMic() => _repo.testRobotMic();

  Future<bool> testRobotSpeaker() => _repo.testRobotSpeaker();

  Future<bool> pingRobotAudio() => _repo.pingRobotAudio();

  Future<bool> cancelRobotAudio({int sessionId = 0}) =>
      _repo.cancelRobotAudio(sessionId: sessionId);
}
