/// Comprehensive automated test suite for ARIA Search Stage 3:
/// On-Device Diagnostics & Real Gemma Acceptance.
library;

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_companion/core/search/domain/search_answer_guard.dart';
import 'package:ai_companion/core/search/domain/search_diagnostics.dart';
import 'package:ai_companion/core/search/domain/search_intent.dart';
import 'package:ai_companion/core/search/domain/search_state.dart';
import 'package:ai_companion/features/settings/presentation/screens/settings_screen.dart';

void main() {
  group('1. SearchDiagnosticsNotifier Unit Tests', () {
    test('Initializes with empty state and zero count', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final turns = container.read(searchDiagnosticsProvider);
      final notifier = container.read(searchDiagnosticsProvider.notifier);

      expect(turns, isEmpty);
      expect(notifier.turnCount, equals(0));
      expect(notifier.recentTurns, isEmpty);

      final jsonMap = jsonDecode(notifier.exportJson()) as Map<String, dynamic>;
      expect(jsonMap['totalTurns'], equals(0));
      expect(jsonMap['turns'], isEmpty);
      expect(jsonMap['service'], equals('Aria Search Diagnostics'));
    });

    test('Records turns and limits to maxTurns bounded FIFO', () {
      final notifier = SearchDiagnosticsNotifier(maxTurns: 3);

      final turn1 = SearchDiagnosticTurn(
        id: 'turn_1',
        timestamp: DateTime(2026, 11, 20, 10, 0, 0),
        userQuery: 'Query 1',
        detectedLanguage: 'english',
        intentType: SearchIntentType.localKnowledge,
        intentConfidence: 0.95,
        shouldSearch: true,
        finalSearchState: SearchExecutionState.searchCompleted,
        totalPipelineLatencyMs: 120,
      );

      final turn2 = SearchDiagnosticTurn(
        id: 'turn_2',
        timestamp: DateTime(2026, 11, 20, 10, 1, 0),
        userQuery: 'Query 2',
        detectedLanguage: 'english',
        intentType: SearchIntentType.currentInformation,
        intentConfidence: 0.90,
        shouldSearch: true,
        finalSearchState: SearchExecutionState.searchCompleted,
        totalPipelineLatencyMs: 150,
      );

      final turn3 = SearchDiagnosticTurn(
        id: 'turn_3',
        timestamp: DateTime(2026, 11, 20, 10, 2, 0),
        userQuery: 'Query 3',
        detectedLanguage: 'tanglish',
        intentType: SearchIntentType.weather,
        intentConfidence: 0.88,
        shouldSearch: true,
        finalSearchState: SearchExecutionState.searchCompleted,
        totalPipelineLatencyMs: 200,
      );

      final turn4 = SearchDiagnosticTurn(
        id: 'turn_4',
        timestamp: DateTime(2026, 11, 20, 10, 3, 0),
        userQuery: 'Query 4',
        detectedLanguage: 'tamilScript',
        intentType: SearchIntentType.politicalPublicOfficial,
        intentConfidence: 0.99,
        shouldSearch: true,
        finalSearchState: SearchExecutionState.searchCompleted,
        totalPipelineLatencyMs: 250,
      );

      notifier.recordTurn(turn1);
      expect(notifier.turnCount, equals(1));
      expect(notifier.recentTurns.first.id, equals('turn_1'));

      notifier.recordTurn(turn2);
      notifier.recordTurn(turn3);
      expect(notifier.turnCount, equals(3));
      // Newest first
      expect(notifier.recentTurns.map((t) => t.id).toList(), [
        'turn_3',
        'turn_2',
        'turn_1',
      ]);

      // Adding 4th should evict 1st (FIFO)
      notifier.recordTurn(turn4);
      expect(notifier.turnCount, equals(3));
      expect(notifier.recentTurns.map((t) => t.id).toList(), [
        'turn_4',
        'turn_3',
        'turn_2',
      ]);
    });

    test('clear() resets all stored turns', () {
      final notifier = SearchDiagnosticsNotifier();
      notifier.recordTurn(
        SearchDiagnosticTurn(
          id: 'turn_x',
          timestamp: DateTime.now(),
          userQuery: 'Test',
          detectedLanguage: 'english',
          intentType: SearchIntentType.normalConversation,
          intentConfidence: 0.9,
          shouldSearch: false,
          finalSearchState: SearchExecutionState.idle,
          totalPipelineLatencyMs: 50,
        ),
      );
      expect(notifier.turnCount, equals(1));

      notifier.clear();
      expect(notifier.turnCount, equals(0));
      expect(notifier.recentTurns, isEmpty);
    });

    test(
      'exportJson generates valid JSON with both pretty and compact formats',
      () {
        final notifier = SearchDiagnosticsNotifier();
        notifier.recordTurn(
          SearchDiagnosticTurn(
            id: 'turn_cm',
            timestamp: DateTime(2026, 11, 20, 12, 30, 0),
            userQuery: 'Who was CM in 1995?',
            detectedLanguage: 'english',
            intentType: SearchIntentType.politicalPublicOfficial,
            intentConfidence: 0.98,
            shouldSearch: true,
            primaryQuery: 'chief minister of tamil nadu 1995',
            executedQueriesCount: 1,
            searchMobLatencyMs: 85,
            searchMobStatus: 'success',
            searchMobStatusCode: 200,
            searchMobResultsCount: 3,
            sourcePageReaderLatencyMs: 140,
            sourcePagesAttempted: 1,
            sourcePagesEnriched: 1,
            factsExtractedCount: 2,
            factCategories: const ['historicalTenure'],
            hasDirectlySupportedFact: true,
            directGroundedAnswerSnippet:
                'J. Jayalalithaa was the Chief Minister of Tamil Nadu in 1995.',
            sufficiencyStatus: 'sufficient',
            gemmaTtftMs: 320,
            gemmaTotalLatencyMs: 890,
            gemmaTokensGenerated: 45,
            guardDecision: SearchValidationDecision.accepted,
            guardReason: 'Direct factual match with citations [1]',
            wasNormalized: false,
            finalAnswerSnippet:
                'In 1995, J. Jayalalithaa was the Chief Minister of Tamil Nadu [1].',
            finalSearchState: SearchExecutionState.searchCompleted,
            totalPipelineLatencyMs: 1115,
          ),
        );

        final prettyJson = notifier.exportJson(pretty: true);
        final compactJson = notifier.exportJson(pretty: false);

        expect(prettyJson, contains('\n'));
        expect(prettyJson, contains('  "service": "Aria Search Diagnostics"'));

        final parsed = jsonDecode(compactJson) as Map<String, dynamic>;
        expect(parsed['totalTurns'], equals(1));
        final turnMap = (parsed['turns'] as List).first as Map<String, dynamic>;
        expect(turnMap['id'], equals('turn_cm'));
        expect(turnMap['userQuery'], equals('Who was CM in 1995?'));
        expect(turnMap['searchMob']['latencyMs'], equals(85));
        expect(turnMap['sourcePageReader']['pagesEnriched'], equals(1));
        expect(turnMap['structuredFacts']['hasDirectlySupportedFact'], isTrue);
        expect(turnMap['gemma']['ttftMs'], equals(320));
        expect(turnMap['answerGuard']['decision'], equals('accepted'));
      },
    );
  });

  group('2. SearchDiagnosticTurn Pipeline Stage Trace & Redaction', () {
    test('Serializes all 15 pipeline stages completely', () {
      final turn = SearchDiagnosticTurn(
        id: 'trace_15_stage',
        timestamp: DateTime(2026, 11, 20, 14, 0, 0),
        userQuery: 'What is the current temperature in Madurai?',
        detectedLanguage: 'english',
        intentType: SearchIntentType.weather,
        intentConfidence: 0.96,
        shouldSearch: true,
        resolvedLocation: 'Madurai',
        primaryQuery: 'Madurai weather temperature',
        recoveryQueries: const ['Madurai live weather'],
        executedQueriesCount: 2,
        searchMobLatencyMs: 120,
        searchMobStatus: 'success',
        searchMobStatusCode: 200,
        searchMobResultsCount: 4,
        searchMobDidYouMean: null,
        searchMobShowingResultsFor: null,
        sourcePageReaderLatencyMs: 95,
        sourcePagesAttempted: 1,
        sourcePagesEnriched: 1,
        factsExtractedCount: 2,
        factCategories: const ['weatherObservation'],
        hasDirectlySupportedFact: true,
        directGroundedAnswerSnippet: '31°C, sunny in Madurai',
        sufficiencyStatus: 'sufficient',
        sufficiencyReason: 'Direct temperature metric verified',
        evidencePromptChars: 850,
        estimatedEvidenceTokens: 212,
        searchSourcesCount: 2,
        gemmaTtftMs: 290,
        gemmaTotalLatencyMs: 750,
        gemmaTokensGenerated: 35,
        guardDecision: SearchValidationDecision.accepted,
        guardReason: 'Grounded weather report verified',
        wasNormalized: false,
        finalAnswerSnippet:
            'Currently in Madurai it is 31°C and mostly sunny [1].',
        finalSearchState: SearchExecutionState.searchCompleted,
        totalPipelineLatencyMs: 965,
      );

      final json = turn.toJson();

      // Check all 15 stages are represented
      expect(json['id'], equals('trace_15_stage'));
      expect(json['detectedLanguage'], equals('english'));
      expect(json['intent']['type'], equals('weather'));
      expect(json['intent']['resolvedLocation'], equals('Madurai'));
      expect(
        json['queryPlanning']['primaryQuery'],
        equals('Madurai weather temperature'),
      );
      expect(
        json['queryPlanning']['recoveryQueries'],
        contains('Madurai live weather'),
      );
      expect(json['searchMob']['statusCode'], equals(200));
      expect(json['sourcePageReader']['pagesEnriched'], equals(1));
      expect(json['structuredFacts']['count'], equals(2));
      expect(json['evidence']['promptChars'], equals(850));
      expect(json['gemma']['ttftMs'], equals(290));
      expect(json['gemma']['totalLatencyMs'], equals(750));
      expect(json['answerGuard']['decision'], equals('accepted'));
      expect(json['outcome']['searchState'], equals('searchCompleted'));
      expect(json['outcome']['totalLatencyMs'], equals(965));

      // Redaction test: ensure no raw HTML or private memory keys
      final encoded = jsonEncode(json);
      expect(encoded, isNot(contains('<html')));
      expect(encoded, isNot(contains('<script')));
      expect(encoded, isNot(contains('private_key')));
      expect(encoded, isNot(contains('systemPrompt')));
    });

    test('Handles null and missing fields gracefully without throwing', () {
      final minimalTurn = SearchDiagnosticTurn(
        id: 'min_1',
        timestamp: DateTime.now(),
        userQuery: 'Hi',
        detectedLanguage: 'english',
        intentType: SearchIntentType.normalConversation,
        intentConfidence: 0.5,
        shouldSearch: false,
        finalSearchState: SearchExecutionState.idle,
        totalPipelineLatencyMs: 40,
      );

      final json = minimalTurn.toJson();
      expect(json['id'], equals('min_1'));
      expect(json['intent']['shouldSearch'], isFalse);
      expect(json['searchMob']['status'], equals('none'));
      expect(json['outcome']['searchState'], equals('idle'));
      expect(json['answerGuard']['decision'], isNull);
    });
  });

  group('3. SettingsScreen Search Diagnostics UI & Actions', () {
    testWidgets('Renders Diagnostics section and updates turn count badge', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      late WidgetRef capturedRef;

      await tester.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (context, ref, child) {
              capturedRef = ref;
              return const MaterialApp(home: SettingsScreen());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Find the diagnostics section
      expect(find.text('Search Diagnostics & Acceptance'), findsOneWidget);
      expect(
        find.byKey(const Key('diagnostics_turn_count_badge')),
        findsOneWidget,
      );
      expect(find.text('0 turns'), findsOneWidget);

      // Buttons initial state: Copy and View Traces should exist
      expect(find.byKey(const Key('copy_diagnostics_button')), findsOneWidget);
      expect(find.byKey(const Key('view_diagnostics_button')), findsOneWidget);
      // Clear button should not be present when turn count is 0
      expect(find.byKey(const Key('clear_diagnostics_button')), findsNothing);

      // Record a test turn
      capturedRef
          .read(searchDiagnosticsProvider.notifier)
          .recordTurn(
            SearchDiagnosticTurn(
              id: 'test_turn_1',
              timestamp: DateTime.now(),
              userQuery: 'Who was Tamil Nadu CM in 1995?',
              detectedLanguage: 'english',
              intentType: SearchIntentType.politicalPublicOfficial,
              intentConfidence: 0.97,
              shouldSearch: true,
              primaryQuery: 'chief minister of tamil nadu 1995',
              searchMobStatus: 'success',
              searchMobStatusCode: 200,
              searchMobResultsCount: 3,
              factsExtractedCount: 1,
              factCategories: const ['historicalTenure'],
              hasDirectlySupportedFact: true,
              guardDecision: SearchValidationDecision.accepted,
              finalAnswerSnippet: 'J. Jayalalithaa served as CM in 1995.',
              finalSearchState: SearchExecutionState.searchCompleted,
              totalPipelineLatencyMs: 820,
            ),
          );

      await tester.pumpAndSettle();

      // Badge should now be 1 turn
      expect(find.text('1 turn'), findsOneWidget);
      // Clear button should now be visible
      expect(find.byKey(const Key('clear_diagnostics_button')), findsOneWidget);

      // Tap View Traces
      await tester.ensureVisible(
        find.byKey(const Key('view_diagnostics_button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('view_diagnostics_button')));
      await tester.pumpAndSettle();

      // Modal bottom sheet should appear with trace title and details
      expect(find.text('Search Diagnostics Traces (1)'), findsOneWidget);
      expect(
        find.text('Query: "Who was Tamil Nadu CM in 1995?"'),
        findsOneWidget,
      );
      expect(
        find.text('J. Jayalalithaa served as CM in 1995.'),
        findsOneWidget,
      );

      // Close modal
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // Tap Clear button
      await tester.tap(find.byKey(const Key('clear_diagnostics_button')));
      await tester.pumpAndSettle();

      // Badge resets to 0 turns
      expect(find.text('0 turns'), findsOneWidget);
      expect(find.text('Search diagnostics cleared.'), findsOneWidget);
    });
  });

  group('4. Acceptance Test Matrix Simulation (5 Physical Phone Scenarios)', () {
    test(
      'Scenario 1: Historical tenure math ("Who was CM of Tamil Nadu in 1995?")',
      () {
        final notifier = SearchDiagnosticsNotifier();
        notifier.recordTurn(
          SearchDiagnosticTurn(
            id: 'scenario_1_cm_1995',
            timestamp: DateTime.now(),
            userQuery: 'Who was the Chief Minister of Tamil Nadu in 1995?',
            detectedLanguage: 'english',
            intentType: SearchIntentType.politicalPublicOfficial,
            intentConfidence: 0.98,
            shouldSearch: true,
            primaryQuery: 'chief minister of tamil nadu 1995',
            searchMobLatencyMs: 90,
            searchMobStatus: 'success',
            searchMobStatusCode: 200,
            searchMobResultsCount: 3,
            sourcePageReaderLatencyMs: 120,
            sourcePagesAttempted: 1,
            sourcePagesEnriched: 1,
            factsExtractedCount: 2,
            factCategories: const ['historicalTenure'],
            hasDirectlySupportedFact: true,
            directGroundedAnswerSnippet:
                'J. Jayalalithaa served from 1991 to 1996.',
            guardDecision: SearchValidationDecision.accepted,
            guardReason: 'Tenure match confirmed (1991-1996 covers 1995)',
            wasNormalized: false,
            finalAnswerSnippet:
                'In 1995, J. Jayalalithaa was the Chief Minister of Tamil Nadu [1].',
            finalSearchState: SearchExecutionState.searchCompleted,
            totalPipelineLatencyMs: 780,
          ),
        );

        final turn = notifier.recentTurns.first;
        expect(turn.hasDirectlySupportedFact, isTrue);
        expect(turn.guardDecision, equals(SearchValidationDecision.accepted));
        expect(turn.finalAnswerSnippet, contains('J. Jayalalithaa'));
      },
    );

    test(
      'Scenario 2: Weather query without location ("Can tell me the current weather")',
      () {
        final notifier = SearchDiagnosticsNotifier();
        notifier.recordTurn(
          SearchDiagnosticTurn(
            id: 'scenario_2_weather_clarify',
            timestamp: DateTime.now(),
            userQuery: 'Can tell me the current weather',
            detectedLanguage: 'english',
            intentType: SearchIntentType.weather,
            intentConfidence: 0.95,
            shouldSearch: true,
            resolvedLocation: null,
            finalAnswerSnippet:
                'Sure! Which city would you like the weather for?',
            finalSearchState: SearchExecutionState.idle,
            totalPipelineLatencyMs: 15,
          ),
        );

        final turn = notifier.recentTurns.first;
        expect(turn.resolvedLocation, isNull);
        expect(turn.finalSearchState, equals(SearchExecutionState.idle));
        expect(turn.finalAnswerSnippet, contains('Which city'));
      },
    );

    test('Scenario 3: News developments (ISRO / India news)', () {
      final notifier = SearchDiagnosticsNotifier();
      notifier.recordTurn(
        SearchDiagnosticTurn(
          id: 'scenario_3_isro_news',
          timestamp: DateTime.now(),
          userQuery: 'Latest ISRO mission news today',
          detectedLanguage: 'english',
          intentType: SearchIntentType.currentInformation,
          intentConfidence: 0.94,
          shouldSearch: true,
          primaryQuery: 'ISRO mission news latest',
          recoveryQueries: const ['ISRO launch news today'],
          executedQueriesCount: 2,
          searchMobLatencyMs: 140,
          searchMobStatus: 'success',
          searchMobStatusCode: 200,
          searchMobResultsCount: 5,
          factsExtractedCount: 3,
          factCategories: const ['newsDevelopment'],
          hasDirectlySupportedFact: true,
          guardDecision: SearchValidationDecision.accepted,
          guardReason:
              'Grounded news development reported without search promises',
          finalAnswerSnippet:
              'ISRO successfully conducted testing for the Gaganyaan mission [1].',
          finalSearchState: SearchExecutionState.searchCompleted,
          totalPipelineLatencyMs: 890,
        ),
      );

      final turn = notifier.recentTurns.first;
      expect(turn.factCategories, contains('newsDevelopment'));
      expect(turn.guardDecision, equals(SearchValidationDecision.accepted));
      expect(turn.finalAnswerSnippet, isNot(contains('let me check')));
    });

    test('Scenario 4: Current officeholder ("cm of Tamil Nadu")', () {
      final notifier = SearchDiagnosticsNotifier();
      notifier.recordTurn(
        SearchDiagnosticTurn(
          id: 'scenario_4_current_cm',
          timestamp: DateTime.now(),
          userQuery: 'cm of Tamil Nadu',
          detectedLanguage: 'english',
          intentType: SearchIntentType.politicalPublicOfficial,
          intentConfidence: 0.99,
          shouldSearch: true,
          primaryQuery: 'current chief minister of tamil nadu 2026',
          searchMobLatencyMs: 75,
          searchMobStatus: 'success',
          searchMobStatusCode: 200,
          searchMobResultsCount: 3,
          factsExtractedCount: 2,
          factCategories: const ['currentIncumbent'],
          hasDirectlySupportedFact: true,
          directGroundedAnswerSnippet:
              'M. K. Stalin is the current Chief Minister of Tamil Nadu.',
          guardDecision: SearchValidationDecision.accepted,
          finalAnswerSnippet:
              'The current Chief Minister of Tamil Nadu is M. K. Stalin [1].',
          finalSearchState: SearchExecutionState.searchCompleted,
          totalPipelineLatencyMs: 650,
        ),
      );

      final turn = notifier.recentTurns.first;
      expect(turn.factCategories, contains('currentIncumbent'));
      expect(turn.finalAnswerSnippet, contains('M. K. Stalin'));
    });

    test('Scenario 5: Strict On-Device Mode (Web search blocked)', () {
      final notifier = SearchDiagnosticsNotifier();
      notifier.recordTurn(
        SearchDiagnosticTurn(
          id: 'scenario_5_strict_privacy',
          timestamp: DateTime.now(),
          userQuery: 'What is happening in world news right now?',
          detectedLanguage: 'english',
          intentType: SearchIntentType.currentInformation,
          intentConfidence: 0.95,
          shouldSearch: true,
          searchMobStatus: 'blocked',
          finalAnswerSnippet:
              'Web search is blocked by Strict On-Device Only mode, so I can’t verify current information.',
          finalSearchState: SearchExecutionState.blockedByStrictPrivacy,
          totalPipelineLatencyMs: 45,
        ),
      );

      final turn = notifier.recentTurns.first;
      expect(
        turn.finalSearchState,
        equals(SearchExecutionState.blockedByStrictPrivacy),
      );
      expect(turn.searchMobStatus, equals('blocked'));
      expect(turn.finalAnswerSnippet, contains('Strict On-Device Only mode'));
    });
  });
}
