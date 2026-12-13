import 'dart:io';

import 'package:ai_companion/core/voice/audio_permission_service.dart';
import 'package:ai_companion/core/voice/audio_recording_service.dart';
import 'package:ai_companion/core/voice/voice_conversation_controller.dart';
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

class _SwitchableMicSeam extends AudioRecordingService {
  String sourceClipPath;
  bool _recording = false;
  String _tempTurnWav = '';

  _SwitchableMicSeam(this.sourceClipPath);

  @override
  bool get isRecording => _recording;

  @override
  Future<String> startRecording({int maxDurationSeconds = 60}) async {
    final src = File(sourceClipPath);
    if (!src.existsSync()) {
      throw StateError('Missing prerecorded clip: $sourceClipPath');
    }
    _tempTurnWav =
        '/data/user/0/com.aicompanion.app.ai_companion/cache/p86_e2e_${DateTime.now().microsecondsSinceEpoch}.wav';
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
      durationMs: 3000,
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
  for (final pack in ['indic_tiny_ta', 'indic_tiny_hi']) {
    final ttsDst = Directory('$base/tts_models/$pack');
    final ttsSrc = Directory('/data/local/tmp/$pack');
    if (!File('${ttsDst.path}/onnx/text_encoder.onnx').existsSync() &&
        ttsSrc.existsSync()) {
      _copyDirSync(ttsSrc, ttsDst);
    }
  }
  for (final clip in ['hi.wav', 'hinglish.wav', 'ta_q1_greeting.wav', 'en.wav']) {
    final clipDst = File('$base/stt_test_clips/$clip');
    final clipSrc = File('/data/local/tmp/aria_stt_test/$clip');
    if (!clipDst.existsSync() && clipSrc.existsSync()) {
      clipDst.parent.createSync(recursive: true);
      clipSrc.copySync(clipDst.path);
    }
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'P8.6 Real-App Multilingual E2E: Hindi -> Hinglish -> Tamil -> English offline',
    (tester) async {
      _ensureAppModelsInAppFiles();
      const clipsDir =
          '/data/user/0/com.aicompanion.app.ai_companion/files/stt_test_clips';
      final micSeam = _SwitchableMicSeam('$clipsDir/hi.wav');
      late ProviderContainer container;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            audioPermissionServiceProvider.overrideWithValue(
              _GrantedPermissionSeam(),
            ),
            audioRecordingServiceProvider.overrideWithValue(micSeam),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return const MaterialApp(home: CompanionScreen());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Wait for P7 auto-loaded Gemma 4 E2B
      final swReady = Stopwatch()..start();
      var manualTriggered = false;
      while (swReady.elapsed.inSeconds < 150) {
        await tester.pump(const Duration(milliseconds: 250));
        final m = container.read(modelManagerProvider).selectedModel;
        if (m.isLoaded) break;
        if (!manualTriggered && swReady.elapsed.inSeconds > 5 && m.isDownloaded) {
          manualTriggered = true;
          await container.read(modelManagerProvider.notifier).loadModel('gemma-4-e2b');
        }
      }
      expect(container.read(modelManagerProvider).selectedModel.isLoaded, isTrue);

      Future<void> runVoiceTurn(String clipName, String label) async {
        micSeam.sourceClipPath = '$clipsDir/$clipName';
        final prevMsgCount = container
            .read(companionChatProvider)
            .messages
            .length;
        final swTurn = Stopwatch()..start();

        final micBtn = find.byType(AppVoiceMicButton);
        expect(micBtn, findsOneWidget);
        await tester.tap(micBtn);

        while (swTurn.elapsed.inSeconds < 20) {
          await tester.pump(const Duration(milliseconds: 100));
          if (container.read(companionVoiceConversationProvider).phase ==
              VoiceTurnPhase.listening) {
            break;
          }
        }
        expect(
          container.read(companionVoiceConversationProvider).phase,
          VoiceTurnPhase.listening,
        );

        await tester.tap(micBtn);

        bool sawSpeaking = false;
        while (swTurn.elapsed.inSeconds < 180) {
          await tester.pump(const Duration(milliseconds: 250));
          final conv = container.read(companionVoiceConversationProvider);
          final chat = container.read(companionChatProvider);
          if (conv.phase == VoiceTurnPhase.speaking) sawSpeaking = true;
          if (sawSpeaking &&
              conv.phase == VoiceTurnPhase.idle &&
              !chat.isGenerating) {
            break;
          }
        }

        final chatAfter = container.read(companionChatProvider);
        final convAfter = container.read(companionVoiceConversationProvider);
        expect(convAfter.phase, VoiceTurnPhase.idle);

        if (convAfter.statusDetail != null &&
            convAfter.statusDetail!.isNotEmpty &&
            chatAfter.messages.length == prevMsgCount) {
          // Clarification turn (e.g. unclear Hinglish 6 PM request)
          // ignore: avoid_print
          print(
            'P87_E2E[$label] CLARIFICATION ms=${swTurn.elapsedMilliseconds} raw=[${convAfter.rawRecognizedTranscript}] prompt=[${convAfter.statusDetail}]',
          );
          return;
        }

        expect(chatAfter.messages.length, greaterThanOrEqualTo(prevMsgCount + 2));
        final userMsg = chatAfter.messages[chatAfter.messages.length - 2];
        final botMsg = chatAfter.messages.last;
        expect(userMsg.sender, ChatSender.user);
        expect(botMsg.sender, ChatSender.companion);
        expect(botMsg.text.trim(), isNotEmpty);

        // ignore: avoid_print
        print(
          'P87_E2E[$label] ms=${swTurn.elapsedMilliseconds} user=[${userMsg.text}] bot=[${botMsg.text}] ${convAfter.lastLatencyMetrics?.toLogLine() ?? ""}',
        );
      }

      // 2. Hindi (offline weather) -> Hinglish (unclear 6pm clarification) -> Tamil (warm greeting) -> English (offline weather)
      await runVoiceTurn('hi.wav', 'HINDI_WEATHER');
      await runVoiceTurn('hinglish.wav', 'HINGLISH_CLARIFY');
      await runVoiceTurn('ta_q1_greeting.wav', 'TAMIL_GREETING');
      await runVoiceTurn('en.wav', 'ENGLISH_WEATHER');

      final msgs = container.read(companionChatProvider).messages;
      final lastEnBot = msgs.last.text.toLowerCase();
      expect(
        lastEnBot.contains('cannot verify') ||
            lastEnBot.contains('can’t verify') ||
            lastEnBot.contains("can't verify") ||
            lastEnBot.contains('strict on-device') ||
            lastEnBot.contains('disabled') ||
            lastEnBot.contains('unavailable'),
        isTrue,
        reason: 'Offline English weather must disclose inability to verify, got: ${msgs.last.text}',
      );
      expect(lastEnBot, isNot(contains('humid')));
      expect(lastEnBot, isNot(contains('muggy')));
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
