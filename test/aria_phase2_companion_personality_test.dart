import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/ai_prompt_manager.dart';
import 'package:ai_companion/core/ai/companion_personality.dart';
import 'package:ai_companion/core/ai/companion_system_prompt.dart';
import 'package:ai_companion/core/ai/context_budget_manager.dart';
import 'package:ai_companion/core/ai/conversational_emotion_detector.dart';
import 'package:ai_companion/core/ai/expressive_speech_metadata.dart';
import 'package:ai_companion/core/ai/language_style_detector.dart';
import 'package:ai_companion/core/ai/native_session_tracker.dart';
import 'package:ai_companion/core/ai/speech_formatter.dart';
import 'package:ai_companion/core/search/data/search_mob_client.dart';
import 'package:ai_companion/core/search/domain/search_cancellation.dart';
import 'package:ai_companion/core/search/domain/search_mob_result.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/search/domain/search_state.dart';
import 'package:ai_companion/core/search/presentation/search_settings_controller.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/core/voice/tts_interface.dart';
import 'package:ai_companion/core/voice/tts_service.dart';
import 'package:ai_companion/core/voice/tts_text_preprocessor.dart';
import 'package:ai_companion/core/voice/voice_state_manager.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';

class _Phase2RecordingRuntime implements AIRuntimeService {
  final List<String> prompts = [];
  final List<String?> systemPrompts = [];
  final List<String?> sessionKeys = [];
  List<String> nextTokens = ['Hey! What\'s up?'];
  bool manualControl = false;
  StreamController<String>? controller;

  @override
  bool get isModelLoaded => true;
  @override
  bool get isVisionReady => false;
  @override
  String get visionState => 'uninitialized';
  @override
  String? get visionFailureReason => null;
  @override
  String? activeSessionKey;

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
    return AiResponse(
      text: nextTokens.join(),
      latencyMs: 10,
      tokensGenerated: nextTokens.length,
    );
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
  }) {
    prompts.add(prompt);
    systemPrompts.add(systemPrompt);
    sessionKeys.add(sessionKey);
    activeSessionKey = sessionKey;
    if (manualControl) {
      controller = StreamController<String>();
      return controller!.stream;
    }
    return Stream.fromIterable(nextTokens);
  }
}

class _Phase2FakeSearchClient extends SearchMobClient {
  List<SearchResult> results = const [];
  int callCount = 0;

  @override
  Future<SearchMobResult> search(
    String rawQuery, {
    int port = SearchSettings.defaultPort,
    int maxResults = SearchSettings.defaultMaxResults,
    SearchCancellation? cancellation,
  }) async {
    callCount++;
    return SearchMobResult.success(results);
  }
}

