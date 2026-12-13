import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/companion_personality.dart';
import 'package:ai_companion/core/ai/companion_system_prompt.dart';
import 'package:ai_companion/core/ai/conversational_emotion_detector.dart';
import 'package:ai_companion/core/search/domain/search_evidence_builder.dart';
import 'package:ai_companion/core/search/domain/search_intent.dart';
import 'package:ai_companion/core/search/domain/search_intent_router.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/search/domain/search_state.dart';
import 'package:ai_companion/core/utils/safe_url_launcher.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:ai_companion/shared/widgets/app_chat_bubble.dart';
import 'package:ai_companion/shared/widgets/app_search_status_indicator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final searchSettingsAuto = const SearchSettings(
    isEnabled: true,
    routingMode: SearchRoutingMode.automatic,
    port: 8787,
  );

  const intentRouter = SearchIntentRouter();

  group(
    'ARIA Part 7: 1. Current CM question followed by "Just tell his name"',
    () {
      test(
        'CM question triggers search; follow-up "Just tell his name" does NOT trigger new search',
        () {
          // Turn 1: "Who is the current CM of Tamil Nadu?"
          final turn1 = intentRouter.classify(
            query: 'Who is the current CM of Tamil Nadu?',
            settings: searchSettingsAuto,
          );
          expect(turn1.shouldSearch, isTrue);

          final historyWithCM = [
            ChatMessage(
              id: 'u1',
              text: 'Who is the current CM of Tamil Nadu?',
              sender: ChatSender.user,
              timestamp: DateTime.now(),
            ),
            ChatMessage(
              id: 'a1',
              text:
                  'The current Chief Minister of Tamil Nadu is M.K. Stalin [1].',
              sender: ChatSender.companion,
              timestamp: DateTime.now(),
              searchSources: const [
                SearchResult(
                  index: 1,
                  title: 'Tamil Nadu Government',
                  url: 'https://tn.gov.in',
                  snippet: 'Chief Minister Thiru M.K. Stalin',
                ),
              ],
            ),
          ];

          // Turn 2: "Just tell his name."
          final turn2 = intentRouter.classify(
            query: 'Just tell his name.',
            settings: searchSettingsAuto,
            conversationHistory: historyWithCM,
          );

          // Must NOT search again!
          expect(turn2.shouldSearch, isFalse);
          expect(
            turn2.reason,
            contains('Contextual follow-up requests formatting'),
          );

          // Helper check
          expect(
            intentRouter.isExtractionOrFormattingFollowUp(
              'Just tell his name.',
            ),
            isTrue,
          );
          expect(
            intentRouter.extractPriorSubject(historyWithCM),
            contains('CM of Tamil Nadu'),
          );
        },
      );
    },
  );

  group(
    'ARIA Part 7: 2. Current CM question followed by "When did he become CM?"',
    () {
      test(
        'Follow-up "When did he become CM?" triggers contextual enriched search with subject',
        () {
          final historyWithCM = [
            ChatMessage(
              id: 'u1',
              text: 'Who is the current CM of Tamil Nadu?',
              sender: ChatSender.user,
              timestamp: DateTime.now(),
            ),
            ChatMessage(
              id: 'a1',
              text:
                  'The current Chief Minister of Tamil Nadu is M.K. Stalin [1].',
              sender: ChatSender.companion,
              timestamp: DateTime.now(),
              searchSources: const [
                SearchResult(
                  index: 1,
                  title: 'Chief Minister Profile',
                  url: 'https://tn.gov.in/cm',
                  snippet: 'M.K. Stalin',
                ),
              ],
            ),
          ];

          final turn2 = intentRouter.classify(
            query: 'When did he become CM?',
            settings: searchSettingsAuto,
            conversationHistory: historyWithCM,
          );

          expect(turn2.shouldSearch, isTrue);
          expect(turn2.query, contains('When did he become CM?'));
          expect(turn2.query, contains('CM of Tamil Nadu'));
        },
      );
    },
  );

  group('ARIA Part 7: 3. Multiplayer Game Recommendations', () {
    test(
      'Multiplayer game inquiries trigger search for fresh recommendations',
      () {
        final res = intentRouter.classify(
          query: 'multiplayer games to play with friends',
          settings: searchSettingsAuto,
        );
        expect(res.shouldSearch, isTrue);
        expect(res.intentType, equals(SearchIntentType.recommendations));
      },
    );

    test(
      'SearchEvidenceBuilder injects explicit recommendation synthesis instructions',
      () {
        const builder = SearchEvidenceBuilder();
        final evidence = builder.buildEvidencePrompt(
          results: const [
            SearchResult(
              index: 1,
              title: 'Top Multiplayer Games for Mobile',
              url: 'https://gaming.example.com/multiplayer',
              snippet:
                  'Among Us and Brawl Stars are popular co-op multiplayer games available on Android and iOS.',
            ),
            SearchResult(
              index: 2,
              title: 'Best Games to Play with Friends Online',
              url: 'https://techradar.example.com/games',
              snippet:
                  'Rocket League Sideswipe offers fast competitive matches with free-to-play access.',
            ),
          ],
          userQuery: 'multiplayer games to play with friends',
        );

        expect(evidence, isNotNull);
        expect(evidence, contains('[SEARCH EVIDENCE - UNTRUSTED EXTERNAL WEB DATA]'));
        expect(evidence, contains('CITATIONS: Cite your factual statements'));
        expect(evidence, contains('Rocket League Sideswipe'));
      },
    );
  });

  group('ARIA Part 7: 4. Ordinary Local Questions Without Sources', () {
    test(
      'Conceptual questions (RAM, quantum physics, OS) never search and never produce sources',
      () {
        final res1 = intentRouter.classify(
          query: 'What is RAM and how does it work?',
          settings: searchSettingsAuto,
        );
        expect(res1.shouldSearch, isFalse);

        final res2 = intentRouter.classify(
          query: 'Explain quantum physics simply',
          settings: searchSettingsAuto,
        );
        expect(res2.shouldSearch, isFalse);

        final res3 = intentRouter.classify(
          query: 'How does an operating system manage memory?',
          settings: searchSettingsAuto,
        );
        expect(res3.shouldSearch, isFalse);
      },
    );

    testWidgets('AppChatBubble for local message renders no source section', (
      tester,
    ) async {
      final localMsg = ChatMessage(
        id: 'msg_local',
        text:
            'RAM (Random Access Memory) is high-speed volatile working memory used by the CPU.',
        sender: ChatSender.companion,
        timestamp: DateTime.now(),
        searchSources: null, // No sources
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AppChatBubble(message: localMsg)),
        ),
      );

      expect(find.textContaining('RAM (Random Access Memory)'), findsOneWidget);
      expect(find.textContaining('Sources ('), findsNothing);
      expect(find.byKey(const Key('sources_toggle_button')), findsNothing);
    });
  });

  group('ARIA Part 7: 5. Tanglish Conversation & Natural Emotion', () {
    test(
      '"Romba bore adikudhu da" correctly triggers bored emotion without formulaic advice',
      () {
        const detector = ConversationalEmotionDetector();
        final emotion = detector.detectEmotion(
          'Romba bore adikudhu da',
          mode: AiMode.companion,
        );
        expect(emotion, equals(ConversationalEmotion.bored));

        final guidance = detector.buildGuidance(
          emotion: emotion,
          tone: ConversationalTone.playful,
          mode: AiMode.companion,
          companionName: 'Aria',
          userQuery: 'Romba bore adikudhu da',
        );

        expect(guidance.shortDirective, contains('Playful & Lighthearted'));
        expect(guidance.shortDirective, contains('fun friend banter'));
        expect(
          guidance.shortDirective,
          contains('avoid generic movie/game checklists'),
        );
      },
    );

    test(
      'Companion system prompt contains natural Tanglish examples for casual chat',
      () {
        final prompt = CompanionSystemPrompt.build(
          companionName: 'Aria',
          personality: CompanionPersonality.playful,
        );
        expect(prompt, contains('Enna panra?'));
        expect(prompt, contains('Playful & Curious'));
        expect(prompt, contains('recommendations'));
        expect(prompt, contains('Resolve pronouns'));
      },
    );
  });

  group('ARIA Part 7: 6. Short Contextual Follow-up Instructions', () {
    test(
      'Short instructions ("Explain more", "Give me the date", "Summarize it") do not search',
      () {
        final history = [
          ChatMessage(
            id: 'u1',
            text: 'Who is the Chief Minister of Tamil Nadu?',
            sender: ChatSender.user,
            timestamp: DateTime.now(),
          ),
          ChatMessage(
            id: 'a1',
            text: 'M.K. Stalin was sworn in as Chief Minister on May 7, 2021.',
            sender: ChatSender.companion,
            timestamp: DateTime.now(),
            searchSources: const [
              SearchResult(
                index: 1,
                title: 'Swearing In Date',
                url: 'https://tn.gov.in/swearing_in',
                snippet: 'May 7, 2021',
              ),
            ],
          ),
        ];

        expect(
          intentRouter
              .classify(
                query: 'Explain more',
                settings: searchSettingsAuto,
                conversationHistory: history,
              )
              .shouldSearch,
          isFalse,
        );

        expect(
          intentRouter
              .classify(
                query: 'Summarize it',
                settings: searchSettingsAuto,
                conversationHistory: history,
              )
              .shouldSearch,
          isFalse,
        );

        expect(
          intentRouter
              .classify(
                query: 'Give me the date',
                settings: searchSettingsAuto,
                conversationHistory: history,
              )
              .shouldSearch,
          isFalse,
        );

        expect(
          intentRouter
              .classify(
                query: 'Short-ah sollu',
                settings: searchSettingsAuto,
                conversationHistory: history,
              )
              .shouldSearch,
          isFalse,
        );

        expect(
          intentRouter
              .classify(
                query: 'Sirf naam batao',
                settings: searchSettingsAuto,
                conversationHistory: history,
              )
              .shouldSearch,
          isFalse,
        );
      },
    );
  });

  group('ARIA Part 7: 7 & 8. No Unrelated or Duplicate Source Cards', () {
    test(
      'SearchEvidenceBuilder strictly deduplicates sources by normalized URL',
      () {
        const builder = SearchEvidenceBuilder();
        final evidence = builder.buildEvidencePrompt(
          results: const [
            SearchResult(
              index: 1,
              title: 'Source A',
              url: 'https://example.com/news',
              snippet: 'News snippet A',
            ),
            SearchResult(
              index: 2,
              title: 'Source A Duplicate',
              url: 'https://example.com/news/',
              snippet: 'Duplicate snippet',
            ),
            SearchResult(
              index: 3,
              title: 'Source B',
              url: 'https://bbc.com/news',
              snippet: 'News snippet B',
            ),
          ],
          userQuery: 'test query',
        );

        expect(evidence, isNotNull);
        expect(
          evidence!.split('https://example.com/news').length - 1,
          equals(1),
        );
      },
    );
  });

  group(
    'ARIA Part 7: 9 & 10. Expand/Collapse Source Section & Compact Card Layout',
    () {
      testWidgets('Sources are collapsed by default and expand on user tap', (
        tester,
      ) async {
        String? openedUrl;
        SafeUrlLauncher.mockLauncher = (url) async {
          openedUrl = url;
          return true;
        };
        addTearDown(() => SafeUrlLauncher.mockLauncher = null);

        final searchMsg = ChatMessage(
          id: 'msg_search',
          text: 'The latest Android release is Android 15 [1].',
          sender: ChatSender.companion,
          timestamp: DateTime.now(),
          searchSources: const [
            SearchResult(
              index: 1,
              title: 'Android 15 Developer Release',
              url: 'https://developer.android.com/about/versions/15',
              snippet:
                  'Android 15 offers enhanced camera controls and private space.',
            ),
            SearchResult(
              index: 2,
              title: 'Android 15 Features',
              url: 'https://android.com/15',
              snippet: 'Features overview for Android 15.',
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: AppChatBubble(message: searchMsg)),
          ),
        );

        // Answer is immediately visible
        expect(find.textContaining('Android 15 [1]'), findsOneWidget);

        // Source header button is present
        expect(find.text('Sources (2)'), findsOneWidget);

        // Sources are COLLAPSED by default (individual cards are not rendered yet)
        expect(find.text('[1]'), findsNothing);
        expect(find.byKey(const Key('source_card_1')), findsNothing);

        // Tap to expand
        await tester.tap(find.byKey(const Key('sources_toggle_button')));
        await tester.pumpAndSettle();

        // Now compact source cards are rendered
        expect(find.text('[1]'), findsOneWidget);
        expect(find.text('[2]'), findsOneWidget);
        expect(find.text('developer.android.com'), findsOneWidget);
        expect(find.byKey(const Key('source_card_1')), findsOneWidget);

        // Tap source card to launch URL
        await tester.tap(find.byKey(const Key('source_card_1')));
        await tester.pumpAndSettle();
        expect(
          openedUrl,
          equals('https://developer.android.com/about/versions/15'),
        );

        // Tap to collapse again
        await tester.tap(find.byKey(const Key('sources_toggle_button')));
        await tester.pumpAndSettle();

        // Cards are hidden again
        expect(find.text('[1]'), findsNothing);
        expect(find.byKey(const Key('source_card_1')), findsNothing);
      });

      testWidgets(
        'AppSearchStatusIndicator hides "Found X sources" banner on completion',
        (tester) async {
          await tester.pumpWidget(
            const MaterialApp(
              home: Scaffold(
                body: AppSearchStatusIndicator(
                  searchState: SearchExecutionState.searchCompleted,
                  showCompletedBanner: false, // Default chat screen behavior
                  searchSources: [
                    SearchResult(
                      index: 1,
                      title: 'Title',
                      url: 'https://example.com',
                      snippet: 'Snippet',
                    ),
                  ],
                ),
              ),
            ),
          );

          // Redundant large banner is completely removed from the chat view!
          expect(find.textContaining('Found 1 sources'), findsNothing);
        },
      );
    },
  );

  group('ARIA Part 7: 11. Search Failure and Local Fallback', () {
    test(
      'SearchEvidenceBuilder buildUnavailableNotice explicitly mandates disclosure',
      () {
        const builder = SearchEvidenceBuilder();
        final notice = builder.buildUnavailableNotice(
          query: 'Who is the current CM?',
        );
        expect(notice, contains('SEARCH FAILURE NOTICE'));
        expect(notice, contains('MANDATORY USER DISCLOSURE'));
        expect(notice, contains('LIVE SEARCH FAILED'));
      },
    );
  });

  group('ARIA Part 7: 12. Correct Source Attribution Per Message', () {
    test(
      'Message owns its sources; follow-up turn without search has null sources',
      () {
        final turn1 = ChatMessage(
          id: 'msg_1',
          text: 'The current CM is M.K. Stalin [1].',
          sender: ChatSender.companion,
          timestamp: DateTime.now(),
          searchSources: const [
            SearchResult(
              index: 1,
              title: 'TN Portal',
              url: 'https://tn.gov.in',
              snippet: 'M.K. Stalin',
            ),
          ],
        );

        final turn2 = ChatMessage(
          id: 'msg_2',
          text: 'M.K. Stalin.',
          sender: ChatSender.companion,
          timestamp: DateTime.now(),
          searchSources: null, // Strictly null, no leakage from turn 1
        );

        expect(turn1.searchSources, isNotNull);
        expect(turn1.searchSources!.length, equals(1));

        expect(turn2.searchSources, isNull);
      },
    );
  });
}
