import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/expressive_speech_metadata.dart';
import 'package:ai_companion/core/ai/speech_formatter.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/core/voice/tts_interface.dart';
import 'package:ai_companion/core/voice/tts_service.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_chat/presentation/screens/ai_chat_screen.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/features/companion/presentation/screens/companion_screen.dart';
import 'package:ai_companion/shared/models/chat_message.dart';

class _StubAiRuntime implements AIRuntimeService {
  final String replyText;
  _StubAiRuntime(this.replyText);

  @override
  bool get isModelLoaded => true;
  @override
  bool get isVisionReady => false;
  @override
  String get visionState => 'uninitialized';
  @override
  String? get visionFailureReason => null;
  @override
  String? get activeSessionKey => null;

  @override
  Future<String> getModelDirectory() async => '/tmp';
  @override
  Future<Map<String, dynamic>> getStorageInfo() async => {};
  @override
  Future<Map<String, dynamic>> validateModel(String modelPath) async => {
    'isValid': true,
  };
  @override
  Future<bool> initializeModel({
    required String modelPath,
    String backend = 'CPU',
  }) async => true;
  @override
  Future<bool> unloadModel() async => true;
  @override
  Future<Map<String, dynamic>> getStatus() async => {'isLoaded': true};

  @override
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  }) async {
    return AiResponse(text: replyText, latencyMs: 10, tokensGenerated: 8);
  }

  @override
  Stream<String> generateStream({
    void Function(int generation, int conversation)? onNativeTrace,
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<List<int>>? imageBytes,
    List<List<int>>? audioBytes,
    List<String>? imagePaths,
  }) async* {
    yield replyText;
  }
}

class _CapturingTtsService extends TtsService {
  final List<String> spokenInputs = [];

  @override
  Future<void> speakText(
    String rawText, {
    required String modeName,
    TtsVoiceConfig? config,
    ExpressiveSpeechMetadata? speechMetadata,
    String? detectedLanguage,
    bool hasFactualSearchSources = false,
    void Function()? onDone,
  }) async {
    spokenInputs.add(rawText);
    onDone?.call();
  }
}

