from pathlib import Path
def edit(name, fn):
 p=Path(name);p.write_text(fn(p.read_text(encoding='utf8')),encoding='utf8')
edit('lib/core/search/domain/search_mob_result.dart',lambda s:s.replace('  final String? endpoint;', '''  final String? endpoint;
  final String? query;
  final String? didYouMean;
  final String? showingResultsFor;

  /// Even a one-letter correction can change an entity (Iran/Iraq).
  /// Never silently assume semantic equivalence from spelling similarity.
  bool needsQueryConfirmation(String requested) {
    String normalize(String text) => text.trim().toLowerCase().replaceAll(RegExp(r'\\s+'), ' ');
    final actual = showingResultsFor ?? query;
    return actual != null && normalize(actual) != normalize(requested);
  }''').replace('    this.endpoint,','    this.endpoint,\n    this.query,\n    this.didYouMean,\n    this.showingResultsFor,').replace('''    String? endpoint,
  }) {
    if (results.isEmpty)''','''    String? endpoint,
    String? query,
    String? didYouMean,
    String? showingResultsFor,
  }) {
    if (results.isEmpty)''').replace('''        endpoint: endpoint,
      );
    }
    return SearchMobResult(''','''        endpoint: endpoint,
        query: query, didYouMean: didYouMean, showingResultsFor: showingResultsFor,
      );
    }
    return SearchMobResult(''',1).replace('''      status: SearchMobStatus.success,
      results: results,''','''      status: SearchMobStatus.success,
      query: query, didYouMean: didYouMean, showingResultsFor: showingResultsFor,
      results: results,'''))
p='lib/core/search/data/search_mob_client.dart'
def client(s):
 a=s.index('      if (results.isEmpty) {',s.index('final results = SearchResult.parseList'))
 b=s.index('      return SearchMobResult.success(',a)
 s=s[:a]+'''      String? metadata(String key) {
        final value = decodedJson is Map ? decodedJson[key] : null;
        if (value is! String || value.trim().isEmpty) return null;
        return value.replaceAll(RegExp(r'[\\x00-\\x1f]'), ' ').trim().substring(
            0, value.replaceAll(RegExp(r'[\\x00-\\x1f]'), ' ').trim().length.clamp(0, maxQueryLength));
      }

'''+s[b:]
 s=s.replace('''        results,
        statusCode: statusCode,''','''        results,
        query: metadata('query'),
        didYouMean: metadata('didYouMean'),
        showingResultsFor: metadata('showingResultsFor'),
        statusCode: statusCode,''')
 return s
edit(p,client)
edit('lib/core/search/domain/search_evidence_builder.dart',lambda s:s.replace("import 'search_result.dart';", "import 'search_result.dart';\nimport 'search_relevance.dart';").replace('for (final res in results) {','for (final res in const SearchRelevance().select(userQuery ?? \'\', results)) {').replace("      source.writeln('URL: ${_cleanField(item.url, 1000)}');", "      source.writeln('URL: ${Uri.parse(item.url)}');").replace("      if (item.url.length > 1000 ||", "      if (Uri.parse(item.url).toString().length > 1000 ||").replace("    buffer.writeln('\\n--- EVIDENCE SOURCES ---');", """    buffer.writeln('Do not treat an outdated or undated report as proof of current status. '
        'If sources disagree, state the disagreement rather than select a winner without evidence.');
    buffer.writeln('\\n--- EVIDENCE SOURCES ---');""").replace('final clean = value\n', "final clean = value\n        .replaceAll(RegExp(r'<[^>]*>'), ' ')\n"))
edit('lib/shared/models/chat_message.dart',lambda s:s.replace('  final List<SearchResult>? searchSources;', '  final List<SearchResult>? searchSources;\n  final String? searchNotice;').replace('    this.searchSources,','    this.searchSources,\n    this.searchNotice,').replace('    List<SearchResult>? searchSources,','    List<SearchResult>? searchSources,\n    String? searchNotice,').replace('      searchSources: searchSources ?? this.searchSources,','      searchSources: searchSources ?? this.searchSources,\n      searchNotice: searchNotice ?? this.searchNotice,').replace("      'text': text,", "      'text': text,\n      if (searchNotice != null) 'searchNotice': searchNotice,").replace('      searchSources: sources,',"      searchSources: sources,\n      searchNotice: json['searchNotice'] as String?,"))
edit('lib/shared/widgets/app_chat_bubble.dart',lambda s:s.replace('''                  if (!isUser &&
                      message.searchSources''','''                  if (!isUser && message.searchNotice != null)
                    Text(message.searchNotice!, key: const Key('search_query_notice'),
                      style: theme.textTheme.labelSmall?.copyWith(color: textColor)),
                  if (!isUser &&
                      message.searchSources'''))
