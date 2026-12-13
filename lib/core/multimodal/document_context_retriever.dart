import 'dart:math';

import '../ai/context_budget_manager.dart';
import 'media_models.dart';

/// Result of intelligent document chunk retrieval.
class DocumentRetrievalResult {
  final List<DocumentChunk> chunks;
  final String contextBlock;
  final String? coverageNotice;
  final bool hasRelevantMatches;
  final String? fallbackMessage;
  final int totalPages;

  const DocumentRetrievalResult({
    required this.chunks,
    required this.contextBlock,
    this.coverageNotice,
    required this.hasRelevantMatches,
    this.fallbackMessage,
    required this.totalPages,
  });

  factory DocumentRetrievalResult.empty({
    required String fileName,
    required int totalPages,
    required String userQuery,
    List<DocumentOutlineEntry> outline = const [],
  }) {
    final sectionsStr = outline.isNotEmpty
        ? outline
              .map((o) => '- ${o.title} (starts page ${o.startPage})')
              .join('\n')
        : '- Pages 1 to $totalPages';

    final fallback =
        'I couldn\'t find specific information matching "$userQuery" in $fileName ($totalPages pages).\n\n'
        'Available document sections:\n$sectionsStr\n\n'
        'You can ask about one of these units or specify a page (e.g. "Explain page 25" or "What are the important questions in Unit 3?").';

    return DocumentRetrievalResult(
      chunks: const [],
      contextBlock: '',
      hasRelevantMatches: false,
      fallbackMessage: fallback,
      totalPages: totalPages,
    );
  }
}

/// Intelligent, page-aware document retrieval engine.
///
/// Features:
/// 1. Page-aware text chunking with original page references.
/// 2. Unit/Chapter targeted retrieval (e.g. "What are the important questions in Unit 3?").
/// 3. Page-specific targeted retrieval (e.g. "Explain page 25").
/// 4. Cross-chapter / comparative multi-topic retrieval (e.g. "Compare X and Y").
/// 5. Global overview / summary multi-section sampling with explicit coverage notes.
/// 6. Overlap deduplication.
/// 7. Graceful fallback when no relevant content matches the query.
/// 8. Strict token budget compliance (never dumps 137 pages into Gemma).
class DocumentContextRetriever {
  /// Default token limit for retrieved document chunks (~1,800 tokens / ~5,500 chars).
  static const int defaultMaxDocumentTokens =
      ContextBudgetManager.defaultMaxDocumentTokens;

  /// Default character limit for backwards compatibility with legacy API.
  static const int defaultMaxContextChars = 6000;

  /// Maximum chunks to retrieve per turn.
  static const int defaultMaxChunks = 5;

  /// English stopwords excluded from relevance scoring.
  static const Set<String> _stopwords = {
    'a',
    'an',
    'the',
    'and',
    'or',
    'but',
    'if',
    'because',
    'as',
    'what',
    'which',
    'this',
    'that',
    'these',
    'those',
    'such',
    'both',
    'through',
    'about',
    'for',
    'is',
    'of',
    'while',
    'during',
    'to',
    'from',
    'in',
    'out',
    'on',
    'off',
    'over',
    'under',
    'again',
    'further',
    'then',
    'once',
    'here',
    'there',
    'when',
    'where',
    'why',
    'how',
    'all',
    'any',
    'each',
    'few',
    'more',
    'most',
    'other',
    'some',
    'no',
    'nor',
    'not',
    'only',
    'own',
    'same',
    'so',
    'than',
    'too',
    'very',
    's',
    't',
    'can',
    'will',
    'just',
    'don',
    'should',
    'now',
    'i',
    'you',
    'he',
    'she',
    'it',
    'we',
    'they',
    'me',
    'him',
    'her',
    'us',
    'them',
    'my',
    'your',
    'his',
    'its',
    'our',
    'their',
    'mine',
    'yours',
    'ours',
    'please',
    'tell',
    'show',
    'explain',
    'give',
    'help',
  };

  const DocumentContextRetriever();

