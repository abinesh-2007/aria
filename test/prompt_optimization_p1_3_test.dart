import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/ai_prompt_manager.dart';
import 'package:ai_companion/core/ai/companion_personality.dart';
import 'package:ai_companion/core/ai/context_budget_manager.dart';
import 'package:ai_companion/core/ai/conversational_emotion_detector.dart';
import 'package:ai_companion/core/ai/language_style_detector.dart';
import 'package:ai_companion/shared/models/chat_message.dart';

void main() {
  const promptManager = AiPromptManager();
  const languageDetector = LanguageStyleDetector();
  const emotionDetector = ConversationalEmotionDetector();
  const budgetManager = ContextBudgetManager();

  ({
    String systemPrompt,
    String combinedGuidance,
    String fullPrompt,
    ConversationLanguageStyle style,
    ConversationalGuidance emotionGuidance,
  })
  buildScenario({
    required AiMode mode,
    required String userText,
    List<ChatMessage> history = const [],
    CompanionPersonality personality = CompanionPersonality.cheerful,
  }) {
    final style = languageDetector.detectStyle(userText, recentTurns: history);
    final langGuidance = languageDetector.getGuidance(
      style: style,
      mode: mode,
      companionName: 'Aria',
      userName: 'Alex',
    );
    final emotion = emotionDetector.detectEmotion(
      userText,
      recentTurns: history,
      mode: mode,
    );
    final intent = emotionDetector.detectIntent(userText, recentTurns: history);
    final tone = emotionDetector.resolveAdaptiveTone(
      emotion: emotion,
      mode: mode,
      presetPersonality: personality,
      intent: intent,
    );
    final emotionGuidance = emotionDetector.buildGuidance(
      emotion: emotion,
      tone: tone,
      mode: mode,
      companionName: 'Aria',
      userQuery: userText,
      recentTurns: history,
      presetPersonality: personality,
    );
    final systemPrompt = promptManager.getSystemPrompt(
      mode: mode,
      config: PromptConfiguration(
        companionName: 'Aria',
        companionPersonality: personality,
        userName: 'Alex',
      ),
      detectedStyle: style,
    );
    final combinedGuidance =
        '[Language: ${langGuidance.shortDirective}]\n'
        '${emotionGuidance.shortDirective}\n'
        '[Repetition Guard: Do NOT repeat previous responses verbatim.]';
    final budget = budgetManager.enforceBudget(
      mode: mode,
      systemPrompt: systemPrompt,
      userQuery: userText,
      modeGuidance: combinedGuidance,
      history: history,
    );
    return (
      systemPrompt: systemPrompt,
      combinedGuidance: combinedGuidance,
      fullPrompt: '${budget.finalSystemPrompt}\n\n${budget.finalPromptForEngine}',
      style: style,
      emotionGuidance: emotionGuidance,
    );
  }

  group('P1.3 prompt & personality optimization', () {
    test('1. Normal English conversation preserves warmth and conciseness', () {
      final res = buildScenario(
        mode: AiMode.companion,
        userText: 'Hey Aria, how is your day going?',
      );
      expect(res.style, ConversationLanguageStyle.english);
      expect(res.systemPrompt, contains('MANDATORY OUTPUT LANGUAGE: ENGLISH'));
      expect(res.systemPrompt, contains('Aria'));
      expect(res.systemPrompt, contains('NEVER prefix replies'));
      expect(res.combinedGuidance, contains('English'));
      debugPrint(
        '[P1.3] English Companion: sys=${res.systemPrompt.length}c, '
        'guid=${res.combinedGuidance.length}c, total=${res.fullPrompt.length}c, '
        'estTokens=${ContextBudgetManager.estimateTokens(res.fullPrompt)}',
      );
    });

    test('2. Tamil script conversation preserves script rules & directness', () {
      final res = buildScenario(
        mode: AiMode.companion,
        userText: 'எனக்கு ஒரு திருக்குறள் சொல்லு',
      );
      expect(res.style, ConversationLanguageStyle.tamilScript);
      expect(res.systemPrompt, contains('TAMIL SCRIPT'));
      expect(res.systemPrompt, contains('Thirukkural'));
      expect(res.combinedGuidance, contains('Tamil script'));
      debugPrint(
        '[P1.3] Tamil Companion: sys=${res.systemPrompt.length}c, '
        'guid=${res.combinedGuidance.length}c, total=${res.fullPrompt.length}c, '
        'estTokens=${ContextBudgetManager.estimateTokens(res.fullPrompt)}',
      );
    });

    test('3. Tanglish conversation preserves friend particles & examples', () {
      final res = buildScenario(
        mode: AiMode.companion,
        userText: 'Enna panra machan? Romba bore adikudhu da',
      );
      expect(res.style, ConversationLanguageStyle.tanglish);
      expect(res.systemPrompt, contains('TANGLISH'));
      expect(res.systemPrompt, contains('machan'));
      expect(res.systemPrompt, contains('Enna panra?'));
      expect(res.emotionGuidance.emotion, ConversationalEmotion.bored);
      debugPrint(
        '[P1.3] Tanglish Companion: sys=${res.systemPrompt.length}c, '
        'guid=${res.combinedGuidance.length}c, total=${res.fullPrompt.length}c, '
        'estTokens=${ContextBudgetManager.estimateTokens(res.fullPrompt)}',
      );
    });

    test('4. Hindi and Hinglish conversations preserve script isolation', () {
      final hindi = buildScenario(
        mode: AiMode.companion,
        userText: 'आज मेरा दिन बहुत अच्छा था',
      );
      final hinglish = buildScenario(
        mode: AiMode.companion,
        userText: 'Arre bhai aaj bahut kaam tha yaar',
      );
      expect(hindi.style, ConversationLanguageStyle.hindiScript);
      expect(hindi.systemPrompt, contains('HINDI SCRIPT'));
      expect(hinglish.style, ConversationLanguageStyle.hinglish);
      expect(hinglish.systemPrompt, contains('HINGLISH'));
      debugPrint(
        '[P1.3] Hindi Companion: sys=${hindi.systemPrompt.length}c, '
        'guid=${hindi.combinedGuidance.length}c, total=${hindi.fullPrompt.length}c, '
        'estTokens=${ContextBudgetManager.estimateTokens(hindi.fullPrompt)}',
      );
      debugPrint(
        '[P1.3] Hinglish Companion: sys=${hinglish.systemPrompt.length}c, '
        'guid=${hinglish.combinedGuidance.length}c, total=${hinglish.fullPrompt.length}c, '
        'estTokens=${ContextBudgetManager.estimateTokens(hinglish.fullPrompt)}',
      );
    });

    test('5. Mixed-language switching adapts per turn cleanly', () {
      final t0 = DateTime(2026, 1, 1, 10, 0);
      final history = [
        ChatMessage(
          id: '1',
          text: 'Hey Aria, good morning!',
          sender: ChatSender.user,
          timestamp: t0,
        ),
        ChatMessage(
          id: '2',
          text: 'Good morning Alex! What is up?',
          sender: ChatSender.companion,
          timestamp: t0,
        ),
      ];
      final switched = buildScenario(
        mode: AiMode.companion,
        userText: 'Seri da, innaiku konjam tired ah iruku',
        history: history,
      );
      expect(switched.style, ConversationLanguageStyle.tanglish);
      expect(switched.systemPrompt, contains('TANGLISH'));
      expect(switched.fullPrompt, contains('Good morning Alex!'));
    });

    test('6. Sad or emotionally sensitive messages preserve empathy without toxic positivity', () {
      final res = buildScenario(
        mode: AiMode.companion,
        userText: 'I failed my interview today and feel really down.',
      );
      expect(
        res.emotionGuidance.emotion,
        ConversationalEmotion.sadDisappointed,
      );
      expect(res.emotionGuidance.shortDirective, contains('Caring & Empathetic'));
      expect(res.emotionGuidance.shortDirective, contains('without toxic positivity'));
      expect(res.systemPrompt, contains('comfort gently'));
    });

    test('7. Frustrated or angry messages preserve calm validation without breathing drills', () {
      final res = buildScenario(
        mode: AiMode.companion,
        userText: 'This build keeps crashing again and I am so frustrated!',
      );
      expect(
        res.emotionGuidance.emotion,
        ConversationalEmotion.frustratedAngry,
      );
      expect(res.emotionGuidance.shortDirective, contains('Calm & Supportive'));
      expect(
        res.emotionGuidance.shortDirective,
        contains('breathing advice'),
      );
    });

    test('8. Casual friendly conversation keeps playful tone & no forced length bloat', () {
      final res = buildScenario(
        mode: AiMode.companion,
        userText: 'Tell me a joke!',
        personality: CompanionPersonality.playful,
      );
      expect(res.emotionGuidance.intent, ConversationalIntent.humorJoke);
      expect(res.emotionGuidance.shortDirective, contains('Playful & Witty'));
      expect(res.systemPrompt, contains('Playful & Curious'));
    });

    test('9. Technical explanations preserve accuracy in Companion and AI Chat', () {
      final aiChat = buildScenario(
        mode: AiMode.aiChat,
        userText: 'Explain UART serial communication and baud rate in detail.',
      );
      final companion = buildScenario(
        mode: AiMode.companion,
        userText: 'Explain UART serial communication in detail.',
      );
      expect(aiChat.systemPrompt, isNot(contains('AI buddy')));
      expect(aiChat.systemPrompt, contains('UART'));
      expect(
        aiChat.emotionGuidance.intent,
        ConversationalIntent.seekingDeepTechnical,
      );
      expect(
        companion.emotionGuidance.intent,
        ConversationalIntent.seekingDeepTechnical,
      );
      debugPrint(
        '[P1.3] AI Chat Technical: sys=${aiChat.systemPrompt.length}c, '
        'guid=${aiChat.combinedGuidance.length}c, total=${aiChat.fullPrompt.length}c, '
        'estTokens=${ContextBudgetManager.estimateTokens(aiChat.fullPrompt)}',
      );
    });

    test('10. Conversation recall and follow-up questions preserve numbered history recall', () {
      final t0 = DateTime(2026, 1, 1, 10, 0);
      final history = [
        ChatMessage(
          id: '1',
          text: 'What is the capital of Tamil Nadu?',
          sender: ChatSender.user,
          timestamp: t0,
        ),
        ChatMessage(
          id: '2',
          text: 'Chennai is the capital of Tamil Nadu.',
          sender: ChatSender.companion,
          timestamp: t0,
        ),
      ];
      final recall = buildScenario(
        mode: AiMode.companion,
        userText: 'What was my first question?',
        history: history,
      );
      expect(
        recall.emotionGuidance.intent,
        ConversationalIntent.conversationRecall,
      );
      expect(recall.emotionGuidance.shortDirective, contains('Recall Directive'));
      expect(recall.emotionGuidance.shortDirective, contains('numbered turns'));
      expect(recall.fullPrompt, contains('Turn 1 (User): What is the capital of Tamil Nadu?'));

      final followUp = buildScenario(
        mode: AiMode.companion,
        userText: 'Why?',
        history: history,
      );
      expect(followUp.emotionGuidance.shortDirective, contains('Follow-up'));
    });
  });
}
