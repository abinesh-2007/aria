import 'dart:typed_data';
import '../domain/companion_state.dart';
import 'companion_platform_service.dart';

/// Repository abstracting native companion platform operations for clean testing.
abstract class CompanionRepository {
  Stream<CompanionState> watchState();
  Future<CompanionState> getState();
  Future<bool> requestBluetoothPermissions();
  Future<void> openBluetoothSettings();
  Future<void> openNotificationAccessSettings();
  Future<void> openAppInfoSettings();
  Future<bool> startScan();
  Future<void> stopScan();
  Future<void> connect(String address, {String? name});
  Future<void> disconnect();
  Future<void> setAutoReconnect(bool enabled);
  Future<void> setBatterySyncEnabled(bool enabled);
  Future<void> setMusicSyncEnabled(bool enabled);
  Future<bool> setDisplayMode(CompanionDisplayMode mode);
  Future<bool> sendExpression(String expression);
  Future<bool> autoConnectIfSaved();

  // BLE V3 SENTIENT extensions (default no-op for existing test fakes)
  Future<bool> sendExpressionWithIntensity(String expression, int intensity) async =>
      sendExpression(expression);
  Future<bool> setTheme(String themeId) async => false;
  Future<bool> setConcept(String conceptId) async => false;
  Future<bool> playSequence(String sequenceId) async => false;
  Future<bool> setActivity(String activityId) async => false;
  Future<bool> setGaze(int gx, int gy) async => false;
  Future<bool> setHaloIntensity(int pct) async => false;
  Future<bool> setBrightness(int pct) async => false;
  Future<bool> setReducedMotion(bool enabled) async => false;
  Future<bool> sendAmplitude(int pct) async => false;
  Future<bool> runDemo(String cmd) async => false;

  // VoiceLink P14 extensions
  Stream<Map<Object?, Object?>> watchVoiceLinkEvents() => const Stream.empty();
  Future<void> setVoiceLinkEnabled(bool enabled) async {}
  Future<void> setMicSource(AudioRoutePreference source) async {}
  Future<void> setSpeakerSource(AudioRoutePreference source) async {}
  Future<void> setAutoFallback(bool enabled) async {}
  Future<bool> configureRobotWifi(String ssid, String password) async => false;
  Future<bool> startRobotSoftAp() async => false;
  Future<bool> connectAudioWifi({String? ip, int? port}) async => false;
  Future<void> disconnectAudioWifi() async {}
  Future<bool> requestVoiceLinkStatus() async => false;
  Future<bool> startRobotMicSession(int sessionId) async => false;
  Future<String?> stopRobotMicSession(int sessionId) async => null;
  Future<bool> cancelRobotAudio({int sessionId = 0}) async => true;
  Future<bool> sendRobotSpeakerPcm(
    int sessionId,
    Uint8List pcmBytes, {
    int sampleRate = 16000,
  }) async =>
      false;
  Future<bool> sendRobotSpeakerWav(int sessionId, String filePath) async =>
      false;
  Future<bool> setRobotVolume(int pct) async => false;
  Future<bool> setRobotMicMuted(bool muted) async => false;
  Future<bool> setRobotSpkMuted(bool muted) async => false;
  Future<bool> testRobotMic() async => false;
  Future<bool> testRobotSpeaker() async => false;
  Future<bool> pingRobotAudio() async => false;
  Future<bool> connectRobotDirectWifi() async => false;
  Future<void> disconnectRobotDirectWifi() async {}
  Future<void> setWifiConnectionMethod(String method) async {}
  Future<bool> requestDiagStats() async => false;
  Future<bool> runTftDiagnostic(String mode) async => false;
  Future<bool> stopRobotMicTest() async => false;
  Future<void> openWifiSettings() async {}
}

class NativeCompanionRepository implements CompanionRepository {
  final CompanionPlatformService _service;

  NativeCompanionRepository({CompanionPlatformService? service})
      : _service = service ?? CompanionPlatformService();

  @override
  Stream<CompanionState> watchState() => _service.stateStream();

  @override
  Future<CompanionState> getState() => _service.getState();

  @override
  Future<bool> requestBluetoothPermissions() =>
      _service.requestBluetoothPermissions();

  @override
  Future<void> openBluetoothSettings() => _service.openBluetoothSettings();

  @override
  Future<void> openNotificationAccessSettings() =>
      _service.openNotificationAccessSettings();

  @override
  Future<void> openAppInfoSettings() => _service.openAppInfoSettings();

  @override
  Future<bool> startScan() => _service.startScan();

  @override
  Future<void> stopScan() => _service.stopScan();

  @override
  Future<void> connect(String address, {String? name}) =>
      _service.connect(address, name: name);

  @override
  Future<void> disconnect() => _service.disconnect();

  @override
  Future<void> setAutoReconnect(bool enabled) =>
      _service.setAutoReconnect(enabled);

