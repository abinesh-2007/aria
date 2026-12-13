import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/mode_chat_state.dart';
import 'package:ai_companion/core/voice/incremental_speech_segmenter.dart';
import 'package:ai_companion/core/voice/voice_state_manager.dart';
import 'package:ai_companion/core/voice/voice_state_models.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/features/navigation_map/domain/navigation_state.dart';
import 'package:ai_companion/features/navigation_map/presentation/controllers/navigation_controller.dart';
import 'package:ai_companion/features/robot/application/aria_experience_orchestrator.dart';
import 'package:ai_companion/features/robot/data/companion_repository.dart';
import 'package:ai_companion/features/robot/domain/companion_state.dart';
import 'package:ai_companion/features/robot/domain/experience_orchestrator_state.dart';
import 'package:ai_companion/features/robot/presentation/controllers/companion_controller.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _SimCompanionRepo extends CompanionRepository {
  final List<String> sentActivities = [];
  int cancelCalls = 0;

  @override
  Stream<CompanionState> watchState() => const Stream.empty();
  @override
  Future<CompanionState> getState() async => const CompanionState();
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
  @override
  Future<bool> setActivity(String activityId) async {
    sentActivities.add(activityId);
    return true;
  }

  @override
  Future<bool> cancelRobotAudio({int sessionId = 0}) async {
    cancelCalls++;
    return true;
  }
}

class _MutableCompanionCtrl extends CompanionController {
  final CompanionState _st;
  _MutableCompanionCtrl(this._st);
  @override
  CompanionState build() => _st;
  void emit(CompanionState next) => state = next;
}

class _MutableVoiceCtrl extends VoiceStateManager {
  _MutableVoiceCtrl(super.modeName);
  @override
  VoiceState build() => const VoiceState();
  void emit(VoiceState next) => state = next;
  @override
  Future<void> cancelVoiceRecording() async {
    state = state.copyWith(recordingStatus: VoiceRecordingStatus.idle);
  }
  @override
  Future<void> stopSpeaking() async {
    state = state.copyWith(isTtsSpeaking: false, isSpeaking: false);
  }
}

class _MutableChatCtrl extends CompanionChatNotifier {
  @override
  ModeChatState build() => const ModeChatState(
        mode: AiMode.companion,
        activeConversationId: 'c1',
        conversations: [],
      );
  void emit(ModeChatState next) => state = next;
}

class _MutableAiChatCtrl extends AIChatNotifier {
  @override
  ModeChatState build() => const ModeChatState(
        mode: AiMode.aiChat,
        activeConversationId: 'a1',
        conversations: [],
      );
}

class _MutableNavCtrl extends NavigationController {
  @override
  NavigationUiState build() => NavigationUiState();
}

