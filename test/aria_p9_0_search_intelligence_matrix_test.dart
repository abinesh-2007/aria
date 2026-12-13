import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/core/search/domain/hybrid_search_intent_classifier.dart';
import 'package:ai_companion/core/search/domain/search_answer_guard.dart';
import 'package:ai_companion/core/search/domain/search_diagnostics.dart';
import 'package:ai_companion/core/search/domain/search_evidence_builder.dart';
import 'package:ai_companion/core/search/domain/search_intent.dart';
import 'package:ai_companion/core/search/domain/search_intent_router.dart';
import 'package:ai_companion/core/search/domain/search_query_planner.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/search/domain/search_state.dart';
import 'package:ai_companion/core/search/domain/structured_fact.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeClassifierRuntime extends Fake implements AIRuntimeService {
  final String reply;
  final Duration delay;
  int calls = 0;

  _FakeClassifierRuntime({
    required this.reply,
    this.delay = Duration.zero,
  });

  @override
  bool get isModelLoaded => true;

  @override
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  }) async {
    calls++;
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    return AiResponse(text: reply, latencyMs: 25);
  }
}

class _MatrixCase {
  final String id;
  final String lang;
  final String category;
  final String query;
  final bool expectedSearch;
  final SearchIntentType? expectedIntent;
  final String? expectedQueryContains;
  final List<ChatMessage>? history;

  const _MatrixCase({
    required this.id,
    required this.lang,
    required this.category,
    required this.query,
    required this.expectedSearch,
    this.expectedIntent,
    this.expectedQueryContains,
    this.history,
  });
}

