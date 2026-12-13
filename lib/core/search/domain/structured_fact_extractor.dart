/// Deterministic, evidence-grounded structured fact extractor for ARIA SearchMob.
///
/// Extracts verified entity-attribute relationships, historical tenure date intervals,
/// current officeholder statuses, weather observations, and news developments from
/// retrieved search snippets and enriched webpage contents.
///
/// Operates without arbitrary numeric confidence scores, maintaining strict
/// source provenance and explicit sufficiency states.
library;

import 'search_intent.dart';
import 'search_query_planner.dart';
import 'search_result.dart';
import 'structured_fact.dart';

class StructuredFactExtractor {
  const StructuredFactExtractor();

  static const Set<String> _nonPersonWords = {
    'list',
    'the',
    'chief',
    'prime',
    'minister',
    'ministers',
    'president',
    'governor',
    'state',
    'government',
    'assembly',
    'official',
    'party',
    'timeline',
    'table',
    'history',
    'article',
    'wikipedia',
    'india',
    'tamil',
    'nadu',
    'office',
    'tenure',
    'incumbent',
    'former',
    'present',
    'and',
    'from',
    'between',
    'served',
    'took',
    'held',
    'term',
    'years',
    'dates',
    'name',
    'details',
    'notes',
    'image',
    'photo',
    'constituency',
    'election',
    'general',
    'all',
    'past',
    'head',
    'portal',
    'index',
    'who',
    'what',
    'which',
    'when',
    'where',
    'how',
    'why',
    'january',
    'february',
    'march',
    'april',
    'may',
    'june',
    'july',
    'august',
    'september',
    'october',
    'november',
    'december',
    'ministry',
    'first',
    'second',
    'third',
    'fourth',
    'fifth',
    'sixth',
    'sworn',
    'updated',
    'posted',
    'published',
    'edited',
  };

  static final RegExp _listHeadingRegex = RegExp(
    r'\b(list\s+of|timeline\s+of|history\s+of|table\s+of|index\s+of|all\s+past)\b',
    caseSensitive: false,
  );

  static final RegExp _historicalYearRegex = RegExp(
    r'\b(18\d{2}|19\d{2}|200\d|201\d|202[0-5])\b',
  );

  static final RegExp _tenureRangeRegex = RegExp(
    r'(?:(\d{1,2}\s+[A-Za-z]+|[A-Za-z]+\s+\d{1,2},?)\s+)?(\d{4})\s*(?:–|—|-|\||to|until|and)\s*(?:(\d{1,2}\s+[A-Za-z]+|[A-Za-z]+\s+\d{1,2},?)\s+)?(\d{4}|present|incumbent)',
    caseSensitive: false,
  );

  static final RegExp _incumbentSignalRegex = RegExp(
    r'\b(is\s+the\s+(?:current\s+)?(?:chief|prime)\s+minister|is\s+the\s+(?:current\s+)?president|became\s+(?:the\s+)?president|became\s+(?:the\s+)?(?:chief|prime)\s+minister|incumbent|serving\s+as\s+(?:the\s+)?(?:chief|prime)\s+minister|serving\s+as\s+(?:the\s+)?president|took\s+office\s+(?:on|in)\s+202\d|assumed\s+office\s+(?:on|in)\s+202\d|since\s+202\d|present\s+(?:chief|prime)\s+minister|present\s+president)\b',
    caseSensitive: false,
  );

  static final RegExp _candidateOrSpeculativeRegex = RegExp(
    r'\b(candidate\s+for|aspirant|aiming\s+to\s+become|prospective|assembly\s+elections?|campaign|will\s+become|actor-turned-politician|party\s+chief|party\s+president|launched\s+party|entry\s+into\s+politics)\b',
    caseSensitive: false,
  );

  static final RegExp _formerOfficialRegex = RegExp(
    r'\b(former\s+(?:chief|prime)\s+minister|ex-chief\s+minister|late\s+(?:chief|prime)\s+minister|died\s+in\s+\d{4}|passed\s+away\s+in\s+\d{4}|obituary|was\s+the\s+chief\s+minister\s+from\s+\d{4}\s+to\s+\d{4}|predecessor)\b',
    caseSensitive: false,
  );

  static final RegExp _weatherTemperatureRegex = RegExp(
    r'(\d{1,2}(?:\.\d+)?)\s*(?:°\s*([CFcf])|degrees?\s*(?:celsius|fahrenheit|([CFcf]))|°)',
  );

  static final RegExp _weatherConditionRegex = RegExp(
    r'\b(sunny|clear|partly\s+cloudy|mostly\s+cloudy|cloudy|overcast|rain|rainy|showers?|thunderstorms?|humid|windy|fog|mist|smoky\s+haze|haze|snow)\b',
    caseSensitive: false,
  );

  static final RegExp _genericWeatherPortalRegex = RegExp(
    r'\b(provides?\s+local\s+and\s+international|weather\s+forecast\s+for\s+thousands\s+of\s+locations|get\s+the\s+local\s+and\s+national|radar\s+maps|hyperlocal\s+weather|radar\s+and\s+forecasts|hourly\s+temperatures?|weekly\s+forecast|real-?time\s+weather\s+updates|check\s+current\s+conditions|10-?day\s+(?:and\s+)?(?:weather\s+)?forecast|16-?day\s+outlook)\b',
    caseSensitive: false,
  );

  /// Menu/SEO phrases on weather portals that mention "rain" or "wind" as
  /// feature labels rather than an actual weather observation.
  static final RegExp _weatherMenuNoiseRegex = RegExp(
    r'\b(?:chances?\s+of\s+rain|rain\s+chances?|rain\s+probability|rain\s+radar|precipitation\s+radar|rain\s+forecast|rain\s+alerts?|rainfall|monsoon|rainy\s+season|wind\s+speed|air\s+quality)\b',
    caseSensitive: false,
  );

  static final RegExp _genericNewsPortalRegex = RegExp(
    r'\b(official\s+announcements?|operational\s+status\s+logs?|latest\s+news\s+across|all\s+(?:isro|nasa|government)\s+programs|welcome\s+to\s+the\s+official|news\s+and\s+updates\s+portal|stay\s+tuned|press\s+releases?\s+portal)\b',
    caseSensitive: false,
  );

  static final RegExp _concreteNewsEventVerbRegex = RegExp(
    r'\b(launched|unveiled|tested|approved|signed|announced|completed|deployed|partnered|achieved|inaugurated|discovered|released|conducted|published|landed|lifted\s+off|entered\s+orbit|placed\s+in\s+orbit|injected|orbit|returned|passed|tabled|protested|opposed|warned|urged|arrested|killed|resigned|won|declined|rose|fell|opened)\b',
    caseSensitive: false,
  );

  /// Extracts structured facts from [sources] according to the [queryPlan] and [query].
  StructuredFactReport extract({
    required String query,
    required SearchQueryPlan queryPlan,
    required List<SearchResult> sources,
    DateTime? now,
  }) {
    if (sources.isEmpty) return StructuredFactReport.empty;

    final currentYear = (now ?? DateTime.now()).year;
    final targetYearMatch = _historicalYearRegex.firstMatch(query);
    final targetYear = targetYearMatch != null
        ? int.tryParse(targetYearMatch.group(1)!)
        : null;

    if (queryPlan.isHistorical && targetYear != null) {
      return _extractHistoricalTenures(
        query: query,
        targetYear: targetYear,
        sources: sources,
        currentYear: currentYear,
      );
    }

    if (queryPlan.isCurrentOfficeholder) {
      return _extractCurrentOfficeholder(
        query: query,
        sources: sources,
        currentYear: currentYear,
      );
    }

    if (queryPlan.resolvedLocation != null ||
        queryPlan.intentType == SearchIntentType.weather) {
      final loc = queryPlan.resolvedLocation ?? _extractLocation(query);
      if (loc != null && loc.isNotEmpty) {
        return _extractWeather(location: loc, query: query, sources: sources);
      }
    }

    if (queryPlan.intentType == SearchIntentType.news ||
        queryPlan.intentType == SearchIntentType.currentNews) {
      return _extractNews(query: query, sources: sources);
    }

    if (queryPlan.intentType == SearchIntentType.priceMarket ||
        queryPlan.intentType == SearchIntentType.pricesAndMarkets) {
      return _extractCommodityPrices(
        query: query,
        sources: sources,
        asOf: now ?? DateTime.now(),
      );
    }

    return _extractGeneralFactual(query: query, sources: sources);
  }

