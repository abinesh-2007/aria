/// Domain model for deterministic structured facts extracted from search evidence.
///
/// Provides explicit evidence categories, exact source provenance, and
/// temporal intervals without arbitrary numeric confidence scores.
library;

/// Explicit factual sufficiency status of an extracted fact or search turn.
enum FactSufficiency {
  /// Directly supported by explicit evidence with clear provenance.
  directlySupported,

  /// Partially supported; some attributes confirmed but lacks complete detail.
  partiallySupported,

  /// Conflicting claims detected across different sources.
  conflicting,

  /// Available evidence lacks the necessary facts to answer the question.
  insufficient,
}

/// Category of the extracted factual query.
enum FactCategory {
  /// Historical officeholder tenure with start and end dates/years.
  historicalTenure,

  /// Current officeholder (distinguishing incumbent from candidate or former).
  currentOfficeholder,

  /// Weather conditions, temperature, and location observations.
  weather,

  /// Discrete news developments, event dates, and publication timestamps.
  news,

  /// Normalized commodity or market price quotations with unit, purity, and date.
  commodityPrice,

  /// General entity-attribute declarative fact.
  general,
}

/// Standardized diagnostic reason codes for rejection or sufficiency states.
abstract final class FactDiagnosticReason {
  static const String invalidHistoricalRecord = 'invalidHistoricalRecord';
  static const String pageRangeMistakenForTenure = 'pageRangeMistakenForTenure';
  static const String genericNewsDescription = 'genericNewsDescription';
  static const String missingNewsEvent = 'missingNewsEvent';
  static const String missingNewsDate = 'missingNewsDate';
  static const String noLocalizedWeatherData = 'noLocalizedWeatherData';
  static const String staleWeatherObservation = 'staleWeatherObservation';
  static const String staleSource = 'staleSource';
  static const String insufficientRequestedAttribute =
      'insufficientRequestedAttribute';
  static const String unsupportedClaim = 'unsupportedClaim';
  static const String citationValidButClaimUnsupported =
      'citationValidButClaimUnsupported';
  static const String needsSourceEnrichment = 'needsSourceEnrichment';
  static const String evidenceRecoveryExhausted = 'evidenceRecoveryExhausted';
}

/// Single structured fact extracted from a verified search source or page.
class ExtractedFact {
  /// Category of the extracted fact.
  final FactCategory category;

  /// Primary subject of the query (e.g. "Chief Minister of Tamil Nadu", "Chennai", "ISRO").
  final String subject;

  /// Specific requested attribute (e.g. "officeholder", "temperature", "launch update").
  final String attribute;

  /// Requested or relevant temporal scope (e.g. "1995", "current", "this week").
  final String? temporalScope;

  /// Extracted answer candidate (e.g. "J. Jayalalithaa", "31°C, Partly Cloudy", "Aditya-L1 insertion").
  final String answerCandidate;

  /// Index of the supporting source (1-based, matches [SearchResult.index]).
  final int sourceIndex;

  /// Provenance URL of the supporting source.
  final String sourceUrl;

  /// Exact supporting text span or table row from which the fact was extracted.
  final String supportingText;

  /// Publication date of the source if available (never invented).
  final String? publishedDate;

  /// Sufficiency level of the supporting evidence.
  final FactSufficiency sufficiency;

  /// Whether conflicting claims were detected for this fact.
  final bool hasContradiction;

  /// Details of any detected contradiction.
  final String? contradictionDetails;

  /// Fine-grained diagnostic reason code for validation tracking.
  final String? diagnosticReason;

  // Specific structured fields for historical tenures:
  final int? tenureStartYear;
  final int? tenureEndYear;
  final String? tenureRawSpan;

  // Specific structured fields for weather:
  final double? temperature;
  final String? temperatureUnit; // 'C' or 'F'
  final String? weatherCondition;

  // Specific structured fields for commodity / numeric facts:
  final double? numericValue;
  final double? normalizedNumericValue;
  final String? currency;
  final String? measurementUnit;
  final String? purity;

  const ExtractedFact({
    required this.category,
    required this.subject,
    required this.attribute,
    this.temporalScope,
    required this.answerCandidate,
    required this.sourceIndex,
    required this.sourceUrl,
    required this.supportingText,
    this.publishedDate,
    required this.sufficiency,
    this.hasContradiction = false,
    this.contradictionDetails,
    this.diagnosticReason,
    this.tenureStartYear,
    this.tenureEndYear,
    this.tenureRawSpan,
    this.temperature,
    this.temperatureUnit,
    this.weatherCondition,
    this.numericValue,
    this.normalizedNumericValue,
    this.currency,
    this.measurementUnit,
    this.purity,
  });

  @override
  String toString() {
    return 'ExtractedFact(category: ${category.name}, subject: "$subject", '
        'candidate: "$answerCandidate", source: [$sourceIndex], sufficiency: ${sufficiency.name})';
  }
}

/// Complete report of structured facts extracted from search results.
class StructuredFactReport {
  /// All extracted candidate facts.
  final List<ExtractedFact> facts;

  /// Overall sufficiency of the evidence.
  final FactSufficiency overallSufficiency;

  /// Concise human-readable summary of the factual findings.
  final String summary;

  /// Diagnostic reason code explaining the overall sufficiency outcome.
  final String? diagnosticReason;

  /// Deterministically formatted direct grounded answer with citations,
  /// used for SearchAnswerGuard fallback when Gemma generates a search promise.
  final String? directGroundedAnswer;

  const StructuredFactReport({
    required this.facts,
    required this.overallSufficiency,
    required this.summary,
    this.diagnosticReason,
    this.directGroundedAnswer,
  });

  /// True if at least one directly supported fact exists with no unresolved contradictions.
  bool get hasDirectlySupportedFact =>
      overallSufficiency == FactSufficiency.directlySupported &&
      facts.any((f) => f.sufficiency == FactSufficiency.directlySupported);

  /// Empty report when no sources or facts were available.
  static const empty = StructuredFactReport(
    facts: [],
    overallSufficiency: FactSufficiency.insufficient,
    summary: 'No facts extracted.',
    diagnosticReason: FactDiagnosticReason.insufficientRequestedAttribute,
  );
}
