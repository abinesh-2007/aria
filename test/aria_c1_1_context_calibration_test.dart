import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/ai_prompt_manager.dart';
import 'package:ai_companion/core/ai/companion_personality.dart';
import 'package:ai_companion/core/ai/context_budget_manager.dart';
import 'package:ai_companion/core/ai/conversational_emotion_detector.dart';
import 'package:ai_companion/core/ai/language_style_detector.dart';
import 'package:ai_companion/shared/models/chat_message.dart';

void main() {
  const detector = ConversationalEmotionDetector();
  const langDetector = LanguageStyleDetector();
  const promptManager = AiPromptManager();
  const budgetManager = ContextBudgetManager();

  group('ARIA Phase C1.1: Context Calibration & Emotional Calibration Tests', () {
    // =========================================================================
    // Group A. Conversation Recall (7 test cases)
    // =========================================================================
    group('Group A: Conversation Recall', () {
      final sampleHistory = [
        ChatMessage(
          id: 'turn_1_user',
          text: 'What is the capital of Tamil Nadu?',
          sender: ChatSender.user,
          timestamp: DateTime.now().subtract(const Duration(minutes: 5)),
        ),
        ChatMessage(
          id: 'turn_1_aria',
          text: 'The capital of Tamil Nadu is Chennai.',
          sender: ChatSender.companion,
          timestamp: DateTime.now().subtract(
            const Duration(minutes: 4, seconds: 50),
          ),
        ),
        ChatMessage(
          id: 'turn_2_user',
          text: 'Can you tell me how to make filter coffee?',
          sender: ChatSender.user,
          timestamp: DateTime.now().subtract(const Duration(minutes: 3)),
        ),
        ChatMessage(
          id: 'turn_2_aria',
          text:
              'To make authentic South Indian filter coffee, use chicory blend and hot frothed milk.',
          sender: ChatSender.companion,
          timestamp: DateTime.now().subtract(
            const Duration(minutes: 2, seconds: 50),
          ),
        ),
        ChatMessage(
          id: 'turn_3_user',
          text: 'Explain UART serial communication.',
          sender: ChatSender.user,
          timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
        ),
        ChatMessage(
          id: 'turn_3_aria',
          text:
              'UART is asynchronous serial communication with TX/RX lines, matching baud rate, and common ground.',
          sender: ChatSender.companion,
          timestamp: DateTime.now().subtract(
            const Duration(minutes: 1, seconds: 40),
          ),
        ),
        ChatMessage(
          id: 'turn_4_user',
          text: 'I adopted a puppy yesterday.',
          sender: ChatSender.user,
          timestamp: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
        ChatMessage(
          id: 'turn_4_aria',
          text: 'That is adorable! What breed did you get?',
          sender: ChatSender.companion,
          timestamp: DateTime.now().subtract(const Duration(seconds: 40)),
        ),
      ];

      test('A1. Recall the first question the user asked', () {
        const query = 'What was the first question I asked you?';
        final intent = detector.detectIntent(query, recentTurns: sampleHistory);
        expect(intent, equals(ConversationalIntent.conversationRecall));

        final guidance = detector.buildGuidance(
          emotion: ConversationalEmotion.neutral,
          tone: ConversationalTone.calm,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: query,
          recentTurns: sampleHistory,
        );

        expect(guidance.shortDirective, contains('Recall Directive'));
        expect(guidance.shortDirective, contains('numbered turns'));
        expect(
          guidance.shortDirective,
          contains('Never claim you cannot remember'),
        );
      });

      test(
        'A2. Recall the third question and Aria\'s reply with clean turn numbers',
        () {
          const query =
              'Can you tell me what was the third question I asked you and what you replied?';
          final intent = detector.detectIntent(
            query,
            recentTurns: sampleHistory,
          );
          expect(intent, equals(ConversationalIntent.conversationRecall));

          final result = budgetManager.enforceBudget(
            mode: AiMode.companion,
            systemPrompt: 'System',
            userQuery: query,
            modeGuidance: '',
            history: sampleHistory,
          );

          // Turn numbering must be explicit 1-indexed for both User and Companion
          expect(
            result.finalPromptForEngine,
            contains('Turn 1 (User): What is the capital of Tamil Nadu?'),
          );
          expect(
            result.finalPromptForEngine,
            contains(
              'Turn 1 (Companion): The capital of Tamil Nadu is Chennai.',
            ),
          );
          expect(
            result.finalPromptForEngine,
            contains('Turn 3 (User): Explain UART serial communication.'),
          );
          expect(
            result.finalPromptForEngine,
            contains(
              'Turn 3 (Companion): UART is asynchronous serial communication',
            ),
          );
        },
      );

      test('A3. Recall an answer Aria gave earlier', () {
        const query = 'What did you reply when I asked about filter coffee?';
        final intent = detector.detectIntent(query, recentTurns: sampleHistory);
        expect(intent, equals(ConversationalIntent.conversationRecall));
      });

      test('A4. Summarize the conversation so far', () {
        const query =
            'Can you give me a quick summary of what we talked about so far?';
        final intent = detector.detectIntent(query, recentTurns: sampleHistory);
        expect(intent, equals(ConversationalIntent.conversationRecall));

        final guidance = detector.buildGuidance(
          emotion: ConversationalEmotion.neutral,
          tone: ConversationalTone.calm,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: query,
          recentTurns: sampleHistory,
        );
        expect(guidance.shortDirective, contains('Review the numbered turns'));
      });

      test('A5. Refer back to an event mentioned 4 turns ago', () {
        const query = 'Remember the puppy I mentioned earlier?';
        final intent = detector.detectIntent(query, recentTurns: sampleHistory);
        expect(intent, equals(ConversationalIntent.conversationRecall));
      });

      test('A6. Mix of recent and older questions in recall query', () {
        const query =
            'What was my first question, and what was the last thing we talked about?';
        final intent = detector.detectIntent(query, recentTurns: sampleHistory);
        expect(intent, equals(ConversationalIntent.conversationRecall));
      });

      test('A7. User asks about something NOT in the conversation', () {
        const query = 'Did I ask you about quantum cryptography earlier?';
        final intent = detector.detectIntent(query, recentTurns: sampleHistory);
        expect(intent, equals(ConversationalIntent.conversationRecall));

        final guidance = detector.buildGuidance(
          emotion: ConversationalEmotion.neutral,
          tone: ConversationalTone.calm,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: query,
          recentTurns: sampleHistory,
        );
        expect(
          guidance.shortDirective,
          contains(
            'If the requested turn was not asked, state clearly that only the shown turns have taken place',
          ),
        );
      });
    });

    // =========================================================================
    // Group B. Sarcasm & Irony (7 test cases)
    // =========================================================================
    group('Group B: Sarcasm & Irony', () {
      test(
        'B1. "Yeah, everything is just perfect 🙃" -> sarcasm/frustration, NOT happiness',
        () {
          const query = 'Yeah, everything is just perfect 🙃';
          final isSarcastic = detector.isSarcasticOrIronic(query);
          expect(isSarcastic, isTrue);

          final emotion = detector.detectEmotion(query);
          expect(emotion, isNot(equals(ConversationalEmotion.happyExcited)));
          expect(emotion, equals(ConversationalEmotion.frustratedAngry));

          final intent = detector.detectIntent(query);
          expect(intent, equals(ConversationalIntent.sarcasticRemark));

          final guidance = detector.buildGuidance(
            emotion: emotion,
            tone: ConversationalTone.calm,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: query,
          );
          expect(
            guidance.shortDirective,
            contains('Sarcasm / Indirect Meaning'),
          );
          expect(
            guidance.shortDirective,
            contains('Do NOT take sarcastic praise literally'),
          );
          expect(guidance.shortDirective, contains('do NOT celebrate'));
        },
      );

      test(
        'B2. "Wow, amazing. My code broke again." -> sarcasm detected, empathetic/calm tone',
        () {
          const query = 'Wow, amazing. My code broke again.';
          final isSarcastic = detector.isSarcasticOrIronic(query);
          expect(isSarcastic, isTrue);

          final emotion = detector.detectEmotion(query);
          expect(emotion, equals(ConversationalEmotion.frustratedAngry));

          final intent = detector.detectIntent(query);
          expect(intent, equals(ConversationalIntent.sarcasticRemark));

          final tone = detector.resolveAdaptiveTone(
            emotion: emotion,
            intent: intent,
            mode: AiMode.companion,
          );
          expect(tone, equals(ConversationalTone.caring));
        },
      );

      test(
        'B3. "Great. Another rejection." -> sarcasm detected, comforting caring tone',
        () {
          const query = 'Great. Another rejection.';
          final isSarcastic = detector.isSarcasticOrIronic(query);
          expect(isSarcastic, isTrue);

          final emotion = detector.detectEmotion(query);
          expect(emotion, equals(ConversationalEmotion.sadDisappointed));

          final intent = detector.detectIntent(query);
          expect(intent, equals(ConversationalIntent.sarcasticRemark));

          final tone = detector.resolveAdaptiveTone(
            emotion: emotion,
            intent: intent,
            mode: AiMode.companion,
          );
          expect(tone, equals(ConversationalTone.caring));
        },
      );

      test('B4. "Oh wonderful, another bug!" -> sarcasm detected', () {
        const query = 'Oh wonderful, another bug!';
        final isSarcastic = detector.isSarcasticOrIronic(query);
        expect(isSarcastic, isTrue);

        final emotion = detector.detectEmotion(query);
        expect(emotion, equals(ConversationalEmotion.frustratedAngry));
      });

      test(
        'B5. "I\'m genuinely so happy today!" -> detected as true happiness, NOT sarcasm',
        () {
          const query = 'I\'m genuinely so happy today!';
          final isSarcastic = detector.isSarcasticOrIronic(query);
          expect(isSarcastic, isFalse);

          final emotion = detector.detectEmotion(query);
          expect(emotion, equals(ConversationalEmotion.happyExcited));

          final intent = detector.detectIntent(query);
          expect(intent, isNot(equals(ConversationalIntent.sarcasticRemark)));
        },
      );

      test(
        'B6. Sarcastic remark without emoji -> detected through contrast markers',
        () {
          const query = 'Fantastic. The server crashed in production.';
          final isSarcastic = detector.isSarcasticOrIronic(query);
          expect(isSarcastic, isTrue);

          final emotion = detector.detectEmotion(query);
          expect(emotion, equals(ConversationalEmotion.frustratedAngry));
        },
      );

      test(
        'B7. Ambiguous statement where sarcasm certainty is low -> responds receptively without assuming',
        () {
          const query = 'Well that was quite an experience.';
          final isSarcastic = detector.isSarcasticOrIronic(query);
          expect(isSarcastic, isFalse);

          final emotion = detector.detectEmotion(query);
          expect(emotion, equals(ConversationalEmotion.neutral));

          final guidance = detector.buildGuidance(
            emotion: emotion,
            tone: ConversationalTone.cheerful,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: query,
          );
          expect(guidance.isUncertain, isTrue);
          expect(guidance.shortDirective, contains('listen receptively'));
        },
      );
    });

    // =========================================================================
    // Group C. Emotional Continuity & Transition (6 test cases)
    // =========================================================================
    group('Group C: Emotional Continuity & Transition', () {
      test(
        'C1. Turn 1 (sad) -> Turn 2 (sad) -> Turn 3 (happy news) -> Aria transitions immediately',
        () {
          final history = [
            ChatMessage(
              id: 't1',
              text: 'I feel really down today, failed my assessment.',
              sender: ChatSender.user,
              timestamp: DateTime.now().subtract(const Duration(minutes: 5)),
            ),
            ChatMessage(
              id: 't2',
              text: 'I am so sorry to hear that. Take time to rest.',
              sender: ChatSender.companion,
              timestamp: DateTime.now().subtract(const Duration(minutes: 4)),
            ),
            ChatMessage(
              id: 't3',
              text: 'Still feeling exhausted and unmotivated.',
              sender: ChatSender.user,
              timestamp: DateTime.now().subtract(const Duration(minutes: 3)),
            ),
            ChatMessage(
              id: 't4',
              text: 'I hear you. Don\'t push yourself today.',
              sender: ChatSender.companion,
              timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
            ),
          ];

          const happyTurn =
              'Wait! Another company just called and gave me an offer!';
          final emotion = detector.detectEmotion(
            happyTurn,
            recentTurns: history,
          );
          final intent = detector.detectIntent(happyTurn, recentTurns: history);

          expect(emotion, equals(ConversationalEmotion.happyExcited));
          expect(
            intent,
            equals(ConversationalIntent.positiveUpdateAfterNegative),
          );

          final guidance = detector.buildGuidance(
            emotion: emotion,
            tone: ConversationalTone.cheerful,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: happyTurn,
            recentTurns: history,
          );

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

      test(
        'C2. Turn 1 (frustrated) -> Turn 2: "Why?" -> inherits frustration context',
        () {
          final history = [
            ChatMessage(
              id: 't1',
              text: 'Our build pipeline failed again right before release!',
              sender: ChatSender.user,
              timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
            ),
            ChatMessage(
              id: 't2',
              text: 'That is so annoying right before a release.',
              sender: ChatSender.companion,
              timestamp: DateTime.now().subtract(const Duration(minutes: 1)),
            ),
          ];

          const followUp = 'Why?';
          final emotion = detector.detectEmotion(
            followUp,
            recentTurns: history,
          );
          expect(emotion, equals(ConversationalEmotion.frustratedAngry));
        },
      );

      test(
        'C3. User experiences multiple consecutive setbacks -> response deepens without canned repetition',
        () {
          final historyWithSetbacks = [
            ChatMessage(
              id: 't1',
              text: 'Failed my main exam.',
              sender: ChatSender.user,
              timestamp: DateTime.now().subtract(const Duration(minutes: 4)),
            ),
            ChatMessage(
              id: 't2',
              text: 'That really hurts after all your prep.',
              sender: ChatSender.companion,
              timestamp: DateTime.now().subtract(const Duration(minutes: 3)),
            ),
            ChatMessage(
              id: 't3',
              text: 'Now I am completely exhausted and burnt out.',
              sender: ChatSender.user,
              timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
            ),
            ChatMessage(
              id: 't4',
              text: 'You\'ve been through so much pressure.',
              sender: ChatSender.companion,
              timestamp: DateTime.now().subtract(const Duration(minutes: 1)),
            ),
          ];

          final consecutiveNegative = detector.countConsecutiveNegativeTurns(
            historyWithSetbacks,
          );
          expect(consecutiveNegative, greaterThanOrEqualTo(2));

          const turn3 = 'And now my laptop display started flickering.';
          final guidance = detector.buildGuidance(
            emotion: ConversationalEmotion.sadDisappointed,
            tone: ConversationalTone.caring,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: turn3,
            recentTurns: historyWithSetbacks,
          );

          expect(
            guidance.shortDirective,
            contains(
              'Continuity: Consecutive setbacks',
            ),
          );
          expect(
            guidance.shortDirective,
            contains('Offer quiet, gentle presence'),
          );
          expect(
            guidance.shortDirective,
            contains('without repeating scripted sympathy formulas'),
          );
        },
      );

      test(
        'C4. User changes subject to technical question after emotional turn -> clean answer without forcing emotional continuity',
        () {
          final history = [
            ChatMessage(
              id: 't1',
              text: 'I was really stressed about my grades today.',
              sender: ChatSender.user,
              timestamp: DateTime.now().subtract(const Duration(minutes: 3)),
            ),
            ChatMessage(
              id: 't2',
              text: 'I understand, that stress is heavy.',
              sender: ChatSender.companion,
              timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
            ),
          ];

          const techQuery = 'Can you explain how I2C communication works?';
          final emotion = detector.detectEmotion(
            techQuery,
            recentTurns: history,
          );
          final intent = detector.detectIntent(techQuery, recentTurns: history);

          expect(emotion, equals(ConversationalEmotion.neutral));
          expect(intent, equals(ConversationalIntent.generalQuery));

          final guidance = detector.buildGuidance(
            emotion: emotion,
            tone: ConversationalTone.calm,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: techQuery,
            recentTurns: history,
          );

          // Technical topic change should not carry emotional baggage
          expect(guidance.shortDirective, isNot(contains('Stress')));
          expect(guidance.shortDirective, isNot(contains('disappointment')));
        },
      );

      test(
        'C5. User says "I don\'t want to talk about it" -> Aria respects boundaries, doesn\'t pry',
        () {
          const boundaryText = 'I don\'t want to talk about it';
          final intent = detector.detectIntent(boundaryText);
          expect(intent, equals(ConversationalIntent.decliningConversation));

          final guidance = detector.buildGuidance(
            emotion: ConversationalEmotion.neutral,
            tone: ConversationalTone.calm,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: boundaryText,
          );

          expect(
            guidance.shortDirective,
            contains('Respect their boundary gracefully and concisely'),
          );
          expect(
            guidance.shortDirective,
            contains('no guilt-tripping or pressure'),
          );
        },
      );

      test(
        'C6. User shares good news after a string of bad news -> celebrates forward-looking',
        () {
          final history = [
            ChatMessage(
              id: 't1',
              text: 'I didn\'t get selected for the internship.',
              sender: ChatSender.user,
              timestamp: DateTime.now().subtract(const Duration(minutes: 3)),
            ),
            ChatMessage(
              id: 't2',
              text: 'I am so sorry to hear that.',
              sender: ChatSender.companion,
              timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
            ),
          ];

          const goodNews =
              'Wait, another company selected me for their core team!';
          final emotion = detector.detectEmotion(
            goodNews,
            recentTurns: history,
          );
          final intent = detector.detectIntent(goodNews, recentTurns: history);

          expect(emotion, equals(ConversationalEmotion.happyExcited));
          expect(
            intent,
            equals(ConversationalIntent.positiveUpdateAfterNegative),
          );

          final guidance = detector.buildGuidance(
            emotion: emotion,
            tone: ConversationalTone.cheerful,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: goodNews,
            recentTurns: history,
          );

          expect(
            guidance.shortDirective,
            contains(
              'Celebrate the good news warmly; do NOT bring up or dwell on previous disappointments',
            ),
          );
        },
      );
    });

    // =========================================================================
    // Group D. Natural Conversation / Eliminating Scripted Habits (6 test cases)
    // =========================================================================
    group('Group D: Natural Conversation & Eliminating Scripted Habits', () {
      test(
        'D1. User expresses frustration -> system prompt & guidance strictly ban "Oh no, that\'s the worst feeling!" and "Take a deep breath"',
        () {
          final companionPrompt = promptManager.getSystemPrompt(
            mode: AiMode.companion,
            config: const PromptConfiguration(companionName: 'Aria'),
          );

          expect(companionPrompt, contains('Rules:'));
          expect(
            companionPrompt,
            contains('that\'s the worst feeling'),
          );
          expect(companionPrompt, contains('"Take a deep breath"'));
          expect(companionPrompt, contains('forced breathing drills'));

          final guidance = detector.buildGuidance(
            emotion: ConversationalEmotion.frustratedAngry,
            tone: ConversationalTone.calm,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: 'Everything broke in production.',
          );
          expect(
            guidance.shortDirective,
            contains('reciting generic breathing advice'),
          );
        },
      );

      test(
        'D2. User makes a statement -> Aria responds naturally WITHOUT ending with repetitive question',
        () {
          final companionPrompt = promptManager.getSystemPrompt(
            mode: AiMode.companion,
            config: const PromptConfiguration(companionName: 'Aria'),
          );

          expect(companionPrompt, contains('1-2 short sentences'));
          expect(
            companionPrompt,
            contains('Never end with "Any questions?"'),
          );
          expect(
            companionPrompt,
            contains('Never end with "Any questions?"'),
          );
        },
      );

      test(
        'D3. User describes stressful situation -> Aria does NOT offer unsolicited breathing exercises',
        () {
          final guidance = detector.buildGuidance(
            emotion: ConversationalEmotion.stressedWorried,
            tone: ConversationalTone.calm,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: 'I have three deadlines tomorrow and feel stressed.',
          );

          expect(
            guidance.shortDirective,
            contains('without generic breathing drills'),
          );
          expect(guidance.shortDirective, isNot(contains('take a breath')));
        },
      );

      test(
        'D4. User explains problem -> Aria does NOT ask "What is making you feel frustrated?" when already told',
        () {
          final companionPrompt = promptManager.getSystemPrompt(
            mode: AiMode.companion,
            config: const PromptConfiguration(companionName: 'Aria'),
          );

          expect(
            companionPrompt,
            contains('without lecturing'),
          );

          final guidance = detector.buildGuidance(
            emotion: ConversationalEmotion.frustratedAngry,
            tone: ConversationalTone.calm,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: 'My gradle build is failing because of missing JDK 17.',
          );

          expect(
            guidance.shortDirective,
            contains(
              'without interrogating',
            ),
          );
        },
      );

      test(
        'D5. User expresses sadness -> Aria comforts without toxic positivity',
        () {
          final companionPrompt = promptManager.getSystemPrompt(
            mode: AiMode.companion,
            config: const PromptConfiguration(companionName: 'Aria'),
          );

          expect(
            companionPrompt,
            contains('comfort gently when stressed/sad'),
          );

          final guidance = detector.buildGuidance(
            emotion: ConversationalEmotion.sadDisappointed,
            tone: ConversationalTone.caring,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: 'I was really hoping to pass, but I failed.',
          );

          expect(
            guidance.shortDirective,
            contains('without toxic positivity'),
          );
        },
      );

      test('D6. Aria does NOT use "Tell me more" in consecutive turns', () {
        final companionPrompt = promptManager.getSystemPrompt(
          mode: AiMode.companion,
          config: const PromptConfiguration(companionName: 'Aria'),
        );

        expect(
          companionPrompt,
          contains('or "Tell me more"'),
        );
      });
    });

    // =========================================================================
    // Group E. Regression & Architecture Integrity
    // =========================================================================
    group('Group E: Regression & Architecture Integrity', () {
      test(
        'E1. System prompt token budget remains compliant (< 1,700 tokens) across all 5 languages',
        () {
          final testInputs = [
            'Hi there!',
            'Enna panra da?',
            'எனக்குத் தமிழில் திருக்குறள் சொல்லு.',
            'मुझे एक कहानी सुनाओ।',
            'Aaj college gaya tha?',
          ];

          for (final input in testInputs) {
            final style = langDetector.detectStyle(input);
            final prompt = promptManager.getSystemPrompt(
              mode: AiMode.companion,
              config: const PromptConfiguration(
                companionName: 'Aria',
                companionPersonality: CompanionPersonality.cheerful,
                userName: 'Alex',
              ),
              detectedStyle: style,
            );

            final estTokens = ContextBudgetManager.estimateTokens(prompt);
            expect(
              estTokens,
              lessThan(1700),
              reason:
                  'Companion prompt for "$input" exceeded 1,700 tokens target: $estTokens tokens',
            );
          }
        },
      );

      test(
        'E2. AI Chat prompt token budget remains compliant (< 950 tokens)',
        () {
          final aiPrompt = promptManager.getSystemPrompt(mode: AiMode.aiChat);
          final estTokens = ContextBudgetManager.estimateTokens(aiPrompt);
          expect(estTokens, lessThan(950));
        },
      );

      test(
        'E3. Mode isolation is maintained between Companion and AI Chat',
        () {
          final companionPrompt = promptManager.getSystemPrompt(
            mode: AiMode.companion,
          );
          final aiChatPrompt = promptManager.getSystemPrompt(
            mode: AiMode.aiChat,
          );

          expect(companionPrompt, contains('warm, witty, empathetic on-device AI buddy'));
          expect(
            aiChatPrompt,
            contains(
              'capable, general-purpose on-device AI Assistant',
            ),
          );
          expect(aiChatPrompt, isNot(contains('lovable')));
        },
      );
    });
  });
}
