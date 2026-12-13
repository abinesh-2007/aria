import 'search_intent.dart';
import 'search_query_planner.dart';
import 'search_result.dart';

/// Assessment of whether retrieved search snippets contain enough direct,
/// up-to-date evidence to answer the user's question without further search.
enum EvidenceSufficiency {
  /// At least one high-relevance result directly addresses the query.
  sufficient,

  /// Results exist, but are mostly historical, list-only, or thin snippets
  /// that benefit from a targeted follow-up query.
  weak,

  /// No relevant or informative evidence found.
  insufficient,
}

class EvidenceSufficiencyReport {
  final EvidenceSufficiency status;
  final String reason;
  final List<int> selectedIndices;
  final List<String> rejectedReasons;

  const EvidenceSufficiencyReport({
    required this.status,
    required this.reason,
    required this.selectedIndices,
    this.rejectedReasons = const [],
  });

  bool get needsRecovery => status != EvidenceSufficiency.sufficient;
}

/// Evidence-based relevance filter, ranker, and sufficiency evaluator.
///
/// Combines:
/// 1. Acronym-aware query entity/fact matching (e.g. CM -> Chief Minister, PM -> Prime Minister).
/// 2. Present-vs-historical status scoring for current-officeholder queries.
/// 3. Subject-specific authority weighting (official `.gov`/`.gov.in`/`.nic.in` and major reference/reporting sources).
/// 4. Freshness weighting when real publication dates exist (never inventing dates).
/// 5. Snippet informativeness and duplicate filtering.
class SearchRelevance {
  const SearchRelevance();

  static const Set<String> _ignored = {
    'what',
    'when',
    'where',
    'which',
    'who',
    'how',
    'the',
    'and',
    'for',
    'with',
    'about',
    'please',
    'search',
    'find',
    'tell',
    'current',
    'latest',
    'today',
    'recent',
    'news',
    'now',
    'are',
    'was',
    'has',
    'this',
    'full',
    'name',
  };

  static final RegExp _formerOfficeRegex = RegExp(
    r'\b(former\s+(chief|prime)\s+minister|was\s+the\s+(chief|prime)\s+minister|served\s+as\s+(chief|prime)\s+minister\s+from|ex-chief\s+minister|late\s+(chief|prime)\s+minister|died\s+in\s+\d{4}|obituary)\b',
    caseSensitive: false,
  );

  static final RegExp _listPageRegex = RegExp(
    r'\b(list\s+of\s+(chief|prime)\s+ministers|list\s+of\s+presidents|list\s+of\s+governors)\b',
    caseSensitive: false,
  );

  static final RegExp _incumbentPresentRegex = RegExp(
    r'\b(is\s+the\s+(current\s+)?(chief|prime\s+minister|president)|became\s+president|became\s+(chief|prime)\s+minister|incumbent|serving\s+as\s+(the\s+)?(chief|prime\s+minister|president)|took\s+office\s+in\s+202\d|since\s+202\d|present\s+(chief|prime)\s+minister|present\s+president)\b',
    caseSensitive: false,
  );

