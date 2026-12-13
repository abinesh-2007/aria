import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'search_answer_guard.dart';
import 'search_intent.dart';
import 'search_state.dart';

/// Comprehensive snapshot of a single search pipeline execution turn.
///
/// Captures timing, classification, search retrieval, webpage reading,
/// fact extraction, Gemma generation latency, and Answer Guard validation
/// without logging sensitive private chats, attachments, or system instructions.
class SearchDiagnosticTurn {
  final String id;
  final DateTime timestamp;
  final String userQuery;
  final String detectedLanguage;
  final SearchIntentType intentType;
  final double intentConfidence;
  final bool shouldSearch;
  final String decisionSource;
  final String? classificationReason;
  final String? resolvedLocation;

  // Hybrid Classifier Telemetry
  final bool classifierInvoked;
  final int classifierLatencyMs;
  final bool classifierTimedOut;
  final bool classifierValidOutput;

  // Query planning
  final String? primaryQuery;
  final List<String> recoveryQueries;
  final int executedQueriesCount;

  // SearchMob execution
  final String? providerInvoked;
  final int searchMobLatencyMs;
  final String searchMobStatus;
  final int? searchMobStatusCode;
  final int searchMobResultsCount;
  final List<String> resultTitles;
  final List<String> resultUrls;
  final Map<String, String> citationMap;
  final String? searchMobDidYouMean;
  final String? searchMobShowingResultsFor;

  // SourcePageReader execution
  final int sourcePageReaderLatencyMs;
  final int sourcePagesAttempted;
  final int sourcePagesEnriched;

  // StructuredFactExtractor execution
  final int factsExtractedCount;
  final List<String> factCategories;
  final bool hasDirectlySupportedFact;
  final String? directGroundedAnswerSnippet;
  final String? sufficiencyStatus;
  final String? sufficiencyReason;

  // Gemma Prompt & Evidence
  final int evidencePromptChars;
  final int estimatedEvidenceTokens;
  final int searchSourcesCount;

  // Gemma Inference Timings
  final int? gemmaTtftMs; // Time To First Token
  final int? gemmaTotalLatencyMs;
  final int gemmaTokensGenerated;

  // Guard & Response
  final SearchValidationDecision? guardDecision;
  final String? guardReason;
  final bool wasNormalized;
  final String finalAnswerSnippet;
  final SearchExecutionState finalSearchState;
  final String failureCategory;
  final int totalPipelineLatencyMs;
  final String? errorMessage;