  /// Deterministic extraction of historical officeholders whose tenure interval
  /// overlaps [targetYear].
  StructuredFactReport _extractHistoricalTenures({
    required String query,
    required int targetYear,
    required List<SearchResult> sources,
    required int currentYear,
  }) {
    final extracted = <ExtractedFact>[];
    final office = _extractOfficeSubject(query);
    var hadPageRangeMistake = false;

    for (final src in sources) {
      final combined = '${src.title}\n${src.snippet}';
      final lines = combined.split(RegExp(r'[\r\n]+'));

      for (final line in lines) {
        // Discard list heading lines that are not table rows
        if (_listHeadingRegex.hasMatch(line) && !line.contains('|')) {
          continue;
        }

        for (final match in _tenureRangeRegex.allMatches(line)) {
          final startYear = int.parse(match.group(2)!);
          final rawEnd = match.group(4)!.toLowerCase();
          final endYear = (rawEnd == 'present' || rawEnd == 'incumbent')
              ? currentYear
              : int.parse(rawEnd);

          // Check tenure span: individuals do not hold a single tenure for > 30 years
          final span = endYear - startYear;
          if (span > 30) {
            hadPageRangeMistake = true;
            continue;
          }

          // Overlap condition: startYear <= targetYear <= endYear
          if (targetYear >= startYear && targetYear <= endYear) {
            final tenureStr = match.group(0)!.trim();
            final beforeDate = line.substring(0, match.start).trim();
            final afterDate = line.substring(match.end).trim();
            final beforeSentence = beforeDate.contains('|')
                ? beforeDate
                : beforeDate.split(RegExp(r'[.!?]\s+')).last;
            var candidateName = _extractNameFromContext(
              beforeSentence,
              line,
              afterDate: afterDate,
            );
            candidateName ??= _extractNameFromContext(
              src.title,
              src.title,
            );

            if (candidateName != null && candidateName.isNotEmpty) {
              final resolvedName = candidateName;
              // Ensure we don't duplicate identical person & source
              final isDuplicate = extracted.any(
                (f) =>
                    f.answerCandidate.toLowerCase() ==
                        resolvedName.toLowerCase() &&
                    f.sourceIndex == src.index,
              );
              if (!isDuplicate) {
                extracted.add(
                  ExtractedFact(
                    category: FactCategory.historicalTenure,
                    subject: office,
                    attribute: 'officeholder in $targetYear',
                    temporalScope: '$targetYear',
                    answerCandidate: resolvedName,
                    sourceIndex: src.index,
                    sourceUrl: src.url,
                    supportingText: line.trim(),
                    publishedDate: src.publishedDate,
                    sufficiency: FactSufficiency.directlySupported,
                    tenureStartYear: startYear,
                    tenureEndYear: endYear,
                    tenureRawSpan: tenureStr,
                  ),
                );
              }
            }
          }
        }
      }

      // Fallback for single-date transition lines (e.g. "sworn in on 6 December 2016",
      // "Third Panneerselvam ministry ... December 2016") when no range dash exists.
      final singleYearMatch = RegExp(
        '(?:sworn\\s+in|assumed\\s+office|took\\s+office|died|in\\s+office|ministry|chief\\s+minister|prime\\s+minister)[^\\r\\n]{0,120}\\b$targetYear\\b',
        caseSensitive: false,
      ).firstMatch(combined);
      if (singleYearMatch != null) {
        final spanText = singleYearMatch.group(0)!.trim();
        final matchLine = lines.firstWhere(
          (l) => l.contains('$targetYear'),
          orElse: () => spanText,
        );
        final candidateName =
            _extractNameFromContext(matchLine, matchLine) ??
            _extractNameFromContext(src.title, src.title);
        if (candidateName != null && candidateName.isNotEmpty) {
          final isDuplicate = extracted.any(
            (f) =>
                f.answerCandidate.toLowerCase() ==
                    candidateName.toLowerCase() &&
                f.sourceIndex == src.index,
          );
          if (!isDuplicate) {
            final exactDate = _extractExplicitDateForYear(
              '$matchLine\n$combined',
              src.url,
              targetYear,
            );
            extracted.add(
              ExtractedFact(
                category: FactCategory.historicalTenure,
                subject: office,
                attribute: 'officeholder in $targetYear',
                temporalScope: '$targetYear',
                answerCandidate: candidateName,
                sourceIndex: src.index,
                sourceUrl: src.url,
                supportingText: spanText,
                publishedDate: src.publishedDate,
                sufficiency: FactSufficiency.directlySupported,
                tenureStartYear: targetYear,
                tenureEndYear: targetYear,
                tenureRawSpan: exactDate != null ? 'from $exactDate' : '$targetYear',
              ),
            );
          }
        }
      }

      // Also extract an outgoing/predecessor officeholder when the source
      // explicitly states a transition in targetYear (e.g. "after the death of
      // Jayalalithaa", "following Jayalalithaa's demise", "to succeed Jayalalithaa").
      final mentionsTargetYear =
          combined.contains('$targetYear') ||
          src.url.contains('$targetYear') ||
          (src.publishedDate?.contains('$targetYear') ?? false);
      if (mentionsTargetYear) {
        final swornTitleMatch = RegExp(
          r'([A-Z][A-Za-z.]*(?:\s+[A-Z][A-Za-z.]*){0,2})\s+(?:sworn\s+in|assumed\s+office|took\s+office)',
        ).firstMatch(src.title.split(',').last);
        if (swornTitleMatch != null) {
          final swornName = _findProperName(swornTitleMatch.group(1)!);
          if (swornName != null && swornName.isNotEmpty) {
            final isDuplicate = extracted.any(
              (f) =>
                  f.answerCandidate.toLowerCase() == swornName.toLowerCase() &&
                  f.sourceIndex == src.index,
            );
            if (!isDuplicate) {
              final exactDate = _extractExplicitDateForYear(
                combined,
                src.url,
                targetYear,
              );
              extracted.add(
                ExtractedFact(
                  category: FactCategory.historicalTenure,
                  subject: office,
                  attribute: 'officeholder in $targetYear',
                  temporalScope: '$targetYear',
                  answerCandidate: swornName,
                  sourceIndex: src.index,
                  sourceUrl: src.url,
                  supportingText: src.title.trim(),
                  publishedDate: src.publishedDate,
                  sufficiency: FactSufficiency.directlySupported,
                  tenureStartYear: targetYear,
                  tenureEndYear: targetYear,
                  tenureRawSpan: exactDate != null
                      ? 'from $exactDate'
                      : '$targetYear',
                ),
              );
            }
          }
        }
        final ministryMatch = RegExp(
          r'\b(?:First|Second|Third|Fourth|Fifth|Sixth|Seventh|Eighth|Ninth|Tenth)\s+([A-Z][A-Za-z.]+(?:\s+[A-Z][A-Za-z.]+){0,1})\s+ministry\b',
          caseSensitive: false,
        ).firstMatch(src.title);
        if (ministryMatch != null) {
          final ministryName = _findProperName(ministryMatch.group(1)!);
          if (ministryName != null && ministryName.isNotEmpty) {
            final isDuplicate = extracted.any(
              (f) =>
                  f.answerCandidate.toLowerCase().contains(
                    ministryName.toLowerCase(),
                  ) &&
                  f.sourceIndex == src.index,
            );
            if (!isDuplicate) {
              final exactDate = _extractExplicitDateForYear(
                combined,
                src.url,
                targetYear,
              );
              extracted.add(
                ExtractedFact(
                  category: FactCategory.historicalTenure,
                  subject: office,
                  attribute: 'officeholder in $targetYear',
                  temporalScope: '$targetYear',
                  answerCandidate: ministryName,
                  sourceIndex: src.index,
                  sourceUrl: src.url,
                  supportingText: src.title.trim(),
                  publishedDate: src.publishedDate,
                  sufficiency: FactSufficiency.directlySupported,
                  tenureStartYear: targetYear,
                  tenureEndYear: targetYear,
                  tenureRawSpan: exactDate != null
                      ? 'from $exactDate'
                      : '$targetYear',
                ),
              );
            }
          }
        }
      }
      if (mentionsTargetYear) {
        final predMatch =
            RegExp(
              r'(?:(?:after|following)\s+(?:the\s+)?(?:death|demise|resignation|passing)\s+of|to\s+succeed|succeeded|succeeding)\s+(?:(?:the|former|late|chief\s+minister|prime\s+minister|president|governor|cm|pm)\s+)*(?:[A-Z]\.\s+)?([A-Z][A-Za-z]{3,}(?:\s+[A-Z][A-Za-z]{2,})?)',
              caseSensitive: false,
            ).firstMatch(combined) ??
            RegExp(
              r"(?:after|following)\s+(?:[A-Z]\.\s+)?([A-Z][A-Za-z]{3,}(?:\s+[A-Z][A-Za-z]{2,})?)'s\s+(?:death|demise|resignation|passing)",
              caseSensitive: false,
            ).firstMatch(combined) ??
            RegExp(
              r'\b([A-Z][A-Za-z]{3,})\s+loyalist\b',
            ).firstMatch(combined);
        if (predMatch != null) {
          final predName = predMatch.group(1)!.trim();
          final isCapitalized = RegExp(r'^[A-Z]').hasMatch(predName);
          if (isCapitalized &&
              !_nonPersonWords.contains(predName.toLowerCase()) &&
              !extracted.any(
                (f) => f.answerCandidate.toLowerCase() == predName.toLowerCase(),
              )) {
            final predDate = _extractExplicitDateForYear(
              combined,
              src.url,
              targetYear,
            );
            extracted.add(
              ExtractedFact(
                category: FactCategory.historicalTenure,
                subject: office,
                attribute: 'officeholder in $targetYear',
                temporalScope: '$targetYear',
                answerCandidate: predName,
                sourceIndex: src.index,
                sourceUrl: src.url,
                supportingText: predMatch.group(0)!.trim(),
                publishedDate: src.publishedDate,
                sufficiency: FactSufficiency.directlySupported,
                tenureStartYear: targetYear - 1,
                tenureEndYear: targetYear,
                tenureRawSpan: predDate != null ? 'until $predDate' : 'until $targetYear',
              ),
            );
          }
        }
      }
    }

    if (extracted.isEmpty) {
      return StructuredFactReport(
        facts: const [],
        overallSufficiency: FactSufficiency.insufficient,
        summary:
            'No historical tenure records covering $targetYear were found for $office.',
        diagnosticReason: hadPageRangeMistake
            ? FactDiagnosticReason.pageRangeMistakenForTenure
            : FactDiagnosticReason.invalidHistoricalRecord,
      );
    }

    // Deduplicate short surname-only entries when a fuller name with the same
    // surname is present (e.g. "Panneerselvam" vs "O. Panneerselvam").
    final deduped = <ExtractedFact>[];
    for (final fact in extracted) {
      final lower = fact.answerCandidate.toLowerCase().trim();
      final isSubsumed = extracted.any((other) {
        if (identical(other, fact)) return false;
        final otherLower = other.answerCandidate.toLowerCase().trim();
        return otherLower.length > lower.length &&
            (otherLower.endsWith(' $lower') || otherLower.endsWith('.$lower'));
      });
      if (!isSubsumed) {
        deduped.add(fact);
      }
    }

    // Sort chronologically using full (year, month, day) parsed from tenureRawSpan
    // so same-year transitions (e.g. 23 May 2016 before 6 December 2016) order properly.
    deduped.sort((a, b) {
      final aKey = _parseTenureSortKey(a, targetYear);
      final bKey = _parseTenureSortKey(b, targetYear);
      final yearCmp = aKey.$1.compareTo(bKey.$1);
      if (yearCmp != 0) return yearCmp;
      final monthCmp = aKey.$2.compareTo(bKey.$2);
      if (monthCmp != 0) return monthCmp;
      final dayCmp = aKey.$3.compareTo(bKey.$3);
      if (dayCmp != 0) return dayCmp;
      final aIsPre = (a.tenureRawSpan ?? '').startsWith('until') ? 0 : 1;
      final bIsPre = (b.tenureRawSpan ?? '').startsWith('until') ? 0 : 1;
      if (aIsPre != bIsPre) return aIsPre.compareTo(bIsPre);
      return (a.tenureEndYear ?? targetYear).compareTo(
        b.tenureEndYear ?? targetYear,
      );
    });

    // Format direct grounded answer for SearchAnswerGuard fallback / synthesis
    String directAnswer;
    if (deduped.length == 1) {
      final f = deduped.first;
      directAnswer =
          'In $targetYear, ${f.answerCandidate} was the $office '
          '(tenure: ${f.tenureRawSpan}) [${f.sourceIndex}].';
    } else {
      // Multiple officeholders held office in that year (chronological transition)
      final namesWithSpans = deduped
          .map(
            (f) =>
                '${f.answerCandidate} (${f.tenureRawSpan}) [${f.sourceIndex}]',
          )
          .join(' and ');
      directAnswer =
          'In $targetYear, $office was held chronologically by $namesWithSpans.';
    }

    return StructuredFactReport(
      facts: deduped,
      overallSufficiency: FactSufficiency.directlySupported,
      summary:
          'Found ${deduped.length} supported officeholder(s) for $office in $targetYear.',
      directGroundedAnswer: directAnswer,
    );
  }

