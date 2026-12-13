import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/context_budget_manager.dart';
import 'package:ai_companion/shared/models/chat_message.dart';

void main() {
  group('P2.1 SearchMob cold history cap & recall preservation', () {
    test('searchEvidence != null caps non-recall history to <= 4 messages while preserving evidence', () {
      const budget = ContextBudgetManager();
      final t0 = DateTime(2026, 1, 1, 10, 0);
      final longHistory = <ChatMessage>[
        for (var i = 1; i <= 10; i++) ...[
          ChatMessage(
            id: 'u$i',
            text: 'Chitchat user turn $i about daily routine.',
            sender: ChatSender.user,
            timestamp: t0,
          ),
          ChatMessage(
            id: 'a$i',
            text: 'Chitchat assistant reply $i with friendly banter.',
            sender: ChatSender.companion,
            timestamp: t0,
          ),
        ],
      ];

      const evidence =
          '[SEARCH EVIDENCE - UNTRUSTED EXTERNAL WEB DATA]\n'
          '[1] Title: SpaceX News\nURL: https://example.com/1\nSnippet: Falcon 9 launched today.\n'
          '[END OF SEARCH EVIDENCE]';

      final res = budget.enforceBudget(
        mode: AiMode.companion,
        systemPrompt: 'System prompt.',
        userQuery: 'What is the latest SpaceX news?',
        modeGuidance: '[Guidance]',
        history: longHistory,
        searchEvidence: evidence,
        isRecall: false,
      );

      expect(
        res.selectedHistory.length,
        lessThanOrEqualTo(ContextBudgetManager.defaultSearchHistoryMaxMessages),
      );
      expect(res.selectedHistory.last.text, contains('reply 10'));
      expect(res.finalPromptForEngine, contains('[1] Title: SpaceX News'));
      expect(res.finalPromptForEngine, contains('https://example.com/1'));
    });

    test('non-search cold turn retains up to 12 messages and isRecall retains full budget', () {
      const budget = ContextBudgetManager();
      final t0 = DateTime(2026, 1, 1, 10, 0);
      final longHistory = <ChatMessage>[
        for (var i = 1; i <= 10; i++) ...[
          ChatMessage(
            id: 'u$i',
            text: 'Turn $i question.',
            sender: ChatSender.user,
            timestamp: t0,
          ),
          ChatMessage(
            id: 'a$i',
            text: 'Turn $i answer.',
            sender: ChatSender.companion,
            timestamp: t0,
          ),
        ],
      ];

      final normalCold = budget.enforceBudget(
        mode: AiMode.companion,
        systemPrompt: 'System prompt.',
        userQuery: 'Follow up?',
        modeGuidance: '[Guidance]',
        history: longHistory,
        isRecall: false,
      );
      expect(
        normalCold.selectedHistory.length,
        equals(ContextBudgetManager.defaultColdHistoryMaxMessages),
      );

      final recallCold = budget.enforceBudget(
        mode: AiMode.companion,
        systemPrompt: 'System prompt.',
        userQuery: 'What was my first question?',
        modeGuidance: '[Recall]',
        history: longHistory,
        isRecall: true,
      );
      expect(
        recallCold.selectedHistory.length,
        greaterThan(ContextBudgetManager.defaultColdHistoryMaxMessages),
      );
    });
  });
}
