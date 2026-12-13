import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/conversation_session.dart';
import 'package:ai_companion/core/ai/mode_chat_state.dart';
import 'package:ai_companion/core/voice/audio_permission_service.dart';
import 'package:ai_companion/core/voice/audio_playback_service.dart';
import 'package:ai_companion/core/voice/audio_recording_service.dart';
import 'package:ai_companion/core/voice/stt_interface.dart';
import 'package:ai_companion/core/voice/stt_service.dart';
import 'package:ai_companion/core/voice/tts_interface.dart';
import 'package:ai_companion/core/voice/tts_service.dart';
import 'package:ai_companion/core/voice/voice_state_models.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/features/robot/data/companion_repository.dart';
import 'package:ai_companion/features/robot/domain/aria_link_state.dart';
import 'package:ai_companion/features/robot/domain/companion_state.dart';
import 'package:ai_companion/features/robot/presentation/controllers/aria_link_controller.dart';
import 'package:ai_companion/features/robot/presentation/controllers/companion_controller.dart';
import 'package:ai_companion/features/robot/presentation/screens/aria_link_screen.dart';
import 'package:ai_companion/shared/models/chat_message.dart';

class _SimAriaLinkRepo extends CompanionRepository {
  final _ctrl = StreamController<CompanionState>.broadcast();
  final _vlCtrl = StreamController<Map<Object?, Object?>>.broadcast();
  CompanionState current = const CompanionState(
    bluetoothSupported: true,
    bluetoothEnabled: true,
    hasBluetoothPermissions: true,
  );
  final List<String> sentExpressions = [];
  bool directWifiCalled = false;
  bool configureWifiCalled = false;
  bool cancelCalled = false;
  bool spkSent = false;
  String? fakeRobotWavPath;

  void emit(CompanionState next) {
    current = next;
    _ctrl.add(next);
  }

  @override
  Stream<CompanionState> watchState() => _ctrl.stream;

  @override
  Future<CompanionState> getState() async => current;

  @override
  Stream<Map<Object?, Object?>> watchVoiceLinkEvents() => _vlCtrl.stream;

  @override
  Future<bool> requestBluetoothPermissions() async => true;

  @override
  Future<void> openBluetoothSettings() async {}

  @override
  Future<void> openNotificationAccessSettings() async {}

  @override
  Future<void> openAppInfoSettings() async {}

  @override
  Future<void> stopScan() async {}

  @override
  Future<bool> autoConnectIfSaved() async => false;

  @override
  Future<void> setAutoReconnect(bool enabled) async {}

  @override
  Future<void> setBatterySyncEnabled(bool enabled) async {}

  @override
  Future<void> setMusicSyncEnabled(bool enabled) async {}

  @override
  Future<bool> setDisplayMode(CompanionDisplayMode mode) async => true;

  @override
  Future<bool> startScan() async {
    emit(current.copyWith(connectionState: CompanionConnectionState.scanning));
    return true;
  }

  @override
  Future<void> connect(String address, {String? name}) async {
    emit(
      current.copyWith(
        connectionState: CompanionConnectionState.connected,
        connectedDeviceAddress: address,
        connectedDeviceName: name ?? 'ARIA-Orbit',
        lastDeviceAddress: address,
        lastDeviceName: name ?? 'ARIA-Orbit',
      ),
    );
  }

  @override
  Future<void> disconnect() async {
    emit(
      current.copyWith(
        connectionState: CompanionConnectionState.disconnected,
        voiceLink: const VoiceLinkInfo(),
      ),
    );
  }

  @override
  Future<bool> connectRobotDirectWifi() async {
    directWifiCalled = true;
    return true;
  }

  @override
  Future<bool> configureRobotWifi(String ssid, String password) async {
    configureWifiCalled = true;
    return true;
  }

  @override
  Future<void> setMicSource(AudioRoutePreference source) async {
    emit(
      current.copyWith(
        voiceLink: VoiceLinkInfo(
          enabled: current.voiceLink.enabled,
          micSource: source,
          speakerSource: current.voiceLink.speakerSource,
          netState: current.voiceLink.netState,
          audioWifiConnected: current.voiceLink.audioWifiConnected,
          audioAuthenticated: current.voiceLink.audioAuthenticated,
          audioWifiError: current.voiceLink.audioWifiError,
        ),
      ),
    );
  }

  @override
  Future<void> setSpeakerSource(AudioRoutePreference source) async {
    emit(
      current.copyWith(
        voiceLink: VoiceLinkInfo(
          enabled: current.voiceLink.enabled,
          micSource: current.voiceLink.micSource,
          speakerSource: source,
          netState: current.voiceLink.netState,
          audioWifiConnected: current.voiceLink.audioWifiConnected,
          audioAuthenticated: current.voiceLink.audioAuthenticated,
          audioWifiError: current.voiceLink.audioWifiError,
        ),
      ),
    );
  }