  static (int, int, int) _parseTenureSortKey(ExtractedFact f, int defaultYear) {
    final span = (f.tenureRawSpan ?? '').toLowerCase();
    final baseYear = f.tenureStartYear ?? defaultYear;
    const months = <String, int>{
      'january': 1,
      'jan': 1,
      'february': 2,
      'feb': 2,
      'march': 3,
      'mar': 3,
      'april': 4,
      'apr': 4,
      'may': 5,
      'june': 6,
      'jun': 6,
      'july': 7,
      'jul': 7,
      'august': 8,
      'aug': 8,
      'september': 9,
      'sep': 9,
      'sept': 9,
      'october': 10,
      'oct': 10,
      'november': 11,
      'nov': 11,
      'december': 12,
      'dec': 12,
    };
    final dmy = RegExp(
      r'\b(\d{1,2})\s+(january|jan|february|feb|march|mar|april|apr|may|june|jun|july|jul|august|aug|september|sept|sep|october|oct|november|nov|december|dec)\s+(\d{4})\b',
    ).firstMatch(span);
    if (dmy != null) {
      return (
        int.parse(dmy.group(3)!),
        months[dmy.group(2)!] ?? 12,
        int.parse(dmy.group(1)!),
      );
    }
    final mdy = RegExp(
      r'\b(january|jan|february|feb|march|mar|april|apr|may|june|jun|july|jul|august|aug|september|sept|sep|october|oct|november|nov|december|dec)\s+(\d{1,2}),?\s+(\d{4})\b',
    ).firstMatch(span);
    if (mdy != null) {
      return (
        int.parse(mdy.group(3)!),
        months[mdy.group(1)!] ?? 12,
        int.parse(mdy.group(2)!),
      );
    }
    return (baseYear, 12, 31);
  }

