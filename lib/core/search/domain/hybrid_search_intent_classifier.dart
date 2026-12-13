import 'dart:async';

import '../../services/ai_runtime_service.dart';
import 'search_intent.dart';
import 'search_intent_router.dart';

/// Hybrid intent classifier combining deterministic [SearchIntentRouter] rules
/// with bounded, structured Gemma classification for ambiguous factual queries.
///
/// Uses the existing loaded [AIRuntimeService] (never a second model), with a
/// strict timeout and deterministic fallback so it never blocks or crashes chat.
class HybridSearchIntentClassifier {
  static const String classifierSessionKey = 'intent_classifier';

  final SearchIntentRouter _router;
  final Duration timeout;

  const HybridSearchIntentClassifier({
    SearchIntentRouter router = const SearchIntentRouter(),
    this.timeout = const Duration(milliseconds: 30000),
  }) : _router = router;

  /// Classifies [query] using rules first, and invokes Gemma only when
  /// [SearchIntentRouter.isAmbiguousForHybridClassifier] is true and [runtime]
  /// is loaded and idle.
  Future<
      ({
        SearchIntentResult result,
        bool usedGemma,
        bool invoked,
        int latencyMs,
        bool timedOut,
        bool validOutput,
      })> classify({
    required String query,
    required SearchIntentResult ruleResult,
    required AIRuntimeService? runtime,
    bool allowGemmaFallback = true,
  }) async {
    if (!allowGemmaFallback ||
        runtime == null ||
        !runtime.isModelLoaded ||
        !_router.isAmbiguousForHybridClassifier(query, ruleResult)) {
      return (
        result: ruleResult,
        usedGemma: false,
        invoked: false,
        latencyMs: 0,
        timedOut: false,
        validOutput: false,
      );
    }

    final sw = Stopwatch()..start();
    try {
      final response = await runtime
          .generate(
            prompt: _buildPrompt(query),
            systemPrompt:
                'You are an intent classifier. Output ONLY two lines:\n'
                'CATEGORY: <LOCAL_KNOWLEDGE|LIVE_SEARCH|HISTORICAL|DEVICE_ACTION|CLARIFY>\n'
                'QUERY: <concise web search query or NONE>',
            sessionKey: classifierSessionKey,
          )
          .timeout(timeout);
      sw.stop();

      final parsed = parseClassifierOutput(
        rawOutput: response.text,
        originalQuery: query,
        fallback: ruleResult,
      );
      final isValid = parsed.decisionSource == 'gemma_classifier';
      return (
        result: parsed,
        usedGemma: isValid,
        invoked: true,
        latencyMs: sw.elapsedMilliseconds,
        timedOut: false,
        validOutput: isValid,
      );
    } on TimeoutException {
      sw.stop();
      return (
        result: ruleResult,
        usedGemma: false,
        invoked: true,
        latencyMs: sw.elapsedMilliseconds,
        timedOut: true,
        validOutput: false,
      );
    } catch (_) {
      sw.stop();
      return (
        result: ruleResult,
        usedGemma: false,
        invoked: true,
        latencyMs: sw.elapsedMilliseconds,
        timedOut: false,
        validOutput: false,
      );
    }
  }

  String _buildPrompt(String query) {
    return 'Classify this user message:\n'
        '"${query.trim()}"\n'
        'Rules:\n'
        '- LIVE_SEARCH: current officeholders, live scores, today/recent news, live prices, weather, current availability/status.\n'
        '- HISTORICAL: past years/events/former leaders.\n'
        '- DEVICE_ACTION: alarm, timer, reminder, device toggle, call, open app.\n'
        '- CLARIFY: too vague to answer without more details.\n'
        '- LOCAL_KNOWLEDGE: timeless concepts, science, coding, math, general facts.';
  }

  /// Parses and validates compact structured classifier output.
  static SearchIntentResult parseClassifierOutput({
    required String rawOutput,
    required String originalQuery,
    required SearchIntentResult fallback,
  }) {
    final categoryMatch = RegExp(
      r'CATEGORY\s*:\s*(LOCAL_KNOWLEDGE|LIVE_SEARCH|HISTORICAL|DEVICE_ACTION|CLARIFY)',
      caseSensitive: false,
    ).firstMatch(rawOutput);
    if (categoryMatch == null) {
      return fallback;
    }

    final category = categoryMatch.group(1)!.toUpperCase();
    final queryMatch = RegExp(
      r'QUERY\s*:\s*([^\r\n]+)',
      caseSensitive: false,
    ).firstMatch(rawOutput);
    final rawQuery = queryMatch?.group(1)?.trim();
    final cleanQuery =
        (rawQuery == null ||
            rawQuery.isEmpty ||
            rawQuery.toUpperCase() == 'NONE')
        ? originalQuery.trim()
        : rawQuery;

    switch (category) {
      case 'LIVE_SEARCH':
        return SearchIntentResult(
          shouldSearch: true,
          intentType: SearchIntentType.timeSensitiveFact,
          query: cleanQuery,
          reason: 'Gemma hybrid classifier identified live/current information need',
          confidence: 0.88,
          decisionSource: 'gemma_classifier',
        );
      case 'HISTORICAL':
        return SearchIntentResult.noSearch(
          originalQuery.trim(),
          intentType: SearchIntentType.historicalResearch,
          reason: 'Gemma hybrid classifier identified historical question',
          decisionSource: 'gemma_classifier',
        );
      case 'DEVICE_ACTION':
        return SearchIntentResult.noSearch(
          originalQuery.trim(),
          intentType: SearchIntentType.deviceAction,
          reason: 'Gemma hybrid classifier identified device action',
          decisionSource: 'gemma_classifier',
        );
      case 'CLARIFY':
        return SearchIntentResult.noSearch(
          originalQuery.trim(),
          intentType: SearchIntentType.ambiguousIntent,
          reason: 'Gemma hybrid classifier requested clarification',
          decisionSource: 'gemma_classifier',
        );
      case 'LOCAL_KNOWLEDGE':
      default:
        return SearchIntentResult.noSearch(
          originalQuery.trim(),
          intentType: SearchIntentType.localKnowledge,
          reason: 'Gemma hybrid classifier confirmed local knowledge',
          decisionSource: 'gemma_classifier',
        );
    }
  }
}