void main() {
  group('P15 IncrementalSpeechSegmenter', () {
    test('extracts speakable phrases across English, Tamil, and Hindi without splitting code fences', () {
      final seg = IncrementalSpeechSegmenter();

      // Partial incomplete sentence
      expect(seg.pushStreamingText('Hello friend, how'), isEmpty);

      // Completed first sentence + start of second
      final p1 = seg.pushStreamingText('Hello friend, how are you doing today? I am ');
      expect(p1, ['Hello friend, how are you doing today?']);

      // Code block + hidden tag should be skipped/sanitized
      final p2 = seg.pushStreamingText(
        'Hello friend, how are you doing today? I am <|internal|>fine! ```dart\nvoid main(){}\n``` வணக்கம் நண்பா! नमस्ते दोस्त।',
        isFinal: true,
      );
      expect(p2.join(' '), contains('fine!'));
      expect(p2.join(' '), contains('வணக்கம் நண்பா!'));
      expect(p2.join(' '), contains('नमस्ते दोस्त।'));
      expect(p2.join(' '), isNot(contains('void main')));
      expect(p2.join(' '), isNot(contains('<|internal|>')));
    });
  });

  group('P15 AriaExperienceOrchestrator & Simulated Integration Harness', () {
    test('distinguishes BLE-only vs Audio Ready and coordinates single-owner activities + cancellation', () async {
      final repo = _SimCompanionRepo();
      final compCtrl = _MutableCompanionCtrl(const CompanionState());
      final compVoice = _MutableVoiceCtrl('Companion');
      final chatVoice = _MutableVoiceCtrl('AI Chat');
      final compChat = _MutableChatCtrl();
      final aiChat = _MutableAiChatCtrl();
      final navCtrl = _MutableNavCtrl();

      final container = ProviderContainer(
        overrides: [
          companionRepositoryProvider.overrideWithValue(repo),
          companionControllerProvider.overrideWith(() => compCtrl),
          companionVoiceProvider.overrideWith(() => compVoice),
          aiChatVoiceProvider.overrideWith(() => chatVoice),
          companionChatProvider.overrideWith(() => compChat),
          aiChatProvider.overrideWith(() => aiChat),
          navigationControllerProvider.overrideWith(() => navCtrl),
        ],
      );
      addTearDown(container.dispose);

      // Initial disconnected state
      var exp = container.read(ariaExperienceOrchestratorProvider);
      expect(exp.connection, ExperienceConnectionStage.disconnected);
      expect(exp.userFacingReadinessLabel, 'Robot Disconnected');

      // BLE connected, Wi-Fi audio offline -> MUST NOT report Voice Ready
      compCtrl.emit(const CompanionState(
        connectionState: CompanionConnectionState.connected,
        voiceLink: VoiceLinkInfo(enabled: true, audioWifiConnected: false),
      ));
      exp = container.read(ariaExperienceOrchestratorProvider);
      expect(exp.connection, ExperienceConnectionStage.bleReady);
      expect(exp.isVoiceReady, isFalse);
      expect(exp.userFacingReadinessLabel, 'Robot Connected (BLE)');

      // VoiceLink authenticated -> Voice Ready
      compCtrl.emit(const CompanionState(
        connectionState: CompanionConnectionState.connected,
        voiceLink: VoiceLinkInfo(
          enabled: true,
          audioWifiConnected: true,
          audioAuthenticated: true,
        ),
      ));
      exp = container.read(ariaExperienceOrchestratorProvider);
      expect(exp.connection, ExperienceConnectionStage.audioReady);
      expect(exp.isVoiceReady, isTrue);
      expect(exp.userFacingReadinessLabel, 'Voice Ready');

      // Simulate full turn: Listening -> Speech Detected -> Thinking -> Speaking
      compVoice.emit(const VoiceState(
        recordingStatus: VoiceRecordingStatus.recording,
        recordingAmplitude: 0.02,
      ));
      expect(repo.sentActivities.last, 'listening');

      compVoice.emit(const VoiceState(
        recordingStatus: VoiceRecordingStatus.recording,
        recordingAmplitude: 0.25,
      ));
      expect(repo.sentActivities.last, 'attentive_listening');

      compVoice.emit(const VoiceState(
        recordingStatus: VoiceRecordingStatus.idle,
      ));
      compChat.emit(ModeChatState(
        mode: AiMode.companion,
        activeConversationId: 'c1',
        conversations: const [],
        isGenerating: true,
      ));
      expect(repo.sentActivities.last, 'thinking');

      compChat.emit(const ModeChatState(
        mode: AiMode.companion,
        activeConversationId: 'c1',
        conversations: [],
        isGenerating: false,
      ));
      compVoice.emit(const VoiceState(
        isTtsSpeaking: true,
        isSpeaking: true,
      ));
      expect(repo.sentActivities.last, 'talking');

      // Coordinated cancellation
      await container
          .read(ariaExperienceOrchestratorProvider.notifier)
          .cancelAllActiveWork();
      expect(repo.cancelCalls, 1);
      expect(repo.sentActivities.last, 'interrupted');
      expect(
        container.read(ariaExperienceOrchestratorProvider).conversation,
        ExperienceConversationStage.cancelled,
      );
    });

    test('ExperienceLatencyTrace computes STT, TTFT, and first-audible latencies safely', () {
      const trace = ExperienceLatencyTrace(
        interactionId: 'turn_1',
        recordingDoneMs: 1000,
        sttStartMs: 1010,
        sttDoneMs: 1450,
        gemmaSubmitMs: 1460,
        firstTokenMs: 1960,
        playbackStartMs: 2500,
      );
      expect(trace.sttDurationMs, 440);
      expect(trace.gemmaTtftMs, 500);
      expect(trace.firstAudibleResponseMs, 1500);
      expect(ChatMessage(
        id: 'm1',
        text: 'ok',
        sender: ChatSender.companion,
        timestamp: DateTime(2026),
      ).text, 'ok');
    });
  });
}