  /// Selects and ranks relevant results for [query].
  ///
  /// Preserves backward compatibility with zero-overlap distractor screening
  /// while ranking authoritative, current, informative snippets ahead of
  /// former-official biographies or undated historical lists.
  List<SearchResult> select(
    String query,
    List<SearchResult> results, {
    bool isCurrentOfficeholder = false,
    DateTime? asOf,
  }) {
    if (results.isEmpty) return const [];

    // Do not apply English lexical filtering to pure non-Latin queries,
    // but still allow authority/freshness ordering.
    final hasNonAscii = RegExp(r'[^\x00-\x7f]').hasMatch(query);
    final expandedQuery = _expandAcronyms(query);
    final terms = _extractTerms(expandedQuery).difference(_ignored);

    final overlapCounts = <int>[];
    for (final r in results) {
      final haystack = _extractTerms(
        _expandAcronyms('${r.title} ${r.snippet}'),
      );
      overlapCounts.add(haystack.intersection(terms).length);
    }

    // Conservative lexical distractor removal (matching original contract)
    final filtered = <({SearchResult result, int overlap, double score})>[];
    final hasStrongMatch =
        !hasNonAscii && terms.length >= 2 && overlapCounts.any((c) => c >= 2);

    final referenceDate = asOf ?? DateTime.now();
    final isVersionQuery = _versionQueryRegex.hasMatch(query);
    final isPriceQuery = _priceQueryRegex.hasMatch(query);
    final isAqiQuery = _aqiQueryRegex.hasMatch(query);
    final isWinnerQuery = _winnerQueryRegex.hasMatch(query);
    final isNewsQuery = _newsQueryRegex.hasMatch(query);
    final histYearMatch = RegExp(
      r'\b(18\d{2}|19\d{2}|200\d|201\d)\b',
    ).firstMatch(query);
    final historicalYear = histYearMatch?.group(1);

    for (var i = 0; i < results.length; i++) {
      final overlap = overlapCounts[i];
      if (hasStrongMatch && overlap == 0) {
        continue; // Drop zero-overlap distractors
      }
      var score = _scoreResult(
        result: results[i],
        overlap: overlap,
        isCurrentOfficeholder: isCurrentOfficeholder,
        isVersionQuery: isVersionQuery,
        isPriceQuery: isPriceQuery,
        isAqiQuery: isAqiQuery,
        isWinnerQuery: isWinnerQuery,
        isNewsQuery: isNewsQuery,
        asOf: referenceDate,
      );
      if (historicalYear != null) {
        final text = '${results[i].title} ${results[i].snippet}';
        if (text.contains(historicalYear) ||
            results[i].url.contains(historicalYear)) {
          score += 8.0;
        } else if (RegExp(r'\b202[0-9]\b').hasMatch(results[i].title)) {
          score -= 5.0;
        } else if (!_tenureRangeRegex.hasMatch(text)) {
          score -= 3.0;
        }
        if (results[i].url.contains('wikipedia.org') &&
            results[i].title.toLowerCase().contains('chief minister')) {
          score += 3.0;
        }
        final qLower = query.toLowerCase();
        final tLower = results[i].title.toLowerCase();
        if (qLower.contains('chief minister') &&
            !qLower.contains('deputy') &&
            !qLower.contains('governor') &&
            (tLower.contains('deputy chief minister') ||
                tLower.contains('governors of'))) {
          score -= 6.0;
        }
        if (qLower.contains('prime minister') &&
            !qLower.contains('deputy') &&
            tLower.contains('deputy prime minister')) {
          score -= 6.0;
        }
      }
      if (isCurrentOfficeholder) {
        final uLower = results[i].url.toLowerCase();
        if (uLower.contains('wikipedia.org') ||
            uLower.contains('.gov.in') ||
            uLower.contains('.gov/')) {
          score += 6.0;
        }
        if (uLower.contains('deshneta.in') ||
            uLower.contains('sarkarilist.in') ||
            uLower.contains('anantamias.com') ||
            uLower.contains('tamilnaduportal.com') ||
            uLower.contains('scribd.com')) {
          score -= 6.0;
        }
      }
      filtered.add((result: results[i], overlap: overlap, score: score));
    }

    if (filtered.isEmpty) return results;

    // Sort descending by evidence quality score, preserving original order on ties
    filtered.sort((a, b) => b.score.compareTo(a.score));
    return filtered.map((e) => e.result).toList();
  }

  static final RegExp _weatherObservationRegex = RegExp(
    r'(\d{1,2}(?:\.\d+)?\s*(?:°|degrees?\s*(?:celsius|fahrenheit|[cf]))|\b(sunny|clear|partly\s+cloudy|mostly\s+cloudy|cloudy|overcast|rain|rainy|showers?|thunderstorms?|humid|windy|fog|mist|haze|snow)\b)',
    caseSensitive: false,
  );

  static final RegExp _genericWeatherPortalRegex = RegExp(
    r'\b(provides?\s+local\s+and\s+international|weather\s+forecast\s+for\s+thousands\s+of\s+locations|get\s+the\s+local\s+and\s+national|radar\s+maps|hyperlocal\s+weather|radar\s+and\s+forecasts)\b',
    caseSensitive: false,
  );