  @override
  Future<void> setBatterySyncEnabled(bool enabled) =>
      _service.setBatterySyncEnabled(enabled);

  @override
  Future<void> setMusicSyncEnabled(bool enabled) =>
      _service.setMusicSyncEnabled(enabled);

  @override
  Future<bool> setDisplayMode(CompanionDisplayMode mode) =>
      _service.setDisplayMode(mode);

  @override
  Future<bool> sendExpression(String expression) =>
      _service.sendExpression(expression);

  @override
  Future<bool> autoConnectIfSaved() => _service.autoConnectIfSaved();

  @override
  Future<bool> sendExpressionWithIntensity(String expression, int intensity) =>
      _service.sendExpressionWithIntensity(expression, intensity);

  @override
  Future<bool> setTheme(String themeId) => _service.setTheme(themeId);

  @override
  Future<bool> setConcept(String conceptId) => _service.setConcept(conceptId);

  @override
  Future<bool> playSequence(String sequenceId) =>
      _service.playSequence(sequenceId);

  @override
  Future<bool> setActivity(String activityId) => _service.setActivity(activityId);

  @override
  Future<bool> setGaze(int gx, int gy) => _service.setGaze(gx, gy);

  @override
  Future<bool> setHaloIntensity(int pct) => _service.setHaloIntensity(pct);

  @override
  Future<bool> setBrightness(int pct) => _service.setBrightness(pct);

  @override
  Future<bool> setReducedMotion(bool enabled) =>
      _service.setReducedMotion(enabled);

  @override
  Future<bool> sendAmplitude(int pct) => _service.sendAmplitude(pct);

  @override
  Future<bool> runDemo(String cmd) => _service.runDemo(cmd);

  @override
  Stream<Map<Object?, Object?>> watchVoiceLinkEvents() =>
      _service.voiceLinkEventStream();

  @override
  Future<void> setVoiceLinkEnabled(bool enabled) =>
      _service.setVoiceLinkEnabled(enabled);

  @override
  Future<void> setMicSource(AudioRoutePreference source) =>
      _service.setMicSource(source);

  @override
  Future<void> setSpeakerSource(AudioRoutePreference source) =>
      _service.setSpeakerSource(source);

  @override
  Future<void> setAutoFallback(bool enabled) =>
      _service.setAutoFallback(enabled);

  @override
  Future<bool> configureRobotWifi(String ssid, String password) =>
      _service.configureRobotWifi(ssid, password);

  @override
  Future<bool> startRobotSoftAp() => _service.startRobotSoftAp();

  @override
  Future<bool> connectRobotDirectWifi() => _service.connectRobotDirectWifi();

  @override
  Future<void> disconnectRobotDirectWifi() =>
      _service.disconnectRobotDirectWifi();

  @override
  Future<void> setWifiConnectionMethod(String method) =>
      _service.setWifiConnectionMethod(method);

  @override
  Future<bool> requestDiagStats() => _service.requestDiagStats();

  @override
  Future<bool> runTftDiagnostic(String mode) => _service.runTftDiagnostic(mode);

  @override
  Future<bool> stopRobotMicTest() => _service.stopRobotMicTest();

  @override
  Future<void> openWifiSettings() => _service.openWifiSettings();

  @override
  Future<bool> connectAudioWifi({String? ip, int? port}) =>
      _service.connectAudioWifi(ip: ip, port: port);

  @override
  Future<void> disconnectAudioWifi() => _service.disconnectAudioWifi();

  @override
  Future<bool> requestVoiceLinkStatus() => _service.requestVoiceLinkStatus();

  @override
  Future<bool> startRobotMicSession(int sessionId) =>
      _service.startRobotMicSession(sessionId);

  @override
  Future<String?> stopRobotMicSession(int sessionId) =>
      _service.stopRobotMicSession(sessionId);

  @override
  Future<bool> cancelRobotAudio({int sessionId = 0}) =>
      _service.cancelRobotAudio(sessionId: sessionId);

  @override
  Future<bool> sendRobotSpeakerPcm(
    int sessionId,
    Uint8List pcmBytes, {
    int sampleRate = 16000,
  }) =>
      _service.sendRobotSpeakerPcm(sessionId, pcmBytes, sampleRate: sampleRate);

  @override
  Future<bool> sendRobotSpeakerWav(int sessionId, String filePath) =>
      _service.sendRobotSpeakerWav(sessionId, filePath);

  @override
  Future<bool> setRobotVolume(int pct) => _service.setRobotVolume(pct);

  @override
  Future<bool> setRobotMicMuted(bool muted) => _service.setRobotMicMuted(muted);

  @override
  Future<bool> setRobotSpkMuted(bool muted) => _service.setRobotSpkMuted(muted);

  @override
  Future<bool> testRobotMic() => _service.testRobotMic();

  @override
  Future<bool> testRobotSpeaker() => _service.testRobotSpeaker();

  @override
  Future<bool> pingRobotAudio() => _service.pingRobotAudio();
}
