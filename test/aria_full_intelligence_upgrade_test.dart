import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/app/theme/app_theme.dart';
import 'package:ai_companion/core/ai/ai_chat_system_prompt.dart';
import 'package:ai_companion/core/ai/companion_personality.dart';
import 'package:ai_companion/core/ai/companion_system_prompt.dart';
import 'package:ai_companion/core/search/data/search_mob_client.dart';
import 'package:ai_companion/core/search/domain/search_evidence_builder.dart';
import 'package:ai_companion/core/search/domain/search_intent.dart';
import 'package:ai_companion/core/search/domain/search_intent_router.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:ai_companion/shared/widgets/app_chat_bubble.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SearchIntentRouter router;
  const settingsAuto = SearchSettings(
    isEnabled: true,
    routingMode: SearchRoutingMode.automatic,
  );

  setUp(() {
    router = const SearchIntentRouter();
  });

  group('ARIA Upgrade: 13 Search Intent Categories', () {
    test(
      '1. localKnowledge: Conceptual queries remain offline without search',
      () {
        final res = router.classify(
          query: 'What is the difference between RAM and ROM?',
          settings: settingsAuto,
        );
        expect(res.shouldSearch, isFalse);
        expect(res.intentType, equals(SearchIntentType.localKnowledge));
      },
    );

    test(
      '2. currentInformation: Real-time public facts trigger web search',
      () {
        final res = router.classify(
          query: 'Who is the current Prime Minister of the UK?',
          settings: settingsAuto,
        );
        expect(res.shouldSearch, isTrue);
        expect(
          res.intentType == SearchIntentType.currentInformation ||
              res.intentType == SearchIntentType.politicalPublicOfficial,
          isTrue,
        );
      },
    );

    test('3. news: Latest breaking news triggers web search', () {
      final res = router.classify(
        query: 'Latest tech news today',
        settings: settingsAuto,
      );
      expect(res.shouldSearch, isTrue);
      expect(
        res.intentType == SearchIntentType.news ||
            res.intentType == SearchIntentType.currentNews,
        isTrue,
      );
    });

    test('4. weather: Weather forecasts trigger web search', () {
      final res = router.classify(
        query: 'What is the weather in Chennai tomorrow?',
        settings: settingsAuto,
      );
      expect(res.shouldSearch, isTrue);
      expect(res.intentType, equals(SearchIntentType.weather));
    });

    test('5. sports: Live scores and standings trigger web search', () {
      final res = router.classify(
        query: 'IPL points table 2026',
        settings: settingsAuto,
      );
      expect(res.shouldSearch, isTrue);
      expect(res.intentType, equals(SearchIntentType.sports));
    });

    test(
      '6. pricesAndMarkets: Currency, stocks, and crypto trigger web search',
      () {
        final res = router.classify(
          query: 'Current Bitcoin price in USD',
          settings: settingsAuto,
        );
        expect(res.shouldSearch, isTrue);
        expect(
          res.intentType == SearchIntentType.pricesAndMarkets ||
              res.intentType == SearchIntentType.priceMarket,
          isTrue,
        );
      },
    );

    test(
      '7. recommendations: Multiplayer games or media inquiries trigger web search',
      () {
        final res = router.classify(
          query: 'top multiplayer games to play with friends',
          settings: settingsAuto,
        );
        expect(res.shouldSearch, isTrue);
        expect(res.intentType, equals(SearchIntentType.recommendations));
      },
    );

    test(
      '8. productAndServiceResearch: Product comparisons trigger web search',
      () {
        final res = router.classify(
          query: 'best noise cancelling headphones review 2026',
          settings: settingsAuto,
        );
        expect(res.shouldSearch, isTrue);
        expect(
          res.intentType,
          equals(SearchIntentType.productAndServiceResearch),
        );
      },
    );

    test(
      '9. navigationAndLinkRequest: Direct GitHub or official link requests trigger search',
      () {
        final res = router.classify(
          query: 'give me the SearchMob GitHub link',
          settings: settingsAuto,
        );
        expect(res.shouldSearch, isTrue);
        expect(
          res.intentType,
          equals(SearchIntentType.navigationAndLinkRequest),
        );
      },
    );

    test(
      '10. contextualFollowUp: Pronoun follow-ups resolve against prior search context',
      () {
        final history = [
          ChatMessage(
            id: 'u1',
            text: 'Who is the Chief Minister of Tamil Nadu?',
            sender: ChatSender.user,
            timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
          ),
          ChatMessage(
            id: 'a1',
            text: 'The current Chief Minister of Tamil Nadu is M.K. Stalin.',
            sender: ChatSender.companion,
            timestamp: DateTime.now().subtract(const Duration(minutes: 1)),
            searchSources: const [
              SearchResult(
                index: 1,
                title: 'Tamil Nadu CM Profile',
                url: 'https://tn.gov.in/cm',
                snippet: 'M.K. Stalin',
              ),
            ],
          ),
        ];

        final res = router.classify(
          query: 'When did he become CM?',
          settings: settingsAuto,
          conversationHistory: history,
        );
        expect(res.shouldSearch, isTrue);
        expect(res.intentType, equals(SearchIntentType.contextualFollowUp));
        expect(res.query, contains('When did he become CM?'));
        expect(res.query, contains('Chief Minister of Tamil Nadu'));
      },
    );

    test(
      '11. explicitSearchRequest: "yeah search for that" retries previous failed search',
      () {
        final history = [
          ChatMessage(
            id: 'u1',
            text: 'Who is the Chief Minister of Tamil Nadu?',
            sender: ChatSender.user,
            timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
          ),
          ChatMessage(
            id: 'a1',
            text:
                'Live search is unavailable right now. Using offline knowledge.',
            sender: ChatSender.companion,
            timestamp: DateTime.now().subtract(const Duration(minutes: 1)),
          ),
        ];

        final res = router.classify(
          query: 'yeah search for that',
          settings: settingsAuto,
          conversationHistory: history,
        );
        expect(res.shouldSearch, isTrue);
        expect(res.intentType, equals(SearchIntentType.explicitSearchRequest));
        expect(res.isManualOverride, isTrue);
        expect(res.query, contains('Chief Minister of Tamil Nadu'));
      },
    );

    test(
      '12. normalConversation: Casual friendly greetings remain offline',
      () {
        final res = router.classify(
          query: 'Good morning Aria! How are you doing today?',
          settings: settingsAuto,
        );
        expect(res.shouldSearch, isFalse);
        expect(res.intentType, equals(SearchIntentType.normalConversation));
      },
    );

    test(
      '13. ambiguousIntent: Short ambiguous words default safely to offline local AI',
      () {
        final res = router.classify(query: 'maybe', settings: settingsAuto);
        expect(res.shouldSearch, isFalse);
        expect(res.intentType, equals(SearchIntentType.ambiguousIntent));
      },
    );
  });

  group('ARIA Upgrade: Multi-Turn Conversation Entity Tracking', () {
    test(
      'Turn 1 (Search) -> Turn 2 (Extract Name) -> Turn 3 (When did he become CM?)',
      () {
        final turn1User = ChatMessage(
          id: 'u1',
          text: 'Who is the Chief Minister of Tamil Nadu?',
          sender: ChatSender.user,
          timestamp: DateTime.now().subtract(const Duration(minutes: 3)),
        );
        final turn1Bot = ChatMessage(
          id: 'a1',
          text:
              'The current Chief Minister of Tamil Nadu is M.K. Stalin, sworn in on May 7, 2021.',
          sender: ChatSender.companion,
          timestamp: DateTime.now().subtract(
            const Duration(minutes: 2, seconds: 50),
          ),
          searchSources: const [
            SearchResult(
              index: 1,
              title: 'Tamil Nadu Government',
              url: 'https://tn.gov.in/cm',
              snippet: 'M.K. Stalin is the Chief Minister',
            ),
          ],
        );

        // Turn 2: User says "Just tell his name."
        final turn2Res = router.classify(
          query: 'Just tell his name.',
          settings: settingsAuto,
          conversationHistory: [turn1User, turn1Bot],
        );
        // Turn 2 is an extraction follow-up: must NOT search!
        expect(turn2Res.shouldSearch, isFalse);

        final turn2User = ChatMessage(
          id: 'u2',
          text: 'Just tell his name.',
          sender: ChatSender.user,
          timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
        );
        final turn2Bot = ChatMessage(
          id: 'a2',
          text: 'M.K. Stalin.',
          sender: ChatSender.companion,
          timestamp: DateTime.now().subtract(
            const Duration(minutes: 1, seconds: 50),
          ),
        );

        // Turn 3: User says "When did he become CM?"
        final turn3Res = router.classify(
          query: 'When did he become CM?',
          settings: settingsAuto,
          conversationHistory: [turn1User, turn1Bot, turn2User, turn2Bot],
        );
        // Turn 3 must trace back across Turn 2 to Turn 1, find CM of Tamil Nadu, and trigger search
        expect(turn3Res.shouldSearch, isTrue);
        expect(turn3Res.query, contains('When did he become CM?'));
        expect(turn3Res.query, contains('Chief Minister of Tamil Nadu'));
      },
    );
  });

  group('ARIA Upgrade: Prefix Elimination & Response Quality', () {
    test(
      'Companion system prompt forbids response prefixes and contains no "Aria:" examples',
      () {
        final prompt = CompanionSystemPrompt.build(
          companionName: 'Aria',
          personality: CompanionPersonality.cheerful,
        );
        expect(prompt, contains('NEVER prefix replies'));
        expect(prompt, contains('NEVER prefix replies with "Aria:"'));
        expect(prompt, isNot(contains('"Aria: ')));
      },
    );

    test(
      'AI Chat system prompt forbids response prefixes and does not mention Aria',
      () {
        final prompt = AiChatSystemPrompt.build();
        expect(prompt, contains('NEVER prefix replies'));
        expect(prompt, isNot(contains('Aria')));
      },
    );

    testWidgets(
      'AppChatBubble strips leading "Aria:" or companion name prefix from display',
      (tester) async {
        final msgWithPrefix = ChatMessage(
          id: 'm1',
          text: 'Aria: Naan un kooda pesitu iruken da!',
          sender: ChatSender.companion,
          timestamp: DateTime.now(),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: AppChatBubble(
                message: msgWithPrefix,
                companionName: 'Aria',
              ),
            ),
          ),
        );

        // The body text must not display "Aria: "
        expect(find.text('Naan un kooda pesitu iruken da!'), findsOneWidget);
        expect(
          find.text('Aria: Naan un kooda pesitu iruken da!'),
          findsNothing,
        );
      },
    );
  });

  group('ARIA Upgrade: Chat UI Typography, Spacing & Source Tray', () {
    test('AppTheme defines clean 15sp bodyMedium with 1.45 line height', () {
      expect(AppTheme.lightTheme.textTheme.bodyMedium?.fontSize, equals(15));
      expect(AppTheme.lightTheme.textTheme.bodyMedium?.height, equals(1.45));
      expect(AppTheme.darkTheme.textTheme.bodyMedium?.fontSize, equals(15));
      expect(AppTheme.darkTheme.textTheme.bodyMedium?.height, equals(1.45));
    });

    testWidgets('Sources tray is collapsed by default and expands on tap', (
      tester,
    ) async {
      final msgWithSources = ChatMessage(
        id: 'm_sources',
        text: 'Here is the verified information [1].',
        sender: ChatSender.companion,
        timestamp: DateTime.now(),
        searchSources: const [
          SearchResult(
            index: 1,
            title: 'Official Documentation',
            url: 'https://github.com/sample/repo',
            snippet: 'SearchMob local search engine documentation',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: AppChatBubble(message: msgWithSources, companionName: 'Aria'),
          ),
        ),
      );

      // Toggle button is visible
      expect(find.byKey(const Key('sources_toggle_button')), findsOneWidget);
      expect(find.text('Sources (1)'), findsOneWidget);

      // Detail card is collapsed by default
      expect(find.byKey(const Key('source_card_1')), findsNothing);

      // Tap to expand
      await tester.tap(find.byKey(const Key('sources_toggle_button')));
      await tester.pumpAndSettle();

      // Detail card is now visible
      expect(find.byKey(const Key('source_card_1')), findsOneWidget);
      expect(find.text('Official Documentation'), findsOneWidget);
    });
  });

  group('ARIA Upgrade: Bounded Mobile Network Timeouts & Client Safety', () {
    test('SearchMobClient defines bounded mobile timeouts', () {
      expect(SearchMobClient.connectionTimeout.inMilliseconds, equals(2500));
      expect(SearchMobClient.readTimeout.inMilliseconds, equals(5000));
      expect(SearchMobClient.overallDeadline.inMilliseconds, equals(8000));
    });
  });

  group('ARIA Upgrade: SearchEvidenceBuilder & Recommendation Directives', () {
    test(
      'Evidence builder includes direct links and strict citation rules',
      () {
        final evidence = const SearchEvidenceBuilder().buildEvidencePrompt(
          userQuery: 'give me SearchMob GitHub link',
          results: const [
            SearchResult(
              index: 1,
              title: 'SearchMob Repository',
              url: 'https://github.com/example/searchmob',
              snippet: 'Local search engine for Android',
            ),
          ],
        );

        expect(evidence, contains('--- EVIDENCE SOURCES ---'));
        expect(evidence, contains('CITATIONS: Cite your factual statements'));
        expect(evidence, contains('https://github.com/example/searchmob'));
      },
    );
  });
}
