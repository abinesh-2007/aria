import 'dart:io';
import 'dart:isolate';

import 'package:ai_companion/core/search/domain/search_diagnostics.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/search/presentation/search_settings_controller.dart';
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

  testWidgets('P9.2.4 Focused Real SearchMob -> Gemma 4 E2B Acceptance Gate', (tester) async {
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
      final deadline = DateTime.now().add(const Duration(seconds: 240));
      while (DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 250));
        if (!container.read(companionChatProvider).isGenerating) return;
      }
      fail('Timed out waiting for Companion Gemma generation');
    }

    final cases = <({String id, String lang, String q})>[
      (id: 'C04', lang: 'en', q: 'Who was the Chief Minister of Tamil Nadu in 2016?'),
      (id: 'C09', lang: 'en', q: "Hello Aria, what's today's gold price?"),
      (id: 'C11', lang: 'en', q: 'What is the latest news in India today?'),
      (id: 'C20', lang: 'hinglish', q: 'Aaj gold rate kya hai?'),
    ];

    final failures = <String>[];

    for (final c in cases) {
      await companion.sendMessage(c.q);
      await waitCompanionIdle();
      final msg = container.read(companionChatProvider).messages.last;
      final diags = container.read(searchDiagnosticsProvider);
      final d = diags.isNotEmpty ? diags.last : null;
      final isInfraBlocked =
          d?.searchMobStatus == 'timeout' ||
          d?.searchMobStatus == 'unavailable' ||
          d?.searchMobStatus == 'error';
      final verdict = isInfraBlocked ? 'BLOCKED' : 'EVALUATED';

      final gemmaSec = (d?.gemmaTotalLatencyMs ?? 0) / 1000.0;
      final tps = gemmaSec > 0 && d?.gemmaTokensGenerated != null
          ? (d!.gemmaTokensGenerated / gemmaSec).toStringAsFixed(2)
          : 'n/a';

      // ignore: avoid_print
      print(
        'P924_CASE[${c.id}|${c.lang}] verdict=$verdict '
        'src=${d?.decisionSource} query=[${d?.primaryQuery}] '
        'smStatus=${d?.searchMobStatus} smCount=${d?.searchMobResultsCount} '
        'smLatMs=${d?.searchMobLatencyMs} '
        'ttftMs=${d?.gemmaTtftMs} gemmaLatMs=${d?.gemmaTotalLatencyMs} '
        'gemmaTok=${d?.gemmaTokensGenerated} tps=$tps '
        'promptChars=${d?.evidencePromptChars} estPromptTok=${d?.estimatedEvidenceTokens} '
        'titles=${d?.resultTitles} urls=${d?.resultUrls} '
        'fact=[${d?.directGroundedAnswerSnippet}] '
        'guard=${d?.guardDecision?.name} citeMap=${d?.citationMap} '
        'latMs=${d?.totalPipelineLatencyMs} '
        'final=[${msg.text.replaceAll('\n', ' ')}]',
      );

      final lower = msg.text.toLowerCase();
      if (d?.guardDecision?.name == 'rejectedInvalidCitation') {
        failures.add('${c.id}: rejectedInvalidCitation');
      }
      if (!isInfraBlocked && c.id == 'C04') {
        if (lower.contains('updated (2016)') ||
            lower.contains('posted (2016)') ||
            lower.contains('published (2016)')) {
          failures.add('C04 contains non-person artefact in final answer');
        }
        final jIdx = lower.indexOf('jayalalithaa');
        final pIdx = lower.indexOf('panneerselvam');
        if (jIdx < 0 || pIdx < 0) {
          failures.add('C04 missing Jayalalithaa or Panneerselvam');
        } else if (jIdx > pIdx &&
            !RegExp(r'(?:after|following|succeeded)\s+[^.]*jayalalithaa')
                .hasMatch(lower)) {
          failures.add('C04 non-chronological order (Panneerselvam before Jayalalithaa)');
        }
      }
      if (!isInfraBlocked && (c.id == 'C09' || c.id == 'C20')) {
        if (RegExp(r'\d,\d{1,2}(?!\d)').hasMatch(msg.text)) {
          failures.add('${c.id}: malformed comma-grouped number in final=[${msg.text}]');
        }
        final factLower = (d?.directGroundedAnswerSnippet ?? '').toLowerCase();
        if (factLower.contains('discrepancy') &&
            !RegExp(r'\b(discrepancy|differ|different|conflict|vary|varies|unlike|range|between)\b')
                .hasMatch(lower)) {
          failures.add('${c.id}: omitted price discrepancy present in evidence');
        }
      }
    }

    expect(failures, isEmpty, reason: 'P9.2.4 focused failures:\n${failures.join('\n')}');
  });
}
