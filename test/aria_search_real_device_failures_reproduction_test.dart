/// Focused test suite capturing the 3 confirmed real-device failures and verifying their fix:
/// Failure A (Historical officeholder: list title date range rejected, no spurious "List" officeholder)
/// Failure B (News: generic portal description rejected, missingNewsEvent/genericNewsDescription)
/// Failure C (Weather: portal without observations marked weak/insufficient by relevance)
/// Failure D (AnswerGuard: non-answer with citation rejected as citationValidButClaimUnsupported)
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:ai_companion/core/search/domain/search_answer_guard.dart';
import 'package:ai_companion/core/search/domain/search_intent.dart';
import 'package:ai_companion/core/search/domain/search_query_planner.dart';
import 'package:ai_companion/core/search/domain/search_relevance.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/domain/structured_fact.dart';
import 'package:ai_companion/core/search/domain/structured_fact_extractor.dart';

void main() {
  group('Real-Device Defect Fix Verification', () {
    test(
      'Fix Failure A: "List of ... (1920-2025)" does NOT extract "List" and rejects multi-decade span',
      () {
        const extractor = StructuredFactExtractor();
        const planner = SearchQueryPlanner();

        final plan = planner.plan(
          query: 'Who was the Chief Minister of Valoria in 1995?',
          intentType: SearchIntentType.politicalPublicOfficial,
        );

        final sources = [
          SearchResult(
            index: 1,
            title: 'List of Chief Ministers of Valoria',
            url:
                'https://en.wikipedia.org/wiki/List_of_Chief_Ministers_of_Valoria',
            snippet:
                'The Chief Minister of Valoria is the head of government of Valoria (1920–2025). The list includes all past ministers.',
          ),
        ];

        final report = extractor.extract(
          query: 'Who was the Chief Minister of Valoria in 1995?',
          queryPlan: plan,
          sources: sources,
        );

        // Verifies the fix: Spurious "List" officeholder with 105-year tenure is REJECTED!
        expect(report.hasDirectlySupportedFact, isFalse);
        expect(report.facts, isEmpty);
        expect(report.overallSufficiency, equals(FactSufficiency.insufficient));
        expect(
          report.diagnosticReason,
          anyOf(
            equals(FactDiagnosticReason.pageRangeMistakenForTenure),
            equals(FactDiagnosticReason.invalidHistoricalRecord),
          ),
        );
      },
    );

    test(
      'Fix Failure B: Generic news portal description is REJECTED as genericNewsDescription',
      () {
        const extractor = StructuredFactExtractor();
        const planner = SearchQueryPlanner();

        final plan = planner.plan(
          query: 'What are the latest three ISRO updates this week?',
          intentType: SearchIntentType.news,
        );

        final sources = [
          SearchResult(
            index: 2,
            title: 'Official ISRO News and Mission Updates',
            url: 'https://www.isro.gov.in/news',
            snippet:
                'Official announcements, operational status logs, and latest news across all ISRO programs.',
          ),
        ];

        final report = extractor.extract(
          query: 'What are the latest three ISRO updates this week?',
          queryPlan: plan,
          sources: sources,
        );

        // Verifies the fix: Generic site description is rejected, requiring concrete news event verbs!
        expect(report.hasDirectlySupportedFact, isFalse);
        expect(report.facts, isEmpty);
        expect(report.overallSufficiency, equals(FactSufficiency.insufficient));
        expect(
          report.diagnosticReason,
          equals(FactDiagnosticReason.genericNewsDescription),
        );
      },
    );

    test(
      'Fix Failure C: Weather portal with 0 observations is marked WEAK by SearchRelevance',
      () {
        const relevance = SearchRelevance();
        const extractor = StructuredFactExtractor();
        const planner = SearchQueryPlanner();

        final plan = planner.plan(
          query: 'Chennai',
          intentType: SearchIntentType.weather,
          resolvedLocation: 'Chennai',
        );

        final sources = [
          SearchResult(
            index: 1,
            title: 'Chennai Weather Forecast and Local Radar',
            url: 'https://weather.example.com/chennai',
            snippet:
                'Provides local and international weather forecast for thousands of locations in Chennai and worldwide.',
          ),
        ];

        // Fact extractor yields 0 facts because there is no temperature or observation:
        final factReport = extractor.extract(
          query: 'weather in Chennai',
          queryPlan: plan,
          sources: sources,
        );
        expect(factReport.facts, isEmpty);
        expect(factReport.hasDirectlySupportedFact, isFalse);
        expect(
          factReport.diagnosticReason,
          equals(FactDiagnosticReason.noLocalizedWeatherData),
        );

        // SearchRelevance now accurately evaluates sufficiency as WEAK due to missing weather data!
        final sufficiency = relevance.evaluateSufficiency(
          'Chennai weather',
          sources,
          queryPlan: plan,
        );
        expect(sufficiency.status, equals(EvidenceSufficiency.weak));
        expect(sufficiency.reason, equals('no_localized_weather_data'));
        expect(sufficiency.needsRecovery, isTrue);
      },
    );

    test(
      'Fix Failure D: AnswerGuard rejects negative non-answer even with citations present',
      () {
        const guard = SearchAnswerGuard();
        final sources = [
          SearchResult(
            index: 2,
            title: 'List of Chief Ministers of Valoria',
            url: 'https://example.com/cm',
            snippet: 'Information on ministers.',
          ),
        ];

        final nonAnswer =
            'Cannot find the specific Chief Minister of Valoria in 1995 [2].';

        final verdict = guard.validateDetailed(
          nonAnswer,
          sources,
          userQuery: 'Who was the Chief Minister of Valoria in 1995?',
        );

        // Verifies the fix: Non-answer is REJECTED despite [2] being present!
        expect(
          verdict.decision,
          equals(SearchValidationDecision.rejectedUnsupportedClaim),
        );
        expect(
          verdict.reason,
          equals(FactDiagnosticReason.citationValidButClaimUnsupported),
        );
        expect(verdict.text, equals(SearchAnswerGuard.unverified));
      },
    );
  });
}