  /// Retrieves relevant chunks and packages a prompt-safe context block.
  DocumentRetrievalResult retrieveContext({
    required DocumentContext document,
    required String userQuery,
    int maxTokens = defaultMaxDocumentTokens,
    int maxChunks = defaultMaxChunks,
    int? startPage,
    int? endPage,
  }) {
    if (document.pages.isEmpty &&
        (document.documentIndex == null ||
            document.documentIndex!.chunks.isEmpty)) {
      return DocumentRetrievalResult.empty(
        fileName: document.fileName,
        totalPages: document.pageCount,
        userQuery: userQuery,
        outline: document.documentIndex?.outline ?? const [],
      );
    }

    // 1. Gather all document chunks (use pre-indexed chunks or generate from pages)
    var allChunks = _resolveAllChunks(document);
    final effectiveStart = startPage ?? document.selectedStartPage;
    final effectiveEnd = endPage ?? document.selectedEndPage;
    if (effectiveStart != null || effectiveEnd != null) {
      allChunks = allChunks.where((c) {
        if (effectiveStart != null && c.pageNumber < effectiveStart) {
          return false;
        }
        if (effectiveEnd != null && c.pageNumber > effectiveEnd) {
          return false;
        }
        return true;
      }).toList();
    }

    if (allChunks.isEmpty) {
      return DocumentRetrievalResult.empty(
        fileName: document.fileName,
        totalPages: document.pageCount,
        userQuery: userQuery,
        outline: document.documentIndex?.outline ?? const [],
      );
    }

    final queryTerms = _tokenize(userQuery);
    final outline = document.documentIndex?.outline ?? const [];

    // 2. Query classification & chunk selection
    final List<DocumentChunk> selectedChunks;
    String? coverageNotice;

    if (_isSpecificPageQuery(userQuery)) {
      // Pattern: "Explain page 25", "what is on page 40"
      final pageTarget = _extractTargetPage(userQuery);
      selectedChunks = _retrieveForSpecificPage(
        allChunks,
        pageTarget,
        maxTokens,
        maxChunks,
      );
    } else if (_isComparativeQuery(userQuery)) {
      // Pattern: "Compare topic A and topic B", "Compare Unit 1 and Unit 2"
      selectedChunks = _retrieveComparative(
        allChunks,
        userQuery,
        maxTokens,
        maxChunks,
      );
    } else if (_isUnitOrChapterQuery(userQuery)) {
      // Pattern: "What are the important questions in Unit 3?", "Explain Chapter 4"
      final unitTarget = _extractUnitTarget(userQuery);
      selectedChunks = _retrieveForUnit(
        allChunks,
        unitTarget,
        userQuery,
        queryTerms,
        outline,
        maxTokens,
        maxChunks,
      );
    } else if (_isGlobalOverviewQuery(userQuery, queryTerms)) {
      // Pattern: "Summarize this PDF", "Give me all important questions", "2-mark and 16-mark"
      final overviewRes = _retrieveGlobalOverview(
        allChunks,
        document.pageCount,
        outline,
        userQuery,
        maxTokens,
        maxChunks,
      );
      selectedChunks = overviewRes.chunks;
      coverageNotice = overviewRes.coverageNotice;
    } else {
      // Standard keyword search
      selectedChunks = _retrieveByKeyword(
        allChunks,
        userQuery,
        queryTerms,
        maxTokens,
        maxChunks,
      );
    }

    // 3. Fallback check: if nothing scored or selected
    if (selectedChunks.isEmpty) {
      return DocumentRetrievalResult.empty(
        fileName: document.fileName,
        totalPages: document.pageCount,
        userQuery: userQuery,
        outline: outline,
      );
    }

    // 4. Build XML document context block
    final buffer = StringBuffer();
    buffer.writeln(
      '<document_context file="${document.fileName}" total_pages="${document.pageCount}">',
    );

    if (coverageNotice != null) {
      buffer.writeln('[Coverage Notice: $coverageNotice]');
      buffer.writeln();
    }

    for (final chunk in selectedChunks) {
      final headingStr = chunk.heading != null ? ' - [${chunk.heading}]' : '';
      buffer.writeln('--- [Page ${chunk.pageNumber}$headingStr] ---');
      buffer.writeln(chunk.text.trim());
      buffer.writeln();
    }

    buffer.writeln('</document_context>');

    return DocumentRetrievalResult(
      chunks: selectedChunks,
      contextBlock: buffer.toString().trim(),
      coverageNotice: coverageNotice,
      hasRelevantMatches: true,
      totalPages: document.pageCount,
    );
  }