void main() {
  const formatter = MultilingualSpeechFormatter();

  group('MultilingualSpeechFormatter Core Unit Tests', () {
    test('1. Pure Tamil remains unchanged', () {
      const input = 'நீ இன்று கல்லூரிக்குச் சென்றாயா?';
      final result = formatter.formatResponse(input);

      expect(result.originalText, input);
      expect(result.displayText, input);
      expect(result.speechText, input);
      expect(result.detectedLanguage, SpeechFormattedLanguage.pureTamil);
      expect(result.conversionStatus, SpeechConversionStatus.unchanged);
    });

    test('2. Pure English remains unchanged', () {
      const input = 'Hey! How are you doing today?';
      final result = formatter.formatResponse(input);

      expect(result.displayText, input);
      expect(result.speechText, input);
      expect(result.detectedLanguage, SpeechFormattedLanguage.pureEnglish);
      expect(result.conversionStatus, SpeechConversionStatus.unchanged);
    });

    test('3. Romanized Tamil converts accurately to Tamil script', () {
      const input = 'Naan inga iruken da! Nee enna panra?';
      final result = formatter.formatResponse(input);

      expect(result.displayText, input);
      expect(result.speechText, 'நான் இங்க இருக்கேன் டா! நீ என்ன பண்ற?');
      expect(result.detectedLanguage, SpeechFormattedLanguage.romanizedTamil);
      expect(result.conversionStatus, SpeechConversionStatus.converted);
    });

    test('4. Natural Tanglish preserves English words and converts Tamil', () {
      const input =
          'Hey machi! Innaiku college poitiya? Assignment complete pannitiya?';
      final result = formatter.formatResponse(input);

      expect(result.displayText, input);
      expect(
        result.speechText,
        'Hey மச்சி! இன்னைக்கு college போயிட்டியா? Assignment complete பண்ணிட்டியா?',
      );
      expect(result.detectedLanguage, SpeechFormattedLanguage.tanglish);
      expect(
        result.conversionStatus,
        SpeechConversionStatus.partiallyConverted,
      );
    });

    test('5. Tamil-English mixed technical sentence preserves tech terms', () {
      const input = 'Naan Flutter project complete panniten.';
      final result = formatter.formatResponse(input);

      expect(result.displayText, input);
      expect(result.speechText, 'நான் Flutter project complete பண்ணிட்டேன்.');
      expect(result.detectedLanguage, SpeechFormattedLanguage.tanglish);
    });

    test('6. Hindi Devanagari remains unchanged', () {
      const input = 'आज कॉलेज गए थे?';
      final result = formatter.formatResponse(input);

      expect(result.displayText, input);
      expect(result.speechText, input);
      expect(result.detectedLanguage, SpeechFormattedLanguage.hindi);
      expect(result.conversionStatus, SpeechConversionStatus.unchanged);
    });

    test('7. Hinglish preserves existing Hinglish behavior', () {
      const input = 'Aaj college gaya tha? Assignment complete kiya?';
      final result = formatter.formatResponse(input);

      expect(result.displayText, input);
      expect(result.speechText, input);
      expect(result.detectedLanguage, SpeechFormattedLanguage.hinglish);
      expect(result.conversionStatus, SpeechConversionStatus.unchanged);
    });

    test('8. Numbers and alphanumeric codes remain intact', () {
      const input = 'Naan 2026 la ESP32 v2 project 100% complete panniten.';
      final result = formatter.formatResponse(input);

      expect(result.speechText, contains('2026'));
      expect(result.speechText, contains('ESP32'));
      expect(result.speechText, contains('v2'));
      expect(result.speechText, contains('100%'));
      expect(result.speechText, contains('நான்'));
      expect(result.speechText, contains('பண்ணிட்டேன்'));
    });

    test('9. Punctuation and newlines are preserved exactly', () {
      const input = 'Naan varen!\nNee ready ah? Seri, poitu varen...';
      final result = formatter.formatResponse(input);

      expect(
        result.speechText,
        'நான் வரேன்!\nநீ ready ஆ? சரி, போயிட்டு வரேன்...',
      );
    });

    test('10. Emojis are preserved in both displayText and speechText', () {
      const input = 'Romba super da! 😊🔥 Unakku pudichirukku ah? ❤️';
      final result = formatter.formatResponse(input);

      expect(result.displayText, input);
      expect(
        result.speechText,
        'ரொம்ப super டா! 😊🔥 உனக்கு புடிச்சிருக்கு ஆ? ❤️',
      );
    });

    test('11. Technical terminology and code blocks are never corrupted', () {
      const input =
          'Naan Android, Python, GitHub, Gemma AI API ellam `flutter pub get` la test panniten.';
      final result = formatter.formatResponse(input);

      expect(result.speechText, contains('Android'));
      expect(result.speechText, contains('Python'));
      expect(result.speechText, contains('GitHub'));
      expect(result.speechText, contains('Gemma AI API'));
      expect(result.speechText, contains('`flutter pub get`'));
      expect(result.speechText, contains('நான்'));
      expect(result.speechText, contains('பண்ணிட்டேன்'));
    });

    test('12. Proper nouns and unknown words are safely preserved', () {
      const input = 'Naan Karthik kooda Coimbatore la Zyloxify paarthen.';
      final result = formatter.formatResponse(input);

      expect(result.speechText, contains('Karthik'));
      expect(result.speechText, contains('Coimbatore'));
      expect(result.speechText, contains('Zyloxify'));
      expect(result.speechText, contains('நான்'));
      expect(result.speechText, contains('கூட'));
      expect(result.speechText, contains('பார்த்தேன்'));
    });

    test('13. Empty and whitespace input handled safely', () {
      final empty = formatter.formatResponse('');
      final spaces = formatter.formatResponse('   ');

      expect(empty.displayText, '');
      expect(empty.speechText, '');
      expect(empty.detectedLanguage, SpeechFormattedLanguage.unknown);
      expect(empty.conversionStatus, SpeechConversionStatus.unchanged);

      expect(spaces.displayText, '   ');
      expect(spaces.speechText, '   ');
    });

    test(
      '14. Already Tamil-script and mixed-script sentences handled safely',
      () {
        const input = 'வணக்கம் da! Flutter project சூப்பர் ah irukku.';
        final result = formatter.formatResponse(input);

        expect(result.displayText, input);
        expect(
          result.speechText,
          'வணக்கம் டா! Flutter project சூப்பர் ஆ இருக்கு.',
        );
        expect(result.detectedLanguage, SpeechFormattedLanguage.mixedScript);
        expect(
          result.conversionStatus,
          SpeechConversionStatus.partiallyConverted,
        );
      },
    );

    test('15. Uppercase, lowercase, and Tanglish spelling variations', () {
      const input1 = 'NAAN INGA IRUKKEN DA! NEE YENNA PANDRA?';
      const input2 = 'nan iniku irukaen machan, saptiya?';

      final r1 = formatter.formatResponse(input1);
      final r2 = formatter.formatResponse(input2);

      expect(r1.speechText, 'நான் இங்க இருக்கேன் டா! நீ என்ன பண்ற?');
      expect(r2.speechText, 'நான் இன்னைக்கு இருக்கேன் மச்சான், சாப்பிட்டியா?');
    });

    test('16. Ambiguous Latin words and pure English fallback safety', () {
      const input = 'It is on the line so do not go in.';
      final result = formatter.formatResponse(input);

      expect(result.speechText, input);
      expect(result.detectedLanguage, SpeechFormattedLanguage.pureEnglish);
      expect(result.conversionStatus, SpeechConversionStatus.unchanged);
    });

    test('17. Idempotency & original response immutability', () {
      const input = 'Naan inga iruken da! Nee enna panra?';
      final first = formatter.formatResponse(input);
      final second = formatter.formatResponse(first.speechText);

      expect(first.originalText, input);
      expect(first.displayText, input);
      expect(second.speechText, first.speechText);
    });
  });

  group('Mode Integration, Persistence & TTS Pipeline Tests', () {
    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('com.aicompanion.app/audio_events'),
            (call) async => null,
          );
    });
    test(
      '18. Backward compatibility: old ChatMessage JSON without speechText loads and speaks safely',
      () {
        final legacyJson = {
          'id': 'msg_legacy_1',
          'text': 'Naan inga iruken da!',
          'sender': 'companion',
          'timestamp': '2026-11-10T10:00:00.000Z',
        };

        final msg = ChatMessage.fromJson(legacyJson);
        expect(msg.text, 'Naan inga iruken da!');
        expect(msg.displayText, 'Naan inga iruken da!');
        expect(msg.speechText, isNull);
        expect(msg.effectiveSpeechText, 'Naan inga iruken da!');

        final encoded =
            jsonDecode(jsonEncode(msg.toJson())) as Map<String, dynamic>;
        expect(encoded.containsKey('speechText'), isFalse);
      },
    );

    test(
      '19. Companion Mode stores original displayText and formatted speechText',
      () async {
        const gemmaOutput = 'Naan inga iruken da! Nee enna panra?';
        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(
              _StubAiRuntime(gemmaOutput),
            ),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(companionChatProvider.notifier);
        await notifier.sendMessage('Enna panra?');
        await Future<void>.delayed(Duration.zero);

        final messages = container.read(companionChatProvider).messages;
        final reply = messages.last;

        expect(reply.sender, ChatSender.companion);
        expect(reply.text, gemmaOutput);
        expect(reply.displayText, gemmaOutput);
        expect(reply.speechText, 'நான் இங்க இருக்கேன் டா! நீ என்ன பண்ற?');
        expect(
          reply.detectedLanguage,
          SpeechFormattedLanguage.romanizedTamil.name,
        );
      },
    );

    test(
      '20. AI Chat Mode stores original displayText and formatted speechText',
      () async {
        const gemmaOutput = 'Flutter la Riverpod romba clean ah irukku.';
        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(
              _StubAiRuntime(gemmaOutput),
            ),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(aiChatProvider.notifier);
        await notifier.sendMessage('Flutter la Riverpod epdi work aagum?');
        await Future<void>.delayed(Duration.zero);

        final messages = container.read(aiChatProvider).messages;
        final reply = messages.last;

        expect(reply.sender, ChatSender.assistant);
        expect(reply.text, gemmaOutput);
        expect(reply.displayText, gemmaOutput);
        expect(reply.speechText, 'Flutter ல Riverpod ரொம்ப clean ஆ இருக்கு.');
      },
    );

    testWidgets(
      '21. Listen button in Companion Mode sends speechText (not displayText) to TTS',
      (tester) async {
        const display = 'Naan inga iruken da!';
        final capturingTts = _CapturingTtsService();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(_StubAiRuntime(display)),
            ttsServiceProvider.overrideWithValue(capturingTts),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: CompanionScreen()),
          ),
        );

        await tester.runAsync(() async {
          await container
              .read(companionChatProvider.notifier)
              .sendMessage('Enna panra?');
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pump();

        expect(find.text(display), findsOneWidget);
        expect(find.text('Listen'), findsWidgets);

        await tester.tap(find.text('Listen').last);
        await tester.pump();

        expect(capturingTts.spokenInputs, isNotEmpty);
        expect(capturingTts.spokenInputs.first, 'நான் இங்க இருக்கேன் டா!');
      },
    );

    testWidgets(
      '22. Listen button in AI Chat Mode sends speechText (not displayText) to TTS',
      (tester) async {
        const display = 'Naan Flutter project complete panniten.';
        final capturingTts = _CapturingTtsService();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(_StubAiRuntime(display)),
            ttsServiceProvider.overrideWithValue(capturingTts),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: AIChatScreen()),
          ),
        );

        await tester.runAsync(() async {
          await container
              .read(aiChatProvider.notifier)
              .sendMessage('Project status?');
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pump();

        expect(find.text(display), findsOneWidget);
        expect(find.text('Listen'), findsWidgets);

        await tester.tap(find.text('Listen').last);
        await tester.pump();

        expect(capturingTts.spokenInputs, isNotEmpty);
        expect(
          capturingTts.spokenInputs.first,
          'நான் Flutter project complete பண்ணிட்டேன்.',
        );
      },
    );

    test(
      '24. Markdown tables and syntax are converted to clean speechText without pipe characters',
      () {
        const tableInput = '''Here is the comparison:

| Memory | Volatility | Speed |
| :--- | :--- | :--- |
| **RAM** | Volatile | Fast |
| **ROM** | Non-Volatile | Slower |

**Key takeaway:** Choose according to requirements.''';

        final result = formatter.formatResponse(tableInput);

        // Display text retains markdown
        expect(result.displayText, tableInput);

        // Speech text MUST NOT contain pipe characters or delimiter lines
        expect(result.speechText, isNot(contains('|')));
        expect(result.speechText, isNot(contains(':---')));
        expect(result.speechText, isNot(contains('**')));

        // Speech text must contain the natural readable lines
        expect(result.speechText, contains('RAM: Volatile, Fast.'));
        expect(result.speechText, contains('ROM: Non-Volatile, Slower.'));
        expect(
          result.speechText,
          contains('Key takeaway: Choose according to requirements.'),
        );
      },
    );

    test(
      '25. Multilingual Markdown tables convert safely for TTS in Tamil and Tanglish',
      () {
        const tamilTable = '''### நினைவக ஒப்பீடு
| சாதனம் | வகை |
| :--- | :--- |
| **ESP32** | மைக்ரோகண்ட்ரோலர் |
| **Raspberry Pi** | மினி கணினி |''';

        final result = formatter.formatResponse(tamilTable);

        // No pipes or hashes in speechText
        expect(result.speechText, isNot(contains('|')));
        expect(result.speechText, isNot(contains('###')));
        expect(result.speechText, isNot(contains(':---')));

        expect(result.speechText, contains('நினைவக ஒப்பீடு'));
        expect(result.speechText, contains('ESP32: மைக்ரோகண்ட்ரோலர்.'));
        expect(result.speechText, contains('Raspberry Pi: மினி கணினி.'));
      },
    );

    test('26. Formatter latency benchmark (pure Dart overhead)', () {
      const sample =
          'Hey machi! Innaiku Flutter project complete panniten. '
          'Naan Android app la Gemma AI API test pannitu iruken da!';
      final sw = Stopwatch()..start();
      const iterations = 1000;
      for (var i = 0; i < iterations; i++) {
        formatter.formatResponse(sample);
      }
      sw.stop();
      final avgMicros = sw.elapsedMicroseconds / iterations;
      // Verify lightweight sub-millisecond execution per response
      expect(avgMicros, lessThan(1000));
      // ignore: avoid_print
      print(
        'Formatter benchmark: $iterations iterations in ${sw.elapsedMilliseconds}ms '
        '(avg ${avgMicros.toStringAsFixed(2)} us/response)',
      );
    });
  });
}