  /// Evidence-based verification of current officeholders, explicitly rejecting
  /// election candidates, former officials, and detecting contradictions.
  StructuredFactReport _extractCurrentOfficeholder({
    required String query,
    required List<SearchResult> sources,
    required int currentYear,
  }) {
    final office = _extractOfficeSubject(query);
    final candidates =
        <
          ({
            String name,
            int sourceIndex,
            String url,
            String text,
            String? date,
          })
        >[];
    var foundFormerOnly = false;
    var foundCandidateOnly = false;

    for (final src in sources) {
      final combined = '${src.title}\n${src.snippet}';

      final isFormer = _formerOfficialRegex.hasMatch(combined);
      final isCandidate = _candidateOrSpeculativeRegex.hasMatch(combined);
      final hasIncumbent = _incumbentSignalRegex.hasMatch(combined);

      if (isFormer && !hasIncumbent) {
        foundFormerOnly = true;
        continue;
      }
      if (isCandidate && !hasIncumbent) {
        foundCandidateOnly = true;
        continue;
      }

      if (hasIncumbent && !isCandidate) {
        final name = _extractCurrentIncumbentName(combined);
        if (name != null && name.isNotEmpty) {
          candidates.add((
            name: name,
            sourceIndex: src.index,
            url: src.url,
            text: src.snippet.trim(),
            date: src.publishedDate,
          ));
        }
      } else if (!isCandidate &&
          !isFormer &&
          (combined.contains('$currentYear') ||
              src.url.toLowerCase().contains('.gov'))) {
        // Fallback for structured 2026/.gov title headings like
        // "Tamil Nadu Government 2026 | Chief Minister C. Joseph Vijay, Cabinet..."
        final titleRoleMatch = RegExp(
          r'(?:Chief\s+Minister|Prime\s+Minister|President)[ \t]+([A-Z]\.[ \t]+[A-Z][A-Za-z.]+(?:[ \t]+[A-Z][A-Za-z.]+){0,2}|[A-Z][A-Za-z.]+(?:[ \t]+[A-Z][A-Za-z.]+){1,2})',
        ).firstMatch(src.title);
        if (titleRoleMatch != null) {
          final cand = titleRoleMatch.group(1)!.trim();
          final lowerCand = cand.toLowerCase();
          if (!lowerCand.contains('tamil') &&
              !lowerCand.contains('nadu') &&
              !lowerCand.contains('india') &&
              !lowerCand.contains('cabinet') &&
              !lowerCand.contains('list') &&
              !_nonPersonWords.contains(lowerCand)) {
            candidates.add((
              name: cand,
              sourceIndex: src.index,
              url: src.url,
              text: '${src.title} ${src.snippet}'.trim(),
              date: src.publishedDate,
            ));
          }
        }
      }
    }

    if (candidates.isEmpty) {
      final reason = foundCandidateOnly
          ? 'Sources mention election candidates but establish no verified incumbent.'
          : foundFormerOnly
          ? 'Sources mention former officeholders but establish no verified incumbent.'
          : 'Sources contain no verified incumbent signal for $office.';
      return StructuredFactReport(
        facts: const [],
        overallSufficiency: FactSufficiency.insufficient,
        summary: reason,
      );
    }

    // Check for contradictions: do different sources claim different incumbent names?
    final uniqueNames = candidates.map((c) => c.name.toLowerCase()).toSet();
    if (uniqueNames.length > 1) {
      // Prefer candidates backed by currentYear (e.g. 2026) or .gov portals over undated bios
      final timelyCandidates = candidates
          .where(
            (c) =>
                c.text.contains('$currentYear') ||
                c.url.contains('$currentYear') ||
                (c.date?.contains('$currentYear') ?? false) ||
                c.url.toLowerCase().contains('.gov'),
          )
          .toList();
      final timelyNames = timelyCandidates.map((c) => c.name.toLowerCase()).toSet();
      if (timelyNames.length == 1) {
        final topTimely = timelyCandidates.first;
        final verifiedFact = ExtractedFact(
          category: FactCategory.currentOfficeholder,
          subject: office,
          attribute: 'current incumbent',
          temporalScope: 'current',
          answerCandidate: topTimely.name,
          sourceIndex: topTimely.sourceIndex,
          sourceUrl: topTimely.url,
          supportingText: topTimely.text,
          publishedDate: topTimely.date,
          sufficiency: FactSufficiency.directlySupported,
        );
        return StructuredFactReport(
          facts: [verifiedFact],
          overallSufficiency: FactSufficiency.directlySupported,
          summary: 'Verified current $office ($currentYear): ${topTimely.name}.',
          directGroundedAnswer:
              'The current $office is ${topTimely.name} [${topTimely.sourceIndex}].',
        );
      }
      // Conflicting claims across sources
      final factList = candidates
          .map(
            (c) => ExtractedFact(
              category: FactCategory.currentOfficeholder,
              subject: office,
              attribute: 'current incumbent',
              temporalScope: 'current',
              answerCandidate: c.name,
              sourceIndex: c.sourceIndex,
              sourceUrl: c.url,
              supportingText: c.text,
              publishedDate: c.date,
              sufficiency: FactSufficiency.conflicting,
              hasContradiction: true,
              contradictionDetails:
                  'Conflicting incumbent claims detected across sources.',
            ),
          )
          .toList();

      return StructuredFactReport(
        facts: factList,
        overallSufficiency: FactSufficiency.conflicting,
        summary: 'Conflicting incumbent claims detected for $office.',
      );
    }

    // Single uncontested incumbent verified
    final top = candidates.first;
    final verifiedFact = ExtractedFact(
      category: FactCategory.currentOfficeholder,
      subject: office,
      attribute: 'current incumbent',
      temporalScope: 'current',
      answerCandidate: top.name,
      sourceIndex: top.sourceIndex,
      sourceUrl: top.url,
      supportingText: top.text,
      publishedDate: top.date,
      sufficiency: FactSufficiency.directlySupported,
    );

    return StructuredFactReport(
      facts: [verifiedFact],
      overallSufficiency: FactSufficiency.directlySupported,
      summary: 'Verified current $office: ${top.name}.',
      directGroundedAnswer:
          'The current $office is ${top.name} [${top.sourceIndex}].',
    );
  }