  const SearchDiagnosticTurn({
    required this.id,
    required this.timestamp,
    required this.userQuery,
    required this.detectedLanguage,
    required this.intentType,
    required this.intentConfidence,
    required this.shouldSearch,
    this.decisionSource = 'rules',
    this.classificationReason,
    this.resolvedLocation,
    this.classifierInvoked = false,
    this.classifierLatencyMs = 0,
    this.classifierTimedOut = false,
    this.classifierValidOutput = false,
    this.primaryQuery,
    this.recoveryQueries = const [],
    this.executedQueriesCount = 0,
    this.providerInvoked,
    this.searchMobLatencyMs = 0,
    this.searchMobStatus = 'none',
    this.searchMobStatusCode,
    this.searchMobResultsCount = 0,
    this.resultTitles = const [],
    this.resultUrls = const [],
    this.citationMap = const {},
    this.searchMobDidYouMean,
    this.searchMobShowingResultsFor,
    this.sourcePageReaderLatencyMs = 0,
    this.sourcePagesAttempted = 0,
    this.sourcePagesEnriched = 0,
    this.factsExtractedCount = 0,
    this.factCategories = const [],
    this.hasDirectlySupportedFact = false,
    this.directGroundedAnswerSnippet,
    this.sufficiencyStatus,
    this.sufficiencyReason,
    this.evidencePromptChars = 0,
    this.estimatedEvidenceTokens = 0,
    this.searchSourcesCount = 0,
    this.gemmaTtftMs,
    this.gemmaTotalLatencyMs,
    this.gemmaTokensGenerated = 0,
    this.guardDecision,
    this.guardReason,
    this.wasNormalized = false,
    this.finalAnswerSnippet = '',
    required this.finalSearchState,
    this.failureCategory = 'none',
    required this.totalPipelineLatencyMs,
    this.errorMessage,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'timestamp': timestamp.toIso8601String(),
      'userQuery': userQuery,
      'detectedLanguage': detectedLanguage,
      'intent': {
        'type': intentType.name,
        'confidence': intentConfidence,
        'shouldSearch': shouldSearch,
        'decisionSource': decisionSource,
        if (classificationReason != null) 'reason': classificationReason,
        if (resolvedLocation != null) 'resolvedLocation': resolvedLocation,
      },
      'queryPlanning': {
        'primaryQuery': primaryQuery,
        'recoveryQueries': recoveryQueries,
        'executedQueriesCount': executedQueriesCount,
      },
      'searchMob': {
        if (providerInvoked != null) 'providerInvoked': providerInvoked,
        'latencyMs': searchMobLatencyMs,
        'status': searchMobStatus,
        'statusCode': searchMobStatusCode,
        'resultsCount': searchMobResultsCount,
        if (resultTitles.isNotEmpty) 'resultTitles': resultTitles,
        if (resultUrls.isNotEmpty) 'resultUrls': resultUrls,
        if (citationMap.isNotEmpty) 'citationMap': citationMap,
        if (searchMobDidYouMean != null) 'didYouMean': searchMobDidYouMean,
        if (searchMobShowingResultsFor != null)
          'showingResultsFor': searchMobShowingResultsFor,
      },
      'sourcePageReader': {
        'latencyMs': sourcePageReaderLatencyMs,
        'pagesAttempted': sourcePagesAttempted,
        'pagesEnriched': sourcePagesEnriched,
      },
      'structuredFacts': {
        'count': factsExtractedCount,
        'categories': factCategories,
        'hasDirectlySupportedFact': hasDirectlySupportedFact,
        if (directGroundedAnswerSnippet != null)
          'directGroundedAnswer': directGroundedAnswerSnippet,
        if (sufficiencyStatus != null) 'sufficiencyStatus': sufficiencyStatus,
        if (sufficiencyReason != null) 'sufficiencyReason': sufficiencyReason,
      },
      'evidence': {
        'promptChars': evidencePromptChars,
        'estimatedTokens': estimatedEvidenceTokens,
        'sourcesCount': searchSourcesCount,
      },
      'gemma': {
        'ttftMs': gemmaTtftMs,
        'totalLatencyMs': gemmaTotalLatencyMs,
        'tokensGenerated': gemmaTokensGenerated,
      },
      'answerGuard': {
        'decision': guardDecision?.name,
        'reason': guardReason,
        'wasNormalized': wasNormalized,
      },
      'outcome': {
        'searchState': finalSearchState.name,
        'failureCategory': failureCategory,
        'totalLatencyMs': totalPipelineLatencyMs,
        'finalAnswerSnippet': finalAnswerSnippet.length > 300
            ? '${finalAnswerSnippet.substring(0, 300)}...'
            : finalAnswerSnippet,
        if (errorMessage != null) 'error': errorMessage,
      },
    };
  }
}

/// Service that retains recent search diagnostic records in memory
/// and provides export functionality for on-device QA and user acceptance.
class SearchDiagnosticsNotifier extends Notifier<List<SearchDiagnosticTurn>> {
  static const int defaultMaxTurns = 25;

  final int maxTurns;
  final List<SearchDiagnosticTurn> _turns = [];

  SearchDiagnosticsNotifier({this.maxTurns = defaultMaxTurns});

  @override
  List<SearchDiagnosticTurn> build() => List.unmodifiable(_turns);

  /// Read-only view of recent turns, newest first.
  List<SearchDiagnosticTurn> get recentTurns =>
      List.unmodifiable(_turns.reversed);

  /// Number of turns currently stored.
  int get turnCount => _turns.length;

  /// Records a completed search turn.
  void recordTurn(SearchDiagnosticTurn turn) {
    _turns.add(turn);
    if (_turns.length > maxTurns) {
      _turns.removeRange(0, _turns.length - maxTurns);
    }
    try {
      state = List.unmodifiable(_turns);
    } catch (_) {
      // Standalone unit test instantiation without ProviderContainer
    }
  }

  /// Clears all recorded diagnostics.
  void clear() {
    _turns.clear();
    try {
      state = const [];
    } catch (_) {
      // Standalone unit test instantiation without ProviderContainer
    }
  }

  /// Serializes all recorded turns into a formatted JSON string
  /// ready for clipboard export or local diagnostics file saving.
  String exportJson({bool pretty = true}) {
    final payload = {
      'exportedAt': DateTime.now().toIso8601String(),
      'service': 'Aria Search Diagnostics',
      'totalTurns': _turns.length,
      'turns': _turns.map((t) => t.toJson()).toList(),
    };

    if (pretty) {
      const encoder = JsonEncoder.withIndent('  ');
      return encoder.convert(payload);
    }
    return jsonEncode(payload);
  }
}

/// Riverpod provider for the singleton [SearchDiagnosticsNotifier].
final searchDiagnosticsProvider =
    NotifierProvider<SearchDiagnosticsNotifier, List<SearchDiagnosticTurn>>(() {
      return SearchDiagnosticsNotifier();
    });
