import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/search/data/search_mob_client.dart';
import 'package:ai_companion/core/search/data/search_settings_repository.dart';
import 'package:ai_companion/core/search/domain/search_mob_result.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/features/settings/presentation/screens/settings_screen.dart';

void main() {
  group('ARIA Phase D2: SearchResult Domain Model Tests', () {
    test('1. Valid HTTPS public domains are accepted', () {
      expect(
        SearchResult.isValidSourceUrl('https://docs.flutter.dev/release/notes'),
        isTrue,
      );
      expect(
        SearchResult.isValidSourceUrl('https://en.wikipedia.org/wiki/UART'),
        isTrue,
      );
      expect(
        SearchResult.isValidSourceUrl(
          'https://tamil.thehindu.com/news/national',
        ),
        isTrue,
      );
      // Valid public IPs (e.g. Cloudflare / Google public DNS)
      expect(
        SearchResult.isValidSourceUrl('https://1.1.1.1/dns-query'),
        isTrue,
      );
      expect(SearchResult.isValidSourceUrl('https://8.8.8.8/test'), isTrue);
    });

    test('2. Insecure HTTP URLs are strictly rejected', () {
      expect(
        SearchResult.isValidSourceUrl('http://docs.flutter.dev/release/notes'),
        isFalse,
      );
      expect(
        SearchResult.isValidSourceUrl('http://en.wikipedia.org/wiki/UART'),
        isFalse,
      );
      expect(
        SearchResult.isValidSourceUrl('http://127.0.0.1:8787/api/search'),
        isFalse,
      );
    });

    test('3. Malformed and non-web URLs are rejected', () {
      expect(SearchResult.isValidSourceUrl(''), isFalse);
      expect(SearchResult.isValidSourceUrl('   '), isFalse);
      expect(SearchResult.isValidSourceUrl('not_a_valid_url'), isFalse);
      expect(
        SearchResult.isValidSourceUrl('file:///sdcard/document.pdf'),
        isFalse,
      );
      expect(SearchResult.isValidSourceUrl('javascript:alert(1)'), isFalse);
      expect(
        SearchResult.isValidSourceUrl('data:text/html;base64,PHNjcmlwdD4='),
        isFalse,
      );
      expect(
        SearchResult.isValidSourceUrl('intent://example.com#Intent'),
        isFalse,
      );
    });

    test('4. URLs containing credentials in userInfo are rejected', () {
      expect(
        SearchResult.isValidSourceUrl('https://user:password@example.com/data'),
        isFalse,
      );
      expect(
        SearchResult.isValidSourceUrl('https://admin@secure.site.org'),
        isFalse,
      );
    });

    test('5. Loopback and pseudo-local domains are rejected', () {
      expect(SearchResult.isValidSourceUrl('https://localhost/api'), isFalse);
      expect(
        SearchResult.isValidSourceUrl('https://sub.localhost/api'),
        isFalse,
      );
      expect(
        SearchResult.isValidSourceUrl('https://myrobot.local/status'),
        isFalse,
      );
      expect(SearchResult.isValidSourceUrl('https://internal.lan/db'), isFalse);
      expect(SearchResult.isValidSourceUrl('https://127.0.0.1/api'), isFalse);
      expect(
        SearchResult.isValidSourceUrl('https://127.0.0.254/status'),
        isFalse,
      );
      expect(SearchResult.isValidSourceUrl('https://[::1]/api'), isFalse);
    });

    test(
      '6. Private and link-local IPv4 addresses are rejected via numerical byte checks',
      () {
        // 10.0.0.0/8
        expect(
          SearchResult.isValidSourceUrl('https://10.0.0.1/status'),
          isFalse,
        );
        expect(
          SearchResult.isValidSourceUrl('https://10.255.255.254/info'),
          isFalse,
        );
        // 172.16.0.0/12
        expect(
          SearchResult.isValidSourceUrl('https://172.16.0.1/data'),
          isFalse,
        );
        expect(
          SearchResult.isValidSourceUrl('https://172.31.255.254/test'),
          isFalse,
        );
        // Note: 172.15.x.x and 172.32.x.x are public IPs, so they are allowed
        expect(
          SearchResult.isValidSourceUrl('https://172.15.1.1/public'),
          isTrue,
        );
        expect(
          SearchResult.isValidSourceUrl('https://172.32.1.1/public'),
          isTrue,
        );
        // 192.168.0.0/16
        expect(
          SearchResult.isValidSourceUrl('https://192.168.1.1/admin'),
          isFalse,
        );
        expect(
          SearchResult.isValidSourceUrl('https://192.168.254.254/test'),
          isFalse,
        );
        // 169.254.0.0/16 (Link-local)
        expect(
          SearchResult.isValidSourceUrl('https://169.254.1.1/link'),
          isFalse,
        );
        // 100.64.0.0/10 (Carrier-Grade NAT)
        expect(
          SearchResult.isValidSourceUrl('https://100.64.0.1/cgn'),
          isFalse,
        );
        expect(
          SearchResult.isValidSourceUrl('https://100.127.255.254/cgn'),
          isFalse,
        );
      },
    );

    test('7. Private and link-local IPv6 addresses are rejected', () {
      // Unique Local Addresses (fc00::/7)
      expect(
        SearchResult.isValidSourceUrl('https://[fc00::1]/service'),
        isFalse,
      );
      expect(
        SearchResult.isValidSourceUrl('https://[fd12:3456:789a::1]/data'),
        isFalse,
      );
      // Link-Local (fe80::/10)
      expect(
        SearchResult.isValidSourceUrl('https://[fe80::1ff:fe00:1]/test'),
        isFalse,
      );
      // IPv4-mapped private IPv6
      expect(
        SearchResult.isValidSourceUrl('https://[::ffff:192.168.1.1]/admin'),
        isFalse,
      );
      expect(
        SearchResult.isValidSourceUrl('https://[::ffff:10.0.0.1]/admin'),
        isFalse,
      );
    });

    test('8. Duplicate URLs are removed based on normalized form', () {
      final rawResults = [
        {
          'title': 'Result 1',
          'url': 'https://example.com/docs/page',
          'snippet': 'First snippet',
        },
        {
          'title': 'Result 2 Duplicate with fragment',
          'url': 'https://example.com/docs/page#section1',
          'snippet': 'Second snippet',
        },
        {
          'title': 'Result 3 Duplicate with uppercase host and trailing slash',
          'url': 'https://EXAMPLE.COM/docs/page/',
          'snippet': 'Third snippet',
        },
        {
          'title': 'Result 4 Distinct page',
          'url': 'https://example.com/docs/other',
          'snippet': 'Fourth snippet',
        },
      ];

      final parsed = SearchResult.parseList(rawResults);
      expect(parsed.length, equals(2));
      expect(parsed[0].title, equals('Result 1'));
      expect(parsed[1].title, equals('Result 4 Distinct page'));
    });

    test('9. Oversized titles (> 120) and snippets (> 700) are trimmed', () {
      final hugeTitle = 'A' * 200;
      final hugeSnippet = 'B' * 1000;
      final rawResults = [
        {
          'title': hugeTitle,
          'url': 'https://example.com/article',
          'snippet': hugeSnippet,
        },
      ];

      final parsed = SearchResult.parseList(rawResults);
      expect(parsed.length, equals(1));
      expect(parsed.first.title.length, equals(SearchResult.maxTitleLength));
      expect(
        parsed.first.snippet.length,
        equals(SearchResult.maxSnippetLength),
      );
    });

    test('10. Results are capped at maxResults (default 5)', () {
      final rawResults = List.generate(
        10,
        (i) => {
          'title': 'Result $i',
          'url': 'https://example.com/page_$i',
          'snippet': 'Snippet $i',
        },
      );

      final parsedDefault = SearchResult.parseList(rawResults);
      expect(parsedDefault.length, equals(5));

      final parsedCappedAt3 = SearchResult.parseList(rawResults, maxCount: 3);
      expect(parsedCappedAt3.length, equals(3));
    });
  });

  group('ARIA Phase D2: SearchSettings Domain & Persistence Tests', () {
    test(
      '1. Default settings are enabled (Auto mode) with port 8787 and maxResults 3',
      () {
        const settings = SearchSettings();
        expect(settings.isEnabled, isTrue);
        expect(settings.port, equals(8787));
        expect(settings.routingMode, equals(SearchRoutingMode.automatic));
        expect(settings.maxResults, equals(3));
      },
    );

    test('2. Invalid ports are clamped or sanitized', () {
      expect(SearchSettings.isValidPort(80), isFalse); // privileged
      expect(SearchSettings.isValidPort(8787), isTrue);
      expect(SearchSettings.isValidPort(65535), isTrue);
      expect(SearchSettings.isValidPort(70000), isFalse);

      expect(
        SearchSettings.sanitizePort(80),
        equals(SearchSettings.defaultPort),
      );
      expect(SearchSettings.sanitizePort(9000), equals(9000));
    });

    test('3. Max results are clamped between 1 and 5', () {
      expect(SearchSettings.sanitizeMaxResults(0), equals(1));
      expect(SearchSettings.sanitizeMaxResults(4), equals(4));
      expect(SearchSettings.sanitizeMaxResults(10), equals(5));
    });

    test('4. SearchSettings serializes and deserializes cleanly via JSON', () {
      const original = SearchSettings(
        isEnabled: true,
        port: 9090,
        routingMode: SearchRoutingMode.manualOnly,
        maxResults: 4,
      );

      final json = original.toJson();
      final restored = SearchSettings.fromJson(json);

      expect(restored.isEnabled, isTrue);
      expect(restored.port, equals(9090));
      expect(restored.routingMode, equals(SearchRoutingMode.manualOnly));
      expect(restored.maxResults, equals(4));
    });

    test(
      '5. LocalSearchSettingsRepository persists and loads settings across reload',
      () async {
        String? tempDir;
        final temp = await Directory.systemTemp.createTemp('aria_search_test_');
        tempDir = temp.path;

        try {
          final repo = LocalSearchSettingsRepository(
            directoryResolver: () async => tempDir!,
          );

          // Initial load returns default
          final initial = await repo.loadSettings();
          expect(initial.isEnabled, isTrue);
          expect(initial.port, equals(8787));

          // Save customized settings
          const updated = SearchSettings(
            isEnabled: false,
            port: 8888,
            routingMode: SearchRoutingMode.manualOnly,
            maxResults: 5,
          );
          await repo.saveSettings(updated);

          // Reload with a fresh repository instance
          final freshRepo = LocalSearchSettingsRepository(
            directoryResolver: () async => tempDir!,
          );
          final loaded = await freshRepo.loadSettings();

          expect(loaded.isEnabled, isFalse);
          expect(loaded.port, equals(8888));
          expect(loaded.routingMode, equals(SearchRoutingMode.manualOnly));
          expect(loaded.maxResults, equals(5));

          // Reset settings
          await freshRepo.resetSettings();
          final resetLoaded = await freshRepo.loadSettings();
          expect(resetLoaded.isEnabled, isTrue);
          expect(resetLoaded.port, equals(8787));
        } finally {
          await temp.delete(recursive: true);
        }
      },
    );
  });

  group('ARIA Phase D2: SearchMobClient Networking & Resilience Tests', () {
    late HttpServer server;
    late int serverPort;

    setUpAll(() {
      HttpOverrides.global = null;
    });

    setUp(() async {
      HttpOverrides.global = null;
      // Bind a real loopback HTTP server to an ephemeral port on 127.0.0.1
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      serverPort = server.port;
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test(
      '1. Successful JSON response with valid search results is parsed',
      () async {
        server.listen((HttpRequest request) {
          expect(request.uri.path, equals('/api/search'));
          expect(request.uri.queryParameters['q'], equals('flutter release'));
          expect(
            request.headers.value(HttpHeaders.acceptHeader),
            equals('application/json'),
          );

          final payload = jsonEncode({
            'results': [
              {
                'title': 'Flutter 3.29 Release',
                'url': 'https://docs.flutter.dev/release',
                'snippet': 'The latest Flutter release features.',
                'engine': 'google',
              },
              {
                'title': 'Dart 3.7 Release',
                'url': 'https://dart.dev/release',
                'snippet': 'Dart updates.',
              },
            ],
          });

          request.response
            ..headers.contentType = ContentType.json
            ..statusCode = HttpStatus.ok
            ..write(payload)
            ..close();
        });

        const client = SearchMobClient();
        final result = await client.search(
          'flutter release',
          port: serverPort,
          maxResults: 5,
        );

        expect(result.status, equals(SearchMobStatus.success));
        expect(result.results.length, equals(2));
        expect(result.results[0].title, equals('Flutter 3.29 Release'));
        expect(
          result.results[0].url,
          equals('https://docs.flutter.dev/release'),
        );
        expect(result.results[1].title, equals('Dart 3.7 Release'));
      },
    );

    test('2. Empty results array returns SearchMobStatus.empty', () async {
      server.listen((HttpRequest request) {
        final payload = jsonEncode({'results': []});
        request.response
          ..headers.contentType = ContentType.json
          ..statusCode = HttpStatus.ok
          ..write(payload)
          ..close();
      });

      const client = SearchMobClient();
      final result = await client.search(
        'random non-existent query',
        port: serverPort,
      );

      expect(result.status, equals(SearchMobStatus.empty));
      expect(result.results, isEmpty);
    });

    test(
      '3. Connection refused on wrong port returns SearchMobStatus.unavailable cleanly',
      () async {
        const client = SearchMobClient();
        // Point to a port where no server is listening
        final result = await client.search(
          'test query',
          port: 65432, // Unused port
        );

        expect(result.status, equals(SearchMobStatus.unavailable));
        expect(result.errorMessage, contains('unreachable'));
        expect(result.results, isEmpty);
      },
    );

    test(
      '4. HTTP 404 or 500 error returns SearchMobStatus.invalidResponse',
      () async {
        server.listen((HttpRequest request) {
          request.response
            ..statusCode = HttpStatus.internalServerError
            ..write('Internal server error in search worker')
            ..close();
        });

        const client = SearchMobClient();
        final result = await client.search('error trigger', port: serverPort);

        expect(result.status, equals(SearchMobStatus.invalidResponse));
        expect(result.statusCode, equals(HttpStatus.internalServerError));
      },
    );

    test('5. Malformed JSON returns SearchMobStatus.invalidResponse', () async {
      server.listen((HttpRequest request) {
        request.response
          ..statusCode = HttpStatus.ok
          ..write('<<< NOT VALID JSON >>>')
          ..close();
      });

      const client = SearchMobClient();
      final result = await client.search('malformed test', port: serverPort);

      expect(result.status, equals(SearchMobStatus.invalidResponse));
      expect(result.errorMessage, contains('Failed to parse SearchMob JSON'));
    });

    test(
      '6. Oversized response (> 256 KB) is rejected to protect memory',
      () async {
        server.listen((HttpRequest request) {
          // Send ~300 KB payload
          final hugeString = 'X' * (300 * 1024);
          request.response
            ..statusCode = HttpStatus.ok
            ..write(hugeString)
            ..close();
        });

        const client = SearchMobClient();
        final result = await client.search('huge payload', port: serverPort);

        expect(result.status, equals(SearchMobStatus.invalidResponse));
        expect(
          result.errorMessage,
          contains('exceeded maximum allowed payload'),
        );
      },
    );

    test(
      '7. Empty query is rejected upfront without sending HTTP request',
      () async {
        const client = SearchMobClient();
        final result = await client.search('   ', port: serverPort);

        expect(result.status, equals(SearchMobStatus.invalidResponse));
        expect(result.errorMessage, contains('cannot be empty'));
      },
    );

    test(
      '8. testConnection() checks health without an upstream query',
      () async {
        server.listen((HttpRequest request) {
          expect(request.uri.path, '/healthz');
          expect(request.uri.queryParameters, isEmpty);
          const payload = 'ok';
          request.response
            ..statusCode = HttpStatus.ok
            ..write(payload)
            ..close();
        });

        const client = SearchMobClient();
        final result = await client.testConnection(port: serverPort);

        // Health confirms only the local server, not online engine availability.
        expect(result.status, equals(SearchMobStatus.healthy));
        expect(result.statusCode, equals(200));
      },
    );
  });

  group('ARIA Phase D2: Settings UI & Controller Widget Tests', () {
    testWidgets('1. SettingsScreen renders SearchMob card with port and toggle', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: SettingsScreen())),
      );
      await tester.pumpAndSettle();

      // Find Web Search section header
      expect(find.text('Web Search (SearchMob)'), findsOneWidget);
      expect(find.text('Enable Web Search'), findsOneWidget);

      // Initially SearchMob is enabled by default in Auto mode, so port field and controls are visible
      expect(find.text('SearchMob Port (1024–65535)'), findsOneWidget);
      expect(find.text('Search Trigger Mode'), findsOneWidget);
      expect(find.text('Test Connection'), findsOneWidget);
      expect(find.text('Not tested'), findsOneWidget);
      expect(
        find.textContaining(
          'When web search is used, your search query is sent through SearchMob',
        ),
        findsOneWidget,
      );

      // Toggle switch to disable
      final switchFinder = find.widgetWithText(
        SwitchListTile,
        'Enable Web Search',
      );
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      // Now port field is not visible
      expect(find.text('SearchMob Port (1024–65535)'), findsNothing);
    });

    testWidgets('2. Port validation feedback is displayed for invalid inputs', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: SettingsScreen())),
      );
      await tester.pumpAndSettle();

      // SearchMob is enabled by default, port field is visible
      final portField = find.byKey(const Key('searchmob_port_field'));
      expect(portField, findsOneWidget);

      // Enter invalid port (80 is below 1024)
      await tester.enterText(portField, '80');
      await tester.pumpAndSettle();

      expect(find.text('Valid port: 1024–65535'), findsOneWidget);

      // Enter valid port (9090)
      await tester.enterText(portField, '9090');
      await tester.pumpAndSettle();

      expect(find.text('Valid port: 1024–65535'), findsNothing);
    });
  });
}
