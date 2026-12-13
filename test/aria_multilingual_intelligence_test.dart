import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_chat_system_prompt.dart';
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
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:ai_companion/shared/models/user_profile.dart';
import 'package:ai_companion/shared/providers/shared_providers.dart';

/// Test double capturing all prompt and system prompt payloads passed to Gemma 4 E2B.
class MultilingualRecordingAiRuntime implements AIRuntimeService {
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
      text: 'Simulated response',
      latencyMs: 12,
      tokensGenerated: 5,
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
  group('ARIA Phase 1 Prompt 1: Multilingual Conversation Intelligence', () {
    const detector = LanguageStyleDetector();

    // =========================================================================
    // Scenario A: Tanglish Casual Conversation (Highest Priority)
    // =========================================================================
    test(
      'Scenario A: Tanglish Casual Conversation detection and directives',
      () {
        final samples = [
          'Enna panra?',
          'Innaiku college poitiya?',
          "I'm feeling tired da",
          'Bore adikuthu enna panlam?',
          'Sapdiya da?',
          'Romba busy ah irukiya?',
          'Aama da innaiku semma rain',
        ];

        for (final text in samples) {
          final style = detector.detectStyle(text);
          expect(
            style,
            equals(ConversationLanguageStyle.tanglish),
            reason: 'Failed to detect Tanglish for: "$text"',
          );
        }

        final guidance = detector.getGuidance(
          style: ConversationLanguageStyle.tanglish,
          mode: AiMode.companion,
          companionName: 'Aria',
        );
        expect(guidance.shortDirective, contains('Tanglish'));
        expect(
          guidance.promptGuidance,
          contains('No English-only replies'),
        );
        expect(guidance.promptGuidance, contains('Use natural friend particles'));

        final systemPrompt = CompanionSystemPrompt.build(
          companionName: 'Aria',
          personality: CompanionPersonality.cheerful,
          detectedStyle: ConversationLanguageStyle.tanglish,
        );
        expect(systemPrompt, contains('Enna panra?'));
        expect(systemPrompt, contains('Enna panra?'));
        expect(systemPrompt, contains("I'm feeling tired da"));
        expect(systemPrompt, contains('Aiyo, rest edu da!'));
        expect(
          systemPrompt,
          contains('never use robotic support phrases'),
        );
        expect(systemPrompt, contains('Use the user\'s name sparingly'));
      },
    );

    // =========================================================================
    // Scenario B: Tamil Script Conversation
    // =========================================================================
    test('Scenario B: Native Tamil script detection and guidance', () {
      final samples = [
        'வணக்கம் எப்படி இருக்கீங்க?',
        'இன்னைக்கு நாள் எப்படி போச்சு?',
        'எனக்கு ஒரு நல்ல கதை சொல்லுங்க',
      ];

      for (final text in samples) {
        final style = detector.detectStyle(text);
        expect(
          style,
          equals(ConversationLanguageStyle.tamilScript),
          reason: 'Failed to detect Tamil script for: "$text"',
        );
      }

      final guidance = detector.getGuidance(
        style: ConversationLanguageStyle.tamilScript,
        mode: AiMode.companion,
      );
      expect(guidance.promptGuidance, contains('தமிழில்'));
      expect(guidance.shortDirective, contains('Tamil script'));
    });

    // =========================================================================
    // Scenario C: English Conversation
    // =========================================================================
    test(
      'Scenario C: English conversation detection and natural friend guidelines',
      () {
        final samples = [
          "Hey Aria, how's your day going?",
          'What are some fun facts about space exploration?',
          'Can you remind me how photosynthesis works?',
        ];

        for (final text in samples) {
          final style = detector.detectStyle(text);
          expect(
            style,
            equals(ConversationLanguageStyle.english),
            reason: 'Failed to detect English for: "$text"',
          );
        }

        final prompt = CompanionSystemPrompt.build(
          companionName: 'Aria',
          personality: CompanionPersonality.playful,
          detectedStyle: ConversationLanguageStyle.english,
        );
        expect(prompt, contains('Playful & Curious'));
        expect(prompt, contains('English'));
        expect(
          prompt,
          contains('Speak as Aria in natural, conversational English'),
        );
      },
    );

    // =========================================================================
    // Scenario D: Hindi Script Conversation
    // =========================================================================
    test(
      'Scenario D: Native Devanagari Hindi script detection and guidance',
      () {
        final samples = [
          'नमस्ते आप कैसी हैं?',
          'आज का मौसम बहुत अच्छा है',
          'मुझे एक अच्छी प्रेरणादायक कहानी सुनाओ',
        ];

        for (final text in samples) {
          final style = detector.detectStyle(text);
          expect(
            style,
            equals(ConversationLanguageStyle.hindiScript),
            reason: 'Failed to detect Hindi script for: "$text"',
          );
        }

        final guidance = detector.getGuidance(
          style: ConversationLanguageStyle.hindiScript,
          mode: AiMode.companion,
        );
        expect(guidance.promptGuidance, contains('हिंदी'));
        expect(guidance.shortDirective, contains('Hindi Devanagari'));
      },
    );

    // =========================================================================
    // Scenario E: Hinglish Conversation
    // =========================================================================
    test('Scenario E: Hinglish conversation detection and guidance', () {
      final samples = [
        'Bhai kya chal raha hai?',
        'Aaj bohot thak gaya yaar',
        'Kaisa hai dost? Kuch naya batao',
        'Tension mat le sab theek ho jayega',
      ];

      for (final text in samples) {
        final style = detector.detectStyle(text);
        expect(
          style,
          equals(ConversationLanguageStyle.hinglish),
          reason: 'Failed to detect Hinglish for: "$text"',
        );
      }

      final guidance = detector.getGuidance(
        style: ConversationLanguageStyle.hinglish,
        mode: AiMode.companion,
      );
      expect(guidance.shortDirective, contains('Hinglish'));
      expect(guidance.promptGuidance, contains('Hinglish'));
    });

    // =========================================================================
    // Scenario F: Mid-Conversation Language Switching
    // =========================================================================
    test(
      'Scenario F: Mid-conversation language switching turn-by-turn adaptation',
      () {
        final history = <ChatMessage>[];

        // Turn 1: Tanglish
        final turn1 = 'Enna panra da?';
        final style1 = detector.detectStyle(turn1, recentTurns: history);
        expect(style1, equals(ConversationLanguageStyle.tanglish));
        history.add(
          ChatMessage(
            id: '1',
            text: turn1,
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
        );

        // Turn 2: Switch to English
        final turn2 = 'Can you explain quantum computing simply?';
        final style2 = detector.detectStyle(turn2, recentTurns: history);
        expect(style2, equals(ConversationLanguageStyle.english));
        history.add(
          ChatMessage(
            id: '2',
            text: turn2,
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
        );

        // Turn 3: Switch naturally to Tamil Script
        final turn3 = 'நல்லா இருக்கேன், நீ எப்படி இருக்க?';
        final style3 = detector.detectStyle(turn3, recentTurns: history);
        expect(style3, equals(ConversationLanguageStyle.tamilScript));
        history.add(
          ChatMessage(
            id: '3',
            text: turn3,
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
        );

        // Turn 4: Switch naturally to Hinglish
        final turn4 = 'Accha ab aage batao bhai';
        final style4 = detector.detectStyle(turn4, recentTurns: history);
        expect(style4, equals(ConversationLanguageStyle.hinglish));
        history.add(
          ChatMessage(
            id: '4',
            text: turn4,
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
        );

        // Turn 5: Switch back to Tanglish
        final turn5 = 'Seri da, romba thanks!';
        final style5 = detector.detectStyle(turn5, recentTurns: history);
        expect(style5, equals(ConversationLanguageStyle.tanglish));
      },
    );

    // =========================================================================
    // Scenario G: Casual Slang and Short Continuations
    // =========================================================================
    test(
      'Scenario G: Casual slang markers and short continuations style inheritance',
      () {
        final slangSamples = [
          'machan epdi irukka',
          'thala semma mass da',
          'aiyo romba kadupethadhey',
          'marana mass movie da',
          'chill pannu bro',
          'kadupula irukken',
        ];

        for (final s in slangSamples) {
          expect(
            detector.detectStyle(s),
            equals(ConversationLanguageStyle.tanglish),
            reason: 'Slang phrase failed Tanglish detection: $s',
          );
        }

        // Preceding turn is Tanglish
        final tanglishHistory = [
          ChatMessage(
            id: 'u1',
            text: 'Innaiku cinema polama?',
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
          ChatMessage(
            id: 'b1',
            text: 'Polam da! Enna padam paakalam?',
            sender: ChatSender.companion,
            timestamp: DateTime.now(),
          ),
        ];

        // Short words should inherit preceding Tanglish style
        expect(
          detector.detectStyle('super', recentTurns: tanglishHistory),
          equals(ConversationLanguageStyle.tanglish),
        );
        expect(
          detector.detectStyle('ok', recentTurns: tanglishHistory),
          equals(ConversationLanguageStyle.tanglish),
        );
        expect(
          detector.detectStyle('haha', recentTurns: tanglishHistory),
          equals(ConversationLanguageStyle.tanglish),
        );
        expect(
          detector.detectStyle('done', recentTurns: tanglishHistory),
          equals(ConversationLanguageStyle.tanglish),
        );
        expect(
          detector.detectStyle('sure', recentTurns: tanglishHistory),
          equals(ConversationLanguageStyle.tanglish),
        );
      },
    );

    // =========================================================================
    // Scenario H: Technical Questions in Tanglish (AI Chat Mode)
    // =========================================================================
    test('Scenario H: Technical questions in Tanglish for AI Chat Mode', () {
      final query =
          'Flutter la state management epdi work aagum? Provider vs Riverpod sollu';
      final style = detector.detectStyle(query);
      expect(style, equals(ConversationLanguageStyle.tanglish));

      final aiChatGuidance = detector.getGuidance(
        style: style,
        mode: AiMode.aiChat,
      );
      expect(
        aiChatGuidance.shortDirective,
        contains('English technical terms'),
      );
      expect(aiChatGuidance.promptGuidance, contains('Answer directly without slang'));
      expect(
        aiChatGuidance.promptGuidance,
        contains('Answer directly without slang'),
      );

      final aiChatPrompt = AiChatSystemPrompt.build(
        preferredLanguage: 'Tanglish',
        detectedStyle: style,
      );
      expect(aiChatPrompt, contains('Explain tech accurately'));
      expect(aiChatPrompt, contains('TANGLISH (Tamil in English letters)'));
      expect(aiChatPrompt, contains('keep English tech terms intact'));
      expect(
        aiChatPrompt,
        contains('Answer directly without slang'),
      );
    });

    // =========================================================================
    // Scenario I: Business Discussions in Tanglish (AI Chat Mode)
    // =========================================================================
    test('Scenario I: Business discussions in Tanglish for AI Chat Mode', () {
      final query = 'Enakku oru nalla business idea sollu, low investment la';
      final style = detector.detectStyle(query);
      expect(style, equals(ConversationLanguageStyle.tanglish));

      final aiChatPrompt = AiChatSystemPrompt.build(
        preferredLanguage: 'English (US)',
        detectedStyle: style,
      );
      expect(
        aiChatPrompt,
        contains('keeping standard English tech terms and code intact'),
      );
      expect(aiChatPrompt, contains('TANGLISH (Tamil in English letters)'));
      expect(aiChatPrompt, contains('general-purpose on-device AI Assistant'));
    });

    // =========================================================================
    // Scenario J: Strict Mode Isolation (Companion vs AI Chat)
    // =========================================================================
    test(
      'Scenario J: Companion persona and slang NEVER leak into AI Chat Mode',
      () {
        const promptManager = AiPromptManager();

        final companionPrompt = promptManager.getSystemPrompt(
          mode: AiMode.companion,
          config: const PromptConfiguration(
            companionName: 'Aria',
            companionPersonality: CompanionPersonality.playful,
            userName: 'Karthik',
            preferredLanguage: 'Tanglish',
          ),
          detectedStyle: ConversationLanguageStyle.tanglish,
        );

        final aiChatPrompt = promptManager.getSystemPrompt(
          mode: AiMode.aiChat,
          config: const PromptConfiguration(
            companionName: 'Aria',
            companionPersonality: CompanionPersonality.playful,
            userName: 'Karthik',
            preferredLanguage: 'Tanglish',
          ),
          detectedStyle: ConversationLanguageStyle.tanglish,
        );

        // Companion prompt expectations
        expect(companionPrompt, contains('Aria'));
        expect(companionPrompt, contains('Karthik'));
        expect(companionPrompt, contains('Playful & Curious'));
        expect(companionPrompt, contains('da'));
        expect(companionPrompt, contains('machan'));

        // AI Chat prompt expectations
        expect(aiChatPrompt, isNot(contains('Playful & Curious')));
        expect(aiChatPrompt, isNot(contains('Karthik')));
        expect(aiChatPrompt, isNot(contains('cute, and lovable')));
        expect(
          aiChatPrompt,
          contains('Answer directly without slang'),
        );
        expect(
          aiChatPrompt,
          contains('general-purpose on-device AI Assistant'),
        );
        expect(aiChatPrompt, contains('Professional, accurate, structured'));
      },
    );

    // =========================================================================
    // Scenario K: Context Budget, Memory Integration, and Dynamic Inference
    // =========================================================================
    test(
      'Scenario K: Full dynamic prompt pipeline, memory builder, and token budget',
      () async {
        final mockRuntime = MultilingualRecordingAiRuntime();
        final mockRepo = LocalConversationRepository();

        final container = ProviderContainer(
          overrides: [
            aiRuntimeServiceProvider.overrideWithValue(mockRuntime),
            conversationRepositoryProvider.overrideWithValue(mockRepo),
          ],
        );
        addTearDown(container.dispose);

        container
            .read(currentUserProvider.notifier)
            .updateProfile(
              const UserProfile(
                id: 'u1',
                displayName: 'Karthik',
                companionNickname: 'Aria',
                companionPersonality: 'cheerful',
                preferredLanguage: 'Tanglish',
              ),
            );

        // 1. Verify MemoryContextBuilder integration
        const memoryBuilder = MemoryContextBuilder();
        final now = DateTime.now();
        final approvedMemories = [
          MemoryItem(
            id: 'm1',
            content: 'User loves filter coffee in the morning.',
            category: MemoryCategory.preferences,
            scope: MemoryScope.shared,
            status: MemoryStatus.approved,
            createdAt: now,
            updatedAt: now,
            confidence: 0.95,
          ),
        ];

        final builtMemoryContext = memoryBuilder.buildPrompt(
          mode: AiMode.companion,
          promptConfig: const PromptConfiguration(
            companionName: 'Aria',
            companionPersonality: CompanionPersonality.cheerful,
            userName: 'Karthik',
          ),
          userQuery: 'Kaalaile coffee kudichiya?',
          allMemories: approvedMemories,
          settings: const MemorySettings(memoryEnabled: true),
          detectedStyle: ConversationLanguageStyle.tanglish,
        );

        expect(builtMemoryContext.systemPrompt, contains('Aria'));
        expect(builtMemoryContext.systemPrompt, contains('Karthik'));
        expect(builtMemoryContext.systemPrompt, contains('filter coffee'));
        expect(
          builtMemoryContext.systemPrompt,
          contains('Active Turn Language Directive'),
        );

        // 2. Verify ContextBudgetManager guarantees token limits with Tanglish and memory
        const budgetManager = ContextBudgetManager();
        final budgetResult = budgetManager.enforceBudget(
          mode: AiMode.companion,
          systemPrompt: builtMemoryContext.systemPrompt,
          userQuery: 'Kaalaile coffee kudichiya?',
          modeGuidance: '[Language Directive: Active language: Tanglish]',
          history: [
            ChatMessage(
              id: 'h1',
              text: 'Good morning Aria!',
              sender: ChatSender.user,
              timestamp: DateTime.now(),
            ),
            ChatMessage(
              id: 'h2',
              text: 'Morning da! Nalla thoonguniya?',
              sender: ChatSender.companion,
              timestamp: DateTime.now(),
            ),
          ],
        );

        expect(budgetResult.isWithinBudget, isTrue);
        expect(
          budgetResult.estimatedInputTokens,
          lessThanOrEqualTo(ContextBudgetManager.maxEffectiveInputTokens),
        );
        expect(
          budgetResult.finalPromptForEngine,
          contains('Morning da!'),
        );
        expect(
          budgetResult.finalPromptForEngine,
          contains('User: Kaalaile coffee kudichiya?'),
        );

        // 3. End-to-end Notifier dispatch test for Companion Mode
        final companionNotifier = container.read(
          companionChatProvider.notifier,
        );
        await companionNotifier.sendMessage('Enna panra da?');

        expect(mockRuntime.recordedPrompts.length, equals(1));
        final capturedEnginePrompt = mockRuntime.recordedPrompts.first;
        final capturedSystemPrompt = mockRuntime.recordedSystemPrompts.first;

        expect(
          capturedEnginePrompt,
          contains('Language: Reply in natural Tanglish'),
        );
        expect(capturedEnginePrompt, contains('User: Enna panra da?'));
        expect(capturedSystemPrompt, contains('Aria'));
        expect(capturedSystemPrompt, contains('Tanglish'));

        // 4. End-to-end Notifier dispatch test for AI Chat Mode
        final aiChatNotifier = container.read(aiChatProvider.notifier);
        await aiChatNotifier.sendMessage(
          'Flutter la Riverpod epdi use panradhu? Code example kudu',
        );

        expect(mockRuntime.recordedPrompts.length, equals(2));
        final capturedAiPrompt = mockRuntime.recordedPrompts.last;
        final capturedAiSystemPrompt = mockRuntime.recordedSystemPrompts.last;

        expect(
          capturedAiPrompt,
          contains('Language: Explain in clear Tanglish'),
        );
        expect(
          capturedAiPrompt,
          contains(
            'User: Flutter la Riverpod epdi use panradhu? Code example kudu',
          ),
        );
        expect(
          capturedAiSystemPrompt,
          contains('general-purpose on-device AI Assistant'),
        );
        expect(capturedAiSystemPrompt, contains('Tanglish'));
        expect(capturedAiSystemPrompt, isNot(contains('Playful & Curious')));
      },
    );
  });
}