  /// Extracts weather observations (temperature, condition, location),
  /// explicitly rejecting generic portal landing pages without live data.
  StructuredFactReport _extractWeather({
    required String location,
    String query = '',
    required List<SearchResult> sources,
  }) {
    final isTomorrow = RegExp(
      r'\b(tomorrow|nalai|naalai|kal|நாளை|कल)\b',
      caseSensitive: false,
    ).hasMatch(query);

    final orderedSources = isTomorrow
        ? [
            ...sources.where(
              (s) => '${s.title} ${s.url} ${s.snippet}'
                  .toLowerCase()
                  .contains('tomorrow'),
            ),
            ...sources.where(
              (s) => !'${s.title} ${s.url} ${s.snippet}'
                  .toLowerCase()
                  .contains('tomorrow'),
            ),
          ]
        : sources;

    ExtractedFact? bestWithTemp;
    ExtractedFact? bestConditionOnly;

    for (final src in orderedSources) {
      final combined = '${src.title} ${src.snippet}';

      // Check if location is mentioned
      if (!combined.toLowerCase().contains(location.toLowerCase())) {
        continue;
      }

      // On tomorrow forecast queries, skip sources that only describe today's weather
      final hasTomorrowInSrc =
          '${src.title} ${src.url} ${src.snippet}'.toLowerCase().contains('tomorrow');
      if (isTomorrow &&
          !hasTomorrowInSrc &&
          orderedSources.any(
            (s) =>
                '${s.title} ${s.url} ${s.snippet}'
                    .toLowerCase()
                    .contains('tomorrow') &&
                '${s.title} ${s.snippet}'
                    .toLowerCase()
                    .contains(location.toLowerCase()),
          )) {
        continue;
      }

      final tempMatch = _weatherTemperatureRegex.firstMatch(combined);
      final strippedForCondition = combined.replaceAll(
        _weatherMenuNoiseRegex,
        ' ',
      );
      RegExpMatch? condMatch;
      if (tempMatch != null) {
        final winStart = (tempMatch.start - 100) < 0 ? 0 : (tempMatch.start - 100);
        final winEnd = (tempMatch.end + 100) > strippedForCondition.length
            ? strippedForCondition.length
            : (tempMatch.end + 100);
        final localWindow = strippedForCondition.substring(winStart, winEnd);
        condMatch = _weatherConditionRegex.firstMatch(localWindow);
      }
      condMatch ??= _weatherConditionRegex.firstMatch(strippedForCondition);

      // Reject generic weather portal homepages without actual observation
      if (tempMatch == null && condMatch == null) {
        continue;
      }

      if (_genericWeatherPortalRegex.hasMatch(combined) && tempMatch == null) {
        continue;
      }

      final tempVal = tempMatch != null
          ? double.tryParse(tempMatch.group(1)!)
          : null;
      final unitRaw = tempMatch != null
          ? (tempMatch.group(2) ?? tempMatch.group(3) ?? 'C')
          : 'C';
      final unit = unitRaw.toUpperCase();
      final cond = condMatch?.group(1);

      final conditionStr = cond != null
          ? '${cond[0].toUpperCase()}${cond.substring(1)}'
          : null;

      final answer = (tempMatch != null && conditionStr != null)
          ? '${tempMatch.group(1)}°$unit, $conditionStr'
          : (tempMatch != null ? '${tempMatch.group(1)}°$unit' : conditionStr!);

      final hasCurrentAnchor = RegExp(
        r'\b(weather\s+now|currently|right\s+now|observed)\b',
        caseSensitive: false,
      ).hasMatch(combined);

      final fact = ExtractedFact(
        category: FactCategory.weather,
        subject: location,
        attribute: isTomorrow ? 'tomorrow weather forecast' : 'current weather',
        temporalScope: isTomorrow ? 'tomorrow' : 'current',
        answerCandidate: answer,
        sourceIndex: src.index,
        sourceUrl: src.url,
        supportingText: src.snippet.trim(),
        publishedDate: src.publishedDate,
        sufficiency: (tempMatch != null || src.publishedDate != null || hasCurrentAnchor)
            ? FactSufficiency.directlySupported
            : FactSufficiency.partiallySupported,
        temperature: tempVal,
        temperatureUnit: unit,
        weatherCondition: conditionStr,
      );

      if (tempMatch != null) {
        bestWithTemp ??= fact;
        break; // Prefer explicit numerical temperature observation
      } else if (fact.sufficiency == FactSufficiency.directlySupported) {
        bestConditionOnly ??= fact;
      }
    }

    final chosen = bestWithTemp ?? bestConditionOnly;
    final extracted = chosen != null ? <ExtractedFact>[chosen] : <ExtractedFact>[];

    if (extracted.isEmpty) {
      return StructuredFactReport(
        facts: const [],
        overallSufficiency: FactSufficiency.insufficient,
        summary:
            'No numerical temperature or weather observation found for $location.',
        diagnosticReason: FactDiagnosticReason.noLocalizedWeatherData,
      );
    }

    final f = extracted.first;
    final direct = isTomorrow
        ? 'The forecast weather in $location for tomorrow is ${f.answerCandidate} [${f.sourceIndex}].'
        : 'The current weather in $location is ${f.answerCandidate} [${f.sourceIndex}].';

    return StructuredFactReport(
      facts: extracted,
      overallSufficiency: FactSufficiency.directlySupported,
      summary: 'Verified weather for $location: ${f.answerCandidate}.',
      directGroundedAnswer: direct,
    );
  }

  /// Extracts discrete news developments and deduplicates across sources.
  StructuredFactReport _extractNews({
    required String query,
    required List<SearchResult> sources,
  }) {
    final extracted = <ExtractedFact>[];
    final seenDevelopments = <String>{};

    for (final src in sources) {
      final snippet = src.snippet.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (snippet.length < 25) continue;

      // Extract sentences
      final sentences = snippet.split(RegExp(r'(?<=[.!?])\s+'));
      for (final sentence in sentences) {
        final firstSentence = sentence.trim();
        if (firstSentence.length < 20) continue;

        // Reject generic news portal boilerplate, Live TV homepages & foreign newspaper menu stubs
        final parsedUri = Uri.tryParse(src.url);
        final path = (parsedUri?.path ?? '')
            .toLowerCase()
            .replaceAll(RegExp(r'/+$'), '');
        final isLiveTvOrHomepage =
            path.isEmpty ||
            path == '/livetv' ||
            path == '/india' ||
            path == '/neighbours' ||
            path == '/leisure' ||
            path == '/world';
        if (isLiveTvOrHomepage ||
            _genericNewsPortalRegex.hasMatch(firstSentence) ||
            RegExp(
              r"\b(jump\s+to\s+a\s+section|from\s+our\s+partners|product\s+by\s+studio|today'?s\s+paper|watch\s+.*live\s+tv|live\s+tv\s+free|live\s+stream|streaming\s+online)\b",
              caseSensitive: false,
            ).hasMatch('${src.title} $firstSentence')) {
          continue;
        }

        // For India-specific news queries, reject obviously unrelated non-India pages
        if (query.toLowerCase().contains('india') &&
            !('${src.title} ${src.url} $snippet'.toLowerCase().contains('india'))) {
          continue;
        }

        // Reject stale explicit dates (> 3 days old) or past-year articles (2020-2025)
        // when query asks for "today" / "latest"
        final isTodayQuery = RegExp(
          r'\b(today|latest)\b',
          caseSensitive: false,
        ).hasMatch(query);
        if (isTodayQuery &&
            (_isStaleExplicitDate(firstSentence, DateTime.now()) ||
                _isStaleExplicitDate(src.title, DateTime.now()) ||
                RegExp(r'/(202[0-5])/').hasMatch(src.url) ||
                RegExp(r'\b(202[0-5])\b').hasMatch('${src.title} $firstSentence'))) {
          continue;
        }

        // Must contain a concrete news event verb
        if (!_concreteNewsEventVerbRegex.hasMatch(firstSentence)) {
          continue;
        }

        // Deduplication: check token overlap with previously seen news items
        final tokens = RegExp(r'[a-z0-9]{3,}')
            .allMatches(firstSentence.toLowerCase())
            .map((m) => m.group(0)!)
            .toSet();

        final isDup = seenDevelopments.any((prev) {
          final prevTokens = RegExp(
            r'[a-z0-9]{3,}',
          ).allMatches(prev.toLowerCase()).map((m) => m.group(0)!).toSet();
          if (tokens.isEmpty || prevTokens.isEmpty) return false;
          final intersection = tokens.intersection(prevTokens).length;
          final minLen = tokens.length < prevTokens.length
              ? tokens.length
              : prevTokens.length;
          return intersection / minLen > 0.65;
        });

        if (!isDup) {
          seenDevelopments.add(firstSentence);
          extracted.add(
            ExtractedFact(
              category: FactCategory.news,
              subject: query,
              attribute: 'latest development',
              temporalScope: 'latest',
              answerCandidate: firstSentence,
              sourceIndex: src.index,
              sourceUrl: src.url,
              supportingText: snippet,
              publishedDate: src.publishedDate,
              sufficiency: FactSufficiency.directlySupported,
            ),
          );
        }
        if (extracted.length >= 3) break;
      }
      if (extracted.length >= 3) break;
    }

    if (extracted.isEmpty) {
      return const StructuredFactReport(
        facts: [],
        overallSufficiency: FactSufficiency.insufficient,
        summary: 'No discrete news developments found in sources.',
        diagnosticReason: FactDiagnosticReason.genericNewsDescription,
      );
    }

    final buf = StringBuffer();
    for (var i = 0; i < extracted.length; i++) {
      final item = extracted[i];
      final clean = item.answerCandidate.replaceAll(RegExp(r'[.!?]+$'), '');
      if (i > 0) buf.write(' ');
      buf.write('$clean [${item.sourceIndex}].');
    }
    if (extracted.length < 3 && query.toLowerCase().contains('three')) {
      buf.write(
        ' (Note: Only ${extracted.length} verified update(s) confirmed in recent sources.)',
      );
    }

    return StructuredFactReport(
      facts: extracted,
      overallSufficiency: FactSufficiency.directlySupported,
      summary: 'Extracted ${extracted.length} distinct news development(s).',
      directGroundedAnswer: buf.toString(),
    );
  }