  /// Resolves candidate chunks from document index or synthesizes them from pages.
  List<DocumentChunk> _resolveAllChunks(DocumentContext document) {
    if (document.documentIndex != null &&
        document.documentIndex!.chunks.isNotEmpty) {
      return document.documentIndex!.chunks;
    }

    final chunks = <DocumentChunk>[];
    for (final page in document.pages) {
      final text = page.text.trim();
      if (text.isEmpty) continue;
      chunks.add(
        DocumentChunk(
          id: 'chunk_p${page.pageNumber}_0',
          pageNumber: page.pageNumber,
          chunkIndex: chunks.length,
          text: text,
          estimatedTokens: ContextBudgetManager.estimateTokens(text),
        ),
      );
    }
    return chunks;
  }

  // --- QUERY CLASSIFIERS ---

  bool _isSpecificPageQuery(String query) {
    return RegExp(
      r'\b(?:page|p\.)\s*([0-9]+)\b',
      caseSensitive: false,
    ).hasMatch(query);
  }

  int? _extractTargetPage(String query) {
    final match = RegExp(
      r'\b(?:page|p\.)\s*([0-9]+)\b',
      caseSensitive: false,
    ).firstMatch(query);
    if (match != null && match.group(1) != null) {
      return int.tryParse(match.group(1)!);
    }
    return null;
  }

  bool _isUnitOrChapterQuery(String query) {
    return RegExp(
      r'\b(?:unit|chapter|module|part|section)\s*([0-9]+|[ivx]+)\b',
      caseSensitive: false,
    ).hasMatch(query);
  }

  String? _extractUnitTarget(String query) {
    final match = RegExp(
      r'\b((?:unit|chapter|module|part|section)\s*([0-9]+|[ivx]+))\b',
      caseSensitive: false,
    ).firstMatch(query);
    return match?.group(1);
  }

  bool _isComparativeQuery(String query) {
    final lower = query.toLowerCase();
    return lower.contains('compare ') ||
        lower.contains('difference between ') ||
        lower.contains(' vs ') ||
        lower.contains(' versus ');
  }

  bool _isGlobalOverviewQuery(String query, Set<String> terms) {
    final lower = query.toLowerCase();
    return lower.contains('summarize') ||
        lower.contains('summary') ||
        lower.contains('overview') ||
        lower.contains('all important questions') ||
        lower.contains('give me important questions') ||
        lower.contains('2-mark') ||
        lower.contains('16-mark') ||
        lower.contains('what is this document') ||
        lower.contains('what is this book') ||
        terms.isEmpty;
  }

  // --- RETRIEVAL STRATEGIES ---

  List<DocumentChunk> _retrieveForSpecificPage(
    List<DocumentChunk> allChunks,
    int? targetPage,
    int maxTokens,
    int maxChunks,
  ) {
    if (targetPage == null) return const [];

    final matching = allChunks
        .where((c) => c.pageNumber == targetPage)
        .toList();

    if (matching.isEmpty) {
      // Find closest page
      final closest =
          (allChunks.toList()..sort(
                (a, b) => (a.pageNumber - targetPage).abs().compareTo(
                  (b.pageNumber - targetPage).abs(),
                ),
              ))
              .take(1)
              .toList();
      return closest;
    }

    return _packChunksUnderBudget(matching, maxTokens, maxChunks);
  }

