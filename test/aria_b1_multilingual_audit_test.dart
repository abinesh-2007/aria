import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/ai_prompt_manager.dart';
import 'package:ai_companion/core/ai/companion_personality.dart';
import 'package:ai_companion/core/ai/context_budget_manager.dart';
import 'package:ai_companion/core/ai/language_style_detector.dart';
import 'package:ai_companion/core/ai/speech_formatter.dart';
import 'package:ai_companion/shared/models/chat_message.dart';

/// Deterministic tests for Phase B – Prompt B1: Multilingual Intelligence Audit & Improvement.
///
/// Note: These tests deterministically validate language detection, explicit instruction
/// priority, multi-turn continuity, technical-term preservation, SpeechFormatter dual
/// representations, and prompt size bounds. They do NOT invoke live Gemma 4 E2B weights.
void main() {
  const detector = LanguageStyleDetector();
  const formatter = MultilingualSpeechFormatter();
  const promptManager = AiPromptManager();

  group('1. Tamil Script Detection (10 scenarios)', () {
    final tamilInputs = [
      'வணக்கம், எப்படி இருக்க?',
      'எனக்குத் தமிழில் திருக்குறள் சொல்லு.',
      'இன்று வானிலை எப்படி உள்ளது?',
      'நான் Flutter கற்றுக்கொண்டு இருக்கிறேன்.',
      'காலை வணக்கம் ஆரியா!',
      'ஒரு சிறிய தமிழ் கதை சொல்லு.',
      'எனக்கு மிகவும் சோர்வாக இருக்கிறது.',
      'ESP32 பற்றி தமிழில் விளக்கு.',
      'இன்றைய வேலை எல்லாம் முடிந்துவிட்டது.',
      'நன்றி, மிகவும் உதவியாக இருந்தது.',
    ];

    for (var i = 0; i < tamilInputs.length; i++) {
      test('Tamil scenario ${i + 1}: "${tamilInputs[i]}"', () {
        final style = detector.detectStyle(tamilInputs[i]);
        expect(style, ConversationLanguageStyle.tamilScript);

        final formatted = formatter.formatResponse(tamilInputs[i]);
        expect(formatted.displayText, tamilInputs[i]);
      });
    }
  });

  group('2. Tanglish Detection (10 scenarios)', () {
    final tanglishInputs = [
      'Enna panra da?',
      'Innaiku college poitiya?',
      'Naan inga iruken da! Nee enna panra?',
      'Bore adikuthu enna panlam?',
      'Summa iruken machan, coffee kudichiya?',
      'Naan Flutter project complete panniten.',
      'ESP32 code la oru chinna bug irukku da.',
      'Therila pa, konjam explain pannu.',
      'Podhum da, nalla rest edu.',
      'Vanakkam nanba, apram enna vishesham?',
    ];

    for (var i = 0; i < tanglishInputs.length; i++) {
      test('Tanglish scenario ${i + 1}: "${tanglishInputs[i]}"', () {
        final style = detector.detectStyle(tanglishInputs[i]);
        expect(style, ConversationLanguageStyle.tanglish);
      });
    }
  });

  group('3. English Detection (10 scenarios)', () {
    final englishInputs = [
      'Hey! How are you doing today?',
      'Can you explain how pointers work in C?',
      'What are some fun facts about space exploration?',
      'Help me debug this Flutter Riverpod provider.',
      'Good morning! What is on my schedule?',
      'Write a clean Python function to parse JSON.',
      'How does Bluetooth Low Energy work on ESP32?',
      'I am feeling a bit tired after work today.',
      'Summarize the main differences between CPU and GPU.',
      'Thanks for the clear explanation!',
    ];

    for (var i = 0; i < englishInputs.length; i++) {
      test('English scenario ${i + 1}: "${englishInputs[i]}"', () {
        final style = detector.detectStyle(englishInputs[i]);
        expect(style, ConversationLanguageStyle.english);

        final formatted = formatter.formatResponse(englishInputs[i]);
        expect(formatted.speechText, englishInputs[i]);
        expect(formatted.conversionStatus, SpeechConversionStatus.unchanged);
      });
    }
  });

  group('4. Hindi Script Detection (10 scenarios)', () {
    final hindiInputs = [
      'नमस्ते, कैसे हो?',
      'मुझे एक अच्छी कहानी सुनाओ।',
      'आज का दिन कैसा रहा?',
      'Flutter कैसे काम करता है?',
      'मैं आज बहुत थका हुआ हूँ।',
      'ESP32 के बारे में हिंदी में बताओ।',
      'एक छोटा सा चुटकुला सुनाओ।',
      'धन्यवाद, यह बहुत मददगार था।',
      'Python में लिस्ट कैसे बनाते हैं?',
      'शुभ रात्रि, कल बात करते हैं।',
    ];

    for (var i = 0; i < hindiInputs.length; i++) {
      test('Hindi scenario ${i + 1}: "${hindiInputs[i]}"', () {
        final style = detector.detectStyle(hindiInputs[i]);
        expect(style, ConversationLanguageStyle.hindiScript);

        final formatted = formatter.formatResponse(hindiInputs[i]);
        expect(formatted.displayText, hindiInputs[i]);
      });
    }
  });

  group('5. Hinglish Detection (10 scenarios)', () {
    final hinglishInputs = [
      'Kya chal raha hai bhai?',
      'Aaj college gaya tha? Assignment complete kiya?',
      'Mujhe Flutter aur Android ke baare mein batao.',
      'Yaar aaj bahut tired lag raha hoon.',
      'Arre tension mat le, sab theek ho jayega.',
      'Ek startup idea batao na.',
      'ESP32 ka code samjhao please.',
      'Main abhi office se wapas aaya hoon.',
      'Bahut badhiya, shukriya dost!',
      'Kuch naya seekhna hai aaj, kya padhein?',
    ];

    for (var i = 0; i < hinglishInputs.length; i++) {
      test('Hinglish scenario ${i + 1}: "${hinglishInputs[i]}"', () {
        final style = detector.detectStyle(hinglishInputs[i]);
        expect(style, ConversationLanguageStyle.hinglish);

        final formatted = formatter.formatResponse(hinglishInputs[i]);
        expect(formatted.speechText, hinglishInputs[i]);
      });
    }
  });

  group('6. Explicit Language Instructions & Switching (10 scenarios)', () {
    final explicitCases = <(String, ConversationLanguageStyle)>[
      ('Speak in Tamil', ConversationLanguageStyle.tamilScript),
      ('Switch to Tamil please', ConversationLanguageStyle.tamilScript),
      ('Speak in Tanglish', ConversationLanguageStyle.tanglish),
      ('Reply in Romanized Tamil', ConversationLanguageStyle.tanglish),
      ('Reply in English', ConversationLanguageStyle.english),
      ('Switch to English now', ConversationLanguageStyle.english),
      ('Hindi mein baat karo', ConversationLanguageStyle.hindiScript),
      ('Speak Hindi from now on', ConversationLanguageStyle.hindiScript),
      ('Use Hinglish', ConversationLanguageStyle.hinglish),
      ('Answer in Hindi English mix', ConversationLanguageStyle.hinglish),
    ];

    for (var i = 0; i < explicitCases.length; i++) {
      final (input, expected) = explicitCases[i];
      test('Explicit switch ${i + 1}: "$input" -> ${expected.name}', () {
        final style = detector.detectStyle(input);
        expect(style, expected);
      });
    }
  });

  group('7. Continuity, Follow-ups, Tech Terms, SpeechFormatter & Prompt Size', () {
    test(
      'Explicit language preference persists across short technical follow-ups',
      () {
        final history = [
          ChatMessage(
            id: 'u1',
            text: 'Speak in Tanglish',
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
          ChatMessage(
            id: 'a1',
            text: 'Seri da! Tanglish la pesalam.',
            sender: ChatSender.companion,
            timestamp: DateTime.now(),
          ),
        ];

        expect(
          detector.detectStyle('What about ESP32?', recentTurns: history),
          ConversationLanguageStyle.tanglish,
        );
        expect(
          detector.detectStyle('tell', recentTurns: history),
          ConversationLanguageStyle.tanglish,
        );
      },
    );

    test(
      'Speak Tamil -> long English technical question -> Tamil preference remains',
      () {
        final history = [
          ChatMessage(
            id: 'u1',
            text: 'Speak in Tamil.',
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
          ChatMessage(
            id: 'a1',
            text: 'சரி! இனிமேல் தமிழில் பேசலாம்.',
            sender: ChatSender.companion,
            timestamp: DateTime.now(),
          ),
        ];

        expect(
          detector.detectStyle(
            'Can you explain how ESP32 works with Wi-Fi and Bluetooth Low Energy?',
            recentTurns: history,
          ),
          ConversationLanguageStyle.tamilScript,
        );
      },
    );

    test(
      'Speak Tanglish -> long English technical question -> Tanglish preference remains',
      () {
        final history = [
          ChatMessage(
            id: 'u1',
            text: 'Speak in Tanglish',
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
          ChatMessage(
            id: 'a1',
            text: 'Seri da! Tanglish la pesalam.',
            sender: ChatSender.companion,
            timestamp: DateTime.now(),
          ),
        ];

        expect(
          detector.detectStyle(
            'Can you explain how Flutter renders widgets on Android in detail?',
            recentTurns: history,
          ),
          ConversationLanguageStyle.tanglish,
        );
      },
    );

    test(
      'Speak Hindi -> long English technical question -> Hindi preference remains',
      () {
        final history = [
          ChatMessage(
            id: 'u1',
            text: 'Speak in Hindi',
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
          ChatMessage(
            id: 'a1',
            text: 'ठीक है, अब हम हिंदी में बात करेंगे।',
            sender: ChatSender.companion,
            timestamp: DateTime.now(),
          ),
        ];

        expect(
          detector.detectStyle(
            'Can you explain how Python handles memory and garbage collection?',
            recentTurns: history,
          ),
          ConversationLanguageStyle.hindiScript,
        );
      },
    );

    test(
      'Switch to English / Hinglish explicitly overrides prior explicit preference',
      () {
        final historyWithTamil = [
          ChatMessage(
            id: 'u1',
            text: 'Speak in Tamil.',
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
          ChatMessage(
            id: 'u2',
            text: 'Can you explain how ESP32 works?',
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
        ];

        expect(
          detector.detectStyle(
            'Switch to English',
            recentTurns: historyWithTamil,
          ),
          ConversationLanguageStyle.english,
        );

        final historyAfterEnglish = [
          ...historyWithTamil,
          ChatMessage(
            id: 'u3',
            text: 'Switch to English',
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
        ];
        expect(
          detector.detectStyle(
            'Enna panra da?',
            recentTurns: historyAfterEnglish,
          ),
          ConversationLanguageStyle.english,
        );

        expect(
          detector.detectStyle(
            'Switch to Hinglish',
            recentTurns: historyAfterEnglish,
          ),
          ConversationLanguageStyle.hinglish,
        );
      },
    );

    test(
      'Normal automatic language switching still works when no explicit preference exists',
      () {
        final naturalHistory = [
          ChatMessage(
            id: 'u1',
            text: 'Enna panra da?',
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
          ChatMessage(
            id: 'a1',
            text: 'Naan inga iruken da!',
            sender: ChatSender.companion,
            timestamp: DateTime.now(),
          ),
        ];

        expect(
          detector.detectStyle(
            'Can you explain how Flutter renders widgets on Android?',
            recentTurns: naturalHistory,
          ),
          ConversationLanguageStyle.english,
        );
        expect(
          detector.detectStyle(
            'Aaj college gaya tha bhai?',
            recentTurns: naturalHistory,
          ),
          ConversationLanguageStyle.hinglish,
        );
        expect(
          detector.detectStyle(
            'मुझे एक कहानी सुनाओ।',
            recentTurns: naturalHistory,
          ),
          ConversationLanguageStyle.hindiScript,
        );
      },
    );

    test(
      'SpeechFormatter preserves ESP32, Flutter, Android, Python, GitHub in Tanglish',
      () {
        const response =
            'Naan ESP32, Flutter, Android, Python, GitHub ellam check panniten da!';
        final formatted = formatter.formatResponse(response);

        expect(formatted.displayText, response);
        expect(formatted.speechText, contains('ESP32'));
        expect(formatted.speechText, contains('Flutter'));
        expect(formatted.speechText, contains('Android'));
        expect(formatted.speechText, contains('Python'));
        expect(formatted.speechText, contains('GitHub'));
        expect(formatted.speechText, contains('நான்'));
        expect(formatted.speechText, contains('பண்ணிட்டேன்'));
      },
    );

    test(
      'Companion & AI Chat system prompts stay compact and include anti-fabrication rule',
      () {
        const config = PromptConfiguration(
          companionName: 'Aria',
          companionPersonality: CompanionPersonality.cheerful,
          userName: 'Alex',
        );

        final companionPrompt = promptManager.getSystemPrompt(
          mode: AiMode.companion,
          config: config,
          detectedStyle: ConversationLanguageStyle.tanglish,
        );
        final aiChatPrompt = promptManager.getSystemPrompt(
          mode: AiMode.aiChat,
          config: config,
          detectedStyle: ConversationLanguageStyle.english,
        );

        expect(
          companionPrompt,
          contains('never invent fake verses, quotes, or references'),
        );
        expect(companionPrompt, contains('1-2 short sentences'));
        expect(companionPrompt, contains('Explain tech accurately'));
        expect(companionPrompt, contains('Tanglish/Hinglish'));
        expect(
          companionPrompt,
          contains('UART: async serial TX/RX, GND, baud rate'),
        );

        expect(aiChatPrompt, contains('Never invent fake facts'));
        expect(aiChatPrompt, contains('concisely by default'));
        expect(aiChatPrompt, contains('Explain tech accurately'));
        expect(
          aiChatPrompt,
          contains('UART: async serial TX/RX, GND, baud rate'),
        );
        expect(aiChatPrompt, contains('keep English tech terms intact in Tanglish/Hinglish'));
        expect(
          ContextBudgetManager.estimateTokens(companionPrompt),
          lessThan(1700),
        );
        expect(
          ContextBudgetManager.estimateTokens(aiChatPrompt),
          lessThan(950),
        );

        // ignore: avoid_print
        print(
          'B1 Prompt Sizes -> Companion(Tanglish): '
          '${ContextBudgetManager.estimateTokens(companionPrompt)} tokens (${companionPrompt.length} chars), '
          'AIChat(English): ${ContextBudgetManager.estimateTokens(aiChatPrompt)} tokens (${aiChatPrompt.length} chars)',
        );
      },
    );
  });
}