  /// General entity-attribute declarative fact extraction.
  StructuredFactReport _extractGeneralFactual({
    required String query,
    required List<SearchResult> sources,
  }) {
    final informative = sources
        .where((s) => s.snippet.trim().length >= 30)
        .toList();
    if (informative.isEmpty) {
      return StructuredFactReport.empty;
    }

    final top = informative.first;
    final snippet = top.snippet.trim().replaceAll(RegExp(r'\s+'), ' ');
    final firstSentence = snippet.split(RegExp(r'(?<=[.!?])\s+')).first.trim();

    if (firstSentence.length < 20) {
      return StructuredFactReport.empty;
    }

    final fact = ExtractedFact(
      category: FactCategory.general,
      subject: query,
      attribute: 'factual claim',
      answerCandidate: firstSentence,
      sourceIndex: top.index,
      sourceUrl: top.url,
      supportingText: snippet,
      publishedDate: top.publishedDate,
      sufficiency: FactSufficiency.directlySupported,
    );

    final cleanEnd = firstSentence.replaceAll(RegExp(r'[.!?]+$'), '');
    return StructuredFactReport(
      facts: [fact],
      overallSufficiency: FactSufficiency.directlySupported,
      summary: 'Extracted general factual answer from source [${top.index}].',
      directGroundedAnswer: '$cleanEnd [${top.index}].',
    );
  }

  /// Extracts the office name from a query (e.g. "Chief Minister of Tamil Nadu").
  String _extractOfficeSubject(String query) {
    final lower = query.toLowerCase();
    final isPM = lower.contains('prime minister') || lower.contains('pm');
    final isPresident = lower.contains('president');
    final isGovernor = lower.contains('governor');

    final role = isPM
        ? 'Prime Minister'
        : isPresident
        ? 'President'
        : isGovernor
        ? 'Governor'
        : 'Chief Minister';

    final ofRegionMatch = RegExp(
      r'\b(?:chief\s+minister|prime\s+minister|president|governor)\s+of\s+([A-Za-z\s]+?)(?:\s+in|\s+during|\s+from|[?.,]|$)',
      caseSensitive: false,
    ).firstMatch(query);

    if (ofRegionMatch != null) {
      final reg = ofRegionMatch.group(1)!.trim();
      if (reg.isNotEmpty) {
        return '$role of $reg';
      }
    }

    final regionMatch = RegExp(
      r'\b(tamil\s*nadu|karnataka|kerala|maharashtra|delhi|india|uk|us|united\s*states)\b',
      caseSensitive: false,
    ).firstMatch(query);

    if (regionMatch != null) {
      var reg = regionMatch.group(1)!.trim();
      if (reg.toLowerCase() == 'tamilnadu') reg = 'Tamil Nadu';
      return '$role of $reg';
    }

    return role;
  }

  bool _isStaleExplicitDate(String text, DateTime now, {int maxAgeDays = 3}) {
    const months = {
      'january': 1, 'february': 2, 'march': 3, 'april': 4,
      'may': 5, 'june': 6, 'july': 7, 'august': 8,
      'september': 9, 'october': 10, 'november': 11, 'december': 12,
    };
    const monthNames =
        'january|february|march|april|may|june|july|august|september|october|november|december';

    DateTime? parsed;
    final mdy = RegExp(
      '\\b($monthNames)\\s+(\\d{1,2}),?\\s+(20\\d{2})\\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (mdy != null) {
      final month = months[mdy.group(1)!.toLowerCase()];
      final day = int.tryParse(mdy.group(2)!);
      final year = int.tryParse(mdy.group(3)!);
      if (month != null && day != null && year != null) {
        parsed = DateTime(year, month, day);
      }
    }

    if (parsed == null) {
      final dmy = RegExp(
        '\\b(\\d{1,2})\\s+($monthNames)\\s+(20\\d{2})\\b',
        caseSensitive: false,
      ).firstMatch(text);
      if (dmy != null) {
        final day = int.tryParse(dmy.group(1)!);
        final month = months[dmy.group(2)!.toLowerCase()];
        final year = int.tryParse(dmy.group(3)!);
        if (month != null && day != null && year != null) {
          parsed = DateTime(year, month, day);
        }
      }
    }

    if (parsed == null) {
      final md = RegExp(
        '\\b($monthNames)\\s+(\\d{1,2})\\b',
        caseSensitive: false,
      ).firstMatch(text);
      if (md != null) {
        final month = months[md.group(1)!.toLowerCase()];
        final day = int.tryParse(md.group(2)!);
        if (month != null && day != null) {
          var cand = DateTime(now.year, month, day);
          if (cand.isAfter(now.add(const Duration(days: 1)))) {
            cand = DateTime(now.year - 1, month, day);
          }
          parsed = cand;
        }
      }
    }

    if (parsed == null) return false;
    return now.difference(parsed).inDays > maxAgeDays;
  }

  /// Extracts the proper noun person name from a table cell prefix or prose sentence.
  String? _extractNameFromContext(
    String prefix,
    String fullLine, {
    String? afterDate,
  }) {
    if (prefix.contains('|')) {
      final cells = prefix
          .split('|')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      for (final cell in cells.reversed) {
        final n = _findProperName(cell);
        if (n != null) return n;
      }
    }

    // Prose sentence: e.g. "Arjun Dev served as the Chief Minister of Valoria from"
    final beforeVerb = RegExp(
      r'^(.*?)\s+(?:served\s+as|was\s+the|was|held\s+office|took\s+office|is\s+the|is)\b',
      caseSensitive: false,
    ).firstMatch(prefix);

    if (beforeVerb != null) {
      final cand = _findProperName(beforeVerb.group(1)!);
      if (cand != null) return cand;
    }

    final fromPrefix = _findProperName(prefix);
    if (fromPrefix != null) return fromPrefix;

    if (afterDate != null && afterDate.contains('|')) {
      final cells = afterDate
          .split('|')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      for (final cell in cells) {
        final n = _findProperName(cell);
        if (n != null) return n;
      }
    }

    return null;
  }