  List<DocumentChunk> _retrieveForUnit(
    List<DocumentChunk> allChunks,
    String? unitTarget,
    String rawQuery,
    Set<String> queryTerms,
    List<DocumentOutlineEntry> outline,
    int maxTokens,
    int maxChunks,
  ) {
    if (unitTarget == null) return const [];
    final lowerUnit = unitTarget.toLowerCase();

    // Check if query asks for questions
    final isAskingQuestions =
        rawQuery.toLowerCase().contains('question') ||
        rawQuery.toLowerCase().contains('exam') ||
        rawQuery.toLowerCase().contains('mark');

    final scored = <_ScoredChunk>[];

    for (final chunk in allChunks) {
      final lowerText = chunk.text.toLowerCase();
      final lowerHeading = (chunk.heading ?? '').toLowerCase();
      var score = 0.0;

      // 1. Direct Unit Match
      if (lowerHeading.contains(lowerUnit) || lowerText.contains(lowerUnit)) {
        score += 50.0;
      }

      // 2. Question keyword boost within the unit
      if (isAskingQuestions) {
        if (lowerText.contains('question') ||
            lowerText.contains('review') ||
            lowerText.contains('exercise') ||
            lowerText.contains('part a') ||
            lowerText.contains('part b')) {
          score += 25.0;
        }
      }

      // 3. Additional query terms
      for (final term in queryTerms) {
        if (lowerText.contains(term)) {
          score += 2.0;
        }
      }

      if (score > 0) {
        scored.add(_ScoredChunk(chunk: chunk, score: score));
      }
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    final candidateChunks = _deduplicateChunks(
      scored.map((s) => s.chunk).toList(),
    );
    return _packChunksUnderBudget(candidateChunks, maxTokens, maxChunks);
  }

  List<DocumentChunk> _retrieveComparative(
    List<DocumentChunk> allChunks,
    String query,
    int maxTokens,
    int maxChunks,
  ) {
    // Split into Topic A and Topic B
    String topicA = '';
    String topicB = '';

    final compareMatch = RegExp(
      r'(?:compare|difference between)\s+(.+?)\s+(?:and|with|to)\s+(.+)',
      caseSensitive: false,
    ).firstMatch(query);

    if (compareMatch != null) {
      topicA = compareMatch.group(1)?.trim() ?? '';
      topicB = compareMatch.group(2)?.trim() ?? '';
    } else {
      final vsParts = query.split(
        RegExp(r'\s+(?:vs\.?|versus)\s+', caseSensitive: false),
      );
      if (vsParts.length >= 2) {
        topicA = vsParts[0].trim();
        topicB = vsParts[1].trim();
      }
    }

    final termsA = _tokenize(topicA);
    final termsB = _tokenize(topicB);

    final chunksA = _scoreAndRank(
      allChunks,
      termsA,
      topicA,
    ).take(2).map((s) => s.chunk).toList();
    final chunksB = _scoreAndRank(
      allChunks,
      termsB,
      topicB,
    ).take(2).map((s) => s.chunk).toList();

    final combined = <DocumentChunk>{...chunksA, ...chunksB}.toList();
    combined.sort((a, b) => a.pageNumber.compareTo(b.pageNumber));

    return _packChunksUnderBudget(combined, maxTokens, maxChunks);
  }

  _OverviewResult _retrieveGlobalOverview(
    List<DocumentChunk> allChunks,
    int totalPages,
    List<DocumentOutlineEntry> outline,
    String rawQuery,
    int maxTokens,
    int maxChunks,
  ) {
    final sampled = <DocumentChunk>[];
    final isQuestionsQuery = rawQuery.toLowerCase().contains('question');

    if (outline.isNotEmpty) {
      // Sample 1 representative chunk per unit
      for (final entry in outline) {
        final unitChunks = allChunks
            .where(
              (c) =>
                  c.pageNumber >= entry.startPage &&
                  (entry.endPage == null || c.pageNumber <= entry.endPage!),
            )
            .toList();

        if (unitChunks.isNotEmpty) {
          if (isQuestionsQuery) {
            // Find chunk with questions in this unit
            final qChunk = unitChunks.firstWhere(
              (c) =>
                  c.text.toLowerCase().contains('question') ||
                  c.text.toLowerCase().contains('review') ||
                  c.text.toLowerCase().contains('exercise'),
              orElse: () => unitChunks.first,
            );
            sampled.add(qChunk);
          } else {
            sampled.add(unitChunks.first);
          }
        }
      }
    } else {
      // Evenly spaced sampling across document
      final step = max(1, (allChunks.length / maxChunks).floor());
      for (
        var i = 0;
        i < allChunks.length && sampled.length < maxChunks;
        i += step
      ) {
        sampled.add(allChunks[i]);
      }
    }

    final packed = _packChunksUnderBudget(
      _deduplicateChunks(sampled),
      maxTokens,
      maxChunks,
    );
    final unitsList = outline.isNotEmpty
        ? outline.map((o) => o.title).join(', ')
        : 'Pages 1-$totalPages';

    final coverageNotice =
        'Sampled key sections across $totalPages pages ($unitsList). '
        'For detailed answers on a specific chapter or page, ask e.g. "Explain Unit 3" or "Important questions in Unit 4".';

    return _OverviewResult(chunks: packed, coverageNotice: coverageNotice);
  }

  List<DocumentChunk> _retrieveByKeyword(
    List<DocumentChunk> allChunks,
    String rawQuery,
    Set<String> queryTerms,
    int maxTokens,
    int maxChunks,
  ) {
    final ranked = _scoreAndRank(allChunks, queryTerms, rawQuery);
    final filtered = ranked
        .where((r) => r.score > 0.5)
        .map((r) => r.chunk)
        .toList();
    final deduplicated = _deduplicateChunks(filtered);
    return _packChunksUnderBudget(deduplicated, maxTokens, maxChunks);
  }

  List<_ScoredChunk> _scoreAndRank(
    List<DocumentChunk> chunks,
    Set<String> terms,
    String rawQuery,
  ) {
    final scored = <_ScoredChunk>[];
    final lowerQuery = rawQuery.toLowerCase().trim();

    for (final chunk in chunks) {
      final lowerText = chunk.text.toLowerCase();
      final lowerHeading = (chunk.heading ?? '').toLowerCase();
      var score = 0.0;

      // Phrase match bonus
      if (lowerQuery.length > 5 && lowerText.contains(lowerQuery)) {
        score += 15.0;
      }

      // Heading match bonus
      for (final term in terms) {
        if (lowerHeading.contains(term)) {
          score += 8.0;
        }
      }

      // Keyword occurrences
      for (final term in terms) {
        final count = _countOccurrences(lowerText, term);
        if (count > 0) {
          score += 1.0 + log(count);
        }
      }

      if (score > 0) {
        scored.add(_ScoredChunk(chunk: chunk, score: score));
      }
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored;
  }

  /// Public utility to deduplicate overlapping chunks from the same page.
  List<DocumentChunk> deduplicateChunks(List<DocumentChunk> chunks) =>
      _deduplicateChunks(chunks);

  List<DocumentChunk> _deduplicateChunks(List<DocumentChunk> chunks) {
    final result = <DocumentChunk>[];
    final seenPages = <int, List<DocumentChunk>>{};

    for (final chunk in chunks) {
      final pageChunks = seenPages.putIfAbsent(chunk.pageNumber, () => []);
      var isDuplicate = false;
      for (final existing in pageChunks) {
        if (_calculateOverlap(chunk.text, existing.text) > 0.4) {
          isDuplicate = true;
          break;
        }
      }
      if (!isDuplicate) {
        pageChunks.add(chunk);
        result.add(chunk);
      }
    }

    return result;
  }

  double _calculateOverlap(String a, String b) {
    if (a.isEmpty || b.isEmpty) return 0.0;
    final wordsA = a.toLowerCase().split(RegExp(r'\s+')).toSet();
    final wordsB = b.toLowerCase().split(RegExp(r'\s+')).toSet();
    final intersection = wordsA.intersection(wordsB);
    return intersection.length / min(wordsA.length, wordsB.length);
  }

  List<DocumentChunk> _packChunksUnderBudget(
    List<DocumentChunk> candidates,
    int maxTokens,
    int maxChunks,
  ) {
    final packed = <DocumentChunk>[];
    var accumulatedTokens = 0;

    for (final chunk in candidates) {
      if (packed.length >= maxChunks) break;
      final tokens = chunk.estimatedTokens > 0
          ? chunk.estimatedTokens
          : ContextBudgetManager.estimateTokens(chunk.text);

      if (accumulatedTokens + tokens > maxTokens && packed.isNotEmpty) {
        continue;
      }

      packed.add(chunk);
      accumulatedTokens += tokens;
    }

    // Keep chronological order by page number
    packed.sort((a, b) => a.pageNumber.compareTo(b.pageNumber));
    return packed;
  }

  int _countOccurrences(String text, String term) {
    var count = 0;
    var index = 0;
    while ((index = text.indexOf(term, index)) != -1) {
      count++;
      index += term.length;
    }
    return count;
  }

  Set<String> _tokenize(String text) {
    return RegExp(r'[a-zA-Z0-9_\-\u0B80-\u0BFF\u0900-\u097F]+')
        .allMatches(text.toLowerCase())
        .map((m) => m.group(0)!)
        .where((w) => w.length > 1 && !_stopwords.contains(w))
        .toSet();
  }

  /// Returns true if the query asks for a whole-document overview, summary, or exam notes.
  bool isGlobalOverviewRequest(String query) =>
      _isGlobalOverviewQuery(query, _tokenize(query));

  /// Groups document chunks into token-bounded sequential batches for staged
  /// map-reduce summarization when a whole-document query exceeds single-turn limits.
  List<List<DocumentChunk>> buildStagedBatches(
    DocumentContext document, {
    int maxTokensPerBatch = 1500,
    int maxBatches = 4,
  }) {
    var allChunks = _resolveAllChunks(document);
    final start = document.selectedStartPage;
    final end = document.selectedEndPage;
    if (start != null || end != null) {
      allChunks = allChunks.where((c) {
        if (start != null && c.pageNumber < start) return false;
        if (end != null && c.pageNumber > end) return false;
        return true;
      }).toList();
    }

    if (allChunks.isEmpty) return const [];

    final batches = <List<DocumentChunk>>[];
    var currentBatch = <DocumentChunk>[];
    var currentTokens = 0;

    for (final chunk in allChunks) {
      final t = chunk.estimatedTokens > 0
          ? chunk.estimatedTokens
          : ContextBudgetManager.estimateTokens(chunk.text);
      if (currentBatch.isNotEmpty && currentTokens + t > maxTokensPerBatch) {
        batches.add(currentBatch);
        if (batches.length >= maxBatches) break;
        currentBatch = <DocumentChunk>[];
        currentTokens = 0;
      }
      currentBatch.add(chunk);
      currentTokens += t + 20;
    }

    if (currentBatch.isNotEmpty && batches.length < maxBatches) {
      batches.add(currentBatch);
    }
    return batches;
  }

  // --- BACKWARDS COMPATIBILITY WRAPPERS ---

  /// Builds a prompt-ready context block (legacy method maintained for backwards compatibility).
  String buildContext({
    required DocumentContext document,
    required String userQuery,
    int maxChars = defaultMaxContextChars,
  }) {
    final maxTokens = (maxChars / 3.2).floor();
    final result = retrieveContext(
      document: document,
      userQuery: userQuery,
      maxTokens: maxTokens,
    );
    return result.contextBlock;
  }

  /// Selects relevant pages (legacy method maintained for backwards compatibility).
  List<DocumentPage> selectRelevantPages({
    required DocumentContext document,
    required String userQuery,
    int maxChars = defaultMaxContextChars,
  }) {
    final maxTokens = (maxChars / 3.2).floor();
    final result = retrieveContext(
      document: document,
      userQuery: userQuery,
      maxTokens: maxTokens,
    );

    final selectedPages = <DocumentPage>[];
    final seen = <int>{};
    for (final ch in result.chunks) {
      if (!seen.contains(ch.pageNumber)) {
        seen.add(ch.pageNumber);
        final page = document.pages.firstWhere(
          (p) => p.pageNumber == ch.pageNumber,
          orElse: () => DocumentPage(pageNumber: ch.pageNumber, text: ch.text),
        );
        selectedPages.add(page);
      }
    }
    return selectedPages;
  }
}

class _ScoredChunk {
  final DocumentChunk chunk;
  final double score;

  const _ScoredChunk({required this.chunk, required this.score});
}

class _OverviewResult {
  final List<DocumentChunk> chunks;
  final String? coverageNotice;

  const _OverviewResult({required this.chunks, this.coverageNotice});
}