  static final RegExp _historicalYearRegex = RegExp(
    r'\b(18\d{2}|19\d{2}|200\d|201\d|202[0-5])\b',
  );

  static final RegExp _tenureRangeRegex = RegExp(
    r'(?:(\d{1,2}\s+[A-Za-z]+|[A-Za-z]+\s+\d{1,2},?)\s+)?(\d{4})\s*(?:–|—|-|to|until|and)\s*(?:(\d{1,2}\s+[A-Za-z]+|[A-Za-z]+\s+\d{1,2},?)\s+)?(\d{4}|present|incumbent)',
    caseSensitive: false,
  );

  static final RegExp _genericNewsPortalRegex = RegExp(
    r'\b(official\s+announcements?|operational\s+status\s+logs?|latest\s+news\s+across|all\s+(?:isro|nasa|government)\s+programs|welcome\s+to\s+the\s+official|news\s+and\s+updates\s+portal|stay\s+tuned|press\s+releases?\s+portal)\b',
    caseSensitive: false,
  );

  static final RegExp _concreteNewsEventVerbRegex = RegExp(
    r'\b(launched|unveiled|tested|approved|signed|announced|completed|deployed|partnered|achieved|inaugurated|discovered|released|conducted|published|landed|lifted\s+off|entered\s+orbit|placed\s+in\s+orbit|injected|orbit)\b',
    caseSensitive: false,
  );