  String? _findProperName(String text) {
    var cleaned = text.replaceAll(
      RegExp(r'\[[a-z0-9]+\]', caseSensitive: false),
      ' ',
    );
    cleaned = cleaned.replaceAll(
      RegExp(
        r'\b(served\s+as|was\s+the|was|held\s+office\s+as|between|from|elected|dr\.|thiru|ms\.|mr\.|mrs\.)\b',
        caseSensitive: false,
      ),
      ' ',
    );
    cleaned = cleaned.replaceAll(
      RegExp(
        r'\b(chief\s+minister|prime\s+minister|president|governor|of\s+[A-Za-z]+)\b',
        caseSensitive: false,
      ),
      ' ',
    );
    cleaned = cleaned.replaceAll(RegExp(r'^\d+\s*'), '').trim();

    final matches = RegExp(
      r'\b([A-Z][A-Za-z.]*(?:\s+[A-Z][A-Za-z.]*)*)\b',
    ).allMatches(cleaned);

    for (final m in matches) {
      final rawCand = m.group(1)!.trim();
      final candTokens = rawCand
          .split(RegExp(r'\s+'))
          .where((t) => t.isNotEmpty)
          .toList();

      final personTokens = candTokens
          .where((t) => !_nonPersonWords.contains(t.toLowerCase()))
          .toList();

      if (personTokens.isEmpty) continue;

      if (personTokens.length == 1) {
        final single = personTokens.first;
        if (single.length < 3 ||
            _nonPersonWords.contains(single.toLowerCase())) {
          continue;
        }
      }

      final reconstructed = personTokens.join(' ');
      if (reconstructed.length >= 3 &&
          !_nonPersonWords.contains(reconstructed.toLowerCase())) {
        return reconstructed;
      }
    }
    return null;
  }

  /// Extracts the incumbent name from text with strong incumbent signals.
  String? _extractCurrentIncumbentName(String text) {
    String? cleanCandidate(String raw) {
      var cand = raw
          .replaceFirst(RegExp(r'^(?:Party|Tenure|Name|Incumbent)\s+'), '')
          .trim();
      final lower = cand.toLowerCase();
      const invalidSingle = {
        'he',
        'she',
        'they',
        'who',
        'what',
        'which',
        'this',
        'that',
        'it',
        'party',
        'incumbent',
        'government',
        'official',
      };
      if (cand.length < 3 ||
          invalidSingle.contains(lower) ||
          _nonPersonWords.contains(lower) ||
          lower.contains('minister') ||
          lower.contains('president') ||
          lower.contains('tamil') ||
          lower.contains('nadu') ||
          lower.contains('india')) {
        return null;
      }
      return cand;
    }

    final match = RegExp(
      r'\b([A-Z][A-Za-z.]+(?:[ \t]+[A-Z][A-Za-z.]+){0,3})[ \t]+(?:is\s+the\s+(?:current\s+)?(?:[Cc]hief\s+[Mm]inister|[Pp]rime\s+[Mm]inister|[Pp]resident)|is\s+(?:the\s+)?president|became\s+(?:the\s+)?president|assumed\s+office|took\s+office)',
    ).firstMatch(text);

    if (match != null) {
      final valid = cleanCandidate(match.group(1)!);
      if (valid != null) return valid;
    }

    // Pattern 2: "... current Chief Minister is <Name>"
    final afterIs = RegExp(
      r'(?:current\s+[Cc]hief\s+[Mm]inister|current\s+[Pp]rime\s+[Mm]inister|current\s+[Pp]resident)\s+(?:of\s+[A-Za-z\s]+?\s+)?is[ \t]+([A-Z][A-Za-z.]+(?:[ \t]+[A-Z][A-Za-z.]+){0,3})',
    ).firstMatch(text);
    if (afterIs != null) {
      final valid = cleanCandidate(afterIs.group(1)!);
      if (valid != null) return valid;
    }

    return null;
  }

