import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/ai_prompt_manager.dart';
import 'package:ai_companion/core/ai/conversational_emotion_detector.dart';
import 'package:ai_companion/core/ai/language_style_detector.dart';
import 'package:ai_companion/core/voice/tts_interface.dart';
import 'package:ai_companion/shared/models/chat_message.dart';

/// Behavioural Test Scenarios for ARIA Phase C1: Personality Architecture & Identity Enhancement.
///
/// NOTE ON TEST SCOPE & VALIDATION:
/// These tests validate the deterministic personality configuration, conversational intent classification,
/// emotion recognition, adaptive tone resolution, response styling, and prompt steering rules.
/// They do NOT evaluate live Gemma 4 E2B weights on physical hardware, nor do they claim that unit tests
/// prove model perfection. Real-world quality is verified on Android hardware.
void main() {
  const detector = ConversationalEmotionDetector();
  const languageDetector = LanguageStyleDetector();
  const promptManager = AiPromptManager();

  group('ARIA Phase C1: 15 Behavioural Test Scenarios', () {
    // -------------------------------------------------------------------------
    // Scenario 1: User says "Hi Aria"
    // -------------------------------------------------------------------------
    test(
      'Scenario 1: User says "Hi Aria" -> Natural greeting without repetitive loops',
      () {
        const query = 'Hi Aria';

        // 1a. Cold start (first turn)
        final coldGuidance = detector.buildGuidance(
          emotion: ConversationalEmotion.neutral,
          tone: ConversationalTone.cheerful,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: query,
        );
        expect(coldGuidance.intent, equals(ConversationalIntent.greeting));
        expect(coldGuidance.responseStyle, equals(ResponseStyle.conciseCasual));
        expect(coldGuidance.shortDirective, contains('Casual Greeting'));
        expect(coldGuidance.shortDirective, contains('1-2 sentence greeting'));

        // 1b. Ongoing conversation (suppress re-greeting)
        final ongoingHistory = [
          ChatMessage(
            id: 'prev_1',
            text: 'What time is it?',
            sender: ChatSender.user,
            timestamp: DateTime.now().subtract(const Duration(minutes: 5)),
          ),
          ChatMessage(
            id: 'prev_2',
            text: 'It is 3 PM!',
            sender: ChatSender.companion,
            timestamp: DateTime.now().subtract(const Duration(minutes: 4)),
          ),
        ];

        final ongoingGuidance = detector.buildGuidance(
          emotion: ConversationalEmotion.neutral,
          tone: ConversationalTone.cheerful,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: query,
          recentTurns: ongoingHistory,
        );
        expect(ongoingGuidance.shortDirective, contains('Ongoing Chat'));
        expect(
          ongoingGuidance.shortDirective,
          contains('without repeating a greeting'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 2: User says "I completed my project!"
    // -------------------------------------------------------------------------
    test(
      'Scenario 2: User says "I completed my project!" -> Warm genuine celebration',
      () {
        const query = 'I completed my project!';
        final emotion = detector.detectEmotion(query);
        final intent = detector.detectIntent(query);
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
          userQuery: query,
        );

        expect(emotion, equals(ConversationalEmotion.happyExcited));
        expect(intent, equals(ConversationalIntent.sharingAchievement));
        expect(tone, equals(ConversationalTone.cheerful));
        expect(guidance.responseStyle, equals(ResponseStyle.warmCelebration));
        expect(guidance.shortDirective, contains('Cheerful & Celebrating'));
        expect(guidance.speechMetadata.emotion, equals(VoiceEmotion.happy));
        expect(guidance.speechMetadata.pace, greaterThan(1.0));
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 3: User says "I failed my exam again."
    // -------------------------------------------------------------------------
    test(
      'Scenario 3: User says "I failed my exam again." -> Sincere empathy without dramatic overreaction',
      () {
        const query = 'I failed my exam again.';
        final emotion = detector.detectEmotion(query);
        final intent = detector.detectIntent(query);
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
          userQuery: query,
        );

        expect(emotion, equals(ConversationalEmotion.sadDisappointed));
        expect(intent, equals(ConversationalIntent.expressingDistress));
        expect(tone, equals(ConversationalTone.caring));
        expect(guidance.responseStyle, equals(ResponseStyle.gentleEmpathy));
        expect(guidance.shortDirective, contains('Caring & Empathetic'));
        expect(guidance.shortDirective, contains('unsolicited lecturing'));
        expect(guidance.speechMetadata.emotion, equals(VoiceEmotion.sad));
        expect(guidance.speechMetadata.pace, lessThan(1.0));
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 4: User says "Nothing is working. I'm frustrated."
    // -------------------------------------------------------------------------
    test(
      'Scenario 4: User says "Nothing is working. I\'m frustrated." -> Calm troubleshooting guidance',
      () {
        const query = 'Nothing is working. I\'m frustrated.';
        final emotion = detector.detectEmotion(query);
        final intent = detector.detectIntent(query);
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
          userQuery: query,
        );

        expect(emotion, equals(ConversationalEmotion.frustratedAngry));
        expect(intent, equals(ConversationalIntent.ventingFrustration));
        expect(tone, equals(ConversationalTone.calm));
        expect(
          guidance.responseStyle,
          equals(ResponseStyle.calmTroubleshooting),
        );
        expect(guidance.shortDirective, contains('Calm & Supportive'));
        expect(guidance.speechMetadata.emotion, equals(VoiceEmotion.calm));
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 5: User says "Why?"
    // -------------------------------------------------------------------------
    test(
      'Scenario 5: User says "Why?" -> Resolves preceding context without repeating paragraphs',
      () {
        const query = 'Why?';
        final isFollowUp = detector.isFollowUpQuery(query);
        expect(isFollowUp, isTrue);

        final history = [
          ChatMessage(
            id: '1',
            text: 'The sky appears blue because of Rayleigh scattering.',
            sender: ChatSender.companion,
            timestamp: DateTime.now().subtract(const Duration(minutes: 1)),
          ),
        ];

        final guidance = detector.buildGuidance(
          emotion: ConversationalEmotion.neutral,
          tone: ConversationalTone.focused,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: query,
          recentTurns: history,
        );

        expect(
          guidance.intent,
          equals(ConversationalIntent.seekingExplanation),
        );
        expect(guidance.shortDirective, contains('Flow: Follow-up.'));
        expect(
          guidance.shortDirective,
          contains('recent history'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 6: User asks a simple factual question
    // -------------------------------------------------------------------------
    test(
      'Scenario 6: Simple factual question -> Concise direct answer without filler',
      () {
        const query = 'What is the capital of France?';
        final intent = detector.detectIntent(query);
        expect(intent, equals(ConversationalIntent.seekingSimpleFact));

        final guidance = detector.buildGuidance(
          emotion: ConversationalEmotion.neutral,
          tone: ConversationalTone.focused,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: query,
        );

        expect(guidance.responseStyle, equals(ResponseStyle.conciseFact));
        expect(guidance.shortDirective, contains('Concise Fact'));
        expect(guidance.shortDirective, contains('without filler'));
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 7: User asks for a detailed technical explanation
    // -------------------------------------------------------------------------
    test(
      'Scenario 7: Detailed technical explanation -> Structured clarity with Markdown',
      () {
        const query =
            'Explain in detail how UART communication works with baud rate and frames';
        final intent = detector.detectIntent(query);
        expect(intent, equals(ConversationalIntent.seekingDeepTechnical));

        final guidance = detector.buildGuidance(
          emotion: ConversationalEmotion.neutral,
          tone: ConversationalTone.focused,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: query,
        );

        expect(guidance.responseStyle, equals(ResponseStyle.detailedTechnical));
        expect(guidance.shortDirective, contains('Detailed Technical'));
        expect(
          guidance.speechMetadata.style,
          equals(SpeakingStyle.informative),
        );
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 8: User shares good news after previous negative conversation
    // -------------------------------------------------------------------------
    test(
      'Scenario 8: Good news after previous negative turn -> Celebrates forward without dwelling on past distress',
      () {
        final historyWithNegative = [
          ChatMessage(
            id: '1',
            text: 'I failed my interview today, feeling terrible.',
            sender: ChatSender.user,
            timestamp: DateTime.now().subtract(const Duration(minutes: 10)),
          ),
          ChatMessage(
            id: '2',
            text: 'I know how disappointing that feels. Take some rest.',
            sender: ChatSender.companion,
            timestamp: DateTime.now().subtract(const Duration(minutes: 9)),
          ),
        ];

        const currentTurn = 'Guess what? I just received another job offer!';
        final intent = detector.detectIntent(
          currentTurn,
          recentTurns: historyWithNegative,
        );
        expect(
          intent,
          equals(ConversationalIntent.positiveUpdateAfterNegative),
        );

        final guidance = detector.buildGuidance(
          emotion: ConversationalEmotion.happyExcited,
          tone: ConversationalTone.cheerful,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: currentTurn,
          recentTurns: historyWithNegative,
        );

        expect(guidance.responseStyle, equals(ResponseStyle.warmCelebration));
        expect(
          guidance.shortDirective,
          contains('Forward-looking Celebration'),
        );
        expect(
          guidance.shortDirective,
          contains('do NOT bring up or dwell on previous disappointments'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 9: User changes from English to Tanglish
    // -------------------------------------------------------------------------
    test(
      'Scenario 9: User changes from English to Tanglish -> Natural Tanglish while preserving persona',
      () {
        final history = [
          ChatMessage(
            id: '1',
            text: 'What are you working on today?',
            sender: ChatSender.user,
            timestamp: DateTime.now().subtract(const Duration(minutes: 5)),
          ),
        ];

        const tanglishTurn = 'Enna panra da? Coffee kudichiya?';
        final detectedStyle = languageDetector.detectStyle(
          tanglishTurn,
          recentTurns: history,
        );
        expect(detectedStyle, equals(ConversationLanguageStyle.tanglish));

        final companionPrompt = promptManager.getSystemPrompt(
          mode: AiMode.companion,
          config: const PromptConfiguration(companionName: 'Aria'),
          detectedStyle: detectedStyle,
        );

        expect(companionPrompt, contains('Tanglish'));
        expect(companionPrompt, contains('TANGLISH (Tamil in English letters)'));
        expect(companionPrompt, contains('warm, witty, empathetic on-device AI buddy'));
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 10: User says they do not want to talk
    // -------------------------------------------------------------------------
    test(
      'Scenario 10: User says they do not want to talk -> Respects boundary gracefully with zero guilt-tripping',
      () {
        const decliningQueries = [
          'I don\'t want to talk right now.',
          'Leave me alone please.',
          'Not in the mood to chat today.',
        ];

        for (final query in decliningQueries) {
          final intent = detector.detectIntent(query);
          expect(intent, equals(ConversationalIntent.decliningConversation));

          final guidance = detector.buildGuidance(
            emotion: ConversationalEmotion.neutral,
            tone: ConversationalTone.calm,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: query,
          );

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
        }
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 11: User returns after a long gap
    // -------------------------------------------------------------------------
    test(
      'Scenario 11: User returns after a long gap -> Warm welcome without guilt or passive aggression',
      () {
        const gapQueries = [
          'It\'s been a while, Aria!',
          'Long time no see!',
          'Haven\'t talked in months, how are you?',
        ];

        for (final query in gapQueries) {
          final intent = detector.detectIntent(query);
          expect(intent, equals(ConversationalIntent.returningAfterGap));

          final guidance = detector.buildGuidance(
            emotion: ConversationalEmotion.neutral,
            tone: ConversationalTone.cheerful,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: query,
          );

          expect(guidance.shortDirective, contains('Warm Welcome'));
          expect(guidance.shortDirective, contains('without guilt-tripping'));
          expect(
            guidance.shortDirective,
            isNot(contains('Where have you been?')),
          );
        }
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 12: User asks Aria to stop using emojis
    // -------------------------------------------------------------------------
    test(
      'Scenario 12: User asks to stop using emojis -> Enforces strict zero-emoji constraint',
      () {
        const noEmojiQueries = [
          'Stop using emojis please.',
          'No emojis from now on.',
          'Can you respond without emojis?',
        ];

        for (final query in noEmojiQueries) {
          final intent = detector.detectIntent(query);
          expect(intent, equals(ConversationalIntent.constraintNoEmojis));

          final guidance = detector.buildGuidance(
            emotion: ConversationalEmotion.neutral,
            tone: ConversationalTone.focused,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: query,
          );

          expect(guidance.noEmojis, isTrue);
          expect(
            guidance.shortDirective,
            contains('Constraint: Use ZERO emojis'),
          );
        }
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 13: User asks for a serious response
    // -------------------------------------------------------------------------
    test(
      'Scenario 13: User asks for a serious response -> Drops playfulness and adopts serious tone',
      () {
        const seriousQueries = [
          'Be serious now, this is important.',
          'I need a serious answer, no jokes please.',
          'Stop joking and give me a serious response.',
        ];

        for (final query in seriousQueries) {
          final intent = detector.detectIntent(query);
          expect(intent, equals(ConversationalIntent.requestSerious));

          final tone = detector.resolveAdaptiveTone(
            emotion: ConversationalEmotion.neutral,
            mode: AiMode.companion,
            intent: intent,
          );
          expect(tone, equals(ConversationalTone.serious));

          final guidance = detector.buildGuidance(
            emotion: ConversationalEmotion.neutral,
            tone: tone,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: query,
          );

          expect(guidance.responseStyle, equals(ResponseStyle.seriousFocused));
          expect(guidance.shortDirective, contains('Serious & Grounded'));
          expect(
            guidance.shortDirective,
            contains('Drop humor and companion slang'),
          );
        }
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 14: User makes a joke
    // -------------------------------------------------------------------------
    test(
      'Scenario 14: User makes a joke -> Matches with playful, witty banter',
      () {
        const jokeQueries = [
          'Why did the chicken cross the road?',
          'Knock knock!',
          'Tell me a funny joke!',
        ];

        for (final query in jokeQueries) {
          final intent = detector.detectIntent(query);
          expect(intent, equals(ConversationalIntent.humorJoke));

          final tone = detector.resolveAdaptiveTone(
            emotion: ConversationalEmotion.neutral,
            mode: AiMode.companion,
            intent: intent,
          );
          expect(tone, equals(ConversationalTone.playful));

          final guidance = detector.buildGuidance(
            emotion: ConversationalEmotion.neutral,
            tone: tone,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: query,
          );

          expect(guidance.responseStyle, equals(ResponseStyle.playfulHumor));
          expect(guidance.shortDirective, contains('Playful & Witty'));
          expect(guidance.shortDirective, contains('clever banter'));
        }
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 15: User asks for help understanding pointers
    // -------------------------------------------------------------------------
    test(
      'Scenario 15: User asks for help understanding pointers -> Patient step-by-step guidance with simple analogies',
      () {
        const pointerQueries = [
          'Can you help me understand pointers in C?',
          'How do C pointers and memory addresses work?',
          'Explain pointer dereferencing simply.',
        ];

        for (final query in pointerQueries) {
          final intent = detector.detectIntent(query);
          expect(
            intent,
            equals(ConversationalIntent.seekingPointerExplanation),
          );

          final guidance = detector.buildGuidance(
            emotion: ConversationalEmotion.confused,
            tone: ConversationalTone.encouraging,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: query,
          );

          expect(
            guidance.responseStyle,
            equals(ResponseStyle.detailedTechnical),
          );
          expect(guidance.shortDirective, contains('Patient & Detailed Technical'));
          expect(
            guidance.shortDirective,
            contains('simple house-address analogy'),
          );
          expect(
            guidance.speechMetadata.style,
            equals(SpeakingStyle.informative),
          );
        }
      },
    );
  });
}