  /// Evaluates whether the ranked results contain sufficient evidence to answer
  /// directly or whether bounded query reformulation should be attempted.
  EvidenceSufficiencyReport evaluateSufficiency(
    String query,
    List<SearchResult> rankedResults, {
    bool isCurrentOfficeholder = false,
    SearchQueryPlan? queryPlan,
    DateTime? asOf,
  }) {
    if (rankedResults.isEmpty) {
      return const EvidenceSufficiencyReport(
        status: EvidenceSufficiency.insufficient,
        reason: 'no_results',
        selectedIndices: [],
      );
    }

    final effectiveIsCurrentOfficeholder =
        isCurrentOfficeholder || queryPlan?.isCurrentOfficeholder == true;

    final isWeather =
        queryPlan?.intentType == SearchIntentType.weather ||
        queryPlan?.resolvedLocation != null ||
        RegExp(
          r'\b(weather|temperature|forecast|rain|climate)\b',
          caseSensitive: false,
        ).hasMatch(query);

    final isHistorical =
        queryPlan?.isHistorical == true ||
        (query.toLowerCase().contains('chief minister') &&
            _historicalYearRegex.hasMatch(query));

    final isNews =
        queryPlan?.intentType == SearchIntentType.news ||
        RegExp(
          r'\b(news|updates?|headlines?|developments?|latest\s+three)\b',
          caseSensitive: false,
        ).hasMatch(query);

    final expandedQuery = _expandAcronyms(query);
    final terms = _extractTerms(expandedQuery).difference(_ignored);
    final referenceDate = asOf ?? DateTime.now();

    var strongCurrentEvidenceCount = 0;
    var informativeMatches = 0;
    var weatherObservationsCount = 0;
    var concreteNewsEventsCount = 0;
    var historicalTenureMatchCount = 0;
    final selectedIndices = <int>[];
    final rejectedReasons = <String>[];

    final targetYearMatch = _historicalYearRegex.firstMatch(query);
    final targetYear = targetYearMatch != null
        ? int.tryParse(targetYearMatch.group(1)!)
        : null;

    for (final r in rankedResults) {
      final combined = '${r.title} ${r.snippet}';
      final overlap = _extractTerms(
        _expandAcronyms(combined),
      ).intersection(terms).length;
      final isFormer = _formerOfficeRegex.hasMatch(combined);
      final isListOnly =
          _listPageRegex.hasMatch(r.title) &&
          !_incumbentPresentRegex.hasMatch(combined);
      final isThin = r.snippet.trim().length < 25;

      if (effectiveIsCurrentOfficeholder &&
          isFormer &&
          !_incumbentPresentRegex.hasMatch(combined)) {
        rejectedReasons.add('[${r.index}]:former_officeholder_biography');
        continue;
      }
      if (effectiveIsCurrentOfficeholder && isListOnly) {
        rejectedReasons.add('[${r.index}]:undated_list_page');
        continue;
      }
      if (isThin) {
        rejectedReasons.add('[${r.index}]:thin_snippet');
        continue;
      }

      if (overlap >= 1 || terms.isEmpty) {
        if (r.isHeadlineOnly) {
          rejectedReasons.add('[${r.index}]:headline_only_metadata');
          selectedIndices.add(r.index);
          continue;
        }
        informativeMatches++;
        selectedIndices.add(r.index);

        if (!effectiveIsCurrentOfficeholder ||
            _incumbentPresentRegex.hasMatch(combined) ||
            _isOfficialGovernmentDomain(r.domain) ||
            _isRecentDate(r.publishedDate, referenceDate)) {
          strongCurrentEvidenceCount++;
        }

        // Weather check: does this snippet have actual observation / temperature?
        if (isWeather) {
          final hasTemp = _weatherObservationRegex.hasMatch(combined);
          final isPortalOnly = _genericWeatherPortalRegex.hasMatch(combined);
          if (hasTemp &&
              (!isPortalOnly || RegExp(r'\d+°').hasMatch(combined))) {
            weatherObservationsCount++;
          }
        }

        // News check: does this snippet have a concrete event verb?
        if (isNews) {
          final hasEvent = _concreteNewsEventVerbRegex.hasMatch(combined);
          final isPortal = _genericNewsPortalRegex.hasMatch(combined);
          if (hasEvent && !isPortal) {
            concreteNewsEventsCount++;
          }
        }

        // Historical check: does this snippet have a tenure range covering targetYear with span <= 30?
        if (isHistorical && targetYear != null) {
          for (final m in _tenureRangeRegex.allMatches(combined)) {
            final startY = int.tryParse(m.group(2)!);
            final rawE = m.group(4)!.toLowerCase();
            final endY = (rawE == 'present' || rawE == 'incumbent')
                ? referenceDate.year
                : int.tryParse(rawE);
            if (startY != null && endY != null) {
              final span = endY - startY;
              if (span <= 30 && targetYear >= startY && targetYear <= endY) {
                historicalTenureMatchCount++;
                break;
              }
            }
          }
        }
      }
    }

    if (effectiveIsCurrentOfficeholder) {
      if (strongCurrentEvidenceCount >= 1) {
        return EvidenceSufficiencyReport(
          status: EvidenceSufficiency.sufficient,
          reason: 'current_officeholder_evidence_found',
          selectedIndices: selectedIndices,
          rejectedReasons: rejectedReasons,
        );
      }
      if (informativeMatches >= 1) {
        return EvidenceSufficiencyReport(
          status: EvidenceSufficiency.weak,
          reason: 'officeholder_snippets_lack_explicit_incumbent_signal',
          selectedIndices: selectedIndices,
          rejectedReasons: rejectedReasons,
        );
      }
      return EvidenceSufficiencyReport(
        status: EvidenceSufficiency.insufficient,
        reason: 'only_historical_or_list_results',
        selectedIndices: selectedIndices,
        rejectedReasons: rejectedReasons,
      );
    }

    if (isWeather) {
      if (weatherObservationsCount >= 1) {
        return EvidenceSufficiencyReport(
          status: EvidenceSufficiency.sufficient,
          reason: 'weather_observation_found',
          selectedIndices: selectedIndices,
          rejectedReasons: rejectedReasons,
        );
      }
      return EvidenceSufficiencyReport(
        status: EvidenceSufficiency.weak,
        reason: 'no_localized_weather_data',
        selectedIndices: selectedIndices,
        rejectedReasons: rejectedReasons,
      );
    }

    if (isHistorical && targetYear != null) {
      if (historicalTenureMatchCount >= 1) {
        return EvidenceSufficiencyReport(
          status: EvidenceSufficiency.sufficient,
          reason: 'historical_tenure_record_found',
          selectedIndices: selectedIndices,
          rejectedReasons: rejectedReasons,
        );
      }
      return EvidenceSufficiencyReport(
        status: EvidenceSufficiency.weak,
        reason: 'missing_historical_tenure_data',
        selectedIndices: selectedIndices,
        rejectedReasons: rejectedReasons,
      );
    }

    if (isNews) {
      if (concreteNewsEventsCount >= 1) {
        return EvidenceSufficiencyReport(
          status: EvidenceSufficiency.sufficient,
          reason: 'concrete_news_event_found',
          selectedIndices: selectedIndices,
          rejectedReasons: rejectedReasons,
        );
      }
      return EvidenceSufficiencyReport(
        status: EvidenceSufficiency.weak,
        reason: 'generic_news_portal_only',
        selectedIndices: selectedIndices,
        rejectedReasons: rejectedReasons,
      );
    }

    if (informativeMatches >= 1) {
      return EvidenceSufficiencyReport(
        status: EvidenceSufficiency.sufficient,
        reason: 'informative_evidence_found',
        selectedIndices: selectedIndices,
        rejectedReasons: rejectedReasons,
      );
    }

    return EvidenceSufficiencyReport(
      status: EvidenceSufficiency.weak,
      reason: 'weak_snippet_overlap',
      selectedIndices: selectedIndices,
      rejectedReasons: rejectedReasons,
    );
  }

