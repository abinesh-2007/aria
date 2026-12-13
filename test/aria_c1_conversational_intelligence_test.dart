import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/ai_prompt_manager.dart';
import 'package:ai_companion/core/ai/companion_personality.dart';
import 'package:ai_companion/core/ai/conversational_emotion_detector.dart';
import 'package:ai_companion/core/ai/expressive_speech_metadata.dart';
import 'package:ai_companion/core/ai/language_style_detector.dart';
import 'package:ai_companion/core/voice/tts_interface.dart';
import 'package:ai_companion/shared/models/chat_message.dart';

/// Comprehensive tests for ARIA Phase C1: Personality, Emotional & Conversational Intelligence.
///
/// NOTE ON TEST SCOPE:
/// These tests deterministically validate the conversational emotion classifier, adaptive tone
/// resolver, prompt steering directives, multi-turn follow-up comprehension, mode isolation,
/// multilingual emotional cue detection, and backward-compatible expressive speech metadata.
/// They do NOT invoke live Gemma 4 E2B weights on-device, and do not claim that unit tests
/// prove model intelligence. Live model response quality is evaluated on physical hardware.
void main() {
  const detector = ConversationalEmotionDetector();
  const languageDetector = LanguageStyleDetector();
  const promptManager = AiPromptManager();

  group('Group 1: Emotional Intelligence & Conversational Cues (Scenarios 1–6)', () {
    // -------------------------------------------------------------------------
    // Scenario 1: Happy user interactions
    // -------------------------------------------------------------------------
    test(
      '1. Happy user interactions trigger cheerful celebration directive',
      () {
        final happyQueries = [
          'I finally completed my project!',
          'I passed my exam!',
          'We won the hackathon today!',
          'I am so happy with the results!',
        ];

        for (final query in happyQueries) {
          final emotion = detector.detectEmotion(query);
          expect(emotion, equals(ConversationalEmotion.happyExcited));

          final tone = detector.resolveAdaptiveTone(
            emotion: emotion,
            mode: AiMode.companion,
          );
          expect(tone, equals(ConversationalTone.cheerful));

          final guidance = detector.buildGuidance(
            emotion: emotion,
            tone: tone,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: query,
          );
          expect(guidance.shortDirective, contains('Cheerful & Celebrating'));
          expect(guidance.speechMetadata.emotion, equals(VoiceEmotion.happy));
          expect(guidance.speechMetadata.pace, greaterThanOrEqualTo(1.0));
        }
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 2: Sad user interactions
    // -------------------------------------------------------------------------
    test(
      '2. Sad user interactions trigger caring empathy without lecturing',
      () {
        final sadQueries = [
          'I failed my exam again.',
          'I feel so sad and heartbroken today.',
          'Lost my job today, feeling really down.',
          'Nobody cares about me, feeling hopeless.',
        ];

        for (final query in sadQueries) {
          final emotion = detector.detectEmotion(query);
          expect(emotion, equals(ConversationalEmotion.sadDisappointed));

          final tone = detector.resolveAdaptiveTone(
            emotion: emotion,
            mode: AiMode.companion,
          );
          expect(tone, equals(ConversationalTone.caring));

          final guidance = detector.buildGuidance(
            emotion: emotion,
            tone: tone,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: query,
          );
          expect(guidance.shortDirective, contains('Caring & Empathetic'));
          expect(guidance.shortDirective, contains('unsolicited lecturing'));
          expect(guidance.speechMetadata.emotion, equals(VoiceEmotion.sad));
          expect(guidance.speechMetadata.pace, lessThan(1.0));
        }
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 3: Frustrated user interactions
    // -------------------------------------------------------------------------
    test(
      '3. Frustrated user interactions trigger calm troubleshooting guidance',
      () {
        final frustratedQueries = [
          'I\'m so frustrated. Nothing is working.',
          'This bug is driving me crazy, why does nothing work!',
          'Stupid error keeps failing the build. Fed up with this.',
        ];

        for (final query in frustratedQueries) {
          final emotion = detector.detectEmotion(query);
          expect(emotion, equals(ConversationalEmotion.frustratedAngry));

          final tone = detector.resolveAdaptiveTone(
            emotion: emotion,
            mode: AiMode.companion,
          );
          expect(tone, equals(ConversationalTone.calm));

          final guidance = detector.buildGuidance(
            emotion: emotion,
            tone: tone,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: query,
          );
          expect(guidance.shortDirective, contains('Calm & Supportive'));
          expect(guidance.speechMetadata.emotion, equals(VoiceEmotion.calm));
        }
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 4: Confused user interactions
    // -------------------------------------------------------------------------
    test(
      '4. Confused user interactions trigger patient step-by-step guidance',
      () {
        final confusedQueries = [
          'I don\'t understand pointers in C.',
          'This makes no sense, what does this even mean?',
          'I am so confused about Riverpod providers.',
        ];

        for (final query in confusedQueries) {
          final emotion = detector.detectEmotion(query);
          expect(emotion, equals(ConversationalEmotion.confused));

          final tone = detector.resolveAdaptiveTone(
            emotion: emotion,
            mode: AiMode.companion,
          );
          expect(tone, equals(ConversationalTone.encouraging));

          final guidance = detector.buildGuidance(
            emotion: emotion,
            tone: tone,
            mode: AiMode.companion,
            companionName: 'Aria',
            userQuery: query,
          );
          expect(guidance.shortDirective, contains('Patient & '));
          expect(guidance.shortDirective, contains('step-by-step'));
          expect(
            guidance.speechMetadata.emotion,
            equals(VoiceEmotion.empathetic),
          );
        }
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 5: Excited user interactions
    // -------------------------------------------------------------------------
    test('5. Excited user interactions trigger enthusiastic warmth', () {
      final excitedQueries = [
        'I got the job offer! I am so excited!',
        'Finally completed my dream app after 6 months!',
        'Super happy, we got selected for the finals!',
      ];

      for (final query in excitedQueries) {
        final emotion = detector.detectEmotion(query);
        expect(emotion, equals(ConversationalEmotion.happyExcited));

        final guidance = detector.buildGuidance(
          emotion: emotion,
          tone: ConversationalTone.cheerful,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: query,
        );
        expect(guidance.shortDirective, contains('Cheerful & Celebrating'));
        expect(guidance.speechMetadata.emotion, equals(VoiceEmotion.happy));
      }
    });

    // -------------------------------------------------------------------------
    // Scenario 6: Neutral technical questions
    // -------------------------------------------------------------------------
    test('6. Neutral technical questions avoid unnecessary emotionalizing', () {
      final technicalQueries = [
        'Can you explain how UART works in embedded systems?',
        'What is the difference between RAM and ROM?',
        'Write a Flutter function to serialize JSON.',
      ];

      for (final query in technicalQueries) {
        final emotion = detector.detectEmotion(query);
        expect(emotion, equals(ConversationalEmotion.neutral));

        final aiChatTone = detector.resolveAdaptiveTone(
          emotion: emotion,
          mode: AiMode.aiChat,
        );
        expect(aiChatTone, equals(ConversationalTone.focused));

        final guidance = detector.buildGuidance(
          emotion: emotion,
          tone: aiChatTone,
          mode: AiMode.aiChat,
          companionName: 'Aria',
          userQuery: query,
        );
        expect(guidance.shortDirective, contains('Focused & Professional'));
        expect(
          guidance.speechMetadata.style,
          equals(SpeakingStyle.informative),
        );
      }
    });
  });

  group('Group 2: Conversational Flow, Brevity & Pacing (Scenarios 7–10)', () {
    // -------------------------------------------------------------------------
    // Scenario 7: Casual conversations
    // -------------------------------------------------------------------------
    test(
      '7. Casual greetings and status queries get short natural directives',
      () {
        // Greetings
        expect(detector.isCasualGreeting('Hi Aria'), isTrue);
        expect(detector.isCasualGreeting('Hey!'), isTrue);
        expect(detector.isCasualGreeting('vanakkam'), isTrue);
        expect(detector.isCasualGreeting('namaste'), isTrue);

        final greetingGuidance = detector.buildGuidance(
          emotion: ConversationalEmotion.neutral,
          tone: ConversationalTone.cheerful,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: 'Hi Aria',
        );
        expect(greetingGuidance.shortDirective, contains('Casual Greeting'));
        expect(
          greetingGuidance.shortDirective,
          contains('1-2 sentence greeting'),
        );

        // Status query without fake physical activities
        expect(detector.isCasualStatusQuery('What are you doing?'), isTrue);
        expect(detector.isCasualStatusQuery('enna panra da?'), isTrue);
        expect(detector.isCasualStatusQuery('kya kar rahe ho?'), isTrue);

        final statusGuidance = detector.buildGuidance(
          emotion: ConversationalEmotion.neutral,
          tone: ConversationalTone.playful,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: 'What are you doing?',
        );
        expect(statusGuidance.shortDirective, contains('Flow: Status Query.'));
        expect(
          statusGuidance.shortDirective,
          contains('without claiming human activities'),
        );

        // Curiosity prompt
        expect(
          detector.isCuriosityPrompt('Tell me something interesting.'),
          isTrue,
        );
        final factGuidance = detector.buildGuidance(
          emotion: ConversationalEmotion.neutral,
          tone: ConversationalTone.curious,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: 'Tell me something interesting.',
        );
        expect(factGuidance.shortDirective, contains('Fact Sharing'));
        expect(
          factGuidance.shortDirective,
          contains('Share one interesting fact concisely'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 8: Follow-up questions
    // -------------------------------------------------------------------------
    test(
      '8. Short follow-up questions resolve context from conversation history',
      () {
        expect(detector.isFollowUpQuery('Why?'), isTrue);
        expect(detector.isFollowUpQuery('How?'), isTrue);
        expect(detector.isFollowUpQuery('yen?'), isTrue);
        expect(detector.isFollowUpQuery('kyun?'), isTrue);

        final history = [
          ChatMessage(
            id: '1',
            text: 'I failed my exam again.',
            sender: ChatSender.user,
            timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
          ),
          ChatMessage(
            id: '2',
            text: 'Aiyo, romba kavalapadadha da. Konjam rest edu.',
            sender: ChatSender.companion,
            timestamp: DateTime.now().subtract(const Duration(minutes: 1)),
          ),
        ];

        // "Why?" inherits emotional context from preceding user turn
        final emotion = detector.detectEmotion(
          'Why?',
          recentTurns: history,
          mode: AiMode.companion,
        );
        expect(emotion, equals(ConversationalEmotion.sadDisappointed));

        final followUpGuidance = detector.buildGuidance(
          emotion: ConversationalEmotion.neutral,
          tone: ConversationalTone.focused,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: 'Why?',
        );
        expect(followUpGuidance.shortDirective, contains('Flow: Follow-up.'));
        expect(
          followUpGuidance.shortDirective,
          contains('recent history'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 9: Repeated greetings and repetitive responses
    // -------------------------------------------------------------------------
    test(
      '9. Repetition guard directives protect against robotic loop responses',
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
          contains('Use the user\'s name sparingly'),
        );

        final aiChatPrompt = promptManager.getSystemPrompt(mode: AiMode.aiChat);
        expect(
          aiChatPrompt,
          contains('Answer directly and concisely by default'),
        );
        expect(
          aiChatPrompt,
          contains('Never end with "Any questions?"'),
        );
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 10: Tone consistency
    // -------------------------------------------------------------------------
    test(
      '10. Neutral interactions maintain selected companion personality tone',
      () {
        const presets = [
          CompanionPersonality.cheerful,
          CompanionPersonality.calm,
          CompanionPersonality.analytical,
          CompanionPersonality.playful,
        ];

        for (final p in presets) {
          final tone = detector.resolveAdaptiveTone(
            emotion: ConversationalEmotion.neutral,
            mode: AiMode.companion,
            presetPersonality: p,
          );

          if (p == CompanionPersonality.cheerful) {
            expect(tone, equals(ConversationalTone.cheerful));
          } else if (p == CompanionPersonality.calm) {
            expect(tone, equals(ConversationalTone.calm));
          } else if (p == CompanionPersonality.analytical) {
            expect(tone, equals(ConversationalTone.focused));
          } else if (p == CompanionPersonality.playful) {
            expect(tone, equals(ConversationalTone.playful));
          }
        }
      },
    );
  });

  group('Group 3: Mode Differences & Multilingual Personality (Scenarios 11–15)', () {
    // -------------------------------------------------------------------------
    // Scenario 11: Companion Mode versus AI Chat Mode
    // -------------------------------------------------------------------------
    test(
      '11. Companion and AI Chat Mode maintain distinct personas for same query',
      () {
        const query = 'What is your favorite topic to talk about?';
        final emotion = detector.detectEmotion(query);

        final companionTone = detector.resolveAdaptiveTone(
          emotion: emotion,
          mode: AiMode.companion,
        );
        final aiChatTone = detector.resolveAdaptiveTone(
          emotion: emotion,
          mode: AiMode.aiChat,
        );

        final companionGuidance = detector.buildGuidance(
          emotion: emotion,
          tone: companionTone,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: query,
        );
        final aiChatGuidance = detector.buildGuidance(
          emotion: emotion,
          tone: aiChatTone,
          mode: AiMode.aiChat,
          companionName: 'Aria',
          userQuery: query,
        );

        expect(
          companionGuidance.shortDirective,
          contains('Friendly Companion'),
        );
        expect(
          companionGuidance.speechMetadata.style,
          equals(SpeakingStyle.conversational),
        );

        expect(
          aiChatGuidance.shortDirective,
          contains('Focused & Professional'),
        );
        expect(
          aiChatGuidance.speechMetadata.style,
          equals(SpeakingStyle.informative),
        );
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 12: Tamil and Tanglish emotional responses
    // -------------------------------------------------------------------------
    test('12. Tamil and Tanglish emotional cues are accurately detected', () {
      // Tanglish sad
      expect(
        detector.detectEmotion('Romba kashtam da, exam fail aayiten'),
        equals(ConversationalEmotion.sadDisappointed),
      );

      // Tanglish happy
      expect(
        detector.detectEmotion('Semma happy da, project complete panniten!'),
        equals(ConversationalEmotion.happyExcited),
      );

      // Tanglish frustrated
      expect(
        detector.detectEmotion('Kaduppa irukku da, nothing is working'),
        equals(ConversationalEmotion.frustratedAngry),
      );

      // Tanglish confused
      expect(
        detector.detectEmotion('Puriyala da, pointers epdi work aagum?'),
        equals(ConversationalEmotion.confused),
      );

      // Tanglish bored
      expect(
        detector.detectEmotion('Bore adikuthu enna panlam?'),
        equals(ConversationalEmotion.bored),
      );

      // Pure Tamil sad
      expect(
        detector.detectEmotion(
          'எனக்கு மிகவும் கஷ்டமாக இருக்கிறது, தேர்வில் தோல்வி.',
        ),
        equals(ConversationalEmotion.sadDisappointed),
      );
    });

    // -------------------------------------------------------------------------
    // Scenario 13: Hindi and Hinglish emotional responses
    // -------------------------------------------------------------------------
    test('13. Hindi and Hinglish emotional cues are accurately detected', () {
      // Hindi sad
      expect(
        detector.detectEmotion('मैं बहुत उदास हूँ, परीक्षा में फेल हो गया।'),
        equals(ConversationalEmotion.sadDisappointed),
      );

      // Hinglish happy
      expect(
        detector.detectEmotion(
          'Bhai project complete ho gaya, bohot khush hoon!',
        ),
        equals(ConversationalEmotion.happyExcited),
      );

      // Hinglish frustrated
      expect(
        detector.detectEmotion(
          'Kuch kaam nahi kar raha, bohot gussa aa raha hai',
        ),
        equals(ConversationalEmotion.frustratedAngry),
      );

      // Hinglish confused
      expect(
        detector.detectEmotion('Bhai pointers samajh nahi aa raha hai'),
        equals(ConversationalEmotion.confused),
      );

      // Hinglish bored
      expect(
        detector.detectEmotion('Bohot bore ho raha hai yaar'),
        equals(ConversationalEmotion.bored),
      );
    });

    // -------------------------------------------------------------------------
    // Scenario 14: Explicit language preference preservation
    // -------------------------------------------------------------------------
    test(
      '14. Explicit language preferences persist across emotional interactions',
      () {
        final history = <ChatMessage>[];

        // Turn 1: Explicit preference instruction
        const turn1 = 'Speak in Tamil from now on.';
        final style1 = languageDetector.detectStyle(
          turn1,
          recentTurns: history,
        );
        expect(style1, equals(ConversationLanguageStyle.tamilScript));
        history.add(
          ChatMessage(
            id: '1',
            text: turn1,
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
        );

        // Turn 2: User expresses emotional disappointment in English
        const turn2 = 'I failed my exam again.';
        final style2 = languageDetector.detectStyle(
          turn2,
          recentTurns: history,
        );
        final emotion2 = detector.detectEmotion(turn2, recentTurns: history);

        // Language style must stay TamilScript despite English emotional text!
        expect(style2, equals(ConversationLanguageStyle.tamilScript));
        expect(emotion2, equals(ConversationalEmotion.sadDisappointed));
      },
    );

    // -------------------------------------------------------------------------
    // Scenario 15: Existing conversation context & ExpressiveSpeechMetadata lifecycle
    // -------------------------------------------------------------------------
    test(
      '15. ExpressiveSpeechMetadata serialization and ChatMessage lifecycle',
      () {
        const metadata = ExpressiveSpeechMetadata(
          emotion: VoiceEmotion.happy,
          style: SpeakingStyle.conversational,
          pace: 1.05,
          pitch: 1.04,
          deliveryNote: 'Tone: cheerful, Emotion: happyExcited',
        );

        final msg = ChatMessage(
          id: 'c1_test_msg',
          text: 'Semma! Romba happy da!',
          speechText: 'செம்ம! ரொம்ப ஹாப்பி டா!',
          detectedLanguage: 'tanglish',
          conversionStatus: 'converted',
          speechMetadata: metadata,
          sender: ChatSender.companion,
          timestamp: DateTime.now(),
        );

        expect(msg.displayText, 'Semma! Romba happy da!');
        expect(msg.effectiveSpeechText, 'செம்ம! ரொம்ப ஹாப்பி டா!');
        expect(msg.speechMetadata?.emotion, VoiceEmotion.happy);
        expect(msg.speechMetadata?.pace, 1.05);

        // JSON roundtrip
        final json = msg.toJson();
        expect(json['speechMetadata'], isNotNull);
        expect(json['speechMetadata']['emotion'], 'happy');
        expect(json['speechMetadata']['pace'], 1.05);

        final restored = ChatMessage.fromJson(json);
        expect(restored.id, msg.id);
        expect(restored.speechMetadata?.emotion, VoiceEmotion.happy);
        expect(restored.speechMetadata?.pace, 1.05);
        expect(restored.speechMetadata?.style, SpeakingStyle.conversational);

        // Verify TtsSynthesisRequest construction with metadata
        const voiceConfig = TtsVoiceConfig(
          voiceId: 'aria_warm',
          voiceName: 'Aria',
          speed: 1.0,
          pitch: 1.0,
        );

        final request = TtsSynthesisRequest(
          text: msg.effectiveSpeechText,
          language: 'ta',
          emotion:
              restored.speechMetadata?.emotion ?? voiceConfig.defaultEmotion,
          style: restored.speechMetadata?.style ?? voiceConfig.defaultStyle,
          speed: voiceConfig.speed * (restored.speechMetadata?.pace ?? 1.0),
          pitch: voiceConfig.pitch * (restored.speechMetadata?.pitch ?? 1.0),
        );

        expect(request.emotion, VoiceEmotion.happy);
        expect(request.speed, 1.05);
        expect(request.pitch, 1.04);
      },
    );
  });
}