void main() {
  const router = SearchIntentRouter();
  const planner = SearchQueryPlanner();
  const guard = SearchAnswerGuard();
  const evidenceBuilder = SearchEvidenceBuilder();
  const enabledSettings = SearchSettings(
    isEnabled: true,
    routingMode: SearchRoutingMode.automatic,
  );

  final weatherHistory = [
    ChatMessage(
      id: 'u1',
      text: "What's the weather in Chennai right now?",
      sender: ChatSender.user,
      timestamp: DateTime(2026, 12, 1, 10, 0),
    ),
    ChatMessage(
      id: 'b1',
      text: 'Chennai is currently 31°C and partly cloudy.',
      sender: ChatSender.companion,
      timestamp: DateTime(2026, 12, 1, 10, 1),
    ),
  ];

  final matrix = <_MatrixCase>[
    // 1. Local knowledge & conceptual (12 cases)
    const _MatrixCase(id: 'LK01', lang: 'en', category: 'LocalKnowledge', query: 'Explain photosynthesis.', expectedSearch: false, expectedIntent: SearchIntentType.localKnowledge),
    const _MatrixCase(id: 'LK02', lang: 'en', category: 'LocalKnowledge', query: 'Why is Chennai humid during summer?', expectedSearch: false, expectedIntent: SearchIntentType.localKnowledge),
    const _MatrixCase(id: 'LK03', lang: 'en', category: 'LocalKnowledge', query: 'How does cricket work?', expectedSearch: false, expectedIntent: SearchIntentType.localKnowledge),
    const _MatrixCase(id: 'LK04', lang: 'en', category: 'LocalKnowledge', query: 'What is binary search?', expectedSearch: false, expectedIntent: SearchIntentType.localKnowledge),
    const _MatrixCase(id: 'LK05', lang: 'en', category: 'LocalKnowledge', query: 'Calculate 15 * 8', expectedSearch: false, expectedIntent: SearchIntentType.localKnowledge),
    const _MatrixCase(id: 'LK06', lang: 'en', category: 'LocalKnowledge', query: 'Explain pointers in C.', expectedSearch: false, expectedIntent: SearchIntentType.localKnowledge),
    const _MatrixCase(id: 'LK07', lang: 'ta', category: 'LocalKnowledge', query: 'ஒளிச்சேர்க்கை என்றால் என்ன?', expectedSearch: false, expectedIntent: SearchIntentType.localKnowledge),
    const _MatrixCase(id: 'LK08', lang: 'ta', category: 'LocalKnowledge', query: 'கணினி எப்படி வேலை செய்கிறது?', expectedSearch: false, expectedIntent: SearchIntentType.localKnowledge),
    const _MatrixCase(id: 'LK09', lang: 'hi', category: 'LocalKnowledge', query: 'प्रकाश संश्लेषण क्या होता है?', expectedSearch: false, expectedIntent: SearchIntentType.localKnowledge),
    const _MatrixCase(id: 'LK10', lang: 'hi', category: 'LocalKnowledge', query: 'गुरुत्वाकर्षण को समझाइए।', expectedSearch: false, expectedIntent: SearchIntentType.localKnowledge),
    const _MatrixCase(id: 'LK11', lang: 'tanglish', category: 'LocalKnowledge', query: 'Photosynthesis pathi explain pannu', expectedSearch: false, expectedIntent: SearchIntentType.localKnowledge),
    const _MatrixCase(id: 'LK12', lang: 'hinglish', category: 'LocalKnowledge', query: 'Binary search kaise kaam karta hai?', expectedSearch: false, expectedIntent: SearchIntentType.localKnowledge),

    // 2. Conversational & Greeting-prefixed (8 cases)
    const _MatrixCase(id: 'CV01', lang: 'en', category: 'Conversation', query: 'Hello Aria, how are you?', expectedSearch: false, expectedIntent: SearchIntentType.normalConversation),
    const _MatrixCase(id: 'CV02', lang: 'en', category: 'Conversation', query: 'I am feeling so tired today', expectedSearch: false, expectedIntent: SearchIntentType.normalConversation),
    const _MatrixCase(id: 'CV03', lang: 'ta', category: 'Conversation', query: 'வணக்கம் ஆரியா, எப்படி இருக்கீங்க?', expectedSearch: false, expectedIntent: SearchIntentType.normalConversation),
    const _MatrixCase(id: 'CV04', lang: 'tanglish', category: 'Conversation', query: 'Epdi iruka da?', expectedSearch: false, expectedIntent: SearchIntentType.normalConversation),
    const _MatrixCase(id: 'CV05', lang: 'hi', category: 'Conversation', query: 'नमस्ते आर्या, आज मेरा मूड खराब है', expectedSearch: false, expectedIntent: SearchIntentType.normalConversation),
    const _MatrixCase(id: 'CV06', lang: 'hinglish', category: 'Conversation', query: 'Kya haal hai Aria?', expectedSearch: false, expectedIntent: SearchIntentType.normalConversation),
    const _MatrixCase(id: 'CV07', lang: 'en', category: 'Greeting+Live', query: "Hello Aria, what's today's gold price?", expectedSearch: true, expectedQueryContains: 'gold price'),
    const _MatrixCase(id: 'CV08', lang: 'tanglish', category: 'Greeting+Live', query: 'Vanakkam Aria, TN CM yaaru?', expectedSearch: true, expectedQueryContains: 'Tamil Nadu'),

    // 3. Current political roles (6 cases)
    const _MatrixCase(id: 'PL01', lang: 'en', category: 'Politics', query: 'Who is the current Chief Minister of Tamil Nadu?', expectedSearch: true, expectedQueryContains: 'official government'),
    const _MatrixCase(id: 'PL02', lang: 'en', category: 'Politics', query: 'Who is the Prime Minister of India?', expectedSearch: true, expectedQueryContains: 'Prime Minister of India'),
    const _MatrixCase(id: 'PL03', lang: 'ta', category: 'Politics', query: 'தமிழ்நாடு தற்போதைய முதல்வர் யார்?', expectedSearch: true, expectedQueryContains: 'Tamil Nadu'),
    const _MatrixCase(id: 'PL04', lang: 'tanglish', category: 'Politics', query: 'TN CM yaaru ippo?', expectedSearch: true, expectedQueryContains: 'Tamil Nadu'),
    const _MatrixCase(id: 'PL05', lang: 'hi', category: 'Politics', query: 'भारत के वर्तमान प्रधानमंत्री कौन हैं?', expectedSearch: true, expectedQueryContains: 'Prime Minister'),
    const _MatrixCase(id: 'PL06', lang: 'hinglish', category: 'Politics', query: 'Abhi India ka PM kaun hai?', expectedSearch: true, expectedQueryContains: 'Prime Minister'),

    // 4. Historical questions (5 cases)
    const _MatrixCase(id: 'HS01', lang: 'en', category: 'Historical', query: 'Who was the latest king of the Chola dynasty?', expectedSearch: false),
    const _MatrixCase(id: 'HS02', lang: 'en', category: 'Historical', query: 'Who won World War II?', expectedSearch: false),
    const _MatrixCase(id: 'HS03', lang: 'en', category: 'Historical', query: 'What is the latest common ancestor of humans and chimps?', expectedSearch: false),
    const _MatrixCase(id: 'HS04', lang: 'en', category: 'Historical', query: 'Who was the Chief Minister of Tamil Nadu in 1995?', expectedSearch: true),
    const _MatrixCase(id: 'HS05', lang: 'en', category: 'Historical', query: 'Who was the Prime Minister of India in 1984?', expectedSearch: true),

    // 5. Weather (8 cases)
    const _MatrixCase(id: 'WT01', lang: 'en', category: 'Weather', query: "What's the weather in Chennai right now?", expectedSearch: true, expectedQueryContains: 'Chennai weather'),
    const _MatrixCase(id: 'WT02', lang: 'en', category: 'Weather', query: 'Will it rain in Bengaluru tomorrow?', expectedSearch: true, expectedQueryContains: 'Bengaluru weather tomorrow'),
    const _MatrixCase(id: 'WT03', lang: 'ta', category: 'Weather', query: 'இன்று சென்னை வானிலை எப்படி இருக்கு?', expectedSearch: true, expectedIntent: SearchIntentType.weather),
    const _MatrixCase(id: 'WT04', lang: 'tanglish', category: 'Weather', query: 'Inaiku Chennai weather epdi irukku?', expectedSearch: true, expectedQueryContains: 'Chennai'),
    const _MatrixCase(id: 'WT05', lang: 'hi', category: 'Weather', query: 'आज दिल्ली का मौसम कैसा है?', expectedSearch: true, expectedIntent: SearchIntentType.weather),
    const _MatrixCase(id: 'WT06', lang: 'hinglish', category: 'Weather', query: 'Aaj Mumbai ka mausam kaisa hai?', expectedSearch: true, expectedQueryContains: 'Mumbai'),
    const _MatrixCase(id: 'WT07', lang: 'en', category: 'WeatherNoCity', query: 'Can you tell me the current weather?', expectedSearch: false),
    const _MatrixCase(id: 'WT08', lang: 'en', category: 'Clock', query: "What is today's date?", expectedSearch: false, expectedIntent: SearchIntentType.localKnowledge),

    // 6. News & Sports (8 cases)
    const _MatrixCase(id: 'NS01', lang: 'en', category: 'News', query: 'What is the latest news in India today?', expectedSearch: true, expectedIntent: SearchIntentType.currentNews),
    const _MatrixCase(id: 'NS02', lang: 'ta', category: 'News', query: 'இன்றைய முக்கிய செய்திகள் என்ன?', expectedSearch: true, expectedIntent: SearchIntentType.currentNews),
    const _MatrixCase(id: 'NS03', lang: 'hi', category: 'News', query: 'आज की ताजा खबर क्या है?', expectedSearch: true, expectedIntent: SearchIntentType.currentNews),
    const _MatrixCase(id: 'NS04', lang: 'tanglish', category: 'News', query: 'Ippo latest AI news enna?', expectedSearch: true, expectedIntent: SearchIntentType.currentNews),
    const _MatrixCase(id: 'SP01', lang: 'en', category: 'Sports', query: "Tell me about today's cricket match.", expectedSearch: true, expectedQueryContains: 'cricket match'),
    const _MatrixCase(id: 'SP02', lang: 'en', category: 'Sports', query: 'Who won the IPL match yesterday?', expectedSearch: true, expectedIntent: SearchIntentType.sports),
    const _MatrixCase(id: 'SP03', lang: 'tanglish', category: 'Sports', query: 'Inaiku India cricket match score enna?', expectedSearch: true, expectedIntent: SearchIntentType.sports),
    const _MatrixCase(id: 'SP04', lang: 'hinglish', category: 'Sports', query: 'Aaj cricket match score kya hai?', expectedSearch: true, expectedIntent: SearchIntentType.sports),

    // 7. Prices & Markets (5 cases)
    const _MatrixCase(id: 'PR01', lang: 'en', category: 'Prices', query: 'What is the gold price in Chennai today?', expectedSearch: true, expectedQueryContains: 'gold price'),
    const _MatrixCase(id: 'PR02', lang: 'en', category: 'Prices', query: 'What is the petrol price in Delhi today?', expectedSearch: true, expectedQueryContains: 'petrol price'),
    const _MatrixCase(id: 'PR03', lang: 'ta', category: 'Prices', query: 'இன்று தங்கம் விலை என்ன?', expectedSearch: true, expectedIntent: SearchIntentType.priceMarket),
    const _MatrixCase(id: 'PR04', lang: 'hinglish', category: 'Prices', query: 'Aaj gold rate kya hai?', expectedSearch: true, expectedIntent: SearchIntentType.priceMarket),
    const _MatrixCase(id: 'PR05', lang: 'en', category: 'Prices', query: 'USD to INR exchange rate today', expectedSearch: true, expectedIntent: SearchIntentType.priceMarket),

    // 8. Device Actions & Ambiguous & Follow-ups (8 cases)
    const _MatrixCase(id: 'DA01', lang: 'en', category: 'DeviceAction', query: 'Set an alarm for 6 AM', expectedSearch: false, expectedIntent: SearchIntentType.deviceAction),
    const _MatrixCase(id: 'DA02', lang: 'en', category: 'DeviceAction', query: 'Turn on Bluetooth', expectedSearch: false, expectedIntent: SearchIntentType.deviceAction),
    const _MatrixCase(id: 'DA03', lang: 'en', category: 'DeviceAction', query: 'Remind me to call mom at 5 PM', expectedSearch: false, expectedIntent: SearchIntentType.deviceAction),
    const _MatrixCase(id: 'AM01', lang: 'en', category: 'Ambiguous', query: 'maybe', expectedSearch: false, expectedIntent: SearchIntentType.ambiguousIntent),
    const _MatrixCase(id: 'AM02', lang: 'en', category: 'Ambiguous', query: 'hmm', expectedSearch: false, expectedIntent: SearchIntentType.ambiguousIntent),
    _MatrixCase(id: 'FU01', lang: 'en', category: 'FollowUp', query: 'What about tomorrow?', expectedSearch: true, expectedQueryContains: 'Chennai', history: weatherHistory),
    _MatrixCase(id: 'FU02', lang: 'en', category: 'FollowUp', query: 'What about Mumbai?', expectedSearch: true, expectedQueryContains: 'Mumbai', history: weatherHistory),
    const _MatrixCase(id: 'NV01', lang: 'en', category: 'Navigation', query: 'SearchMob GitHub link', expectedSearch: true, expectedIntent: SearchIntentType.navigationAndLinkRequest),
  ];

  group('P9.0 — 60-Case Multilingual Search Intelligence & Quality Matrix', () {
    test('All 60 matrix cases route, preserve context, and rewrite queries accurately', () {
      expect(matrix.length, greaterThanOrEqualTo(60));
      for (final c in matrix) {
        final intent = router.classify(
          query: c.query,
          settings: enabledSettings,
          conversationHistory: c.history,
        );
        expect(
          intent.shouldSearch,
          c.expectedSearch,
          reason: '[${c.id} ${c.lang}/${c.category}] "${c.query}" got shouldSearch=${intent.shouldSearch} (${intent.intentType.name}: ${intent.reason})',
        );
        if (c.expectedIntent != null) {
          expect(
            intent.intentType,
            c.expectedIntent,
            reason: '[${c.id}] expected ${c.expectedIntent}, got ${intent.intentType}',
          );
        }
        if (c.expectedSearch && c.expectedQueryContains != null) {
          final plan = planner.plan(
            query: intent.query,
            intentType: intent.intentType,
            resolvedLocation: intent.resolvedLocation,
          );
          expect(
            plan.primaryQuery.toLowerCase(),
            contains(c.expectedQueryContains!.toLowerCase()),
            reason: '[${c.id}] planned query "${plan.primaryQuery}" missing "${c.expectedQueryContains}"',
          );
        }
      }
    });
  });

  group('P9.0 — Hybrid Gemma Classifier, Evidence & Citation Integrity', () {
    test('HybridSearchIntentClassifier invokes Gemma only for ambiguous queries and validates output', () async {
      final runtime = _FakeClassifierRuntime(
        reply: 'CATEGORY: LIVE_SEARCH\nQUERY: OpenAI current CEO',
      );
      const classifier = HybridSearchIntentClassifier();

      // Clear local knowledge -> should NOT invoke Gemma
      final clearRule = router.classify(
        query: 'Explain photosynthesis.',
        settings: enabledSettings,
      );
      final clearOutcome = await classifier.classify(
        query: 'Explain photosynthesis.',
        ruleResult: clearRule,
        runtime: runtime,
      );
      expect(clearOutcome.usedGemma, isFalse);
      expect(runtime.calls, 0);

      // Ambiguous factual query -> invokes Gemma and parses structured response
      final ambigRule = router.classify(
        query: 'Who owns Twitter now?',
        settings: enabledSettings,
      );
      final ambigOutcome = await classifier.classify(
        query: 'Who owns Twitter now?',
        ruleResult: ambigRule,
        runtime: runtime,
      );
      expect(ambigOutcome.usedGemma, isTrue);
      expect(ambigOutcome.result.shouldSearch, isTrue);
      expect(ambigOutcome.result.query, 'OpenAI current CEO');
      expect(ambigOutcome.result.decisionSource, 'gemma_classifier');
    });

    test('HybridSearchIntentClassifier falls back cleanly on timeout or malformed output', () async {
      final slowRuntime = _FakeClassifierRuntime(
        reply: 'CATEGORY: LIVE_SEARCH\nQUERY: test',
        delay: const Duration(milliseconds: 200),
      );
      const fastTimeoutClassifier = HybridSearchIntentClassifier(
        timeout: Duration(milliseconds: 20),
      );
      final rule = router.classify(
        query: 'Did the budget pass?',
        settings: enabledSettings,
      );
      final outcome = await fastTimeoutClassifier.classify(
        query: 'Did the budget pass?',
        ruleResult: rule,
        runtime: slowRuntime,
      );
      expect(outcome.usedGemma, isFalse);
      expect(outcome.result.shouldSearch, rule.shouldSearch);
    });

    test('SearchEvidenceBuilder marks undated sources and conflicting extracted facts', () {
      const results = [
        SearchResult(
          index: 1,
          title: 'Source A',
          url: 'https://example.org/a',
          snippet: 'Gold rate today is Rs 7200 per gram in Chennai.',
        ),
        SearchResult(
          index: 2,
          title: 'Source B',
          url: 'https://example.org/b',
          snippet: 'Gold rate today is Rs 7450 per gram in Chennai.',
          publishedDate: '2026-12-01',
        ),
      ];
      const facts = [
        ExtractedFact(
          category: FactCategory.news,
          subject: 'Gold price',
          attribute: 'rate',
          answerCandidate: 'Rs 7200 per gram',
          sourceIndex: 1,
          sourceUrl: 'https://example.org/a',
          supportingText: 'Gold rate today is Rs 7200 per gram in Chennai.',
          sufficiency: FactSufficiency.directlySupported,
        ),
        ExtractedFact(
          category: FactCategory.news,
          subject: 'Gold price',
          attribute: 'rate',
          answerCandidate: 'Rs 7450 per gram',
          sourceIndex: 2,
          sourceUrl: 'https://example.org/b',
          supportingText: 'Gold rate today is Rs 7450 per gram in Chennai.',
          sufficiency: FactSufficiency.directlySupported,
        ),
      ];
      final prompt = evidenceBuilder.buildEvidencePrompt(
        results: results,
        extractedFacts: facts,
        userQuery: 'gold price Chennai today',
        alreadyRanked: true,
      );
      expect(prompt, isNotNull);
      expect(prompt!, contains('CONFLICTING EVIDENCE DETECTED'));
      expect(prompt, contains('Undated (cannot prove recency alone)'));
      expect(prompt, contains('Published Date: 2026-12-01'));
    });

    test('SearchAnswerGuard rejects invalid citations and fabricated URLs', () {
      const sources = [
        SearchResult(
          index: 1,
          title: 'Tamil Nadu Govt Portal',
          url: 'https://www.tn.gov.in/cm',
          snippet: 'M. K. Stalin is the Chief Minister of Tamil Nadu.',
        ),
      ];
      final badCite = guard.validateDetailed(
        'The Chief Minister of Tamil Nadu is M. K. Stalin [9].',
        sources,
        userQuery: 'Who is the current Chief Minister of Tamil Nadu?',
      );
      expect(badCite.isRejected, isTrue);
      expect(badCite.decision, SearchValidationDecision.rejectedInvalidCitation);

      final fakeUrl = guard.validateDetailed(
        'Check https://fake-news-invented.example/article [1].',
        sources,
        userQuery: 'Who is the current Chief Minister of Tamil Nadu?',
      );
      expect(fakeUrl.isRejected, isTrue);
      expect(fakeUrl.decision, SearchValidationDecision.rejectedInventedUrl);
    });

    test('SearchDiagnosticTurn serializes P9.0 privacy-safe diagnostic fields', () {
      final turn = SearchDiagnosticTurn(
        id: 't1',
        timestamp: DateTime(2026, 12, 1, 12, 0),
        userQuery: 'Who is the current Chief Minister of Tamil Nadu?',
        detectedLanguage: 'english',
        intentType: SearchIntentType.politicalPublicOfficial,
        intentConfidence: 0.95,
        shouldSearch: true,
        decisionSource: 'rules',
        classificationReason: 'Current political officeholder query',
        providerInvoked: 'embedded_searchmob',
        primaryQuery: 'Chief Minister of Tamil Nadu current official government',
        resultTitles: const ['Tamil Nadu Government'],
        resultUrls: const ['https://www.tn.gov.in'],
        finalSearchState: SearchExecutionState.searchCompleted,
        failureCategory: 'none',
        totalPipelineLatencyMs: 420,
      );
      final json = turn.toJson();
      expect(json['intent']['decisionSource'], 'rules');
      expect(json['searchMob']['providerInvoked'], 'embedded_searchmob');
      expect(json['searchMob']['resultUrls'], ['https://www.tn.gov.in']);
      expect(json['outcome']['failureCategory'], 'none');
    });
  });
}
