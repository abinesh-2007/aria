from pathlib import Path
p=Path('lib/core/search/data/search_mob_client.dart')
s=p.read_text()
s=s.replace("import '../domain/search_mob_result.dart';", "import '../domain/search_mob_result.dart';\nimport '../domain/search_cancellation.dart';")
s=s.replace('    int maxResults = SearchSettings.defaultMaxResults,\n', '    int maxResults = SearchSettings.defaultMaxResults,\n    SearchCancellation? cancellation,\n',1)
s=s.replace('      path: _preferredEndpoint,','      cancellation: cancellation,\n      path: _preferredEndpoint,',1)
s=s.replace("      path: _preferredEndpoint,\n      queryParameters: {'q': 'ping'},", "      path: '/healthz',\n      queryParameters: const {},")
a=s.index('    try {', s.index('Future<SearchMobResult> _executeRequestWithDeadline'))
b=s.index('  /// Internal HTTP',a)
s=s[:a]+'''    final client = _clientFactory?.call() ?? HttpClient();
    try {
      if (cancellation?.isCancelled == true) {
        return const SearchMobResult(status: SearchMobStatus.cancelled);
      }
      return await Future.any<SearchMobResult>([
        _executeInternal(
          client: client,
          path: path,
          queryParameters: queryParameters,
          port: port,
          maxResults: maxResults,
        ),
        if (cancellation != null)
          cancellation.whenCancelled.then((_) =>
              const SearchMobResult(status: SearchMobStatus.cancelled)),
      ]).timeout(overallDeadline, onTimeout: () =>
          SearchMobResult.timeout('Search request deadline exceeded'));
    } finally {
      // Future.timeout alone does not stop IO, especially a stalled body stream.
      client.close(force: true);
    }
  }

'''+s[b:]
s=s.replace('    required String path,\n', '    SearchCancellation? cancellation,\n    required String path,\n',1)
pos=s.index('Future<SearchMobResult> _executeInternal')
s=s[:pos]+s[pos:].replace('    required String path,','    required HttpClient client,\n    required String path,',1).replace('    final client = _clientFactory?.call() ?? HttpClient();\n','',1)
s=s.replace('      request.headers.set(HttpHeaders.acceptHeader', '      request.followRedirects = false;\n      request.headers.set(HttpHeaders.acceptHeader')
s=s.replace('if (response.statusCode == HttpStatus.notFound)', "if (path != '/healthz' && response.statusCode == HttpStatus.notFound)")
s=s.replace('        fallbackReq.headers.set(HttpHeaders.acceptHeader', '        fallbackReq.followRedirects = false;\n        fallbackReq.headers.set(HttpHeaders.acceptHeader')
s=s.replace('        allowMalformed: true,','        allowMalformed: false,')
pos=s.index('      if (bodyString.trim().isEmpty)')
s=s[:pos]+'''      if (path == '/healthz') {
        return bodyString.trim() == 'ok'
            ? const SearchMobResult(status: SearchMobStatus.healthy,
                statusCode: 200, endpoint: '/healthz')
            : SearchMobResult.invalidResponse('Invalid health response');
      }

'''+s[pos:]
s=s.replace("'Failed to parse SearchMob JSON payload: $e'", "'Failed to parse SearchMob JSON payload'")
pos=s.index('      final results = SearchResult.parseList')
s=s[:pos]+'''      final items = decodedJson is Map
          ? (decodedJson['results'] ?? decodedJson['data'] ?? decodedJson['items'])
          : decodedJson;
      if (items is! List) {
        return SearchMobResult.invalidResponse('Missing search results array',
            statusCode: statusCode, endpoint: effectiveEndpoint);
      }

'''+s[pos:]
s=s.replace('response timeout (3,500 ms)', 'response timeout (5,000 ms)').replace('5-second hard deadline','8-second hard deadline').replace('Issues a minimal test query and checks for a valid SearchMob response.', 'Checks GET /healthz without contacting upstream search engines.')
p.write_text(s)
p=Path('lib/core/search/domain/search_mob_result.dart'); s=p.read_text().replace('enum SearchMobStatus {','enum SearchMobStatus {\n  healthy,\n  cancelled,');p.write_text(s)
p=Path('lib/core/search/domain/search_result.dart');s=p.read_text();s=s.replace("      final publishedDate =\n", "      final millis = item['publishedMillis'];\n      final epochDate = millis is int && millis.abs() <= 8640000000000000\n          ? DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true).toIso8601String()\n          : null;\n      final publishedDate =\n          epochDate ??\n");p.write_text(s)
for name in ['test/aria_d3_search_integration_test.dart','test/aria_p0_native_session_and_search_loop_test.dart']:
 p=Path(name);s=p.read_text();s="import 'package:ai_companion/core/search/domain/search_cancellation.dart';\n"+s;s=s.replace('  Future<SearchMobResult> search(\n','  Future<SearchMobResult> search(\n');pos=s.index('  Future<SearchMobResult> search(');end=s.index('  })',pos);s=s[:end]+'    SearchCancellation? cancellation,\n'+s[end:];p.write_text(s)
