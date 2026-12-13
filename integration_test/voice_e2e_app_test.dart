import 'dart:io';

import 'package:ai_companion/core/voice/audio_permission_service.dart';
import 'package:ai_companion/core/voice/audio_recording_service.dart';
import 'package:ai_companion/core/voice/stt_interface.dart';
import 'package:ai_companion/core/voice/voice_conversation_controller.dart';
import 'package:ai_companion/core/voice/voice_state_manager.dart';
import 'package:ai_companion/core/voice/voice_state_models.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/features/companion/presentation/screens/companion_screen.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:ai_companion/shared/widgets/app_voice_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

class _GrantedPermissionSeam extends AudioPermissionService {
  @override
  Future<AudioPermissionStatus> checkPermission() async =>
      AudioPermissionStatus.granted;

  @override
  Future<AudioPermissionStatus> requestPermission() async =>
      AudioPermissionStatus.granted;
}

/// Controlled prerecorded WAV seam at the microphone boundary ONLY.
/// All downstream components (VoiceConversationController, SttService,
/// WhisperCppEngine, CompanionChatNotifier, GemmaLocalAiEngine, TtsService,
/// IndicTinyTamilTtsEngine, NativeAudioPlayer) run 100% real on-device.
class _PrerecordedMicSeam extends AudioRecordingService {
  final String sourceClipPath;
  bool _recording = false;
  String _tempTurnWav = '';

  _PrerecordedMicSeam(this.sourceClipPath);

  @override
  bool get isRecording => _recording;

  @override
  Future<String> startRecording({int maxDurationSeconds = 60}) async {
    final src = File(sourceClipPath);
    if (!src.existsSync()) {
      throw StateError('Missing prerecorded clip: $sourceClipPath');
    }
    _tempTurnWav =
        '/data/user/0/com.aicompanion.app.ai_companion/cache/e2e_turn_${DateTime.now().microsecondsSinceEpoch}.wav';
    File(_tempTurnWav).parent.createSync(recursive: true);
    src.copySync(_tempTurnWav);
    _recording = true;
    return _tempTurnWav;
  }

  @override
  Future<AudioRecordingResult?> stopRecording() async {
    _recording = false;
    final f = File(_tempTurnWav);
    return AudioRecordingResult(
      filePath: _tempTurnWav,
      durationMs: 2690,
      sampleRate: 16000,
      fileSizeBytes: f.existsSync() ? f.lengthSync() : 0,
    );
  }

  @override
  Future<bool> cancelRecording() async {
    _recording = false;
    final f = File(_tempTurnWav);
    if (f.existsSync()) f.deleteSync();
    return true;
  }
}

void _copyDirSync(Directory src, Directory dst) {
  if (!dst.existsSync()) dst.createSync(recursive: true);
  for (final entity in src.listSync(followLinks: false)) {
    final name = entity.uri.pathSegments.where((s) => s.isNotEmpty).last;
    if (entity is Directory) {
      _copyDirSync(entity, Directory('${dst.path}/$name'));
    } else if (entity is File) {
      final target = File('${dst.path}/$name');
      if (!target.existsSync() || target.lengthSync() != entity.lengthSync()) {
        entity.copySync(target.path);
      }
    }
  }
}