class _Phase2SpyTtsService extends TtsService {
  final List<String> spokenTexts = [];
  final List<ExpressiveSpeechMetadata?> receivedMetadata = [];
  final List<void Function()?> pendingDoneCallbacks = [];
  bool deferCompletion = false;
  int stopCount = 0;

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
    spokenTexts.add(rawText);
    receivedMetadata.add(speechMetadata);
    if (deferCompletion) {
      pendingDoneCallbacks.add(onDone);
    } else {
      onDone?.call();
    }
  }

  @override
  Future<void> stop() async {
    stopCount++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const emotionDetector = ConversationalEmotionDetector();
  const promptManager = AiPromptManager();
  const speechFormatter = MultilingualSpeechFormatter();

  group('ARIA Phase 2 — Companion Personality & Prompt Design', () {
    test(
      '1. Companion prompt establishes warm buddy persona, AI honesty, and spoken-friendly style within compact token budget',
      () {
        final englishPrompt = CompanionSystemPrompt.build(
          companionName: 'Aria',
          personality: CompanionPersonality.playful,
          detectedStyle: ConversationLanguageStyle.english,
        );

        expect(englishPrompt, contains('Rules:'));
        expect(englishPrompt, contains('Spoken-friendly style:'));
        expect(englishPrompt, contains('without pretending to be human'));
        expect(englishPrompt, contains('NEVER prefix replies'));
        expect(englishPrompt, contains('As an AI'));
        expect(englishPrompt, contains('1-2 short sentences for casual chat'));
        // English prompt uses English buddy examples instead of Tanglish examples
        expect(englishPrompt, contains('Tone Examples'));
        expect(englishPrompt, isNot(contains('Enna panra?')));

        // Token budget remains compact (< 1,550 estimated tokens out of 3,384 effective input tokens)
        final estimatedTokens = ContextBudgetManager.estimateTokens(
          englishPrompt,
        );
        expect(estimatedTokens, lessThan(1550));
      },
    );

    test(
      '2. AI Chat Mode remains completely isolated from Companion buddy personality',
      () {
        final companionPrompt = promptManager.getSystemPrompt(
          mode: AiMode.companion,
          detectedStyle: ConversationLanguageStyle.english,
        );
        final aiChatPrompt = promptManager.getSystemPrompt(
          mode: AiMode.aiChat,
          detectedStyle: ConversationLanguageStyle.english,
        );

        expect(companionPrompt, contains('AI buddy'));
        expect(companionPrompt, contains('Spoken-friendly style:'));
        expect(aiChatPrompt, isNot(contains('AI buddy')));
        expect(aiChatPrompt, isNot(contains('Spoken-friendly style:')));
        expect(
          aiChatPrompt,
          contains('No playful companion slang'),
        );
      },
    );

    test(
      '3. Multilingual Companion prompts adapt cleanly across English, Tamil, Tanglish, Hindi, and Hinglish',
      () {
        for (final style in ConversationLanguageStyle.values) {
          final prompt = CompanionSystemPrompt.build(
            companionName: 'Aria',
            personality: CompanionPersonality.cheerful,
            detectedStyle: style,
          );
          expect(prompt, contains('Active Turn Language Directive:'));
          expect(prompt, contains(style.displayName));
        }

        final tamilPrompt = CompanionSystemPrompt.build(
          companionName: 'Aria',
          personality: CompanionPersonality.cheerful,
          detectedStyle: ConversationLanguageStyle.tamilScript,
        );
        expect(tamilPrompt, contains('TAMIL SCRIPT'));
        expect(
          ContextBudgetManager.estimateTokens(tamilPrompt),
          lessThan(1700),
        );

        final tanglishPrompt = CompanionSystemPrompt.build(
          companionName: 'Aria',
          personality: CompanionPersonality.cheerful,
          detectedStyle: ConversationLanguageStyle.tanglish,
        );
        expect(tanglishPrompt, contains('Enna panra?'));
        expect(
          ContextBudgetManager.estimateTokens(tanglishPrompt),
          lessThan(1700),
        );
      },
    );
  });

  group('ARIA Phase 2 — Emotion Adaptation & Conversational Follow-Ups', () {
    test(
      '4. Detects tiredness, rough days, anger, boredom, happiness, stress, and neutral accurately',
      () {
        expect(
          emotionDetector.detectEmotion("I'm really tired."),
          ConversationalEmotion.sadDisappointed,
        );
        expect(
          emotionDetector.detectEmotion("I don't feel good today."),
          ConversationalEmotion.sadDisappointed,
        );
        expect(
          emotionDetector.detectEmotion("I'm so angry right now!"),
          ConversationalEmotion.frustratedAngry,
        );
        expect(
          emotionDetector.detectEmotion("I'm bored."),
          ConversationalEmotion.bored,
        );
        expect(
          emotionDetector.detectEmotion('I passed my exam!'),
          ConversationalEmotion.happyExcited,
        );
        expect(
          emotionDetector.detectEmotion("I'm so stressed about tomorrow."),
          ConversationalEmotion.stressedWorried,
        );
        expect(
          emotionDetector.detectEmotion('Explain black holes.'),
          ConversationalEmotion.neutral,
        );
      },
    );

    test(
      '5. Recognizes natural follow-ups ("Okay.", "Tell me more.", "What happened next?", "What about tomorrow?", "What do you think?")',
      () {
        const followUps = [
          'Why?',
          'Tell me more.',
          'What happened next?',
          'Okay.',
          'Really?',
          'What about tomorrow?',
          'What do you think?',
        ];
        for (final q in followUps) {
          expect(
            emotionDetector.isFollowUpQuery(q),
            isTrue,
            reason: 'Expected "$q" to be detected as a follow-up query',
          );
        }
      },
    );

    test(
      '6. Companion continuation grounds short acceptance ("Okay.") in ARIA\'s immediately preceding suggestion without leaking into AI Chat',
      () async {
        final runtime = _Phase2RecordingRuntime();
        final container = ProviderContainer(
          overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
        );
        addTearDown(container.dispose);

        final companion = container.read(companionChatProvider.notifier);
        runtime.nextTokens = [
          'Wanna do something fun? We could play a guessing game!',
        ];
        await companion.sendMessage("I'm bored.");
        await Future<void>.delayed(const Duration(milliseconds: 60));

        runtime.nextTokens = [
          'Nice! I am thinking of something. Ready for your first clue?',
        ];
        await companion.sendMessage('Okay.');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(runtime.prompts.length, 2);
        expect(runtime.prompts[1], contains('Continuation Directive:'));
        expect(runtime.prompts[1], contains('play a guessing game'));

        // Verify AI Chat Mode does NOT inject Companion suggestion continuation
        final aiChat = container.read(aiChatProvider.notifier);
        runtime.nextTokens = ['Sure, I can explain binary trees.'];
        await aiChat.sendMessage('Can you explain binary trees?');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        runtime.nextTokens = ['A binary tree has at most two children.'];
        await aiChat.sendMessage('Okay.');
        await Future<void>.delayed(const Duration(milliseconds: 60));

        expect(
          runtime.prompts.last,
          isNot(contains('directly following your last message')),
        );
      },
    );
  });

  group('ARIA Phase 2 — Speech-Friendly Text & Lifecycle Safety', () {
    test(
      '7. Display text preserves citations & URLs while spoken text strips citations, URLs, markdown, and internal labels without losing facts',
      () {
        const raw =
            '## Weather Update\n'
            'Chennai is **32°C** today with 65% humidity [1][2]. '
            'Check [IMD Forecast](https://mausam.imd.gov.in/chennai) or https://example.com/weather for alerts. '
            '[Page 3] [Inference interrupted: test]';

        final formatted = speechFormatter.formatResponse(raw);

        // Display text retains exact original formatting and citations
        expect(formatted.displayText, equals(raw));

        // Speech text removes citations, raw URLs, markdown headings, and internal labels
        expect(formatted.speechText, isNot(contains('[1]')));
        expect(formatted.speechText, isNot(contains('[2]')));
        expect(formatted.speechText, isNot(contains('[Page 3]')));
        expect(formatted.speechText, isNot(contains('Inference interrupted')));
        expect(formatted.speechText, isNot(contains('https://')));
        expect(formatted.speechText, isNot(contains('##')));
        expect(formatted.speechText, isNot(contains('**')));

        // Meaningful numbers, facts, and anchor text are preserved
        expect(formatted.speechText, contains('32°C'));
        expect(formatted.speechText, contains('65%'));
        expect(formatted.speechText, contains('IMD Forecast'));

        // TtsTextPreprocessor also cleanly strips citations & internal brackets
        final ttsReady = TtsTextPreprocessor.preprocessForCompanion(raw);
        expect(ttsReady, isNot(contains('[1]')));
        expect(ttsReady, isNot(contains('[2]')));
        expect(ttsReady, isNot(contains('https://')));
        expect(ttsReady, contains('32°C'));
        expect(ttsReady, contains('65%'));
      },
    );

    test(
      '8. VoiceStateManager forwards ExpressiveSpeechMetadata, deduplicates active messageId, and blocks stale onDone callbacks',
      () async {
        final spyTts = _Phase2SpyTtsService()..deferCompletion = true;
        final container = ProviderContainer(
          overrides: [ttsServiceProvider.overrideWithValue(spyTts)],
        );
        addTearDown(container.dispose);

        final voiceNotifier = container.read(companionVoiceProvider.notifier);
        const meta = ExpressiveSpeechMetadata(
          emotion: VoiceEmotion.playful,
          style: SpeakingStyle.conversational,
          pace: 1.04,
          pitch: 1.03,
        );

        await voiceNotifier.speakMessage(
          'Hey! Ready for your first clue?',
          speechMetadata: meta,
          messageId: 'msg_1',
        );

        expect(spyTts.spokenTexts.length, 1);
        expect(spyTts.receivedMetadata.single?.emotion, VoiceEmotion.playful);
        expect(
          container.read(companionVoiceProvider).currentSpokenMessageId,
          'msg_1',
        );

        // Duplicate call for the same active messageId is ignored
        await voiceNotifier.speakMessage(
          'Hey! Ready for your first clue?',
          speechMetadata: meta,
          messageId: 'msg_1',
        );
        expect(spyTts.spokenTexts.length, 1);

        // Stop speech and start a new utterance; firing old onDone must NOT clear new state
        await voiceNotifier.stopSpeaking();
        final staleDone = spyTts.pendingDoneCallbacks.first;

        await voiceNotifier.speakMessage('Second message!', messageId: 'msg_2');
        expect(container.read(companionVoiceProvider).isTtsSpeaking, isTrue);
        expect(
          container.read(companionVoiceProvider).currentSpokenMessageId,
          'msg_2',
        );

        // Trigger stale callback from msg_1
        staleDone?.call();
        expect(container.read(companionVoiceProvider).isTtsSpeaking, isTrue);
        expect(
          container.read(companionVoiceProvider).currentSpokenMessageId,
          'msg_2',
        );

        // Empty text is safely ignored
        await voiceNotifier.speakMessage('   ', messageId: 'msg_empty');
        expect(spyTts.spokenTexts.length, 2);
      },
    );

    test(
      '9. SearchMob citations stay intact in display text while speechText strips citation brackets, and cancelled turns stay cold without stale speech',
      () async {
        final runtime = _Phase2RecordingRuntime();
        final fakeSearch = _Phase2FakeSearchClient()
          ..results = const [
            SearchResult(
              index: 1,
              title: 'Tamil Nadu Government',
              url: 'https://www.tn.gov.in',
              snippet: 'M.K. Stalin is the Chief Minister of Tamil Nadu.',
            ),
          ];

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            searchMobClientProvider.overrideWithValue(fakeSearch),
          ],
        );
        addTearDown(container.dispose);

        await container.read(searchSettingsProvider.notifier).setEnabled(true);
        final companion = container.read(companionChatProvider.notifier);

        runtime.nextTokens = [
          'M.K. Stalin is the current Chief Minister of Tamil Nadu [1].',
        ];
        await companion.sendMessage(
          'Who is the current Chief Minister of Tamil Nadu?',
        );
        await Future<void>.delayed(const Duration(milliseconds: 60));

        final state = container.read(companionChatProvider);
        expect(state.searchState, SearchExecutionState.searchCompleted);
        final msg = state.messages.last;
        expect(msg.searchSources?.length, 1);
        expect(msg.displayText, contains('[1]'));
        expect(msg.effectiveSpeechText, isNot(contains('[1]')));
        expect(msg.effectiveSpeechText, contains('M.K. Stalin'));

        // Cancelled generation does not populate speechText or leave warm session
        runtime.manualControl = true;
        unawaited(companion.sendMessage('Tell me a story'));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        runtime.controller!.add('Once upon a time...');
        await Future<void>.delayed(const Duration(milliseconds: 20));

        companion.cancelGeneration();
        await runtime.controller!.close();

        final afterCancel = container.read(companionChatProvider);
        expect(afterCancel.isGenerating, isFalse);
        expect(afterCancel.messages.last.speechText, isNull);
        expect(
          container.read(nativeSessionTrackerProvider).activeSessionKey,
          isNull,
        );
      },
    );
  });
}