  @override
  Future<bool> sendExpression(String expression) async {
    sentExpressions.add(expression);
    return true;
  }

  @override
  Future<bool> startRobotMicSession(int sessionId) async => true;

  @override
  Future<String?> stopRobotMicSession(int sessionId) async => fakeRobotWavPath;

  @override
  Future<bool> cancelRobotAudio({int sessionId = 0}) async {
    cancelCalled = true;
    return true;
  }

  @override
  Future<bool> sendRobotSpeakerPcm(
    int sessionId,
    Uint8List pcmBytes, {
    int sampleRate = 16000,
  }) async {
    spkSent = true;
    _vlCtrl.add({'type': 'vlSpkAckStart', 'sessionId': sessionId});
    _vlCtrl.add({'type': 'vlSpkAckDone', 'sessionId': sessionId});
    return true;
  }

  void dispose() {
    _ctrl.close();
    _vlCtrl.close();
  }
}

class _SimPermissionSvc extends AudioPermissionService {
  @override
  Future<AudioPermissionStatus> checkPermission() async =>
      AudioPermissionStatus.granted;

  @override
  Future<AudioPermissionStatus> requestPermission() async =>
      AudioPermissionStatus.granted;
}

class _SimRecordingSvc extends AudioRecordingService {
  final _progCtrl = StreamController<AudioProgressEvent>.broadcast();
  String? nextWavPath;
  int nextDurationMs = 1200;

  @override
  Stream<AudioProgressEvent> get progressStream => _progCtrl.stream;

  @override
  Future<String> startRecording({int maxDurationSeconds = 60}) async {
    _progCtrl.add(const AudioProgressEvent(durationMs: 300, amplitude: 0.45));
    return nextWavPath ?? '';
  }

  @override
  Future<AudioRecordingResult?> stopRecording() async {
    if (nextWavPath == null) return null;
    return AudioRecordingResult(
      filePath: nextWavPath!,
      durationMs: nextDurationMs,
      fileSizeBytes: 38444,
      sampleRate: 16000,
      channels: 1,
      format: 'wav',
    );
  }

  @override
  Future<bool> cancelRecording() async => true;
}

class _SimPlaybackSvc extends AudioPlaybackService {
  @override
  Future<String> playFile(String path) async => path;

  @override
  Future<void> stop() async {}
}

class _SimSttSvc extends SttService {
  String reply = 'Hello ARIA';
  @override
  Future<SttTranscriptionResult> transcribeAudioFile(
    String filePath, {
    SttLanguage? language,
    String? initialPrompt,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    return SttTranscriptionResult(
      text: reply,
      confidence: 0.95,
      detectedLanguage: 'en',
      audioDurationMs: 1200,
      transcriptionDurationMs: 120,
    );
  }

  @override
  Future<void> cancelTranscription() async {}
}

class _SimTtsSvc extends TtsService {
  Future<bool> Function(Uint8List, int)? sink;
  Future<void> Function()? cancelSink;
  bool phoneSpoken = false;
  bool stopped = false;

  @override
  void setExternalOutputSink(
    Future<bool> Function(Uint8List pcmBytes, int sampleRate)? pcmSink, [
    Future<void> Function()? cancelSink,
  ]) {
    sink = pcmSink;
    this.cancelSink = cancelSink;
  }

  @override
  Future<void> speakText(
    String text, {
    String modeName = 'companion',
    TtsVoiceConfig? config,
    dynamic speechMetadata,
    String? detectedLanguage,
    bool hasFactualSearchSources = false,
    VoidCallback? onDone,
  }) async {
    if (sink != null) {
      await sink!(Uint8List.fromList(List.filled(640, 1)), 16000);
    } else {
      phoneSpoken = true;
    }
    onDone?.call();
  }

