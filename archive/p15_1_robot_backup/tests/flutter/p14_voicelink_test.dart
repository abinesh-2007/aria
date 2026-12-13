import 'package:ai_companion/features/robot/application/voice_link_audio_router.dart';
import 'package:ai_companion/features/robot/data/companion_repository.dart';
import 'package:ai_companion/features/robot/domain/companion_state.dart';
import 'package:ai_companion/features/robot/presentation/controllers/companion_controller.dart';
import 'package:ai_companion/features/robot/presentation/widgets/voice_link_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeCompanionRepo extends CompanionRepository {
  final CompanionState initialState;
  _FakeCompanionRepo(this.initialState);

  @override
  Stream<CompanionState> watchState() => const Stream.empty();

  @override
  Future<CompanionState> getState() async => initialState;

  @override
  Future<bool> requestBluetoothPermissions() async => true;
  @override
  Future<void> openBluetoothSettings() async {}
  @override
  Future<void> openNotificationAccessSettings() async {}
  @override
  Future<void> openAppInfoSettings() async {}
  @override
  Future<bool> startScan() async => true;
  @override
  Future<void> stopScan() async {}
  @override
  Future<void> connect(String address, {String? name}) async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> setAutoReconnect(bool enabled) async {}
  @override
  Future<void> setBatterySyncEnabled(bool enabled) async {}
  @override
  Future<void> setMusicSyncEnabled(bool enabled) async {}
  @override
  Future<bool> setDisplayMode(CompanionDisplayMode mode) async => true;
  @override
  Future<bool> sendExpression(String expression) async => true;
  @override
  Future<bool> autoConnectIfSaved() async => false;
}

class _FixedCompanionController extends CompanionController {
  final CompanionState _fixed;
  _FixedCompanionController(this._fixed);

  @override
  CompanionState build() => _fixed;
}

void main() {
  test('VoiceLinkInfo parses native capability and audio status map', () {
    final info = VoiceLinkInfo.fromMap({
      'enabled': true,
      'micSource': 'robot',
      'speakerSource': 'auto',
      'robotVolumePct': 30,
      'micMuted': false,
      'spkMuted': true,
      'autoFallback': false,
      'wifiSsid': 'HomeNet',
      'robotIp': '192.168.1.45',
      'audioPort': 8765,
      'netState': 2,
      'audioWifiConnected': true,
      'audioAuthenticated': true,
      'micPinReserved': true,
      'spkPinReserved': true,
      'micInitialized': true,
      'spkInitialized': false,
      'lastMicRms': 0.12,
      'micSpeechDetected': true,
      'audioLatencyMs': 18,
    });

    expect(info.micSource, AudioRoutePreference.robot);
    expect(info.speakerSource, AudioRoutePreference.auto);
    expect(info.robotVolumePct, 30);
    expect(info.spkMuted, isTrue);
    expect(info.netStateLabel, 'Wi-Fi Connected');
    expect(info.audioAuthenticated, isTrue);
    expect(info.micInitialized, isTrue);
    expect(info.spkInitialized, isFalse);
    expect(info.audioLatencyMs, 18);
  });

  test('VoiceLinkAudioRouter never falls back silently when Robot Mic is explicit', () {
    const offlineRobotState = CompanionState(
      connectionState: CompanionConnectionState.connected,
      voiceLink: VoiceLinkInfo(
        enabled: true,
        micSource: AudioRoutePreference.robot,
        speakerSource: AudioRoutePreference.robot,
        autoFallback: false,
        audioWifiConnected: false,
      ),
    );

    final container = ProviderContainer(
      overrides: [
        companionRepositoryProvider
            .overrideWithValue(_FakeCompanionRepo(offlineRobotState)),
        companionControllerProvider
            .overrideWith(() => _FixedCompanionController(offlineRobotState)),
      ],
    );
    addTearDown(container.dispose);

    final router = container.read(voiceLinkAudioRouterProvider);
    final inRes = router.resolveInputRoute();
    expect(inRes.isValid, isFalse);
    expect(inRes.route, ActiveAudioRoute.robot);

    final outRes = router.resolveOutputRoute();
    expect(outRes.isValid, isFalse);
  });

  test('VoiceLinkAudioRouter routes to robot when BLE and VoiceLink Wi-Fi are connected', () {
    const readyState = CompanionState(
      connectionState: CompanionConnectionState.connected,
      voiceLink: VoiceLinkInfo(
        enabled: true,
        micSource: AudioRoutePreference.auto,
        speakerSource: AudioRoutePreference.auto,
        audioWifiConnected: true,
        audioAuthenticated: true,
      ),
    );

    final container = ProviderContainer(
      overrides: [
        companionRepositoryProvider
            .overrideWithValue(_FakeCompanionRepo(readyState)),
        companionControllerProvider
            .overrideWith(() => _FixedCompanionController(readyState)),
      ],
    );
    addTearDown(container.dispose);

    final router = container.read(voiceLinkAudioRouterProvider);
    expect(router.resolveInputRoute().route, ActiveAudioRoute.robot);
    expect(router.resolveOutputRoute().route, ActiveAudioRoute.robot);
  });

  testWidgets('VoiceLinkCard renders status chips, selectors, and controls', (tester) async {
    const st = CompanionState(
      connectionState: CompanionConnectionState.connected,
      voiceLink: VoiceLinkInfo(
        enabled: true,
        micPinReserved: true,
        spkPinReserved: true,
        micInitialized: true,
        robotVolumePct: 25,
        netState: 2,
        robotIp: '192.168.1.42',
        audioWifiConnected: true,
        audioAuthenticated: true,
        audioLatencyMs: 14,
      ),
    );

    final container = ProviderContainer(
      overrides: [
        companionRepositoryProvider.overrideWithValue(_FakeCompanionRepo(st)),
        companionControllerProvider
            .overrideWith(() => _FixedCompanionController(st)),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: VoiceLinkCard(
                state: st,
                controller: container.read(companionControllerProvider.notifier),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('voicelink_card')), findsOneWidget);
    expect(find.text('Voice Ready'), findsOneWidget);
    expect(find.textContaining('RTT: 14 ms'), findsOneWidget);
    expect(find.byKey(const Key('voicelink_mic_source_seg')), findsOneWidget);
    expect(find.byKey(const Key('voicelink_spk_source_seg')), findsOneWidget);
  });
}
