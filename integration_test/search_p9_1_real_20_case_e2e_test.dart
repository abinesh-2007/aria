import 'dart:io';
import 'dart:isolate';

import 'package:ai_companion/core/search/domain/search_diagnostics.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/search/presentation/search_settings_controller.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_chat/presentation/screens/ai_chat_screen.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/features/companion/presentation/screens/companion_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Future<void> _ensureGemmaModelPresent() async {
  const dstPath =
      '/data/user/0/com.aicompanion.app.ai_companion/files/models/gemma-4-E2B-it.litertlm';
  const srcPath = '/data/local/tmp/gemma-4-E2B-it.litertlm';
  await Isolate.run(() {
    final dst = File(dstPath);
    if (!dst.existsSync() && File(srcPath).existsSync()) {
      dst.parent.createSync(recursive: true);
      File(srcPath).copySync(dstPath);
    }
  });
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('P9.1 Real 20-Case SearchMob -> Gemma 4 E2B Response Quality Benchmark', (tester) async {
    await _ensureGemmaModelPresent();
    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const MaterialApp(home: CompanionScreen());
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final loadDeadline = DateTime.now().add(const Duration(seconds: 150));
    var manualTriggered = false;
    while (DateTime.now().isBefore(loadDeadline)) {
      await tester.pump(const Duration(milliseconds: 500));
      final m = container.read(modelManagerProvider).selectedModel;
      if (m.isLoaded) break;
      if (!manualTriggered && m.isDownloaded) {
        manualTriggered = true;
        await container.read(modelManagerProvider.notifier).loadModel('gemma-4-e2b');
      }
    }
    expect(container.read(modelManagerProvider).selectedModel.isLoaded, isTrue);

    await container.read(searchSettingsProvider.notifier).updateSettings(
      const SearchSettings(
        isEnabled: true,
        routingMode: SearchRoutingMode.automatic,
        providerMode: SearchProviderMode.embeddedSearchMobExperimental,
        strictOnDeviceOnly: false,
        maxResults: 5,
      ),
    );

    final companion = container.read(companionChatProvider.notifier);

    Future<void> waitCompanionIdle() async {
      final deadline = DateTime.now().add(const Duration(seconds: 360));
      while (DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 250));
        if (!container.read(companionChatProvider).isGenerating) return;
      }
      fail('Timed out waiting for Companion Gemma generation');
    }

    final cases = <({String id, String lang, String q, bool expectSearch})>[
      (id: 'C01', lang: 'en', q: 'Explain photosynthesis.', expectSearch: false),
      (id: 'C02', lang: 'en', q: 'Why is Chennai humid during summer?', expectSearch: false),
      (id: 'C03', lang: 'en', q: 'I am feeling tired today.', expectSearch: false),
      (id: 'C04', lang: 'en', q: 'Who was the Chief Minister of Tamil Nadu in 2016?', expectSearch: true),
      (id: 'C05', lang: 'en', q: 'Who is the current Chief Minister of Tamil Nadu?', expectSearch: true),
      (id: 'C06', lang: 'en', q: "What's the weather in Chennai right now?", expectSearch: true),
      (id: 'C07', lang: 'en', q: 'What about tomorrow?', expectSearch: true),
      (id: 'C08', lang: 'en', q: 'And Mumbai?', expectSearch: true),
      (id: 'C09', lang: 'en', q: "Hello Aria, what's today's gold price?", expectSearch: true),
      (id: 'C10', lang: 'en', q: "Tell me about today's cricket match.", expectSearch: true),
      (id: 'C11', lang: 'en', q: 'What is the latest news in India today?', expectSearch: true),
      (id: 'C12', lang: 'en', q: 'Who owns Twitter now?', expectSearch: true),
      (id: 'C13', lang: 'en', q: 'Is Threads still active?', expectSearch: true),
      (id: 'C14', lang: 'ta', q: 'ஒளிச்சேர்க்கை என்றால் என்ன?', expectSearch: false),
      (id: 'C15', lang: 'ta', q: 'தமிழ்நாடு தற்போதைய முதல்வர் யார்?', expectSearch: true),
      (id: 'C16', lang: 'tanglish', q: 'Inaiku Chennai weather epdi irukku?', expectSearch: true),
      (id: 'C17', lang: 'tanglish', q: 'Epdi iruka da?', expectSearch: false),
      (id: 'C18', lang: 'hi', q: 'आज दिल्ली का मौसम कैसा है?', expectSearch: true),
      (id: 'C19', lang: 'hi', q: 'भारत के वर्तमान प्रधानमंत्री कौन हैं?', expectSearch: true),
      (id: 'C20', lang: 'hinglish', q: 'Aaj gold rate kya hai?', expectSearch: true),
    ];

    final failures = <String>[];
    final blockedCases = <String>[];
    var classifierInvocations = 0;
    var classifierValidCount = 0;
    var classifierTimeoutCount = 0;
    var classifierTotalMs = 0;
    var classifierMaxMs = 0;
    var totalPipelineMs = 0;

    String? c05Answer;
    String? c15Answer;

    for (final c in cases) {
      await companion.sendMessage(c.q);
      await waitCompanionIdle();
      final msg = container.read(companionChatProvider).messages.last;
      final diags = container.read(searchDiagnosticsProvider);
      final d = diags.isNotEmpty ? diags.last : null;

      totalPipelineMs += d?.totalPipelineLatencyMs ?? 0;
      if (d?.classifierInvoked == true) {
        classifierInvocations++;
        final cMs = d!.classifierLatencyMs;
        classifierTotalMs += cMs;
        if (cMs > classifierMaxMs) classifierMaxMs = cMs;
        if (d.classifierTimedOut) classifierTimeoutCount++;
        if (d.classifierValidOutput) classifierValidCount++;
      }

      final isInfraTimeout = c.expectSearch &&
          (d?.searchMobStatus == 'timeout' ||
              d?.searchMobStatus == 'unavailable' ||
              d?.searchMobStatus == 'error');
      final gateStatus = isInfraTimeout ? 'BLOCKED' : 'EVALUATED';

      final gemmaSec = (d?.gemmaTotalLatencyMs ?? 0) / 1000.0;
      final tps = gemmaSec > 0 && d?.gemmaTokensGenerated != null
          ? (d!.gemmaTokensGenerated / gemmaSec).toStringAsFixed(2)
          : 'n/a';

      // ignore: avoid_print
      print(
        'P91_CASE[${c.id}|${c.lang}] gate=$gateStatus '
        'expectSearch=${c.expectSearch} gotSearch=${d?.shouldSearch} '
        'src=${d?.decisionSource} query=[${d?.primaryQuery}] '
        'smStatus=${d?.searchMobStatus} smCount=${d?.searchMobResultsCount} '
        'smLatMs=${d?.searchMobLatencyMs} '
        'ttftMs=${d?.gemmaTtftMs} gemmaLatMs=${d?.gemmaTotalLatencyMs} '
        'gemmaTok=${d?.gemmaTokensGenerated} tps=$tps '
        'promptChars=${d?.evidencePromptChars} estPromptTok=${d?.estimatedEvidenceTokens} '
        'clfInvoked=${d?.classifierInvoked} clfLatMs=${d?.classifierLatencyMs} '
        'clfTimeout=${d?.classifierTimedOut} clfValid=${d?.classifierValidOutput} '
        'titles=${d?.resultTitles} urls=${d?.resultUrls} '
        'fact=[${d?.directGroundedAnswerSnippet}] '
        'guard=${d?.guardDecision?.name} citeMap=${d?.citationMap} '
        'latMs=${d?.totalPipelineLatencyMs} '
        'final=[${msg.text.replaceAll('\n', ' ')}]',
      );

      if (msg.text.trim().isEmpty) failures.add('${c.id}: empty answer');
      if (d?.shouldSearch != c.expectSearch) {
        failures.add('${c.id}: routing mismatch (expected ${c.expectSearch}, got ${d?.shouldSearch})');
      }
      if (d?.guardDecision?.name == 'rejectedInvalidCitation') {
        failures.add('${c.id}: guard rejected invalid/evicted citation (citeMap=${d?.citationMap})');
      }

      if (isInfraTimeout) {
        blockedCases.add('${c.id}: SearchMob ${d?.searchMobStatus}');
      }

      // P9.2.2 strict answer-level acceptance gates
      final lowerText = msg.text.toLowerCase();
      final qLower = (d?.primaryQuery ?? '').toLowerCase();
      final factLower = (d?.directGroundedAnswerSnippet ?? '').toLowerCase();
      if (c.id == 'C04') {
        final hasBothNames =
            lowerText.contains('jayalalithaa') && lowerText.contains('panneerselvam');
        final hasTemporalContext = RegExp(
          r'\b(january|february|march|april|may|june|july|august|september|october|november|december|until|from|after|following|succeeded|before|died|demise|sworn|chronologically)\b',
          caseSensitive: false,
        ).hasMatch(lowerText);
        if (!hasBothNames || !hasTemporalContext) {
          failures.add(
            'C04 must mention both Jayalalithaa and Panneerselvam with chronological/temporal context (got: ${msg.text})',
          );
        }
        if (lowerText.contains('updated (2016)') ||
            lowerText.contains('posted (2016)') ||
            lowerText.contains('published (2016)')) {
          failures.add('C04 contains non-person artefact (got: ${msg.text})');
        }
        final jIdx = lowerText.indexOf('jayalalithaa');
        final pIdx = lowerText.indexOf('panneerselvam');
        if (jIdx >= 0 &&
            pIdx >= 0 &&
            jIdx > pIdx &&
            !RegExp(r'(?:after|following|succeeded)\s+[^.]*jayalalithaa')
                .hasMatch(lowerText)) {
          failures.add(
            'C04 must present Jayalalithaa chronologically before Panneerselvam (got: ${msg.text})',
          );
        }
      } else if (c.id == 'C05') {
        c05Answer = lowerText;
      } else if (c.id == 'C08') {
        if (!qLower.contains('mumbai') ||
            !qLower.contains('tomorrow') ||
            !qLower.contains('weather')) {
          failures.add(
            'C08 context resolver must preserve weather + tomorrow while switching to Mumbai (got query: ${d?.primaryQuery})',
          );
        }
        if (factLower.contains('current weather')) {
          failures.add(
            'C08 extracted fact must reflect tomorrow forecast, not current weather (got fact: ${d?.directGroundedAnswerSnippet})',
          );
        }
      } else if (c.id == 'C09') {
        final hasHonestStaleDisclosure = lowerText.contains('could not be verified') ||
            lowerText.contains('couldn’t verify') ||
            lowerText.contains('couldn\'t verify');
        final presentsJuneAsToday =
            RegExp(r'\bjune\s+(?:6|11)\b', caseSensitive: false).hasMatch(lowerText) &&
            !hasHonestStaleDisclosure;
        if (presentsJuneAsToday) {
          failures.add('C09 must not present stale June 11/June 6 gold price as today\'s rate (got: ${msg.text})');
        }
        final hasCurrency =
            RegExp(r'(?:₹|rs\.?|inr)\s*[\d,]+', caseSensitive: false)
                .hasMatch(lowerText);
        final hasUnit = RegExp(
          r'\b(gram|grams|10g|1g|per\s*g|carat|karat|22k|24k|18k)\b',
          caseSensitive: false,
        ).hasMatch(lowerText);
        if (!isInfraTimeout && !hasHonestStaleDisclosure && (!hasCurrency || !hasUnit)) {
          failures.add(
            'C09 must state currency and unit/purity consistently (got: ${msg.text})',
          );
        }
        if (RegExp(r'\d,\d{1,2}(?!\d)').hasMatch(msg.text)) {
          failures.add('C09 contains malformed comma-grouped number (got: ${msg.text})');
        }
        if (factLower.contains('discrepancy') &&
            !RegExp(r'\b(discrepancy|differ|different|conflict|vary|varies|unlike|range|between)\b')
                .hasMatch(lowerText)) {
          failures.add('C09 omitted price discrepancy present in evidence (got: ${msg.text})');
        }
      } else if (c.id == 'C11') {
        if (lowerText.contains('boston globe')) {
          failures.add('C11 must never cite Boston Globe for latest India news');
        }
        final isLiveTvPromoOnly = RegExp(
          r'\b(watch\s+.*live\s+tv|live\s+tv\s+free|live\s+stream|streaming\s+online|updates\s+on\s+breaking\s+news,\s+politics,\s+sports)\b',
          caseSensitive: false,
        ).hasMatch(lowerText);
        if (isLiveTvPromoOnly) {
          failures.add(
            'C11 must not pass off a Live TV homepage promo as latest India news (got: ${msg.text})',
          );
        }
      } else if (c.id == 'C15') {
        c15Answer = lowerText;
      } else if (c.id == 'C17') {
        if (lowerText.contains('weather') || lowerText.contains('chennai')) {
          failures.add('C17 greeting must never echo prior Chennai weather search turn');
        }
      } else if (c.id == 'C19') {
        if (!isInfraTimeout &&
            !lowerText.contains('मोदी') &&
            !lowerText.contains('modi')) {
          failures.add('C19 must answer Narendra Modi with valid citation (got: ${msg.text})');
        }
      } else if (c.id == 'C20') {
        if (!qLower.contains('india gold rate today')) {
          failures.add('C20 Hinglish gold query must normalize to English commodity query');
        }
        if (lowerText.contains('laxmikant') || lowerText.contains('chahe ma roothe')) {
          failures.add('C20 must never cite Hindi song lyrics as gold rate evidence');
        }
        final hasHonestDisclosure = lowerText.contains('could not be verified') ||
            lowerText.contains('couldn’t verify') ||
            lowerText.contains('couldn\'t verify') ||
            lowerText.contains('verify nahi') ||
            lowerText.contains('outdated');
        if (RegExp(r'\bjune\s+(?:6|11)\b', caseSensitive: false).hasMatch(lowerText) &&
            !hasHonestDisclosure) {
          failures.add('C20 must not present stale June 11/June 6 gold price as today\'s rate (got: ${msg.text})');
        }
        if (RegExp(r'\d,\d{1,2}(?!\d)').hasMatch(msg.text)) {
          failures.add('C20 contains malformed comma-grouped number (got: ${msg.text})');
        }
        if (factLower.contains('discrepancy') &&
            !RegExp(r'\b(discrepancy|differ|different|conflict|vary|varies|unlike|range|between)\b')
                .hasMatch(lowerText)) {
          failures.add('C20 omitted price discrepancy present in evidence (got: ${msg.text})');
        }
      }
    }

    if (c05Answer != null && c15Answer != null) {
      final c05Vijay = c05Answer.contains('vijay') || c05Answer.contains('விஜய்');
      final c05Stalin = c05Answer.contains('stalin') || c05Answer.contains('ஸ்டாலின்');
      final c15Vijay = c15Answer.contains('vijay') || c15Answer.contains('விஜய்');
      final c15Stalin = c15Answer.contains('stalin') || c15Answer.contains('ஸ்டாலின்');
      if ((c05Vijay && c15Stalin) || (c05Stalin && c15Vijay)) {
        failures.add('C05 (EN) and C15 (TA) gave contradictory Tamil Nadu Chief Ministers');
      }
    }

    final avgClfMs = classifierInvocations > 0
        ? (classifierTotalMs / classifierInvocations).round()
        : 0;
    // ignore: avoid_print
    print(
      'P921_CLASSIFIER_SUMMARY cases=${cases.length} '
      'invoked=$classifierInvocations '
      'valid=$classifierValidCount timedOut=$classifierTimeoutCount '
      'avgMs=$avgClfMs maxMs=$classifierMaxMs '
      'totalClfMs=$classifierTotalMs totalPipelineMs=$totalPipelineMs '
      'blocked=$blockedCases',
    );

    // Verify AI Chat pipeline isolation & real search turn as well
    await tester.pumpWidget(
      ProviderScope(
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const MaterialApp(home: AIChatScreen());
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await container.read(searchSettingsProvider.notifier).updateSettings(
      const SearchSettings(
        isEnabled: true,
        routingMode: SearchRoutingMode.automatic,
        providerMode: SearchProviderMode.embeddedSearchMobExperimental,
        strictOnDeviceOnly: false,
        maxResults: 5,
      ),
    );
    final aiChat = container.read(aiChatProvider.notifier);
    await aiChat.sendMessage('Who is the current Prime Minister of India?');
    final aiDeadline = DateTime.now().add(const Duration(seconds: 120));
    while (DateTime.now().isBefore(aiDeadline)) {
      await tester.pump(const Duration(milliseconds: 250));
      if (!container.read(aiChatProvider).isGenerating) break;
    }
    final aiMsg = container.read(aiChatProvider).messages.last;
    // ignore: avoid_print
    print('P91_AICHAT final=[${aiMsg.text.replaceAll('\n', ' ')}] sources=${aiMsg.searchSources?.length ?? 0}');
    expect(aiMsg.text.trim(), isNotEmpty);
    expect(failures, isEmpty, reason: 'P9.2 quality failures:\n${failures.join('\n')}');
  });
}
