import 'package:ai_companion/core/search/domain/search_answer_guard.dart';
import 'package:ai_companion/core/search/domain/search_intent.dart';
import 'package:ai_companion/core/search/domain/search_query_planner.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/domain/structured_fact.dart';
import 'package:ai_companion/core/search/domain/structured_fact_extractor.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:ai_companion/shared/widgets/app_chat_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('P9.1 — Semantic Support, Weather Freshness & UI Citation Mapping', () {
    test('SearchAnswerGuard rejects sentence citing an unrelated source', () {
      const guard = SearchAnswerGuard();
      const sources = [
        SearchResult(
          index: 1,
          title: 'Chennai Weather',
          url: 'https://example.org/weather',
          snippet: 'Chennai temperature is 29°C with patchy rain nearby.',
        ),
        SearchResult(
          index: 2,
          title: 'ISRO Launch',
          url: 'https://example.org/isro',
          snippet: 'ISRO launched an earth observation satellite from Sriharikota.',
        ),
      ];
      // Sentence claims gold price while citing [2] (ISRO) -> unsupported!
      final verdict = guard.validateDetailed(
        'Gold price reached 7500 rupees per gram in Mumbai [2].',
        sources,
        userQuery: 'gold price today',
      );
      expect(verdict.isRejected, isTrue);
      expect(verdict.decision, SearchValidationDecision.rejectedUnsupportedClaim);
    });

    test('StructuredFactExtractor prefers explicit temperature over undated menu snippet', () {
      const extractor = StructuredFactExtractor();
      const plan = SearchQueryPlan(
        originalQuery: "What's the weather in Chennai right now?",
        candidates: ['Chennai weather today'],
        isCurrentOfficeholder: false,
        isHistorical: false,
        intentType: SearchIntentType.weather,
        resolvedLocation: 'Chennai',
      );
      final report = extractor.extract(
        query: 'Chennai weather today',
        queryPlan: plan,
        sources: const [
          SearchResult(
            index: 1,
            title: 'Chennai Weather Today | Ease Weather',
            url: 'https://easeweather.com/chennai',
            snippet: 'Chennai weather today: rain radar, hourly wind and UV.',
          ),
          SearchResult(
            index: 2,
            title: 'Chennai Live Temperature',
            url: 'https://temperatures.com/weather/chennai',
            snippet: 'Chennai, India weather now: 84°F (29°C), patchy rain nearby.',
          ),
        ],
      );
      expect(report.overallSufficiency, FactSufficiency.directlySupported);
      expect(report.facts.single.sourceIndex, 2);
      expect(report.facts.single.answerCandidate, contains('84°F'));
    });

    testWidgets('AppChatBubble maps non-contiguous source.index badges & expands clickable sources', (tester) async {
      final msg = ChatMessage(
        id: 'm1',
        text: 'Chennai temperature is 29°C [5].',
        sender: ChatSender.companion,
        timestamp: DateTime(2026, 12, 1, 20, 0),
        searchSources: const [
          SearchResult(
            index: 2,
            title: 'Chennai Forecast',
            url: 'https://example.org/2',
            snippet: 'Hourly forecast.',
          ),
          SearchResult(
            index: 5,
            title: 'Chennai Live Temp',
            url: 'https://example.org/5',
            snippet: '29°C observed.',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppChatBubble(message: msg),
          ),
        ),
      );

      expect(find.text('Sources (2)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('sources_toggle_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('source_card_2')), findsOneWidget);
      expect(find.byKey(const Key('source_card_5')), findsOneWidget);
      expect(find.text('[5]'), findsWidgets);
    });
  });
}