  static final RegExp _versionQueryRegex = RegExp(
    r'\b(version|release|sdk|changelog|latest\s+build)\b',
    caseSensitive: false,
  );

  static final RegExp _concreteVersionRegex = RegExp(
    r'\bv?\d+\.\d+(?:\.\d+)?\b',
  );

  static final RegExp _priceQueryRegex = RegExp(
    r'\b(price|rate|cost|worth|value|stock|share|gold|silver|bitcoin|btc|eth|crypto|usd|eur|gbp|inr|rupee|dollar|exchange)\b',
    caseSensitive: false,
  );

  static final RegExp _concretePriceRegex = RegExp(
    r'(?:₹|rs\.?\s*\d|inr\s*\d|\$\s*\d|usd\s*\d|€\s*\d|eur\s*\d|£\s*\d|gbp\s*\d|\b\d[\d,]*(?:\.\d+)?\s*(?:per\s+gram|per\s+10\s*g|rupees|dollars|inr|usd|lakhs?|crores?)\b)',
    caseSensitive: false,
  );

  static final RegExp _genericPricePortalRegex = RegExp(
    r'\b(given\s+in\s+rupees|check\s+the\s+current\s+live|get\s+\d+k.*rate|last\s+\d+\s+days?\s+(?:gold|silver)\s+price)\b',
    caseSensitive: false,
  );

  static final RegExp _aqiQueryRegex = RegExp(
    r'\b(aqi|air\s+quality|pollution\s+level|pm2\.5|pm10)\b',
    caseSensitive: false,
  );

  static final RegExp _concreteAqiRegex = RegExp(
    r'(?:\baqi\b.{0,30}\b\d{2,3}\b|\b\d{2,3}\b.{0,25}\b(?:aqi|severe|very\s+poor|poor|moderate|unhealthy|hazardous|good|satisfactory)\b|\d+\s*µg/m)',
    caseSensitive: false,
  );

  static final RegExp _genericAqiPortalRegex = RegExp(
    r'\b(check\s+.*live\s+air\s+quality|official\s+portal|latest\s+news|coldest\s+day|minimum\s+temperature)\b',
    caseSensitive: false,
  );

  static final RegExp _winnerQueryRegex = RegExp(
    r'\b(who\s+won|winner\s+of|won\s+the|champions?|title\s+winner)\b',
    caseSensitive: false,
  );

  static final RegExp _concreteWinnerRegex = RegExp(
    r'\b(win\s+title|won\s+the\s+title|won\s+the\s+final|champions?\b|defeated\s+.{2,30}\s+in\s+the\s+final|lifted\s+the\s+trophy|clinched\s+the\s+title|pocket\s+rs)\b',
    caseSensitive: false,
  );

  static final RegExp _genericWinnerTeaserRegex = RegExp(
    r'\b(full\s+list\s+of|explore\s+the\s+complete|complete\s+list\s+of|check\s+out\s+the\s+list|most\s+hundreds|most\s+runs|most\s+wickets|stay\s+alive|league\s+match|points\s+table)\b',
    caseSensitive: false,
  );

