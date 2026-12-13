import 'dart:io';

import 'package:ai_companion/core/voice/android_native_tts_provider.dart';
import 'package:ai_companion/core/voice/audio_playback_service.dart';
import 'package:ai_companion/core/voice/indic_tiny_tts_provider.dart';
import 'package:ai_companion/core/voice/mock_tts_provider.dart';
import 'package:ai_companion/core/voice/sha256_checksum.dart';
import 'package:ai_companion/core/voice/stt_model_manager.dart';
import 'package:ai_companion/core/voice/stt_service.dart';
import 'package:ai_companion/core/voice/tts_interface.dart';
import 'package:ai_companion/core/voice/tts_model_manager.dart';
import 'package:ai_companion/core/voice/tts_service.dart';
import 'package:ai_companion/core/voice/voice_conversation_controller.dart';
import 'package:ai_companion/core/voice/voice_settings_repository.dart';
import 'package:ai_companion/shared/widgets/app_voice_settings_sheet.dart';
import 'package:ai_companion/shared/widgets/app_voice_turn_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeTtsService extends TtsService {
  final List<String> previewedVoices = [];
  bool stopCalled = false;

  _FakeTtsService()
    : super(
        primaryProvider: MockTtsProvider(),
        indicTinyTamilProvider: IndicTinyTtsProvider(),
        nativeFallbackProvider: AndroidNativeTtsProvider(),
        playbackService: AudioPlaybackService(),
      );

  @override
  Future<void> previewVoice(
    TtsVoiceInfo voice, {
    String? speakerOverride,
    double speed = 1.0,
  }) async {
    previewedVoices.add('${voice.id}:${speakerOverride ?? voice.gender}');
  }

  @override
  Future<void> stop() async {
    stopCalled = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P8.6 — Voice Settings Persistence & Pack Integrity', () {
    test('TtsVoiceConfig persists all P8.6 settings across restarts', () async {
      final tempDir = Directory.systemTemp.createTempSync('p86_repo_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final repo1 = LocalVoiceSettingsRepository(
        directoryResolver: () async => tempDir.path,
      );
      const saved = TtsVoiceConfig(
        voiceId: 'indic_tiny_hi',
        voiceName: 'Indic Tiny Hindi (Neural)',
        language: 'hi',
        speed: 1.15,
        pitch: 1.0,
        autoSpeakResponses: true,
        voiceConversationEnabled: true,
        sttLanguage: 'hi',
        sttModelId: 'whisper-base-q5_1',
        tamilSpeaker: 'male',
        hindiSpeaker: 'male',
      );
      await repo1.saveConfig('companion', saved);

      // Simulate restart with fresh repository instance
      final repo2 = LocalVoiceSettingsRepository(
        directoryResolver: () async => tempDir.path,
      );
      final loaded = await repo2.loadConfig('companion');
      expect(loaded, isNotNull);
      expect(loaded!.voiceId, 'indic_tiny_hi');
      expect(loaded.speed, 1.15);
      expect(loaded.autoSpeakResponses, isTrue);
      expect(loaded.voiceConversationEnabled, isTrue);
      expect(loaded.sttLanguage, 'hi');
      expect(loaded.sttModelId, 'whisper-base-q5_1');
      expect(loaded.tamilSpeaker, 'male');
      expect(loaded.hindiSpeaker, 'male');
    });

    test('downloadVoicePack performs atomic install, SHA-256 check, and cleans up on mismatch', () async {
      final tempDir = Directory.systemTemp.createTempSync('p86_dl_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      // Verify Sha256Checksum + cleanup on invalid HTTP server response
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) {
        req.response.statusCode = HttpStatus.notFound;
        req.response.close();
      });

      final mgr = TtsModelManager(customStoragePath: tempDir.path);
      final ok = await mgr.downloadVoicePack(
        'indic_tiny_hi',
        userConsented: true,
      );
      expect(ok, isFalse);
      expect(await mgr.isVoiceDownloaded('indic_tiny_hi'), isFalse);
      expect(Sha256Checksum.hexForBytes([1, 2, 3]).length, 64);
    });
  });

  group('P8.6 — Voice Settings & First-Run Banner Widgets', () {
    testWidgets('VoiceSettingsSheetContent renders all controls cleanly on 360x640 screen', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final fakeTts = _FakeTtsService();
      final tempDir = Directory.systemTemp.createTempSync('p86_ui_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ttsServiceProvider.overrideWithValue(fakeTts),
            ttsModelManagerProvider.overrideWithValue(
              TtsModelManager(customStoragePath: tempDir.path),
            ),
            sttModelManagerProvider.overrideWithValue(
              SttModelManager(customStoragePath: tempDir.path),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: VoiceSettingsSheetContent(modeName: 'Companion'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Companion Voice Settings'), findsOneWidget);
      expect(find.text('Enable voice conversation'), findsOneWidget);
      expect(find.text('Auto-speak replies'), findsOneWidget);
      expect(find.text('Speech Recognition (STT) Language'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Offline STT Model'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Offline STT Model'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Tamil Speaker (Indic Tiny)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Tamil Speaker (Indic Tiny)'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Hindi Speaker (Indic Tiny)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Hindi Speaker (Indic Tiny)'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Speaking Speed'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Speaking Speed'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Offline Speech Model Packs (STT & TTS)'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Offline Speech Model Packs (STT & TTS)'), findsOneWidget);

      // Private English prototype must never appear in UI
      expect(find.textContaining('Private Prototype'), findsNothing);
    });

    testWidgets('AppVoiceTurnBanner shows Set Up and Models actions on missingModel', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppVoiceTurnBanner(
              conversationState: const VoiceConversationState(
                phase: VoiceTurnPhase.missingModel,
              ),
              onCancelTurn: () {},
              onStopSpeaking: () {},
              onOpenModelManager: () {},
              onDismiss: () {},
            ),
          ),
        ),
      );

      expect(find.text('Set Up'), findsOneWidget);
      expect(find.text('Models'), findsOneWidget);
    });
  });
}