  @override
  Future<void> stop() async {
    stopped = true;
    await cancelSink?.call();
  }
}

class _SimChatNotifier extends CompanionChatNotifier {
  int sendCount = 0;
  @override
  ModeChatState build() {
    return ModeChatState(
      mode: AiMode.companion,
      activeConversationId: 'c1',
      conversations: [
        ConversationSession(
          id: 'c1',
          mode: AiMode.companion,
          title: 'Companion Chat',
          messages: [
            ChatMessage(
              id: 'w1',
              text: 'Welcome',
              sender: ChatSender.companion,
              timestamp: DateTime(2026),
            ),
          ],
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      ],
    );
  }

  @override
  Future<void> sendMessage(
    String text, {
    String? attachmentName,
    List<String>? explicitImagePaths,
    bool forceSearch = false,
  }) async {
    sendCount++;
    final currentConv = state.conversations.first;
    final updatedConv = currentConv.copyWith(
      messages: [
        ...currentConv.messages,
        ChatMessage(
          id: 'u_$sendCount',
          text: text,
          sender: ChatSender.user,
          timestamp: DateTime(2026),
        ),
        ChatMessage(
          id: 'a_$sendCount',
          text: 'Hi! I heard "$text".',
          sender: ChatSender.companion,
          timestamp: DateTime(2026),
        ),
      ],
    );
    state = state.copyWith(conversations: [updatedConv]);
  }
}

String _createTempWav(Directory dir, int dataBytes) {
  final f = File('${dir.path}/test_${DateTime.now().microsecondsSinceEpoch}.wav');
  final bytes = Uint8List(44 + dataBytes);
  f.writeAsBytesSync(bytes);
  return f.path;
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('aria_link_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  ProviderContainer makeContainer({
    required _SimAriaLinkRepo repo,
    required _SimRecordingSvc rec,
    required _SimSttSvc stt,
    required _SimTtsSvc tts,
    required _SimChatNotifier chat,
  }) {
    return ProviderContainer(
      overrides: [
        companionRepositoryProvider.overrideWithValue(repo),
        audioPermissionServiceProvider.overrideWithValue(_SimPermissionSvc()),
        audioRecordingServiceProvider.overrideWithValue(rec),
        audioPlaybackServiceProvider.overrideWithValue(_SimPlaybackSvc()),
        sttServiceProvider.overrideWithValue(stt),
        ttsServiceProvider.overrideWithValue(tts),
        companionChatProvider.overrideWith(() => chat),
      ],
    );
  }

  test('1. Explicit Robot source fails without silent fallback when offline', () async {
    final repo = _SimAriaLinkRepo();
    final rec = _SimRecordingSvc();
    final stt = _SimSttSvc();
    final tts = _SimTtsSvc();
    final chat = _SimChatNotifier();
    final c = makeContainer(repo: repo, rec: rec, stt: stt, tts: tts, chat: chat);
    addTearDown(() {
      c.dispose();
      repo.dispose();
    });

    final ctrl = c.read(ariaLinkControllerProvider.notifier);
    await ctrl.setMicSource(AudioRoutePreference.robot);
    await ctrl.setSpeakerSource(AudioRoutePreference.robot);
    final ok = await ctrl.startListening();

    expect(ok, isFalse);
    final st = c.read(ariaLinkControllerProvider);
    expect(st.voiceStage, AriaLinkVoiceStage.failed);
    expect(st.errorMessage, contains('Robot Microphone is selected'));
  });

  test('2. Four I/O combinations & manual Start/Stop/Send/Cancel/StopSpeaking', () async {
    final repo = _SimAriaLinkRepo();
    final wavPhone = _createTempWav(tempDir, 32000);
    final wavRobot = _createTempWav(tempDir, 32000);
    repo.fakeRobotWavPath = wavRobot;
    final rec = _SimRecordingSvc()..nextWavPath = wavPhone;
    final stt = _SimSttSvc();
    final tts = _SimTtsSvc();
    final chat = _SimChatNotifier();
    final c = makeContainer(repo: repo, rec: rec, stt: stt, tts: tts, chat: chat);
    addTearDown(() {
      c.dispose();
      repo.dispose();
    });

    // Connect BLE + VoiceLink Wi-Fi
    repo.emit(
      const CompanionState(
        bluetoothSupported: true,
        bluetoothEnabled: true,
        hasBluetoothPermissions: true,
        connectionState: CompanionConnectionState.connected,
        connectedDeviceAddress: 'AA:BB:CC:DD:EE:FF',
        connectedDeviceName: 'ARIA-Orbit',
        voiceLink: VoiceLinkInfo(
          enabled: true,
          netState: 3,
          robotIp: '192.168.4.1',
          audioWifiConnected: true,
          audioAuthenticated: true,
          micInitialized: true,
          spkInitialized: true,
        ),
      ),
    );

    final ctrl = c.read(ariaLinkControllerProvider.notifier);

    // Test A: Phone Mic -> Phone Speaker
    await ctrl.setMicSource(AudioRoutePreference.phone);
    await ctrl.setSpeakerSource(AudioRoutePreference.phone);
    expect(await ctrl.startListening(), isTrue);
    await ctrl.stopAndSendToAi();
    expect(c.read(ariaLinkControllerProvider).voiceStage, AriaLinkVoiceStage.completed);
    expect(tts.phoneSpoken, isTrue);

    // Test D: Robot Mic -> Robot Speaker
    await ctrl.setMicSource(AudioRoutePreference.robot);
    await ctrl.setSpeakerSource(AudioRoutePreference.robot);
    expect(await ctrl.startListening(), isTrue);
    // Duplicate start is ignored
    expect(await ctrl.startListening(), isFalse);
    await ctrl.stopAndSendToAi();
    expect(c.read(ariaLinkControllerProvider).voiceStage, AriaLinkVoiceStage.completed);
    expect(repo.spkSent, isTrue);
    expect(repo.sentExpressions, contains('listening'));
    expect(repo.sentExpressions, contains('thinking'));
    expect(repo.sentExpressions, contains('talking'));
    expect(repo.sentExpressions.last, 'neutral');

    // Cancel without submission
    expect(await ctrl.startListening(), isTrue);
    final prevSendCount = chat.sendCount;
    await ctrl.cancelRecording();
    expect(c.read(ariaLinkControllerProvider).voiceStage, AriaLinkVoiceStage.cancelled);
    expect(chat.sendCount, prevSendCount);

    // Stop Speaking
    await ctrl.stopSpeaking();
    expect(tts.stopped, isTrue);
    expect(repo.cancelCalled, isTrue);
  });