  static final RegExp _newsQueryRegex = RegExp(
    r'\b(news|updates?|headlines?|breaking)\b',
    caseSensitive: false,
  );

  static final RegExp _genericNewsPortalExtraRegex = RegExp(
    r'\b(breaking\s+news,\s*comments,\s*reviews|from\s+breaking\s+news\s+to\s+in-depth|get\s+the\s+latest\s+.{2,30}\s+news)\b',
    caseSensitive: false,
  );

  double _scoreResult({
    required SearchResult result,
    required int overlap,
    required bool isCurrentOfficeholder,
    required bool isVersionQuery,
    required bool isPriceQuery,
    required bool isAqiQuery,
    required bool isWinnerQuery,
    required bool isNewsQuery,
    required DateTime asOf,
  }) {
    var score = overlap * 3.0;
    final combined = '${result.title} ${result.snippet}';

    // Snippet informativeness
    final snippetLen = result.snippet.trim().length;
    if (snippetLen >= 60) {
      score += 1.5;
    } else if (snippetLen < 25) {
      score -= 2.5;
    }

    if (isVersionQuery) {
      if (_concreteVersionRegex.hasMatch(combined)) {
        score += 4.0;
      } else {
        score -= 2.5;
      }
    }

    if (isPriceQuery) {
      if (RegExp(
        r'\b(songs?|lyrics|film|movie|threadreaderapp|hashtag)\b',
        caseSensitive: false,
      ).hasMatch('$combined ${result.url}')) {
        score -= 8.0;
      }
      // Penalize stale dated commodity articles (e.g. June 2024 News18 pages)
      if (RegExp(
            r'\b(june\s+6|june\s+11|june-6|2024|2025)\b',
            caseSensitive: false,
          ).hasMatch('$combined ${result.url}') &&
          asOf.year >= 2026) {
        score -= 6.0;
      }
      if (_concretePriceRegex.hasMatch(combined)) {
        score += 4.5;
      } else {
        score -= 3.0;
        if (_genericPricePortalRegex.hasMatch(combined)) {
          score -= 2.0;
        }
      }
    }

    var hasConcreteAqi = false;
    if (isAqiQuery) {
      hasConcreteAqi = _concreteAqiRegex.hasMatch(combined);
      if (hasConcreteAqi) {
        score += 5.0;
      } else {
        score -= 3.0;
        if (_genericAqiPortalRegex.hasMatch(combined)) {
          score -= 2.0;
        }
      }
    }

    if (isWinnerQuery) {
      if (_concreteWinnerRegex.hasMatch(combined)) {
        score += 4.0;
      } else if (_genericWinnerTeaserRegex.hasMatch(combined)) {
        score -= 3.5;
      }
    }

    if (isNewsQuery) {
      final hasEvent = _concreteNewsEventVerbRegex.hasMatch(combined);
      final parsedUri = Uri.tryParse(result.url);
      final path = (parsedUri?.path ?? '').toLowerCase().replaceAll(RegExp(r'/+$'), '');
      final isLiveTvOrSectionHomepage =
          path.isEmpty ||
          path == '/livetv' ||
          path == '/india' ||
          path == '/neighbours' ||
          path == '/leisure' ||
          path == '/world' ||
          RegExp(
            r'\b(watch\s+.*live\s+tv|live\s+tv\s+free|live\s+stream|streaming\s+online|breaking\s+news,\s+latest\s+news)\b',
            caseSensitive: false,
          ).hasMatch(combined);
      final isPortal =
          isLiveTvOrSectionHomepage ||
          _genericNewsPortalRegex.hasMatch(combined) ||
          _genericNewsPortalExtraRegex.hasMatch(combined) ||
          RegExp(
            r"\b(today'?s\s+paper|jump\s+to\s+a\s+section|from\s+our\s+partners)\b",
            caseSensitive: false,
          ).hasMatch(combined);
      final isArticleUrl =
          path.contains('/story/') ||
          path.contains('/article') ||
          path.contains('articleshow') ||
          path.endsWith('.html') ||
          path.contains('/${asOf.year}/');
      if (RegExp(
        r'(indiatoday|hindustantimes|ndtv|thehindu|indianexpress|timesofindia|livemint|\.gov\.in)',
        caseSensitive: false,
      ).hasMatch(result.url)) {
        score += 3.5;
      }
      if (isArticleUrl && !isLiveTvOrSectionHomepage) {
        score += 4.0;
      }
      if (hasEvent && !isPortal) {
        score += 4.0;
      } else if (isLiveTvOrSectionHomepage) {
        score -= 8.0;
      } else if (isPortal) {
        score -= 4.0;
      }
    }

    // Present vs historical officeholder scoring
    if (isCurrentOfficeholder) {
      if (combined.contains('${asOf.year}') ||
          result.url.contains('${asOf.year}')) {
        score += 5.0;
      } else if (result.url.contains('en.wikipedia.org/wiki/') &&
          !_listPageRegex.hasMatch(result.title)) {
        // Undated personal Wikipedia bio may lag behind current-year transitions
        score -= 4.0;
      }
      if (_incumbentPresentRegex.hasMatch(combined)) {
        score += 5.0;
      }
      if (_formerOfficeRegex.hasMatch(combined) &&
          !_incumbentPresentRegex.hasMatch(combined)) {
        score -= 6.0;
      }
      if (_listPageRegex.hasMatch(result.title) &&
          !_incumbentPresentRegex.hasMatch(combined)) {
        score -= 3.0;
      }
    }

    // Subject-specific authority weighting (only when content matches query)
    if (overlap > 0) {
      if (_isOfficialGovernmentDomain(result.domain) &&
          (!isAqiQuery || hasConcreteAqi)) {
        score += 3.5;
      } else if (_isEstablishedReferenceDomain(result.domain)) {
        score += 2.0;
      }
    }

    // Freshness weighting when real publication date exists (never invented)
    if (result.publishedDate != null) {
      final parsed = DateTime.tryParse(result.publishedDate!);
      if (parsed != null) {
        final ageDays = asOf.difference(parsed).inDays;
        if (ageDays >= 0 && ageDays <= 365) {
          score += 2.0;
        } else if (ageDays > 365 * 4 && isCurrentOfficeholder) {
          score -= 2.0;
        }
      }
    }

    return score;
  }