void _ensureAppModelsInAppFiles() {
  const base = '/data/user/0/com.aicompanion.app.ai_companion/files';
  final gemmaDst = File('$base/models/gemma-4-E2B-it.litertlm');
  final gemmaSrc = File('/data/local/tmp/gemma-4-E2B-it.litertlm');
  if (!gemmaDst.existsSync() && gemmaSrc.existsSync()) {
    gemmaDst.parent.createSync(recursive: true);
    gemmaSrc.copySync(gemmaDst.path);
  }
  final sttDst = File('$base/stt_models/whisper_small_q5_1/ggml-small-q5_1.bin');
  final sttSrc = File('/data/local/tmp/aria_stt_test/ggml-small-q5_1.bin');
  if (!sttDst.existsSync() && sttSrc.existsSync()) {
    sttDst.parent.createSync(recursive: true);
    sttSrc.copySync(sttDst.path);
  }
  final ttsDst = Directory('$base/tts_models/indic_tiny_ta');
  final ttsSrc = Directory('/data/local/tmp/indic_tiny_ta');
  if (!File('${ttsDst.path}/onnx/text_encoder.onnx').existsSync() &&
      ttsSrc.existsSync()) {
    _copyDirSync(ttsSrc, ttsDst);
  }
  final clipDst = File('$base/stt_test_clips/ta_q1_greeting.wav');
  final clipSrc = File('/data/local/tmp/aria_stt_test/ta_q1_greeting.wav');
  if (!clipDst.existsSync() && clipSrc.existsSync()) {
    clipDst.parent.createSync(recursive: true);
    clipSrc.copySync(clipDst.path);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Real-App E2E: CompanionScreen -> AppVoiceMicButton -> VoiceConversationController -> Whisper -> Gemma -> Indic Tiny -> NativeAudioPlayer',
    (tester) async {
      _ensureAppModelsInAppFiles();
      final tStart = DateTime.now().millisecondsSinceEpoch;
      final micSeam = _PrerecordedMicSeam(
        '/data/user/0/com.aicompanion.app.ai_companion/files/stt_test_clips/ta_q1_greeting.wav',
      );

      late WidgetRef capturedRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            audioPermissionServiceProvider.overrideWithValue(
              _GrantedPermissionSeam(),
            ),
            audioRecordingServiceProvider.overrideWithValue(micSeam),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return const CompanionScreen();
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // 1. Wait for P7 automatic Gemma 4 E2B model loading (up to 150s on emulator)
      final loadDeadline = DateTime.now().add(const Duration(seconds: 150));
      var manualTriggered = false;
      while (DateTime.now().isBefore(loadDeadline)) {
        await tester.pump(const Duration(milliseconds: 250));
        final m = capturedRef.read(modelManagerProvider).selectedModel;
        if (m.isLoaded) break;
        if (!manualTriggered &&
            DateTime.now().millisecondsSinceEpoch - tStart > 5000 &&
            m.isDownloaded) {
          manualTriggered = true;
          await capturedRef
              .read(modelManagerProvider.notifier)
              .loadModel('gemma-4-e2b');
        }
      }
      final tGemmaReady = DateTime.now().millisecondsSinceEpoch;
      expect(
        capturedRef.read(modelManagerProvider).selectedModel.isLoaded,
        isTrue,
      );

      // Select explicit Tamil STT language to avoid 2x auto-detect encoder pass
      capturedRef
          .read(companionVoiceProvider.notifier)
          .setTargetLanguage(SttLanguage.tamil);

      // 2. Tap the real AppVoiceMicButton in CompanionScreen to start listening
      final tMicStart = DateTime.now().millisecondsSinceEpoch;
      await tester.tap(find.byType(AppVoiceMicButton));
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        capturedRef.read(companionVoiceConversationProvider).phase,
        VoiceTurnPhase.listening,
      );

      // 3. Tap AppVoiceMicButton again to stop recording and run the full offline turn
      final tMicStop = DateTime.now().millisecondsSinceEpoch;
      await tester.tap(find.byType(AppVoiceMicButton));
      await tester.pump();

      // Poll until VoiceConversationController returns to idle after TTS playback completes
      final deadline = DateTime.now().add(const Duration(seconds: 180));
      while (DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 250));
        final phase = capturedRef.read(companionVoiceConversationProvider).phase;
        if (phase == VoiceTurnPhase.idle &&
            capturedRef.read(companionChatProvider).messages.length >= 3) {
          break;
        }
        if (phase == VoiceTurnPhase.error || phase == VoiceTurnPhase.missingModel) {
          fail(
            'Voice turn failed in phase=$phase: ${capturedRef.read(companionVoiceConversationProvider).errorMessage}',
          );
        }
      }
      final tTurnDone = DateTime.now().millisecondsSinceEpoch;

      final convState = capturedRef.read(companionVoiceConversationProvider);
      final chatState = capturedRef.read(companionChatProvider);
      expect(convState.phase, VoiceTurnPhase.idle);

      // Verify exactly 1 user message and 1 completed companion reply added
      final userMsgs = chatState.messages
          .where((m) => m.sender == ChatSender.user)
          .toList();
      final botMsgs = chatState.messages
          .where((m) => m.sender == ChatSender.companion && !m.isSimulated)
          .toList();
      expect(userMsgs.length, 1);
      expect(botMsgs.length, 1);
      expect(userMsgs.single.text.trim(), isNotEmpty);
      expect(botMsgs.single.text.trim(), isNotEmpty);

      debugPrint(
        'REAL_APP_E2E_METRICS gemmaReadyMs=${tGemmaReady - tStart} '
        'micStopToIdleMs=${tTurnDone - tMicStop} '
        'micDurMs=${tMicStop - tMicStart} '
        'userText=[${userMsgs.single.text}] '
        'botText=[${botMsgs.single.text}]',
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
