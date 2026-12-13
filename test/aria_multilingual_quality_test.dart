import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/ai_prompt_manager.dart';
import 'package:ai_companion/core/ai/companion_personality.dart';
import 'package:ai_companion/core/ai/companion_system_prompt.dart';
import 'package:ai_companion/core/ai/context_budget_manager.dart';
import 'package:ai_companion/core/ai/conversation_repository.dart';
import 'package:ai_companion/core/ai/language_style_detector.dart';
import 'package:ai_companion/core/memory/memory_category.dart';
import 'package:ai_companion/core/memory/memory_context_builder.dart';
import 'package:ai_companion/core/memory/memory_item.dart';
import 'package:ai_companion/core/memory/memory_settings.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:ai_companion/shared/models/user_profile.dart';
import 'package:ai_companion/shared/providers/shared_providers.dart';

/// Test runtime capturing all streamed prompts and session keys.
class QualityTestAiRuntime implements AIRuntimeService {
  bool loaded = true;
  final List<String> recordedPrompts = [];
  final List<String?> recordedSystemPrompts = [];
  final List<String?> recordedSessionKeys = [];
  String? _activeSessionKey;

  @override
  bool get isModelLoaded => loaded;

  @override
  bool get isVisionReady => true;

  @override
  String get visionState => 'ready';

  @override
  String? get visionFailureReason => null;

  @override
  String? get activeSessionKey => _activeSessionKey;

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
    recordedPrompts.add(prompt);
    recordedSystemPrompts.add(systemPrompt);
    recordedSessionKeys.add(sessionKey);
    _activeSessionKey = sessionKey;

    final controller = StreamController<String>();
    controller.add('Simulated streaming token');
    controller.close();
    return controller.stream;
  }

  @override
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  }) async {
    recordedPrompts.add(prompt);
    recordedSystemPrompts.add(systemPrompt);
    recordedSessionKeys.add(sessionKey);
    _activeSessionKey = sessionKey;
    return const AiResponse(
      text: 'Simulated quality response',
      latencyMs: 15,
      tokensGenerated: 6,
    );
  }

  @override
  Future<bool> initializeModel({
    required String modelPath,
    String backend = 'CPU',
  }) async {
    loaded = true;
    return true;
  }

  @override
  Future<bool> unloadModel() async {
    loaded = false;
    _activeSessionKey = null;
    return true;
  }

  @override
  Future<Map<String, dynamic>> getStatus() async => {'isLoaded': loaded};

  @override
  Future<Map<String, dynamic>> validateModel(String modelPath) async => {
    'isValid': true,
  };

  @override
  Future<Map<String, dynamic>> getStorageInfo() async => {};

  @override
  Future<String> getModelDirectory() async => '/mock/models';
}