  String? _extractExplicitDateForYear(String text, String url, int year) {
    const months =
        'January|February|March|April|May|June|July|August|September|October|November|December';
    final dmy = RegExp(
      '\\b(\\d{1,2}\\s+(?:$months)\\s+$year)\\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (dmy != null) return dmy.group(1);

    final mdy = RegExp(
      '\\b((?:$months)\\s+\\d{1,2},?\\s+$year)\\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (mdy != null) return mdy.group(1)?.replaceAll(',', '');

    final urlDate = RegExp('($year)-(\\d{2})-(\\d{2})').firstMatch(url);
    if (urlDate != null) {
      final monthNum = int.tryParse(urlDate.group(2)!);
      final dayNum = int.tryParse(urlDate.group(3)!);
      const monthNames = [
        'January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December',
      ];
      if (monthNum != null &&
          monthNum >= 1 &&
          monthNum <= 12 &&
          dayNum != null &&
          dayNum >= 1 &&
          dayNum <= 31) {
        return '$dayNum ${monthNames[monthNum - 1]} $year';
      }
    }

    final my = RegExp(
      '\\b((?:$months)\\s+$year)\\b',
      caseSensitive: false,
    ).firstMatch(text);
    return my?.group(1);
  }

  /// Extracts normalized commodity price quotes preserving currency, commodity,
  /// purity (22K/24K/18K), weight (1g/8g/10g), location, and source date.
  StructuredFactReport _extractCommodityPrices({
    required String query,
    required List<SearchResult> sources,
    required DateTime asOf,
  }) {
    final quotes = <({
      ExtractedFact fact,
      double amount,
      String currency,
      String purity,
      int grams,
      String location,
      String dateLabel,
      bool isStale,
    })>[];

    final isTodayQuery = RegExp(
      r'\b(today|aaj|inaiku|latest|current)\b',
      caseSensitive: false,
    ).hasMatch(query);

    final priceRegex = RegExp(
      r'(₹|Rs\.?|INR)\s*([\d,]{3,12}(?:\.\d{1,2})?)',
      caseSensitive: false,
    );

    for (final src in sources) {
      final combined = '${src.title}\n${src.snippet}';
      if (RegExp(
        r'\b(songs?|lyrics|film|movie|threadreaderapp)\b',
        caseSensitive: false,
      ).hasMatch('$combined ${src.url}')) {
        continue;
      }

      final isStale =
          isTodayQuery &&
          (_isStaleExplicitDate(combined, asOf, maxAgeDays: 0) ||
              (src.publishedDate != null &&
                  _isStaleExplicitDate(src.publishedDate!, asOf, maxAgeDays: 0)) ||
              RegExp(r'\b(202[0-5])\b').hasMatch('${src.title} ${src.url}'));

      final sentences = combined.split(RegExp(r'(?<=[.!?])\s+|\n'));
      for (final sentence in sentences) {
        final match = priceRegex.firstMatch(sentence);
        if (match == null) continue;
        final rawNum = match.group(2)!.replaceAll(',', '');
        final amount = double.tryParse(rawNum);
        if (amount == null || amount < 500) continue;
        // Skip daily price deltas like "rose by ₹880" / "down ₹500"
        final beforeMatch = sentence
            .substring(0, match.start)
            .toLowerCase();
        if (RegExp(
          r'\b(?:rose|fell|up|down|jumps?|jumped|drops?|dropped|gains?|gained|hiked|slashed|increase[ds]?|decrease[ds]?)\s+(?:by\s+)?$',
          caseSensitive: false,
        ).hasMatch(beforeMatch)) {
          continue;
        }

        final currency = match.group(1)!.toUpperCase().startsWith('RS') ||
                match.group(1)!.toUpperCase() == 'INR'
            ? '₹'
            : match.group(1)!;

        // Purity extraction
        var purity = 'unspecified purity';
        final purityMatch = RegExp(
          r'\b(24|22|18)\s*(?:k|kt|carat|karat)\b',
          caseSensitive: false,
        ).firstMatch(sentence);
        if (purityMatch != null) {
          purity = '${purityMatch.group(1)}K';
        } else {
          final titlePurity = RegExp(
            r'\b(24|22|18)\s*(?:k|kt|carat|karat)\b',
            caseSensitive: false,
          ).firstMatch(src.title);
          if (titlePurity != null) {
            purity = '${titlePurity.group(1)}K';
          }
        }

        // Weight / unit extraction
        var grams = 0;
        final lowerSent = sentence.toLowerCase();
        if (RegExp(r'\b10\s*(?:g|gm|gms|gram|grams)\b').hasMatch(lowerSent)) {
          grams = 10;
        } else if (RegExp(r'\b8\s*(?:g|gm|gms|gram|grams)\b').hasMatch(lowerSent)) {
          grams = 8;
        } else if (RegExp(r'(?:per\s+gram|/\s*g\b|\b1\s*(?:g|gm|gram)\b)')
            .hasMatch(lowerSent)) {
          grams = 1;
        } else if (RegExp(r'\b10\s*(?:g|gm|gms|gram|grams)\b')
            .hasMatch(src.title.toLowerCase())) {
          grams = 10;
        }

        // Location extraction
        final locMatch = RegExp(
          r'\b(India|Delhi|Mumbai|Chennai|Bengaluru|Bangalore|Kolkata|Hyderabad)\b',
          caseSensitive: false,
        ).firstMatch('$sentence ${src.title}');
        final location = locMatch?.group(1) ?? 'India';

        // Require a known weight unit (1g/8g/10g) or a full 10g-scale bullion price (>= 5000)
        if (grams == 0 && amount < 5000) {
          continue;
        }

        // Date label extraction
        final dateMatch = RegExp(
          r'\b(\d{1,2}\s+(?:January|February|March|April|May|June|July|August|September|October|November|December)(?:\s+\d{4})?|(?:January|February|March|April|May|June|July|August|September|October|November|December)\s+\d{1,2}(?:,?\s+\d{4})?)\b',
          caseSensitive: false,
        ).firstMatch(combined);
        final dateLabel = dateMatch?.group(1) ?? (src.publishedDate ?? 'undated');

        final unitStr = grams > 0
            ? (grams == 1 ? 'per 1g' : 'per ${grams}g')
            : 'unit unspecified';
        final per10gNote = grams == 1
            ? ' (₹${(amount * 10).round()} per 10g)'
            : '';
        final candidateText =
            '$location gold ($purity, $unitStr$per10gNote, $dateLabel): $currency${amount.toStringAsFixed(amount == amount.roundToDouble() ? 0 : 2)}';

        final normalized10g = grams > 0
            ? (grams == 1
                  ? amount * 10
                  : (grams == 8 ? (amount * 10) / 8 : amount))
            : null;
        quotes.add((
          fact: ExtractedFact(
            category: FactCategory.commodityPrice,
            subject: '$location gold ($purity)',
            attribute: unitStr,
            temporalScope: dateLabel,
            answerCandidate: candidateText,
            sourceIndex: src.index,
            sourceUrl: src.url,
            supportingText: sentence.trim(),
            publishedDate: src.publishedDate,
            sufficiency: FactSufficiency.directlySupported,
            numericValue: amount,
            normalizedNumericValue: normalized10g,
            currency: currency,
            measurementUnit: unitStr,
            purity: purity,
          ),
          amount: amount,
          currency: currency,
          purity: purity,
          grams: grams,
          location: location,
          dateLabel: dateLabel,
          isStale: isStale,
        ));
      }
    }

    if (quotes.isEmpty) {
      return const StructuredFactReport(
        facts: [],
        overallSufficiency: FactSufficiency.insufficient,
        summary: 'No verified commodity price quotes with units were extracted.',
      );
    }

    // Prefer fresh (non-stale) quotes; on "today" queries, never present stale quotes as today's price
    final fresh = quotes.where((q) => !q.isStale).toList();
    if (isTodayQuery && fresh.isEmpty) {
      return StructuredFactReport(
        facts: const [],
        overallSufficiency: FactSufficiency.insufficient,
        summary:
            'Only outdated price quotations (${quotes.first.dateLabel}) were found; today\'s rate could not be verified.',
        diagnosticReason: FactDiagnosticReason.staleSource,
      );
    }
    final selected = fresh.isNotEmpty ? fresh : quotes;
    final top = selected.take(3).toList();
    final facts = top.map((q) => q.fact).toList();

    // Detect comparable per-10g discrepancy within same purity (> 8% spread)
    var hasComparableDiscrepancy = false;
    final byPurity10g = <String, List<double>>{};
    for (final q in top) {
      if (q.grams <= 0 || q.purity == 'unspecified purity') continue;
      final per10g = q.grams == 1
          ? q.amount * 10
          : (q.grams == 8 ? (q.amount * 10) / 8 : q.amount);
      byPurity10g.putIfAbsent(q.purity, () => []).add(per10g);
    }
    for (final vals in byPurity10g.values) {
      if (vals.length >= 2) {
        final minV = vals.reduce((a, b) => a < b ? a : b);
        final maxV = vals.reduce((a, b) => a > b ? a : b);
        if (minV > 0 && ((maxV - minV) / minV) > 0.08) {
          hasComparableDiscrepancy = true;
          break;
        }
      }
    }

    final hasDistinctDates =
        top.map((q) => q.dateLabel.toLowerCase()).toSet().length > 1;
    final buf = StringBuffer();
    for (var i = 0; i < top.length; i++) {
      if (i > 0) buf.write('; ');
      buf.write('${top[i].fact.answerCandidate} [${top[i].fact.sourceIndex}]');
    }
    buf.write('.');
    if (hasComparableDiscrepancy) {
      buf.write(
        ' (Discrepancy: Sources report significantly different normalized per-10g rates—likely reflecting different market types or timestamps.)',
      );
    } else if (hasDistinctDates) {
      buf.write(' (Note: Quotations span different dates; compare per-unit rates carefully.)');
    }

    final effectiveFacts = hasComparableDiscrepancy
        ? facts
              .map(
                (f) => ExtractedFact(
                  category: f.category,
                  subject: f.subject,
                  attribute: f.attribute,
                  temporalScope: f.temporalScope,
                  answerCandidate: f.answerCandidate,
                  sourceIndex: f.sourceIndex,
                  sourceUrl: f.sourceUrl,
                  supportingText: f.supportingText,
                  publishedDate: f.publishedDate,
                  sufficiency: FactSufficiency.conflicting,
                  hasContradiction: true,
                  contradictionDetails:
                      'Normalized per-10g rates differ by more than 8% across sources.',
                  numericValue: f.numericValue,
                  normalizedNumericValue: f.normalizedNumericValue,
                  currency: f.currency,
                  measurementUnit: f.measurementUnit,
                  purity: f.purity,
                ),
              )
              .toList()
        : facts;

    return StructuredFactReport(
      facts: effectiveFacts,
      overallSufficiency: hasComparableDiscrepancy
          ? FactSufficiency.conflicting
          : FactSufficiency.directlySupported,
      summary:
          'Extracted ${effectiveFacts.length} normalized commodity price quote(s).',
      directGroundedAnswer: buf.toString(),
    );
  }

  String? _extractLocation(String query) {
    final inMatch = RegExp(
      r'\bin\s+([A-Za-z\s]+?)(?:\s+today|\s+now|[?.,]|$)',
      caseSensitive: false,
    ).firstMatch(query);
    if (inMatch != null) {
      return inMatch.group(1)?.trim();
    }
    return null;
  }
}
