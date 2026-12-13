import 'package:flutter/services.dart';
import '../domain/companion_state.dart';

/// Platform channel client communicating with native Android [CompanionPlatformChannel].
class CompanionPlatformService {
  static const MethodChannel _methodChannel = MethodChannel(
    'com.aicompanion.app/companion',
  );
  static const EventChannel _eventChannel = EventChannel(
    'com.aicompanion.app/companion_stream',
  );

  Stream<CompanionState> stateStream() {
    return _eventChannel
        .receiveBroadcastStream()
        .where(
          (event) =>
              event is Map<Object?, Object?> &&
              event.containsKey('connectionState'),
        )
        .map((event) => CompanionState.fromMap(event as Map<Object?, Object?>));
  }

  Stream<Map<Object?, Object?>> voiceLinkEventStream() {
    return _eventChannel
        .receiveBroadcastStream()
        .where(
          (event) => event is Map<Object?, Object?> && event['type'] is String,
        )
        .cast<Map<Object?, Object?>>();
  }

  Future<CompanionState> getState() async {
    final result = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
      'getState',
    );
    if (result == null) return const CompanionState();
    return CompanionState.fromMap(result);
  }

  Future<bool> requestBluetoothPermissions() async {
    return await _methodChannel.invokeMethod<bool>(
          'requestBluetoothPermissions',
        ) ??
        false;
  }

  Future<void> openBluetoothSettings() async {
    await _methodChannel.invokeMethod<void>('openBluetoothSettings');
  }

  Future<void> openNotificationAccessSettings() async {
    await _methodChannel.invokeMethod<void>('openNotificationAccessSettings');
  }

  Future<void> openAppInfoSettings() async {
    await _methodChannel.invokeMethod<void>('openAppInfoSettings');
  }

  Future<bool> startScan() async {
    return await _methodChannel.invokeMethod<bool>('startScan') ?? false;
  }

  Future<void> stopScan() async {
    await _methodChannel.invokeMethod<void>('stopScan');
  }

  Future<void> connect(String address, {String? name}) async {
    await _methodChannel.invokeMethod<void>('connect', {
      'address': address,
      'name': name,
    });
  }

  Future<void> disconnect() async {
    await _methodChannel.invokeMethod<void>('disconnect');
  }

  Future<void> setAutoReconnect(bool enabled) async {
    await _methodChannel.invokeMethod<void>('setAutoReconnect', {
      'enabled': enabled,
    });
  }

  Future<void> setBatterySyncEnabled(bool enabled) async {
    await _methodChannel.invokeMethod<void>('setBatterySyncEnabled', {
      'enabled': enabled,
    });
  }

  Future<void> setMusicSyncEnabled(bool enabled) async {
    await _methodChannel.invokeMethod<void>('setMusicSyncEnabled', {
      'enabled': enabled,
    });
  }

  Future<bool> setDisplayMode(CompanionDisplayMode mode) async {
    return await _methodChannel.invokeMethod<bool>('setDisplayMode', {
          'mode': mode.code,
        }) ??
        false;
  }

  Future<bool> sendExpression(String expression) async {
    return await _methodChannel.invokeMethod<bool>('sendExpression', {
          'expression': expression,
        }) ??
        false;
  }

  Future<bool> autoConnectIfSaved() async {
    return await _methodChannel.invokeMethod<bool>('autoConnectIfSaved') ??
        false;
  }

  Future<bool> sendExpressionWithIntensity(String expression, int intensity) async {
    return await _methodChannel.invokeMethod<bool>(
          'sendExpressionWithIntensity',
          {'expression': expression, 'intensity': intensity},
        ) ??
        false;
  }

  Future<bool> setTheme(String themeId) async {
    return await _methodChannel.invokeMethod<bool>('setTheme', {
          'themeId': themeId,
        }) ??
        false;
  }

  Future<bool> setConcept(String conceptId) async {
    return await _methodChannel.invokeMethod<bool>('setConcept', {
          'conceptId': conceptId,
        }) ??
        false;
  }

  Future<bool> playSequence(String sequenceId) async {
    return await _methodChannel.invokeMethod<bool>('playSequence', {
          'sequenceId': sequenceId,
        }) ??
        false;
  }

  Future<bool> setActivity(String activityId) async {
    return await _methodChannel.invokeMethod<bool>('setActivity', {
          'activityId': activityId,
        }) ??
        false;
  }

  Future<bool> setGaze(int gx, int gy) async {
    return await _methodChannel.invokeMethod<bool>('setGaze', {
          'gx': gx,
          'gy': gy,
        }) ??
        false;
  }

  Future<bool> setHaloIntensity(int pct) async {
    return await _methodChannel.invokeMethod<bool>('setHaloIntensity', {
          'pct': pct,
        }) ??
        false;
  }

  Future<bool> setBrightness(int pct) async {
    return await _methodChannel.invokeMethod<bool>('setBrightness', {
          'pct': pct,
        }) ??
        false;
  }

  Future<bool> setReducedMotion(bool enabled) async {
    return await _methodChannel.invokeMethod<bool>('setReducedMotion', {
          'enabled': enabled,
        }) ??
        false;
  }

  Future<bool> sendAmplitude(int pct) async {
    return await _methodChannel.invokeMethod<bool>('sendAmplitude', {
          'pct': pct,
        }) ??
        false;
  }

  Future<bool> runDemo(String cmd) async {
    return await _methodChannel.invokeMethod<bool>('runDemo', {'cmd': cmd}) ??
        false;
  }

  // --- VoiceLink P14 Platform Methods ---

  Future<void> setVoiceLinkEnabled(bool enabled) async {
    await _methodChannel.invokeMethod<void>('setVoiceLinkEnabled', {
      'enabled': enabled,
    });
  }

  Future<void> setMicSource(AudioRoutePreference source) async {
    await _methodChannel.invokeMethod<void>('setMicSource', {
      'source': source.wire,
    });
  }

  Future<void> setSpeakerSource(AudioRoutePreference source) async {
    await _methodChannel.invokeMethod<void>('setSpeakerSource', {
      'source': source.wire,
    });
  }

  Future<void> setAutoFallback(bool enabled) async {
    await _methodChannel.invokeMethod<void>('setAutoFallback', {
      'enabled': enabled,
    });
  }

  Future<bool> configureRobotWifi(String ssid, String password) async {
    return await _methodChannel.invokeMethod<bool>('configureRobotWifi', {
          'ssid': ssid,
          'password': password,
        }) ??
        false;
  }

  Future<bool> startRobotSoftAp() async {
    return await _methodChannel.invokeMethod<bool>('startRobotSoftAp') ??
        false;
  }

  Future<bool> connectRobotDirectWifi() async {
    return await _methodChannel.invokeMethod<bool>('connectRobotDirectWifi') ??
        false;
  }

  Future<void> disconnectRobotDirectWifi() async {
    await _methodChannel.invokeMethod<void>('disconnectRobotDirectWifi');
  }

  Future<void> setWifiConnectionMethod(String method) async {
    await _methodChannel.invokeMethod<void>('setWifiConnectionMethod', {
      'method': method,
    });
  }

  Future<bool> requestDiagStats() async {
    return await _methodChannel.invokeMethod<bool>('requestDiagStats') ??
        false;
  }

  Future<bool> runTftDiagnostic(String mode) async {
    return await _methodChannel.invokeMethod<bool>('runTftDiagnostic', {
          'mode': mode,
        }) ??
        false;
  }

  Future<bool> stopRobotMicTest() async {
    return await _methodChannel.invokeMethod<bool>('stopRobotMicTest') ??
        false;
  }

  Future<void> openWifiSettings() async {
    await _methodChannel.invokeMethod<void>('openWifiSettings');
  }

  Future<bool> connectAudioWifi({String? ip, int? port}) async {
    return await _methodChannel.invokeMethod<bool>('connectAudioWifi', {
          'ip': ?ip,
          'port': ?port,
        }) ??
        false;
  }

  Future<void> disconnectAudioWifi() async {
    await _methodChannel.invokeMethod<void>('disconnectAudioWifi');
  }

  Future<bool> requestVoiceLinkStatus() async {
    return await _methodChannel.invokeMethod<bool>('requestVoiceLinkStatus') ??
        false;
  }

  Future<bool> startRobotMicSession(int sessionId) async {
    return await _methodChannel.invokeMethod<bool>('startRobotMicSession', {
          'sessionId': sessionId,
        }) ??
        false;
  }

  Future<String?> stopRobotMicSession(int sessionId) async {
    return await _methodChannel.invokeMethod<String?>('stopRobotMicSession', {
      'sessionId': sessionId,
    });
  }

  Future<bool> cancelRobotAudio({int sessionId = 0}) async {
    return await _methodChannel.invokeMethod<bool>('cancelRobotAudio', {
          'sessionId': sessionId,
        }) ??
        true;
  }

  Future<bool> sendRobotSpeakerPcm(
    int sessionId,
    Uint8List pcmBytes, {
    int sampleRate = 16000,
  }) async {
    return await _methodChannel.invokeMethod<bool>('sendRobotSpeakerPcm', {
          'sessionId': sessionId,
          'pcmBytes': pcmBytes,
          'sampleRate': sampleRate,
        }) ??
        false;
  }

  Future<bool> sendRobotSpeakerWav(int sessionId, String filePath) async {
    return await _methodChannel.invokeMethod<bool>('sendRobotSpeakerWav', {
          'sessionId': sessionId,
          'filePath': filePath,
        }) ??
        false;
  }

  Future<bool> setRobotVolume(int pct) async {
    return await _methodChannel.invokeMethod<bool>('setRobotVolume', {
          'pct': pct,
        }) ??
        false;
  }

  Future<bool> setRobotMicMuted(bool muted) async {
    return await _methodChannel.invokeMethod<bool>('setRobotMicMuted', {
          'muted': muted,
        }) ??
        false;
  }

  Future<bool> setRobotSpkMuted(bool muted) async {
    return await _methodChannel.invokeMethod<bool>('setRobotSpkMuted', {
          'muted': muted,
        }) ??
        false;
  }

  Future<bool> testRobotMic() async {
    return await _methodChannel.invokeMethod<bool>('testRobotMic') ?? false;
  }

  Future<bool> testRobotSpeaker() async {
    return await _methodChannel.invokeMethod<bool>('testRobotSpeaker') ??
        false;
  }

  Future<bool> pingRobotAudio() async {
    return await _methodChannel.invokeMethod<bool>('pingRobotAudio') ?? false;
  }
}
