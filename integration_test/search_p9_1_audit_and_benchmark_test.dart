import 'dart:io';

import 'package:ai_companion/core/search/data/embedded_searchmob_provider.dart';
import 'package:ai_companion/core/search/domain/aria_search_provider.dart';
import 'package:ai_companion/core/search/domain/hybrid_search_intent_classifier.dart';
import 'package:ai_companion/core/search/domain/search_intent.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/screens/companion_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void _ensureGemmaModelPresent() {
  const dstPath =
      '/data/user/0/com.aicompanion.app.ai_companion/files/models/gemma-4-E2B-it.litertlm';
  const srcPath = '/data/local/tmp/gemma-4-E2B-it.litertlm';
  final dst = File(dstPath);
  if (!dst.existsSync() && File(srcPath).existsSync()) {
    dst.parent.createSync(recursive: true);
    File(srcPath).copySync(dstPath);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('P9.1 Audit Raw SearchMob Results & Benchmark Hybrid Classifier', (tester) async {
    _ensureGemmaModelPresent();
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

    // 1. Audit raw SearchMob results for 5 real queries
    final searchMob = EmbeddedSearchMobProvider();
    final auditQueries = [
      'Chief Minister of Tamil Nadu current official government',
      'Chennai weather today current weather temperature',
      'gold price today India 24k 22k rate',
      'today cricket match live score schedule',
      'latest news in India today',
    ];
    for (final q in auditQueries) {
      final sw = Stopwatch()..start();
      final resp = await searchMob.search(q, const AriaSearchOptions(maxResults: 5));
      sw.stop();
      // ignore: avoid_print
      print('RAW_SM query=[$q] status=${resp.status.name} ms=${sw.elapsedMilliseconds} count=${resp.results.length}');
      for (final r in resp.results) {
        // ignore: avoid_print
        print('  [${r.index}] engine=${r.engine} date=${r.publishedDate} title=[${r.title}] url=[${r.url}] snippet=[${r.snippet}]');
      }
    }

    // 2. Wait for Gemma 4 E2B readiness
    final loadDeadline = DateTime.now().add(const Duration(seconds: 120));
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

    // 3. Benchmark HybridSearchIntentClassifier on 20 genuinely ambiguous queries
    final runtime = container.read(aiRuntimeServiceProvider);
    final ambiguousCases = <({String q, bool expectLive})>[
      (q: 'Who owns Twitter now?', expectLive: true),
      (q: 'Is the new iPhone out yet?', expectLive: true),
      (q: 'Did the US shutdown bill pass?', expectLive: true),
      (q: 'What happened in Manipur yesterday?', expectLive: true),
      (q: 'Who leads OpenAI right now?', expectLive: true),
      (q: 'Is Threads still active?', expectLive: true),
      (q: 'Did India win the hockey final?', expectLive: true),
      (q: 'Is SpaceX Starship launched?', expectLive: true),
      (q: 'Who is in charge of the RBI now?', expectLive: true),
      (q: 'What is the current status of Chandrayaan-4?', expectLive: true),
      (q: 'Who owns the Eiffel Tower?', expectLive: false),
      (q: 'Did Alan Turing invent the Turing machine?', expectLive: false),
      (q: 'Is Pluto still classified as a dwarf planet?', expectLive: false),
      (q: 'What happened in the Battle of Plassey?', expectLive: false),
      (q: 'Who wrote the Mahabharata?', expectLive: false),
      (q: 'Is water a polar molecule?', expectLive: false),
      (q: 'Did Alexander Fleming discover penicillin?', expectLive: false),
      (q: 'Who leads the orchestra in a symphony?', expectLive: false),
      (q: 'Is Python an interpreted language?', expectLive: false),
      (q: 'What happened during the 1991 Indian economic reform?', expectLive: false),
    ];

    // Benchmark first with 2500ms (current P9.0 timeout) on first 4, then 25000ms on all 20
    const classifier2500 = HybridSearchIntentClassifier(timeout: Duration(milliseconds: 2500));
    var timeoutsAt2500 = 0;
    for (var i = 0; i < 4; i++) {
      final c = ambiguousCases[i];
      final sw = Stopwatch()..start();
      final out = await classifier2500.classify(
        query: c.q,
        ruleResult: SearchIntentResult.noSearch(
          c.q,
          intentType: SearchIntentType.localKnowledge,
          reason: 'No current or time-sensitive information required',
        ),
        runtime: runtime,
      );
      sw.stop();
      if (!out.usedGemma) timeoutsAt2500++;
      // ignore: avoid_print
      print('CLF_2500[${i + 1}] q=[${c.q}] usedGemma=${out.usedGemma} ms=${sw.elapsedMilliseconds}');
    }
    // ignore: avoid_print
    print('CLF_2500_SUMMARY timeouts=$timeoutsAt2500/4');

    const classifier25s = HybridSearchIntentClassifier(timeout: Duration(milliseconds: 25000));
    var validStructured = 0;
    var correctClass = 0;
    var timeouts25s = 0;
    final latencies = <int>[];
    for (var i = 0; i < ambiguousCases.length; i++) {
      final c = ambiguousCases[i];
      final sw = Stopwatch()..start();
      final out = await classifier25s.classify(
        query: c.q,
        ruleResult: SearchIntentResult.noSearch(
          c.q,
          intentType: SearchIntentType.localKnowledge,
          reason: 'No current or time-sensitive information required',
        ),
        runtime: runtime,
      );
      sw.stop();
      latencies.add(sw.elapsedMilliseconds);
      if (!out.usedGemma) {
        timeouts25s++;
      } else {
        if (out.result.decisionSource == 'gemma_classifier') validStructured++;
        if (out.result.shouldSearch == c.expectLive) correctClass++;
      }
      // ignore: avoid_print
      print('CLF_25S[${i + 1}] q=[${c.q}] expectLive=${c.expectLive} gotSearch=${out.result.shouldSearch} src=${out.result.decisionSource} rewritten=[${out.result.query}] ms=${sw.elapsedMilliseconds}');
    }
    final avgMs = latencies.reduce((a, b) => a + b) ~/ latencies.length;
    // ignore: avoid_print
    print('CLF_25S_SUMMARY total=${ambiguousCases.length} validStructured=$validStructured correct=$correctClass timeouts=$timeouts25s avgMs=$avgMs');
  });
}