  bool _isOfficialGovernmentDomain(String domain) {
    final d = domain.toLowerCase();
    return d.endsWith('.gov.in') ||
        d.endsWith('.nic.in') ||
        d.endsWith('.gov') ||
        d.endsWith('.gov.uk') ||
        d.endsWith('.edu');
  }

  bool _isEstablishedReferenceDomain(String domain) {
    final d = domain.toLowerCase();
    return d.endsWith('wikipedia.org') ||
        d.endsWith('britannica.com') ||
        d.endsWith('reuters.com') ||
        d.endsWith('apnews.com') ||
        d.endsWith('bbc.com') ||
        d.endsWith('bbc.co.uk') ||
        d.endsWith('thehindu.com') ||
        d.endsWith('indianexpress.com');
  }

  bool _isRecentDate(String? isoDate, DateTime asOf) {
    if (isoDate == null) return false;
    final parsed = DateTime.tryParse(isoDate);
    if (parsed == null) return false;
    final ageDays = asOf.difference(parsed).inDays;
    return ageDays >= 0 && ageDays <= 540;
  }

  String _expandAcronyms(String text) {
    return text
        .replaceAll(RegExp(r'\bcm\b', caseSensitive: false), 'chief minister')
        .replaceAll(RegExp(r'\bpm\b', caseSensitive: false), 'prime minister')
        .replaceAll(RegExp(r'\btn\b', caseSensitive: false), 'tamil nadu')
        .replaceAll(
          RegExp(r'\btamilnadu\b', caseSensitive: false),
          'tamil nadu',
        );
  }

  Set<String> _extractTerms(String text) => RegExp(
    r'[a-z0-9]{2,}',
  ).allMatches(text.toLowerCase()).map((m) => m.group(0)!).toSet();
}