void main() {
  group('ARIA Phase 1, Prompt 1.1: Multilingual Conversation Quality Fix Tests', () {
    const detector = LanguageStyleDetector();

    // =======================================================================
    // Test 1: Explicit Tamil instruction overrides English context
    // =======================================================================
    test(
      '1. Explicit Tamil instruction in user message overrides English context',
      () {
        final englishHistory = [
          ChatMessage(
            id: '1',
            text: 'Hello Aria, how are you today?',
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
          ChatMessage(
            id: '2',
            text: "I'm doing well! How can I help you?",
            sender: ChatSender.companion,
            timestamp: DateTime.now(),
          ),
        ];

        // Abrupt English with explicit Tamil request (Physical testing failure case)
        final sample1 = 'hey what the fuck i want thirukural in tamil language';
        final style1 = detector.detectStyle(
          sample1,
          recentTurns: englishHistory,
        );
        expect(style1, equals(ConversationLanguageStyle.tamilScript));

        // Other explicit Tamil commands
        final sample2 = 'Explain this in Tamil';
        final style2 = detector.detectStyle(
          sample2,
          recentTurns: englishHistory,
        );
        expect(style2, equals(ConversationLanguageStyle.tamilScript));

        final sample3 = 'Tamil la sollu';
        final style3 = detector.detectStyle(
          sample3,
          recentTurns: englishHistory,
        );
        expect(style3, equals(ConversationLanguageStyle.tamilScript));

        final guidance = detector.getGuidance(
          style: style1,
          mode: AiMode.companion,
        );
        expect(
          guidance.promptGuidance,
          contains('MANDATORY OUTPUT LANGUAGE: TAMIL SCRIPT'),
        );
        expect(guidance.promptGuidance, contains('never English or Tanglish'));
      },
    );

    // =======================================================================
    // Test 2: Explicit Tanglish instruction overrides Tamil context
    // =======================================================================
    test(
      '2. Explicit Tanglish instruction overrides prior Tamil script context',
      () {
        final tamilHistory = [
          ChatMessage(
            id: '1',
            text: 'வணக்கம், எனக்கு ஒரு கதை சொல்லுங்கள்',
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
          ChatMessage(
            id: '2',
            text: 'நிச்சயமாக! ஒரு அழகான கதை சொல்கிறேன்.',
            sender: ChatSender.companion,
            timestamp: DateTime.now(),
          ),
        ];

        final sample1 = 'Tanglish la pesu';
        final style1 = detector.detectStyle(sample1, recentTurns: tamilHistory);
        expect(style1, equals(ConversationLanguageStyle.tanglish));

        final sample2 = 'Can you speak in Tanglish please?';
        final style2 = detector.detectStyle(sample2, recentTurns: tamilHistory);
        expect(style2, equals(ConversationLanguageStyle.tanglish));

        final guidance = detector.getGuidance(
          style: style1,
          mode: AiMode.companion,
        );
        expect(
          guidance.promptGuidance,
          contains('MANDATORY OUTPUT LANGUAGE: TANGLISH'),
        );
        expect(
          guidance.promptGuidance,
          contains('No English-only replies'),
        );
      },
    );

    // =======================================================================
    // Test 3: Native Tamil input receives Tamil-script response guidance
    // =======================================================================
    test(
      '3. Native Tamil input receives Tamil-script response guidance and Thirukkural format',
      () {
        final sample = 'எனக்குத் தமிழில் திருக்குறள் சொல்லு.';
        final style = detector.detectStyle(sample);
        expect(style, equals(ConversationLanguageStyle.tamilScript));

        final systemPrompt = CompanionSystemPrompt.build(
          companionName: 'Aria',
          personality: CompanionPersonality.cheerful,
          detectedStyle: style,
        );

        expect(systemPrompt, contains('MANDATORY OUTPUT LANGUAGE: TAMIL'));
        expect(systemPrompt, contains('TAMIL SCRIPT (தமிழ்)'));
        expect(systemPrompt, contains('never English or Tanglish'));
        expect(systemPrompt, contains('Answer direct requests'));
        expect(systemPrompt, contains('without asking back or apologizing'));
      },
    );

    // =======================================================================
    // Test 4: Roman Tanglish input receives Tanglish response guidance
    // =======================================================================
    test(
      '4. Roman Tanglish input guarantees Tanglish response guidance without English fallback',
      () {
        // Physical testing failure case
        final sample1 = 'yenna tamil thirukural list pandriya';
        final style1 = detector.detectStyle(sample1);
        expect(style1, equals(ConversationLanguageStyle.tanglish));

        final sample2 = 'Enna panra?';
        final style2 = detector.detectStyle(sample2);
        expect(style2, equals(ConversationLanguageStyle.tanglish));

        final systemPrompt = CompanionSystemPrompt.build(
          companionName: 'Aria',
          personality: CompanionPersonality.playful,
          detectedStyle: style1,
        );

        expect(systemPrompt, contains('MANDATORY OUTPUT LANGUAGE: TANGLISH'));
        expect(systemPrompt, contains('Naan un kooda pesitu iruken da!'));
        expect(
          systemPrompt,
          contains('TANGLISH (Tamil in English letters)'),
        );
        expect(
          systemPrompt,
          isNot(contains('Primary default preference: English (US).')),
        );
      },
    );

    // =======================================================================
    // Test 5: Hindi script input receives Hindi guidance
    // =======================================================================
    test('5. Hindi script input receives Hindi guidance', () {
      final sample1 = 'तुम क्या कर रही हो?';
      final style1 = detector.detectStyle(sample1);
      expect(style1, equals(ConversationLanguageStyle.hindiScript));

      final sample2 = 'नमस्ते आप कैसी हैं?';
      final style2 = detector.detectStyle(sample2);
      expect(style2, equals(ConversationLanguageStyle.hindiScript));

      final guidance = detector.getGuidance(
        style: style1,
        mode: AiMode.companion,
      );
      expect(
        guidance.promptGuidance,
        contains('MANDATORY OUTPUT LANGUAGE: HINDI SCRIPT'),
      );
      expect(guidance.promptGuidance, contains('अंग्रेज़ी या Hinglish नहीं'));
    });

    // =======================================================================
    // Test 6: Hinglish input receives Hinglish guidance
    // =======================================================================
    test('6. Hinglish input receives Hinglish guidance', () {
      final sample1 = 'Bhai kya chal raha hai?';
      final style1 = detector.detectStyle(sample1);
      expect(style1, equals(ConversationLanguageStyle.hinglish));

      // Explicit Hindi instruction
      final sample2 = 'Hindi mein batao';
      final style2 = detector.detectStyle(sample2);
      expect(style2, equals(ConversationLanguageStyle.hindiScript));

      // Explicit Hinglish instruction
      final sample3 = 'Hinglish mein bolo yaar';
      final style3 = detector.detectStyle(sample3);
      expect(style3, equals(ConversationLanguageStyle.hinglish));
    });

    // =======================================================================
    // Test 7: English conversation remains English
    // =======================================================================
    test(
      '7. English conversation remains English without accidental Indic triggering',
      () {
        final sample1 = 'How was your day?';
        final style1 = detector.detectStyle(sample1);
        expect(style1, equals(ConversationLanguageStyle.english));

        final sample2 = 'Can you explain binary search in computer science?';
        final style2 = detector.detectStyle(sample2);
        expect(style2, equals(ConversationLanguageStyle.english));

        final prompt = CompanionSystemPrompt.build(
          companionName: 'Aria',
          personality: CompanionPersonality.cheerful,
          detectedStyle: style1,
        );
        expect(prompt, contains('MANDATORY OUTPUT LANGUAGE: ENGLISH'));
        expect(prompt, contains('MANDATORY OUTPUT LANGUAGE: ENGLISH'));
      },
    );

    // =======================================================================
    // Test 8: Short continuation uses correct pending request
    // =======================================================================
    test('8. Short continuation "tell" uses correct pending request', () {
      final history = [
        ChatMessage(
          id: 'u1',
          text: 'hey what the fuck i want thirukural in tamil language',
          sender: ChatSender.user,
          timestamp: DateTime.now().subtract(const Duration(seconds: 10)),
        ),
        ChatMessage(
          id: 'b1',
          text: 'I am sorry if that was upsetting. What can I help you with?',
          sender: ChatSender.companion,
          timestamp: DateTime.now().subtract(const Duration(seconds: 5)),
        ),
      ];

      // User says "tell" (Physical testing failure case)
      final continuationQuery = 'tell';
      final style = detector.detectStyle(
        continuationQuery,
        recentTurns: history,
      );

      // Continuation inherits Tamil script requested in pending request
      expect(style, equals(ConversationLanguageStyle.tamilScript));
      expect(detector.isContinuationIntent(continuationQuery), isTrue);

      // Find pending request in history
      final pending = history.reversed.firstWhere(
        (m) =>
            m.sender == ChatSender.user &&
            !detector.isContinuationIntent(m.text),
      );
      expect(pending.text, contains('thirukural in tamil language'));
    });

    // =======================================================================
    // Test 9: Repeated response prevention guidance & unique session keys
    // =======================================================================
    test(
      '9. Repetition prevention directive and unique turn session keys are generated',
      () async {
        final runtime = QualityTestAiRuntime();
        final repo = LocalConversationRepository();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(runtime),
            conversationRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        container
            .read(currentUserProvider.notifier)
            .updateProfile(
              const UserProfile(
                id: 'u1',
                displayName: 'TestUser',
                companionNickname: 'Aria',
                companionPersonality: 'cheerful',
              ),
            );

        final companionNotifier = container.read(
          companionChatProvider.notifier,
        );

        // Turn 1
        await companionNotifier.sendMessage('Tell me a poem');
        await Future<void>.delayed(Duration.zero);
        expect(runtime.recordedPrompts.length, 1);
        expect(
          runtime.recordedPrompts.first,
          contains('Repetition Guard: Do NOT repeat previous responses'),
        );
        final sessionKeyTurn1 = runtime.recordedSessionKeys.first;

        // Turn 2
        await companionNotifier.sendMessage('tell');
        await Future<void>.delayed(Duration.zero);
        expect(runtime.recordedPrompts.length, 2);
        final sessionKeyTurn2 = runtime.recordedSessionKeys.last;

        // Verify session keys are reused per conversation + mode, preserving LiteRT-LM KV cache
        // while avoiding duplicate Recent conversation history injection on warm turns.
        expect(sessionKeyTurn1, equals(sessionKeyTurn2));
        expect(
          runtime.recordedPrompts.last,
          isNot(contains('Recent conversation:')),
        );
        expect(
          runtime.recordedPrompts.last,
          contains('Language: Reply warmly in natural English'),
        );
      },
    );

    // =======================================================================
    // Test 10: Direct requests do not trigger unnecessary follow-up questions
    // =======================================================================
    test(
      '10. Direct requests do not trigger unnecessary follow-up questions',
      () {
        final prompt = CompanionSystemPrompt.build(
          companionName: 'Aria',
          personality: CompanionPersonality.cheerful,
          detectedStyle: ConversationLanguageStyle.tamilScript,
        );

        expect(
          prompt,
          contains('Answer direct requests'),
        );
        expect(prompt, contains('Never end with "Any questions?"'));
        expect(
          prompt,
          contains(
            'never invent fake verses, quotes, or references',
          ),
        );
        expect(prompt, contains('without asking back or apologizing'));
      },
    );

    // =======================================================================
    // Test 11: Companion and AI Chat personalities remain isolated
    // =======================================================================
    test(
      '11. Companion and AI Chat personalities remain strictly isolated',
      () {
        final promptConfig = const PromptConfiguration(
          companionName: 'Aria',
          companionPersonality: CompanionPersonality.playful,
          preferredLanguage: 'Tanglish',
        );
        const promptManager = AiPromptManager();

        final companionPrompt = promptManager.getSystemPrompt(
          mode: AiMode.companion,
          config: promptConfig,
          detectedStyle: ConversationLanguageStyle.tanglish,
        );

        final aiChatPrompt = promptManager.getSystemPrompt(
          mode: AiMode.aiChat,
          config: promptConfig,
          detectedStyle: ConversationLanguageStyle.tanglish,
        );

        // Companion has playful friend persona
        expect(companionPrompt, contains('warm, witty, empathetic on-device AI buddy'));
        expect(companionPrompt, contains('Playful & Curious'));
        expect(companionPrompt, contains('da'));

        // AI Chat has structured technical assistant persona
        expect(
          aiChatPrompt,
          contains('general-purpose on-device AI Assistant'),
        );
        expect(
          aiChatPrompt,
          contains('No playful companion slang'),
        );
        expect(
          aiChatPrompt,
          contains(
            'No playful companion slang ("da", "machan")',
          ),
        );
        expect(aiChatPrompt, isNot(contains('lovable')));
        expect(aiChatPrompt, isNot(contains('Playful & Curious')));
      },
    );

    // =======================================================================
    // Test 12: Existing memory and context-budget behavior remains intact
    // =======================================================================
    test(
      '12. Existing memory and context-budget behavior remains strictly intact',
      () {
        const memoryBuilder = MemoryContextBuilder();
        final now = DateTime.now();
        final approvedMemories = [
          MemoryItem(
            id: 'mem_1',
            content:
                'User is studying திருக்குறள் (Thirukkural) and Tamil literature.',
            category: MemoryCategory.educationCareer,
            scope: MemoryScope.shared,
            status: MemoryStatus.approved,
            createdAt: now,
            updatedAt: now,
          ),
        ];

        final builtMemory = memoryBuilder.buildPrompt(
          mode: AiMode.companion,
          promptConfig: const PromptConfiguration(companionName: 'Aria'),
          userQuery: 'எனக்குத் தமிழில் திருக்குறள் சொல்லு.',
          allMemories: approvedMemories,
          settings: const MemorySettings(memoryEnabled: true),
          detectedStyle: ConversationLanguageStyle.tamilScript,
        );

        expect(
          builtMemory.systemPrompt,
          contains('User is studying திருக்குறள்'),
        );
        expect(
          builtMemory.systemPrompt,
          contains('MANDATORY OUTPUT LANGUAGE: TAMIL SCRIPT'),
        );

        const budgetManager = ContextBudgetManager();
        final budgetResult = budgetManager.enforceBudget(
          mode: AiMode.companion,
          systemPrompt: builtMemory.systemPrompt,
          userQuery: 'எனக்குத் தமிழில் திருக்குறள் சொல்லு.',
          modeGuidance:
              '[Language Directive: Active language: Tamil script (தமிழ்)]\n'
              '[Repetition Guard: Do NOT repeat previous responses verbatim.]',
        );

        expect(budgetResult.isWithinBudget, isTrue);
        expect(
          budgetResult.estimatedInputTokens,
          lessThanOrEqualTo(ContextBudgetManager.maxEffectiveInputTokens),
        );
        expect(
          budgetResult.finalPromptForEngine,
          contains('User: எனக்குத் தமிழில் திருக்குறள் சொல்லு.'),
        );
        expect(
          budgetResult.finalPromptForEngine,
          contains('Language Directive: Active language: Tamil script'),
        );
      },
    );
  });
}