  test('3. Empty recording rejection & connection loss during recording', () async {
    final repo = _SimAriaLinkRepo();
    final emptyWav = _createTempWav(tempDir, 100);
    final rec = _SimRecordingSvc()
      ..nextWavPath = emptyWav
      ..nextDurationMs = 50;
    final stt = _SimSttSvc();
    final tts = _SimTtsSvc();
    final chat = _SimChatNotifier();
    final c = makeContainer(repo: repo, rec: rec, stt: stt, tts: tts, chat: chat);
    addTearDown(() {
      c.dispose();
      repo.dispose();
    });

    final ctrl = c.read(ariaLinkControllerProvider.notifier);
    await ctrl.setMicSource(AudioRoutePreference.phone);
    await ctrl.setSpeakerSource(AudioRoutePreference.phone);
    expect(await ctrl.startListening(), isTrue);
    await ctrl.stopAndSendToAi();
    expect(c.read(ariaLinkControllerProvider).voiceStage, AriaLinkVoiceStage.failed);
    expect(chat.sendCount, 0);

    // Connection loss during Robot Mic recording
    repo.emit(
      const CompanionState(
        bluetoothSupported: true,
        bluetoothEnabled: true,
        hasBluetoothPermissions: true,
        connectionState: CompanionConnectionState.connected,
        voiceLink: VoiceLinkInfo(
          enabled: true,
          audioWifiConnected: true,
          audioAuthenticated: true,
        ),
      ),
    );
    await ctrl.setMicSource(AudioRoutePreference.robot);
    await ctrl.setSpeakerSource(AudioRoutePreference.robot);
    expect(await ctrl.startListening(), isTrue);

    repo.emit(
      const CompanionState(
        bluetoothSupported: true,
        bluetoothEnabled: true,
        hasBluetoothPermissions: true,
        connectionState: CompanionConnectionState.disconnected,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(c.read(ariaLinkControllerProvider).voiceStage, AriaLinkVoiceStage.failed);
    expect(
      c.read(ariaLinkControllerProvider).errorMessage,
      contains('connection lost'),
    );
  });

  testWidgets('4. AriaLinkScreen renders Simulated Preview, Firmware-limited volume & Voice Ready',
      (tester) async {
    final repo = _SimAriaLinkRepo();
    repo.current = const CompanionState(
      bluetoothSupported: true,
      bluetoothEnabled: true,
      hasBluetoothPermissions: true,
      connectionState: CompanionConnectionState.connected,
      connectedDeviceName: 'ARIA-Orbit',
      connectedDeviceAddress: '44:B1:76:17:CF:B8',
      voiceLink: VoiceLinkInfo(
        enabled: true,
        netState: 3,
        robotIp: '192.168.4.1',
        audioWifiConnected: true,
        audioAuthenticated: true,
        bleAuthenticated: true,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          companionRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(home: AriaLinkScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('aria_link_simulated_preview_label')),
      findsOneWidget,
    );
    expect(find.text('Voice Ready'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('aria_link_volume_label')),
      300,
    );
    expect(find.textContaining('Firmware-limited volume'), findsOneWidget);
    expect(find.byKey(const Key('aria_link_start_listening_btn')), findsOneWidget);
  });
}
