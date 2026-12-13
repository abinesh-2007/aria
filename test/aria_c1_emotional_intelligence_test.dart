import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/ai_prompt_manager.dart';
import 'package:ai_companion/core/ai/context_budget_manager.dart';
import 'package:ai_companion/core/ai/conversational_emotion_detector.dart';
import 'package:ai_companion/core/ai/language_style_detector.dart';
import 'package:ai_companion/shared/models/chat_message.dart';

/// Comprehensive Behavioural and Unit Tests for ARIA Phase C1:
/// Personality, Emotional Intelligence, Conversational Naturalness & Continuity.
///
/// NOTE ON TEST SCOPE & VALIDATION:
/// These tests validate the deterministic personality configuration, conversational intent classification,
/// emotion recognition, adaptive tone resolution, response styling, and prompt steering rules.
/// They do NOT evaluate live Gemma 4 E2B weights on physical hardware, nor do they claim that unit tests
/// prove model perfection. Real-world quality is verified on Android hardware.
void main() {
  const detector = ConversationalEmotionDetector();
  const promptManager = AiPromptManager();

  group('ARIA Phase C1: 14 Core Emotional & Conversational Requirements', () {
    // -------------------------------------------------------------------------
    // 1. Achievement and Celebration (Scenario A)
    // -------------------------------------------------------------------------
    test(
      '1. Achievement and celebration generates warm forward-looking celebration',
      () {
        const userText = 'I finally completed my project!';
        final emotion = detector.detectEmotion(userText);
        final intent = detector.detectIntent(userText);
        final tone = detector.resolveAdaptiveTone(
          emotion: emotion,
          mode: AiMode.companion,
          intent: intent,
        );
        final guidance = detector.buildGuidance(
          emotion: emotion,
          tone: tone,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: userText,
        );

        expect(emotion, equals(ConversationalEmotion.happyExcited));
        expect(intent, equals(ConversationalIntent.sharingAchievement));
        expect(tone, equals(ConversationalTone.cheerful));
        expect(guidance.responseStyle, equals(ResponseStyle.warmCelebration));
        expect(
          guidance.shortDirective,
          contains('Celebrate their good news warmly and naturally'),
        );
        expect(guidance.shortDirective, contains('warmly and naturally'));
      },
    );

    // -------------------------------------------------------------------------
    // 2. Exam Failure (Scenario B)
    // -------------------------------------------------------------------------
    test(
      '2. Exam failure triggers gentle empathy without toxic positivity or lectures',
      () {
        const userText = 'I failed my exam again.';
        final emotion = detector.detectEmotion(userText);
        final intent = detector.detectIntent(userText);
        final tone = detector.resolveAdaptiveTone(
          emotion: emotion,
          mode: AiMode.companion,
          intent: intent,
        );
        final guidance = detector.buildGuidance(
          emotion: emotion,
          tone: tone,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: userText,
        );

        expect(emotion, equals(ConversationalEmotion.sadDisappointed));
        expect(intent, equals(ConversationalIntent.expressingDistress));
        expect(tone, equals(ConversationalTone.caring));
        expect(guidance.responseStyle, equals(ResponseStyle.gentleEmpathy));
        expect(
          guidance.shortDirective,
          contains('Acknowledge their hurt gently'),
        );
        expect(
          guidance.shortDirective,
          contains('without toxic positivity or unsolicited lecturing'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // 3. Interview Rejection
    // -------------------------------------------------------------------------
    test(
      '3. Interview rejection is recognized as sadness/disappointment with caring tone',
      () {
        const userText = 'I got rejected from an interview.';
        final emotion = detector.detectEmotion(userText);
        final intent = detector.detectIntent(userText);
        final tone = detector.resolveAdaptiveTone(
          emotion: emotion,
          mode: AiMode.companion,
          intent: intent,
        );
        final guidance = detector.buildGuidance(
          emotion: emotion,
          tone: tone,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: userText,
        );

        expect(emotion, equals(ConversationalEmotion.sadDisappointed));
        expect(tone, equals(ConversationalTone.caring));
        expect(guidance.responseStyle, equals(ResponseStyle.gentleEmpathy));
        expect(
          guidance.shortDirective,
          contains('Acknowledge their hurt gently'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // 4. Frustration (Scenario C)
    // -------------------------------------------------------------------------
    test(
      '4. Frustration triggers calm troubleshooting without pressure or breathing drills',
      () {
        const userText = 'Nothing is working. I\'m frustrated.';
        final emotion = detector.detectEmotion(userText);
        final intent = detector.detectIntent(userText);
        final tone = detector.resolveAdaptiveTone(
          emotion: emotion,
          mode: AiMode.companion,
          intent: intent,
        );
        final guidance = detector.buildGuidance(
          emotion: emotion,
          tone: tone,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: userText,
        );

        expect(emotion, equals(ConversationalEmotion.frustratedAngry));
        expect(intent, equals(ConversationalIntent.ventingFrustration));
        expect(tone, equals(ConversationalTone.calm));
        expect(
          guidance.responseStyle,
          equals(ResponseStyle.calmTroubleshooting),
        );
        expect(guidance.shortDirective, contains('Validate their frustration steadily'));
        expect(
          guidance.shortDirective,
          contains('without interrogating or reciting generic breathing advice'),
        );
        expect(
          guidance.shortDirective,
          contains('without interrogating'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // 5. Confusion
    // -------------------------------------------------------------------------
    test(
      '5. Confusion triggers patient, step-by-step breakdown with accessible analogy',
      () {
        const userText = 'I\'m so confused, this makes no sense.';
        final emotion = detector.detectEmotion(userText);
        final tone = detector.resolveAdaptiveTone(
          emotion: emotion,
          mode: AiMode.companion,
        );
        final guidance = detector.buildGuidance(
          emotion: emotion,
          tone: tone,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: userText,
        );

        expect(emotion, equals(ConversationalEmotion.confused));
        expect(tone, equals(ConversationalTone.encouraging));
        expect(
          guidance.shortDirective,
          contains('Break the concept down step-by-step with a simple analogy'),
        );
        expect(
          guidance.shortDirective,
          contains('simple analogy'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // 6. Boredom
    // -------------------------------------------------------------------------
    test('6. Boredom engages with lighthearted, playful banter', () {
      const userText = 'I am so bored, nothing to do.';
      final emotion = detector.detectEmotion(userText);
      final tone = detector.resolveAdaptiveTone(
        emotion: emotion,
        mode: AiMode.companion,
      );
      final guidance = detector.buildGuidance(
        emotion: emotion,
        tone: tone,
        mode: AiMode.companion,
        companionName: 'Aria',
        userQuery: userText,
      );

      expect(emotion, equals(ConversationalEmotion.bored));
      expect(tone, equals(ConversationalTone.playful));
      expect(guidance.shortDirective, contains('Playful & Lighthearted'));
      expect(guidance.shortDirective, contains('fun friend banter'));
    });

    // -------------------------------------------------------------------------
    // 7. User Changing from Sadness to Happiness (Scenario D)
    // -------------------------------------------------------------------------
    test(
      '7. Negative context is replaced immediately when user shares good news',
      () {
        final history = [
          ChatMessage(
            id: 'turn_1',
            text: 'I\'m frustrated.',
            sender: ChatSender.user,
            timestamp: DateTime.now().subtract(const Duration(minutes: 4)),
          ),
          ChatMessage(
            id: 'turn_2',
            text: 'What\'s been frustrating you?',
            sender: ChatSender.companion,
            timestamp: DateTime.now().subtract(const Duration(minutes: 3)),
          ),
          ChatMessage(
            id: 'turn_3',
            text: 'I got rejected from an interview.',
            sender: ChatSender.user,
            timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
          ),
          ChatMessage(
            id: 'turn_4',
            text:
                'I\'m really sorry about the interview rejection. That hurts.',
            sender: ChatSender.companion,
            timestamp: DateTime.now().subtract(const Duration(minutes: 1)),
          ),
        ];

        const currentTurn = 'Wait! I got another company offer!';
        final emotion = detector.detectEmotion(
          currentTurn,
          recentTurns: history,
        );
        final intent = detector.detectIntent(currentTurn, recentTurns: history);
        final tone = detector.resolveAdaptiveTone(
          emotion: emotion,
          mode: AiMode.companion,
          intent: intent,
        );
        final guidance = detector.buildGuidance(
          emotion: emotion,
          tone: tone,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: currentTurn,
          recentTurns: history,
        );

        expect(emotion, equals(ConversationalEmotion.happyExcited));
        expect(
          intent,
          equals(ConversationalIntent.positiveUpdateAfterNegative),
        );
        expect(tone, equals(ConversationalTone.cheerful));
        expect(guidance.responseStyle, equals(ResponseStyle.warmCelebration));
        expect(
          guidance.shortDirective,
          contains('Forward-looking Celebration'),
        );
        expect(
          guidance.shortDirective,
          contains('Celebrate the good news warmly; do NOT bring up or dwell on previous disappointments'),
        );
        expect(
          guidance.shortDirective,
          contains('do NOT bring up or dwell on previous disappointments'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // 8. User Refusing to Discuss a Topic / Wanting Space (Scenario F)
    // -------------------------------------------------------------------------
    test(
      '8. User refusing to talk has boundaries respected without pressure or guilt',
      () {
        const userText = 'I don\'t want to talk about it.';
        final intent = detector.detectIntent(userText);
        final tone = detector.resolveAdaptiveTone(
          emotion: ConversationalEmotion.neutral,
          mode: AiMode.companion,
          intent: intent,
        );
        final guidance = detector.buildGuidance(
          emotion: ConversationalEmotion.neutral,
          tone: tone,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: userText,
        );

        expect(intent, equals(ConversationalIntent.decliningConversation));
        expect(guidance.responseStyle, equals(ResponseStyle.gracefulSpace));
        expect(guidance.shortDirective, contains('Respect their boundary gracefully'));
        expect(
          guidance.shortDirective,
          contains('Respect their boundary gracefully'),
        );
        expect(
          guidance.shortDirective,
          contains('no guilt-tripping or pressure'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // 9. Short Greetings (Scenario E)
    // -------------------------------------------------------------------------
    test(
      '9. Short greetings produce natural 1-2 sentence replies without walls of text',
      () {
        const userText = 'Hi Aria';
        final intent = detector.detectIntent(userText);
        final guidance = detector.buildGuidance(
          emotion: ConversationalEmotion.neutral,
          tone: ConversationalTone.cheerful,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: userText,
        );

        expect(intent, equals(ConversationalIntent.greeting));
        expect(guidance.responseStyle, equals(ResponseStyle.conciseCasual));
        expect(guidance.shortDirective, contains('Casual Greeting'));
        expect(guidance.shortDirective, contains('1-2 sentence greeting'));
        expect(
          guidance.shortDirective,
          contains('1-2 sentence greeting'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // 10. Avoiding Repetitive Empathy & Banned Openings
    // -------------------------------------------------------------------------
    test(
      '10. Persona rules strictly ban formulaic empathetic openers ("I totally understand", "Oh no")',
      () {
        final companionPrompt = promptManager.getSystemPrompt(
          mode: AiMode.companion,
          config: const PromptConfiguration(companionName: 'Aria'),
        );

        expect(companionPrompt, contains('vary openings'));
        expect(
          companionPrompt,
          contains('vary openings'),
        );
        expect(
          companionPrompt,
          contains(
            '"Hey there", "Oh no", "Absolutely"',
          ),
        );
        expect(companionPrompt, contains('avoid unnecessary emojis'));
      },
    );

    // -------------------------------------------------------------------------
    // 11. Avoiding Repeated Questions & Interrogations
    // -------------------------------------------------------------------------
    test(
      '11. Persona rules strictly ban trailing questions and asking "Tell me more"',
      () {
        final companionPrompt = promptManager.getSystemPrompt(
          mode: AiMode.companion,
          config: const PromptConfiguration(companionName: 'Aria'),
        );

        expect(
          companionPrompt,
          contains('or "Tell me more"'),
        );
        expect(
          companionPrompt,
          contains('Never end with "Any questions?"'),
        );
        expect(
          companionPrompt,
          contains('without lecturing'),
        );
        expect(companionPrompt, contains('1-2 short sentences'));
      },
    );

    // -------------------------------------------------------------------------
    // 12. Conversation Context Continuity & Follow-Up Resolution
    // -------------------------------------------------------------------------
    test(
      '12. Follow-up queries inherit context from preceding user turn and suppress re-greetings',
      () {
        final history = [
          ChatMessage(
            id: 'turn_1',
            text: 'I failed my exam again.',
            sender: ChatSender.user,
            timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
          ),
          ChatMessage(
            id: 'turn_2',
            text: 'I\'m really sorry. Take your time.',
            sender: ChatSender.companion,
            timestamp: DateTime.now().subtract(const Duration(minutes: 1)),
          ),
        ];

        // A single word follow-up query inherits distress context
        final followUpEmotion = detector.detectEmotion(
          'Why?',
          recentTurns: history,
        );
        expect(followUpEmotion, equals(ConversationalEmotion.sadDisappointed));

        // A mid-conversation greeting suppresses repetitive greetings
        final ongoingGuidance = detector.buildGuidance(
          emotion: ConversationalEmotion.neutral,
          tone: ConversationalTone.cheerful,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: 'Hey there',
          recentTurns: history,
        );
        expect(ongoingGuidance.shortDirective, contains('Ongoing Chat'));
        expect(
          ongoingGuidance.shortDirective,
          contains('without repeating a greeting'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // 13. Multilingual Personality Consistency Across 5 Language Styles
    // -------------------------------------------------------------------------
    test(
      '13. Warm personality and token budget (<1,700 tokens) are preserved across 5 language styles',
      () {
        final styles = [
          ConversationLanguageStyle.english,
          ConversationLanguageStyle.tanglish,
          ConversationLanguageStyle.tamilScript,
          ConversationLanguageStyle.hinglish,
          ConversationLanguageStyle.hindiScript,
        ];

        for (final style in styles) {
          final prompt = promptManager.getSystemPrompt(
            mode: AiMode.companion,
            config: const PromptConfiguration(companionName: 'Aria'),
            detectedStyle: style,
          );

          // Core personality is present in every language
          expect(prompt, contains('warm, witty, empathetic on-device AI buddy'));
          expect(prompt, contains('Rules:'));
          expect(prompt, contains('1-2 short sentences'));

          // Token budget must stay strictly under 1,700 tokens
          final tokens = ContextBudgetManager.estimateTokens(prompt);
          expect(
            tokens,
            lessThan(1700),
            reason:
                'Companion prompt in ${style.displayName} exceeded token budget: $tokens tokens',
          );
        }
      },
    );

    // -------------------------------------------------------------------------
    // 14. Companion and AI Chat Mode Isolation
    // -------------------------------------------------------------------------
    test(
      '14. AI Chat Mode maintains objective professionalism and strictly forbids companion slang',
      () {
        final aiChatPrompt = promptManager.getSystemPrompt(mode: AiMode.aiChat);
        final companionPrompt = promptManager.getSystemPrompt(
          mode: AiMode.companion,
        );

        // AI Chat prompt must remain strictly under 950 tokens
        final aiChatTokens = ContextBudgetManager.estimateTokens(aiChatPrompt);
        expect(aiChatTokens, lessThan(950));

        // AI Chat mode specifically bans companion slang
        expect(
          aiChatPrompt,
          contains('No playful companion slang ("da", "machan")'),
        );
        expect(
          aiChatPrompt,
          contains('Answer directly and concisely by default'),
        );
        expect(
          aiChatPrompt,
          contains('Never end with "Any questions?"'),
        );

        // Companion mode includes companion camaraderie
        expect(companionPrompt, contains('warm, witty, empathetic on-device AI buddy'));
        expect(
          companionPrompt,
          contains('Languages: Tanglish'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // 15. Motivation and Confidence Recognition
    // -------------------------------------------------------------------------
    test(
      '15. Motivation and confidence is recognized with encouraging tone',
      () {
        const userText = 'I am feeling confident, ready for this!';
        final emotion = detector.detectEmotion(userText);
        final tone = detector.resolveAdaptiveTone(
          emotion: emotion,
          mode: AiMode.companion,
        );
        final guidance = detector.buildGuidance(
          emotion: emotion,
          tone: tone,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: userText,
        );

        expect(emotion, equals(ConversationalEmotion.motivatedConfident));
        expect(tone, equals(ConversationalTone.encouraging));
        expect(guidance.shortDirective, contains('Encouraging & Confident'));
        expect(
          guidance.shortDirective,
          contains('Match their momentum naturally'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // 16. Uncertainty Handling for Ambiguous Contexts
    // -------------------------------------------------------------------------
    test(
      '16. Ambiguous turns flag uncertainty and instruct listening receptively',
      () {
        const ambiguousQuery = 'I wonder what happens next.';
        final emotion = detector.detectEmotion(ambiguousQuery);
        final intent = detector.detectIntent(ambiguousQuery);
        final guidance = detector.buildGuidance(
          emotion: emotion,
          tone: ConversationalTone.cheerful,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: ambiguousQuery,
        );

        expect(emotion, equals(ConversationalEmotion.neutral));
        expect(intent, equals(ConversationalIntent.generalQuery));
        expect(guidance.isUncertain, isTrue);
        expect(
          guidance.shortDirective,
          contains('listen receptively without assuming emotion'),
        );
        expect(
          guidance.shortDirective,
          contains('without assuming emotion'),
        );
      },
    );
  });
}
