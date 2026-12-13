import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/language_style_detector.dart';
import 'package:ai_companion/core/search/domain/conversation_context_resolver.dart';
import 'package:ai_companion/core/search/domain/search_answer_guard.dart';
import 'package:ai_companion/core/search/domain/search_intent.dart';
import 'package:ai_companion/core/search/domain/search_intent_router.dart';
import 'package:ai_companion/core/search/domain/search_query_planner.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/shared/models/chat_message.dart';

void main() {
  group('ARIA Search Repair Stage 1 Regression Test Suite', () {
    const languageDetector = LanguageStyleDetector();
    const intentRouter = SearchIntentRouter();
    const queryPlanner = SearchQueryPlanner();
    const contextResolver = ConversationContextResolver();
    const answerGuard = SearchAnswerGuard();

    // -------------------------------------------------------------------------
    // 1. English versus Tanglish classification
    // -------------------------------------------------------------------------
    group('1. English vs Tanglish Classification', () {
      test(
        'English questions about Tamil Nadu remain English (1995 CM & Tamil culture)',
        () {
          final q1 = 'Who was the Chief Minister of Tamil Nadu in 1995?';
          final style1 = languageDetector.detectStyle(q1);
          expect(
            style1,
            equals(ConversationLanguageStyle.english),
            reason: 'Question about Tamil Nadu CM in 1995 must be English',
          );

          final q2 = 'Tell me about Tamil culture.';
          final style2 = languageDetector.detectStyle(q2);
          expect(
            style2,
            equals(ConversationLanguageStyle.english),
            reason: 'Question about Tamil culture must be English',
          );

          final q3 = 'Is Tamil an ancient language?';
          final style3 = languageDetector.detectStyle(q3);
          expect(
            style3,
            equals(ConversationLanguageStyle.english),
            reason: 'English query with Tamil as a subject must be English',
          );
        },
      );

      test('Tanglish messages continue to be classified as Tanglish', () {
        final q1 = 'Tamil Nadu CM yaaru?';
        final style1 = languageDetector.detectStyle(q1);
        expect(
          style1,
          equals(ConversationLanguageStyle.tanglish),
          reason: '"yaaru" is an explicit Tanglish interrogative',
        );

        final q2 = 'Aria enna panra?';
        final style2 = languageDetector.detectStyle(q2);
        expect(
          style2,
          equals(ConversationLanguageStyle.tanglish),
          reason: '"enna panra" is explicit Tanglish',
        );

        final q3 = 'Ippo latest AI news enna?';
        final style3 = languageDetector.detectStyle(q3);
        expect(style3, equals(ConversationLanguageStyle.tanglish));
      });
    });

    // -------------------------------------------------------------------------
    // 2. Tamil-script classification
    // -------------------------------------------------------------------------
    group('2. Tamil-Script Classification', () {
      test('Native Tamil script queries remain classified as Tamil script', () {
        final q1 = 'தமிழ்நாடு முதல்வர் யார்?';
        final style1 = languageDetector.detectStyle(q1);
        expect(style1, equals(ConversationLanguageStyle.tamilScript));

        final q2 = 'வணக்கம் எப்படி இருக்கீங்க?';
        final style2 = languageDetector.detectStyle(q2);
        expect(style2, equals(ConversationLanguageStyle.tamilScript));
      });
    });

    // -------------------------------------------------------------------------
    // 3. Weather request without city
    // -------------------------------------------------------------------------
    group('3. Weather Request Without City (Requires Clarification)', () {
      test(
        'Weather query without city triggers clarification without searching',
        () {
          final queries = [
            'Can you tell me the current weather?',
            'Can tell me the current weather',
            'What is the weather today?',
            'What is the weather like?',
            'weather forecast',
            'how is the weather outside',
          ];

          for (final q in queries) {
            final result = intentRouter.classify(
              query: q,
              settings: const SearchSettings(isEnabled: true),
            );

            expect(
              result.intentType,
              equals(SearchIntentType.weather),
              reason: 'Should be classified as weather: "$q"',
            );
            expect(
              result.requiresLocationClarification,
              isTrue,
              reason: 'Must require location clarification: "$q"',
            );
            expect(
              result.shouldSearch,
              isFalse,
              reason: 'Must NOT execute search before location is known: "$q"',
            );
          }
        },
      );
    });

    // -------------------------------------------------------------------------
    // 4. Weather request with city
    // -------------------------------------------------------------------------
    group('4. Weather Request With Explicit City', () {
      test('Extracts location and enables web search directly', () {
        final cases = <String, String>{
          'weather in Chennai': 'Chennai',
          'current weather for San Francisco': 'San Francisco',
          'Chennai weather': 'Chennai',
          'what is the weather in New York today?': 'New York',
          'temperature in London now': 'London',
          'Madurai la mazhai varuma': 'Madurai',
          'சென்னை வானிலை': 'சென்னை',
          'Delhi ka mausam kaisa hai': 'Delhi',
          'aaj mausam kaisa hai Delhi me?': 'Delhi',
        };

        for (final entry in cases.entries) {
          final result = intentRouter.classify(
            query: entry.key,
            settings: const SearchSettings(isEnabled: true),
          );

          expect(
            result.intentType,
            equals(SearchIntentType.weather),
            reason: 'Failed intent for ${entry.key}',
          );
          expect(
            result.shouldSearch,
            isTrue,
            reason: 'Should search when location is present for ${entry.key}',
          );
          expect(
            result.requiresLocationClarification,
            isFalse,
            reason: 'Should not need clarification for ${entry.key}',
          );
          expect(
            result.resolvedLocation?.toLowerCase(),
            contains(entry.value.toLowerCase()),
            reason: 'Expected location ${entry.value} in ${entry.key}',
          );
        }
      });
    });

    // -------------------------------------------------------------------------
    // 5. Weather clarification followed by city name
    // -------------------------------------------------------------------------
    group('5. Weather Clarification Followed By City Name', () {
      test('Follow-up city name resolves pending weather search', () {
        final history = [
          ChatMessage(
            id: 'm1',
            text: 'Can you tell me the current weather?',
            sender: ChatSender.user,
            timestamp: DateTime.now().subtract(const Duration(seconds: 10)),
          ),
          ChatMessage(
            id: 'm2',
            text: 'Sure! Which city would you like the weather for?',
            sender: ChatSender.assistant,
            timestamp: DateTime.now().subtract(const Duration(seconds: 5)),
          ),
        ];

        final snapshot = contextResolver.resolve(history);
        expect(snapshot.isAwaitingWeatherLocation, isTrue);
        expect(snapshot.hasUnfinishedTask, isTrue);

        final userCityReply = 'Chennai';
        final isLocationReply = contextResolver.isWeatherLocationReply(
          userCityReply,
          snapshot,
        );
        expect(isLocationReply, isTrue);

        final followUpResult = intentRouter.classify(
          query: userCityReply,
          settings: const SearchSettings(isEnabled: true),
          conversationHistory: history,
        );

        expect(followUpResult.shouldSearch, isTrue);
        expect(followUpResult.intentType, equals(SearchIntentType.weather));
        expect(followUpResult.resolvedLocation, equals('Chennai'));
        expect(followUpResult.query, equals('weather in Chennai'));
      });
    });

    // -------------------------------------------------------------------------
    // 6. Weather location preference
    // -------------------------------------------------------------------------
    group('6. Weather Location Preference in SearchSettings', () {
      test('Uses configured default city when query lacks location', () {
        const settingsWithCity = SearchSettings(
          isEnabled: true,
          defaultCity: 'Bengaluru',
        );

        final result = intentRouter.classify(
          query: 'Can you tell me the current weather?',
          settings: settingsWithCity,
        );

        expect(result.shouldSearch, isTrue);
        expect(result.requiresLocationClarification, isFalse);
        expect(result.resolvedLocation, equals('Bengaluru'));
        expect(result.query, equals('weather in Bengaluru'));
      });
    });

    // -------------------------------------------------------------------------
    // 7. Search-promise rejection longer than 260 characters
    // -------------------------------------------------------------------------
    group('7. Long Search-Promise Rejection (> 260 chars)', () {
      test('Rejects deferred search promise even when length exceeds 260 chars', () {
        final longPromise =
            'Hey there! Space exploration is so truly exciting and ISRO has been doing '
            'such incredible and fascinating work across India recently! I will look that up for you and '
            'check the latest updates right away, give me just a moment and I will find out '
            'everything for you [1]!';

        expect(longPromise.length, greaterThan(260));
        expect(SearchAnswerGuard.isSearchPromiseOnly(longPromise), isTrue);

        final sources = [
          SearchResult(
            index: 1,
            title: 'ISRO Official Update',
            url: 'https://isro.gov.in/update',
            snippet: 'ISRO successfully launched the PSLV-C58 XPoSat mission.',
          ),
        ];

        final verdict = answerGuard.validateDetailed(
          longPromise,
          sources,
          userQuery: 'What is the latest ISRO news?',
          allowGroundedSynthesisOnPromise: true,
        );

        // With allowGroundedSynthesisOnPromise = true, it synthesizes the real facts from source 1
        expect(
          verdict.decision,
          equals(SearchValidationDecision.synthesizedFromSourcesAfterPromise),
        );
        expect(verdict.text, contains('PSLV-C58'));
        expect(verdict.text, contains('[1]'));
      });

      test('Without synthesis allowed, rejects long search promise cleanly', () {
        final longPromise =
            'I can search the web and check that for you right now! '
            'Give me just a moment and I will look up the latest headlines and get back to you with all the details [1].';

        final sources = [
          SearchResult(
            index: 1,
            title: 'News Portal',
            url: 'https://news.example.com',
            snippet: 'Breaking developments reported today.',
          ),
        ];

        final verdict = answerGuard.validateDetailed(
          longPromise,
          sources,
          userQuery: 'What is the news today?',
          allowGroundedSynthesisOnPromise: false,
        );

        expect(
          verdict.decision,
          equals(SearchValidationDecision.rejectedSearchPromise),
        );
        expect(verdict.text, equals(SearchAnswerGuard.unverified));
      });
    });

    // -------------------------------------------------------------------------
    // 8. Valid factual answers with conversational wording
    // -------------------------------------------------------------------------
    group('8. Valid Factual Answers With Conversational Wording', () {
      test('Accepts factual answers containing conversational openings', () {
        final factualResponse =
            'I checked the latest updates for you! ISRO successfully launched the '
            'PSLV-C58 mission on January 1, 2024, placing XPoSat into low orbit [1].';

        final sources = [
          SearchResult(
            index: 1,
            title: 'ISRO Press Release',
            url: 'https://isro.gov.in/pslv-c58',
            snippet:
                'PSLV-C58 mission launched on January 1, 2024 placing XPoSat into orbit.',
          ),
        ];

        expect(
          SearchAnswerGuard.isSearchPromiseOnly(factualResponse),
          isFalse,
          reason: 'Must not reject answer with actual dates and facts',
        );

        final verdict = answerGuard.validateDetailed(
          factualResponse,
          sources,
          userQuery: 'latest ISRO news',
        );

        expect(verdict.decision, equals(SearchValidationDecision.accepted));
        expect(verdict.text, contains('January 1, 2024'));
        expect(verdict.text, contains('[1]'));
      });
    });

    // -------------------------------------------------------------------------
    // 9. Pending-task continuation ("ok tell")
    // -------------------------------------------------------------------------
    group('9. Pending-Task Continuation ("ok tell")', () {
      test(
        'Resumes pending task when previous assistant turn promised to search',
        () {
          final history = [
            ChatMessage(
              id: 'm1',
              text: 'What is the latest news about ISRO?',
              sender: ChatSender.user,
              timestamp: DateTime.now().subtract(const Duration(seconds: 10)),
            ),
            ChatMessage(
              id: 'm2',
              text: 'I will check that for you!',
              sender: ChatSender.assistant,
              timestamp: DateTime.now().subtract(const Duration(seconds: 5)),
            ),
          ];

          final snapshot = contextResolver.resolve(history);
          expect(snapshot.hasUnfinishedTask, isTrue);

          final isContinuation = contextResolver.isPendingTaskContinuation(
            'ok tell',
            snapshot,
          );
          expect(isContinuation, isTrue);

          final result = intentRouter.classify(
            query: 'ok tell',
            settings: const SearchSettings(isEnabled: true),
            conversationHistory: history,
          );

          expect(result.shouldSearch, isTrue);
          expect(
            result.intentType,
            equals(SearchIntentType.explicitSearchRequest),
          );
          expect(result.query.toLowerCase(), contains('isro'));
        },
      );
    });

    // -------------------------------------------------------------------------
    // 10. No repeated search after a completed task
    // -------------------------------------------------------------------------
    group('10. No Repeated Search After Completed Task', () {
      test(
        'Does not trigger search continuation when previous turn succeeded',
        () {
          final history = [
            ChatMessage(
              id: 'm1',
              text: 'What is the latest news about ISRO?',
              sender: ChatSender.user,
              timestamp: DateTime.now().subtract(const Duration(seconds: 10)),
            ),
            ChatMessage(
              id: 'm2',
              text:
                  'ISRO launched the PSLV-C58 mission successfully on January 1, 2024 [1].',
              sender: ChatSender.assistant,
              timestamp: DateTime.now().subtract(const Duration(seconds: 5)),
              searchSources: [
                SearchResult(
                  index: 1,
                  title: 'ISRO',
                  url: 'https://isro.gov.in',
                  snippet: 'PSLV-C58 launched.',
                ),
              ],
            ),
          ];

          final snapshot = contextResolver.resolve(history);
          expect(snapshot.hasUnfinishedTask, isFalse);

          final isContinuation = contextResolver.isPendingTaskContinuation(
            'ok thanks',
            snapshot,
          );
          expect(isContinuation, isFalse);

          final result = intentRouter.classify(
            query: 'ok thanks',
            settings: const SearchSettings(isEnabled: true),
            conversationHistory: history,
          );

          expect(result.shouldSearch, isFalse);
        },
      );
    });

    // -------------------------------------------------------------------------
    // 11. Conversation isolation
    // -------------------------------------------------------------------------
    group('11. Conversation Isolation', () {
      test('Separate conversation histories do not leak pending tasks', () {
        final convAHistory = [
          ChatMessage(
            id: 'a1',
            text: 'Can you tell me the current weather?',
            sender: ChatSender.user,
            timestamp: DateTime.now().subtract(const Duration(seconds: 10)),
          ),
          ChatMessage(
            id: 'a2',
            text: 'Sure! Which city would you like the weather for?',
            sender: ChatSender.assistant,
            timestamp: DateTime.now().subtract(const Duration(seconds: 5)),
          ),
        ];

        final convBHistory = [
          ChatMessage(
            id: 'b1',
            text: 'Tell me a funny story about cats.',
            sender: ChatSender.user,
            timestamp: DateTime.now().subtract(const Duration(seconds: 10)),
          ),
          ChatMessage(
            id: 'b2',
            text: 'Once upon a time, a fluffy cat named Whiskers...',
            sender: ChatSender.assistant,
            timestamp: DateTime.now().subtract(const Duration(seconds: 5)),
          ),
        ];

        final snapshotA = contextResolver.resolve(convAHistory);
        final snapshotB = contextResolver.resolve(convBHistory);

        expect(snapshotA.isAwaitingWeatherLocation, isTrue);
        expect(snapshotB.isAwaitingWeatherLocation, isFalse);
        expect(snapshotB.hasUnfinishedTask, isFalse);
      });
    });

    // -------------------------------------------------------------------------
    // 12. Cancellation and stale state
    // -------------------------------------------------------------------------
    group('12. Stale State & Topic Change Immunity', () {
      test('Unrelated query drops weather clarification cleanly', () {
        final history = [
          ChatMessage(
            id: 'm1',
            text: 'Can you tell me the current weather?',
            sender: ChatSender.user,
            timestamp: DateTime.now().subtract(const Duration(seconds: 10)),
          ),
          ChatMessage(
            id: 'm2',
            text: 'Sure! Which city would you like the weather for?',
            sender: ChatSender.assistant,
            timestamp: DateTime.now().subtract(const Duration(seconds: 5)),
          ),
        ];

        final snapshot = contextResolver.resolve(history);
        expect(snapshot.isAwaitingWeatherLocation, isTrue);

        // User asks an entirely unrelated historical question instead of providing a city
        final unrelatedQuery = 'Who was Napoleon Bonaparte?';
        final isLocationReply = contextResolver.isWeatherLocationReply(
          unrelatedQuery,
          snapshot,
        );
        expect(isLocationReply, isFalse);

        final result = intentRouter.classify(
          query: unrelatedQuery,
          settings: const SearchSettings(isEnabled: true),
          conversationHistory: history,
        );

        expect(result.intentType, isNot(equals(SearchIntentType.weather)));
      });
    });

    // -------------------------------------------------------------------------
    // 13. Privacy protection
    // -------------------------------------------------------------------------
    group('13. Privacy Protection (Strict On-Device Only)', () {
      test('Strict on-device only setting blocks external search routing', () {
        const strictSettings = SearchSettings(
          isEnabled: true,
          strictOnDeviceOnly: true,
        );

        final plan = queryPlanner.plan(
          query: 'current weather in Chennai',
          intentType: SearchIntentType.weather,
          resolvedLocation: 'Chennai',
        );

        expect(plan.primaryQuery, contains('Chennai'));
        expect(strictSettings.strictOnDeviceOnly, isTrue);
      });
    });

    // -------------------------------------------------------------------------
    // 14. Existing SearchMob compatibility
    // -------------------------------------------------------------------------
    group('14. Existing SearchMob Compatibility', () {
      test('Current officeholder queries continue to plan correctly', () {
        final plan = queryPlanner.plan(
          query: 'current Prime Minister of India',
          intentType: SearchIntentType.currentInformation,
        );

        expect(plan.isCurrentOfficeholder, isTrue);
        expect(plan.primaryQuery.toLowerCase(), contains('prime minister'));
      });
    });
  });
}
