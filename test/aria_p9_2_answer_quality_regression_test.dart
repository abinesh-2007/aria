import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:ai_companion/core/search/domain/search_answer_guard.dart';
import 'package:ai_companion/core/search/domain/search_evidence_builder.dart';
import 'package:ai_companion/core/search/domain/search_intent.dart';
import 'package:ai_companion/core/search/domain/search_intent_router.dart';
import 'package:ai_companion/core/search/domain/search_query_planner.dart';
import 'package:ai_companion/core/search/domain/search_relevance.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/search/domain/structured_fact.dart';
import 'package:ai_companion/core/search/domain/structured_fact_extractor.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _ReplayInspectRuntime extends Fake implements AIRuntimeService {
  final List<String> prompts = [];
  String nextReply = 'Nalla irukken da!';

  @override
  bool get isModelLoaded => true;

  @override
  String? get activeSessionKey => null;

  @override
  Stream<String> generateStream({
    void Function(int generation, int conversation)? onNativeTrace,
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<List<int>>? imageBytes,
    List<List<int>>? audioBytes,
    List<String>? imagePaths,
  }) async* {
    prompts.add(prompt);
    yield nextReply;
  }

  @override
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  }) async {
    return AiResponse(text: nextReply, latencyMs: 10);
  }
}

void main() {
  group('P9.2 — Fix C04, C11, C17, C20 Answer Quality', () {
    test('C04: Historical leadership transition spanning 2016 extracts ALL overlapping officeholders', () {
      const extractor = StructuredFactExtractor();
      const planner = SearchQueryPlanner();
      const evidenceBuilder = SearchEvidenceBuilder();
      const query = 'Who was the Chief Minister of Tamil Nadu in 2016?';
      final plan = planner.plan(
        query: query,
        intentType: SearchIntentType.politicalPublicOfficial,
      );

      const sources = [
        SearchResult(
          index: 1,
          title: 'Third Panneerselvam ministry - Wikipedia',
          url: 'https://en.wikipedia.org/wiki/Third_Panneerselvam_ministry',
          snippet: 'O. Panneerselvam was sworn in as Chief Minister of Tamil Nadu on 6 December 2016.',
        ),
        SearchResult(
          index: 2,
          title: 'Sixth Jayalalithaa ministry - Wikipedia',
          url: 'https://en.wikipedia.org/wiki/Sixth_Jayalalithaa_ministry',
          snippet: 'J. Jayalalithaa served as Chief Minister from 23 May 2016 to 5 December 2016.',
        ),
      ];

      final report = extractor.extract(
        query: query,
        queryPlan: plan,
        sources: sources,
      );
      expect(report.overallSufficiency, FactSufficiency.directlySupported);
      final names = report.facts.map((f) => f.answerCandidate.toLowerCase()).join(' ');
      expect(names, contains('panneerselvam'));
      expect(names, contains('jayalalithaa'));
      expect(report.directGroundedAnswer, contains('Panneerselvam'));
      expect(report.directGroundedAnswer, contains('Jayalalithaa'));

      final prompt = evidenceBuilder.buildEvidencePrompt(
        results: sources,
        extractedFacts: report.facts,
        userQuery: query,
        alreadyRanked: true,
      );
      expect(prompt, contains('HISTORICAL TRANSITION'));
    });

    test('C11: India news rejects foreign newspaper boilerplate and stale dates, prefers Indian event reporting', () {
      const relevance = SearchRelevance();
      const extractor = StructuredFactExtractor();
      const query = 'What is the latest news in India today?';
      final today = DateTime.now().toIso8601String().split('T').first;

      final results = [
        const SearchResult(
          index: 1,
          title: "Today's Paper | The Boston Globe",
          url: 'https://www.bostonglobe.com/todayspaper?p1=SCMenu_TodaysPaper',
          snippet: 'November 21, 2026 Jump to a section FROM OUR PARTNERS product by Studio/B.',
        ),
        SearchResult(
          index: 2,
          title: 'India launches coastal weather satellite from Sriharikota',
          url: 'https://www.indiatoday.in/science/story/isro-launch',
          snippet: 'ISRO successfully launched a new coastal monitoring satellite from Sriharikota today.',
          publishedDate: today,
        ),
      ];

      final ranked = relevance.select(query, results);
      expect(ranked.first.url, contains('indiatoday.in'));

      final report = extractor.extract(
        query: query,
        queryPlan: const SearchQueryPlan(
          originalQuery: query,
          candidates: [query],
          isCurrentOfficeholder: false,
          isHistorical: false,
          intentType: SearchIntentType.news,
        ),
        sources: ranked,
      );
      expect(report.facts, isNotEmpty);
      expect(report.facts.first.supportingText, contains('ISRO'));
      expect(report.facts.first.supportingText, isNot(contains('Boston Globe')));
    });

    test('C20: Hinglish gold price normalizes to clean English query and rejects Hindi song distractors', () {
      const router = SearchIntentRouter();
      const planner = SearchQueryPlanner();
      const relevance = SearchRelevance();
      const settings = SearchSettings(
        isEnabled: true,
        routingMode: SearchRoutingMode.automatic,
      );

      final intent = router.classify(query: 'Aaj gold rate kya hai?', settings: settings);
      expect(intent.shouldSearch, isTrue);

      final plan = planner.plan(query: intent.query, intentType: intent.intentType);
      expect(plan.primaryQuery, 'India gold rate today 22 carat 24 carat INR per 10 grams');

      // Explicit city & purity are preserved
      final cityPlan = planner.plan(
        query: 'Chennai 22k gold rate today',
        intentType: SearchIntentType.priceMarket,
      );
      expect(cityPlan.primaryQuery, 'Chennai 22k gold rate today');
      expect(cityPlan.primaryQuery, isNot(contains('India ')));

      // Song distractors penalized below real gold rate page
      const raw = [
        SearchResult(
          index: 1,
          title: 'List of Hindi songs recorded by Asha Bhosle',
          url: 'https://en.wikipedia.org/wiki/List_of_Hindi_songs_recorded_by_Asha_Bhosle',
          snippet: 'Aaj Mausam Bada Be-Imaan Hai and Mere Dil Mein Aaj Kya Hai.',
        ),
        SearchResult(
          index: 2,
          title: 'Gold Rate Today in India - 24K & 22K',
          url: 'https://www.tanishq.co.in/gold-rate.html',
          snippet: 'Today 24K gold rate is ₹12,615 per gram and 22K is ₹11,565 per gram.',
        ),
      ];
      final ranked = relevance.select(plan.primaryQuery, raw);
      expect(ranked.first.url, contains('tanishq.co.in'));
    });

    test('C17: Search -> greeting strips search-grounded weather history from cold replay prompt', () async {
      final runtime = _ReplayInspectRuntime();
      final container = ProviderContainer(
        overrides: [aiRuntimeServiceProvider.overrideWithValue(runtime)],
      );
      addTearDown(container.dispose);

      // Simulate a prior search-grounded turn in history
      final chat = container.read(companionChatProvider.notifier);
      await chat.sendMessage('Inaiku Chennai weather epdi irukku?');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Now send Tanglish greeting
      runtime.prompts.clear();
      await chat.sendMessage('Epdi iruka da?');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(runtime.prompts, isNotEmpty);
      expect(
        runtime.prompts.last,
        contains('without repeating previous web search topics'),
      );
    });

    test('P9.2.1 C04: Chronological transition ordering & guard rejects name-only answers without temporal context', () {
      const extractor = StructuredFactExtractor();
      const planner = SearchQueryPlanner();
      const guard = SearchAnswerGuard();

      const query = 'Who was the Chief Minister of Tamil Nadu in 2016?';
      final plan = planner.plan(query: query, intentType: SearchIntentType.currentInformation);
      const sources = [
        SearchResult(
          index: 1,
          title: 'Third Panneerselvam ministry - Wikipedia',
          url: 'https://en.wikipedia.org/wiki/Third_Panneerselvam_ministry',
          snippet: 'O. Panneerselvam was sworn in as Chief Minister on 6 December 2016 following the death of Jayalalithaa.',
        ),
      ];
      final report = extractor.extract(query: query, queryPlan: plan, sources: sources);
      expect(report.overallSufficiency, FactSufficiency.directlySupported);
      expect(report.directGroundedAnswer, isNotNull);
      final answer = report.directGroundedAnswer!;
      // Chronological order: Jayalalithaa (until ...) before O. Panneerselvam (from 6 December 2016)
      expect(answer.indexOf('Jayalalithaa'), lessThan(answer.indexOf('Panneerselvam')));
      expect(answer, contains('6 December 2016'));

      // Guard rejects incomplete name-only response lacking temporal context
      final validation = guard.validateDetailed(
        'Jayalalithaa and O. Panneerselvam [1].',
        sources,
        extractedFacts: report.facts,
        directGroundedAnswer: report.directGroundedAnswer,
        allowGroundedSynthesisOnPromise: true,
      );
      expect(validation.decision, SearchValidationDecision.synthesizedFromSourcesAfterPromise);
      expect(validation.text, contains('6 December 2016'));
    });

    test('P9.2.1 C08: Follow-up preserves weather subject and tomorrow date when switching Chennai -> Mumbai', () {
      const router = SearchIntentRouter();
      const settings = SearchSettings(
        isEnabled: true,
        routingMode: SearchRoutingMode.automatic,
      );
      final history = [
        ChatMessage(
          id: '1',
          text: "What's the weather in Chennai?",
          sender: ChatSender.user,
          timestamp: DateTime(2026, 12, 2, 9, 0),
        ),
        ChatMessage(
          id: '2',
          text: 'It is 29°C and partly cloudy in Chennai.',
          sender: ChatSender.companion,
          timestamp: DateTime(2026, 12, 2, 9, 0, 5),
        ),
        ChatMessage(
          id: '3',
          text: 'What about tomorrow?',
          sender: ChatSender.user,
          timestamp: DateTime(2026, 12, 2, 9, 1),
        ),
        ChatMessage(
          id: '4',
          text: 'Tomorrow in Chennai, expect patchy rain with a high of 30.1°C [1].',
          sender: ChatSender.companion,
          timestamp: DateTime(2026, 12, 2, 9, 1, 5),
        ),
      ];

      final res = router.classify(
        query: 'And Mumbai?',
        conversationHistory: history,
        settings: settings,
      );
      expect(res.shouldSearch, isTrue);
      expect(res.intentType, SearchIntentType.weather);
      expect(res.query.toLowerCase(), contains('mumbai'));
      expect(res.query.toLowerCase(), contains('tomorrow'));
      expect(res.query.toLowerCase(), contains('weather'));
    });

    test('P9.2.1 C09: Commodity price extractor preserves units/purities/dates and prefers fresh Dec 2026 over stale June 11', () {
      const extractor = StructuredFactExtractor();
      const planner = SearchQueryPlanner();
      const query = "Hello Aria, what's today's gold price?";
      final plan = planner.plan(query: query, intentType: SearchIntentType.priceMarket);
      final sources = [
        const SearchResult(
          index: 1,
          title: 'Gold Rate Today Rises In India on June 6',
          url: 'https://www.news18.com/business/gold-rate-today-on-june-6-8922876.html',
          snippet: 'On June 11, the price of 10 grams of gold stayed around Rs 71,000.',
        ),
        const SearchResult(
          index: 2,
          title: 'Gold Rate Today (2 December 2026)',
          url: 'https://www.goodreturns.in/gold-rates/',
          snippet: 'Today 2 December 2026, 24 carat gold price in India is ₹12,599 per gram and 22 carat gold is ₹11,549 per gram.',
        ),
      ];
      final report = extractor.extract(
        query: query,
        queryPlan: plan,
        sources: sources,
        now: DateTime(2026, 12, 2),
      );
      expect(report.overallSufficiency, FactSufficiency.directlySupported);
      expect(report.directGroundedAnswer, contains('24K'));
      expect(report.directGroundedAnswer, contains('per 1g'));
      expect(report.directGroundedAnswer, contains('125990 per 10g'));
      expect(report.directGroundedAnswer, isNot(contains('June 11')));
    });

    test('P9.2.1 C11: Rejects Live TV homepages and returns honest insufficient-evidence when no discrete news event exists', () {
      const extractor = StructuredFactExtractor();
      const planner = SearchQueryPlanner();
      const guard = SearchAnswerGuard();
      const query = 'What is the latest news in India today?';
      final plan = planner.plan(query: query, intentType: SearchIntentType.news);
      const sources = [
        SearchResult(
          index: 1,
          title: 'India Today Live TV, Live News Channel',
          url: 'https://www.indiatoday.in/livetv',
          snippet: 'Watch India Today Live TV for free – live stream breaking news, latest headlines, politics, sports, entertainment.',
        ),
      ];
      final report = extractor.extract(query: query, queryPlan: plan, sources: sources);
      expect(report.overallSufficiency, FactSufficiency.insufficient);
      expect(report.diagnosticReason, FactDiagnosticReason.genericNewsDescription);

      final validation = guard.validateDetailed(
        'Watch India Today Live TV for free for breaking news streaming online [1].',
        sources,
        extractedFacts: report.facts,
        directGroundedAnswer: report.directGroundedAnswer,
      );
      expect(validation.decision, SearchValidationDecision.rejectedUnsupportedClaim);
    });

    test('P9.2.2 Priority 1: Current officeholder prefers 2026 official/news source over outdated bio & rejects pronouns across 5 languages', () {
      const router = SearchIntentRouter();
      const planner = SearchQueryPlanner();
      const extractor = StructuredFactExtractor();
      const settings = SearchSettings(
        isEnabled: true,
        routingMode: SearchRoutingMode.automatic,
      );

      // Equivalent officeholder queries in 5 language styles all route to current officeholder search
      for (final q in [
        'Who is the current Chief Minister of Tamil Nadu?',
        'தமிழ்நாடு தற்போதைய முதல்வர் யார்?',
        'Tamil Nadu current CM yaaru da?',
        'तमिलनाडु के वर्तमान मुख्यमंत्री कौन हैं?',
        'Tamil Nadu ka current CM kaun hai?',
      ]) {
        final intent = router.classify(query: q, settings: settings);
        expect(intent.shouldSearch, isTrue, reason: 'Failed for $q');
      }

      final plan = planner.plan(
        query: 'Who is the current Chief Minister of Tamil Nadu?',
        intentType: SearchIntentType.currentInformation,
      );
      const sources = [
        SearchResult(
          index: 1,
          title: 'M. K. Stalin',
          url: 'https://en.wikipedia.org/wiki/M._K._Stalin',
          snippet: 'M. K. Stalin is an Indian politician. He is the current Chief Minister of Tamil Nadu.',
        ),
        SearchResult(
          index: 2,
          title: 'Tamil Nadu Government 2026 | Chief Minister C. Joseph Vijay',
          url: 'https://tnexplorer.com/elections/tn2026/answers/who-is-chief-minister/',
          snippet: 'C. Joseph Vijay is the current Chief Minister of Tamil Nadu, having taken oath on May 10, 2026.',
          publishedDate: '2026-05-10',
        ),
      ];
      final report = extractor.extract(
        query: 'Who is the current Chief Minister of Tamil Nadu?',
        queryPlan: plan,
        sources: sources,
        now: DateTime(2026, 12, 2),
      );
      expect(report.overallSufficiency, FactSufficiency.directlySupported);
      expect(report.facts.single.answerCandidate, 'C. Joseph Vijay');
      expect(report.directGroundedAnswer, isNot(contains('He')));
      expect(report.directGroundedAnswer, isNot(contains('Who')));
    });

    test('P9.2.2 Priority 2: SearchEvidenceBuilder promotes fact-supporting source [8] before maxResults truncation', () {
      const builder = SearchEvidenceBuilder();
      final results = List.generate(
        8,
        (i) => SearchResult(
          index: i + 1,
          title: 'Source ${i + 1}',
          url: 'https://example.org/doc${i + 1}',
          snippet: 'Detailed government directory snippet number ${i + 1} with factual context.',
        ),
      );
      final facts = [
        const ExtractedFact(
          category: FactCategory.currentOfficeholder,
          subject: 'Prime Minister of India',
          attribute: 'current incumbent',
          temporalScope: 'current',
          answerCandidate: 'Narendra Modi',
          sourceIndex: 8,
          sourceUrl: 'https://example.org/doc8',
          supportingText: 'Narendra Modi is the current Prime Minister of India.',
          sufficiency: FactSufficiency.directlySupported,
        ),
      ];
      final prompt = builder.buildEvidencePrompt(
        results: results,
        extractedFacts: facts,
        userQuery: 'India current Prime Minister',
        alreadyRanked: true,
      );
      expect(prompt, isNotNull);
      expect(prompt, contains('[8] Title: Source 8'));
    });

    test('P9.2.2 Priority 3: Stale-only June 11 gold price on today/Aaj query returns insufficient & guard blocks stale claim', () {
      const extractor = StructuredFactExtractor();
      const planner = SearchQueryPlanner();
      const guard = SearchAnswerGuard();
      const query = 'Aaj gold rate kya hai?';
      final plan = planner.plan(query: query, intentType: SearchIntentType.pricesAndMarkets);
      expect(plan.recoveryQueries.join(' '), contains('2026'));

      const staleSources = [
        SearchResult(
          index: 1,
          title: 'Gold Rate Today Rises In India on June 6',
          url: 'https://www.news18.com/business/gold-rate-today-on-june-6-8922876.html',
          snippet: 'On June 11, the price of 10 grams of 22K gold stayed around ₹71,000.',
        ),
      ];
      final report = extractor.extract(
        query: query,
        queryPlan: plan,
        sources: staleSources,
        now: DateTime(2026, 12, 2),
      );
      expect(report.overallSufficiency, FactSufficiency.insufficient);
      expect(report.diagnosticReason, FactDiagnosticReason.staleSource);

      final validation = guard.validateDetailed(
        'Aaj 10 gram 22K gold ka rate June 11 ko ₹71,000 tha [1].',
        staleSources,
        userQuery: query,
        extractedFacts: report.facts,
      );
      expect(validation.decision, SearchValidationDecision.rejectedUnsupportedClaim);
    });

    test('P9.2.2 Priority 4: Tomorrow weather forecast extracts tomorrow condition/temp without labeling it current weather', () {
      const extractor = StructuredFactExtractor();
      const planner = SearchQueryPlanner();
      const query = 'mumbai weather tomorrow';
      final plan = planner.plan(
        query: query,
        intentType: SearchIntentType.weather,
        resolvedLocation: 'mumbai',
      );
      const sources = [
        SearchResult(
          index: 1,
          title: 'Mumbai Weather Tomorrow 3 December 2026 - Times of India',
          url: 'https://timesofindia.indiatimes.com/weather/tomorrow/mumbai-weather-forecast-tomorrow/3258',
          snippet: 'Mumbai weather tomorrow: Smoky haze with a maximum temperature of 32.8°C and minimum 20.5°C.',
        ),
      ];
      final report = extractor.extract(query: query, queryPlan: plan, sources: sources);
      expect(report.overallSufficiency, FactSufficiency.directlySupported);
      expect(report.facts.single.temporalScope, 'tomorrow');
      expect(report.facts.single.weatherCondition?.toLowerCase(), contains('haze'));
      expect(report.directGroundedAnswer, contains('tomorrow'));
      expect(report.directGroundedAnswer, isNot(contains('current weather')));
    });

    test('P9.2.4 C20: Rejects malformed numeric corruption (₹124,00) and preserves typed numeric values', () {
      const extractor = StructuredFactExtractor();
      const planner = SearchQueryPlanner();
      const guard = SearchAnswerGuard();
      const query = 'india gold rate today';
      final plan = planner.plan(
        query: query,
        intentType: SearchIntentType.pricesAndMarkets,
      );
      final now = DateTime.now();
      const months = [
        'January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December',
      ];
      final todayStr = '${now.day} ${months[now.month - 1]} ${now.year}';
      final sources = [
        SearchResult(
          index: 1,
          title: 'Gold Rate Today in India - $todayStr',
          url: 'https://www.goodreturns.in/gold-rates/',
          snippet: 'Today 24K gold price in India is ₹12,400 per gram on $todayStr.',
          publishedDate: todayStr,
        ),
      ];
      final report = extractor.extract(query: query, queryPlan: plan, sources: sources);
      expect(report.facts, isNotEmpty);
      expect(report.facts.first.numericValue, 12400.0);
      expect(report.facts.first.normalizedNumericValue, 124000.0);

      final malformed = guard.validateDetailed(
        'Aaj India mein 24K gold ka rate ₹124,00 per gram hai [1].',
        sources,
        userQuery: query,
        extractedFacts: report.facts,
      );
      expect(malformed.decision, SearchValidationDecision.rejectedUnsupportedClaim);

      final mismatched = guard.validateDetailed(
        'Aaj India mein 24K gold ka rate ₹19,999 per gram hai [1].',
        sources,
        userQuery: query,
        extractedFacts: report.facts,
      );
      expect(mismatched.decision, SearchValidationDecision.rejectedUnsupportedClaim);

      final valid = guard.validateDetailed(
        'Aaj India mein 24K gold ka rate ₹12,400 per gram hai [1].',
        sources,
        userQuery: query,
        extractedFacts: report.facts,
      );
      expect(valid.decision, SearchValidationDecision.accepted);

      final unitMismatch = guard.validateDetailed(
        '2 December 2026 ko 24K gold ki rate ₹12,400 per 10 gram hai [1].',
        sources,
        userQuery: query,
        extractedFacts: report.facts,
      );
      expect(unitMismatch.decision, SearchValidationDecision.rejectedUnsupportedClaim);
    });

    test('P9.2.4 C20: Requires discrepancy disclosure when conflicting gold prices exist', () {
      const extractor = StructuredFactExtractor();
      const planner = SearchQueryPlanner();
      const guard = SearchAnswerGuard();
      const query = 'india gold rate today';
      final plan = planner.plan(
        query: query,
        intentType: SearchIntentType.pricesAndMarkets,
      );
      final now = DateTime.now();
      const months = [
        'January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December',
      ];
      final todayStr = '${now.day} ${months[now.month - 1]} ${now.year}';
      final sources = [
        SearchResult(
          index: 1,
          title: 'Goodreturns Gold Rate $todayStr',
          url: 'https://www.goodreturns.in/gold-rates/',
          snippet: '24K gold price in India is ₹12,400 per gram on $todayStr.',
          publishedDate: todayStr,
        ),
        SearchResult(
          index: 2,
          title: 'BankBazaar Gold Rate $todayStr',
          url: 'https://www.bankbazaar.com/gold-rate-india.html',
          snippet: '24K gold price in India is ₹109,309 per 10g on $todayStr.',
          publishedDate: todayStr,
        ),
      ];
      final report = extractor.extract(query: query, queryPlan: plan, sources: sources);
      expect(report.overallSufficiency, FactSufficiency.conflicting);
      expect(report.facts.every((f) => f.hasContradiction), isTrue);
      expect(report.directGroundedAnswer, contains('Discrepancy'));

      final omittedConflict = guard.validateDetailed(
        'Today 24K gold price in India is ₹12,400 per gram [1].',
        sources,
        userQuery: query,
        extractedFacts: report.facts,
      );
      expect(omittedConflict.decision, SearchValidationDecision.rejectedUnsupportedClaim);
    });

    test('P9.2.4 C04: Sorts same-year officeholders chronologically and excludes Updated artefact', () {
      const extractor = StructuredFactExtractor();
      const planner = SearchQueryPlanner();
      const guard = SearchAnswerGuard();
      const query = 'Who was the Chief Minister of Tamil Nadu in 2016?';
      final plan = planner.plan(
        query: query,
        intentType: SearchIntentType.currentInformation,
      );
      const sources = [
        SearchResult(
          index: 1,
          title: 'O. Panneerselvam - Wikipedia',
          url: 'https://en.wikipedia.org/wiki/O._Panneerselvam',
          snippet: 'O. Panneerselvam served as Chief Minister from 6 December 2016 to 15 February 2017.',
        ),
        SearchResult(
          index: 2,
          title: 'J. Jayalalithaa - Wikipedia',
          url: 'https://en.wikipedia.org/wiki/J._Jayalalithaa',
          snippet: 'J. Jayalalithaa served as Chief Minister from 23 May 2016 until her death on 5 December 2016.',
        ),
        SearchResult(
          index: 3,
          title: 'List of Chief Ministers of Tamil Nadu',
          url: 'https://example.org/tn-cm-list',
          snippet: 'Updated (2016): Chief Minister of Tamil Nadu transition.',
        ),
      ];
      final report = extractor.extract(query: query, queryPlan: plan, sources: sources);
      expect(report.facts.length, 2);
      expect(report.facts[0].answerCandidate, 'J. Jayalalithaa');
      expect(report.facts[1].answerCandidate, 'O. Panneerselvam');
      expect(report.directGroundedAnswer, isNot(contains('Updated')));

      final reversed = guard.validateDetailed(
        'In 2016, O. Panneerselvam (from 6 December 2016) [1] and J. Jayalalithaa (from 23 May 2016) [2] served as Chief Minister.',
        sources,
        userQuery: query,
        extractedFacts: report.facts,
      );
      expect(reversed.decision, SearchValidationDecision.rejectedUnsupportedClaim);
    });

    test('P9.2.4 C09/C20: Today gold query rejects yesterday date as stale (maxAgeDays: 0)', () {
      const extractor = StructuredFactExtractor();
      const planner = SearchQueryPlanner();
      const query = 'india gold rate today';
      final plan = planner.plan(
        query: query,
        intentType: SearchIntentType.pricesAndMarkets,
      );
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      const months = [
        'January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December',
      ];
      final yestStr = '${yesterday.day} ${months[yesterday.month - 1]} ${yesterday.year}';
      final sources = [
        SearchResult(
          index: 1,
          title: 'Gold Rate $yestStr',
          url: 'https://www.goodreturns.in/gold-rates/',
          snippet: '24K gold price in India was ₹12,400 per gram on $yestStr.',
          publishedDate: yestStr,
        ),
      ];
      final report = extractor.extract(query: query, queryPlan: plan, sources: sources);
      expect(report.overallSufficiency, FactSufficiency.insufficient);
      expect(report.diagnosticReason, FactDiagnosticReason.staleSource);
    });
  });
}
