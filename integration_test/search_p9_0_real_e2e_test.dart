import 'dart:io';

import 'package:ai_companion/core/search/domain/search_diagnostics.dart';
import 'package:ai_companion/core/search/domain/search_intent.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/search/presentation/search_settings_controller.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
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

  testWidgets('P9.0 Real Embedded SearchMob -> Gemma 4 E2B End-to-End Verification', (tester) async {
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

    // Wait for automatic P7 Gemma 4 E2B model loading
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
    expect(
      container.read(modelManagerProvider).selectedModel.isLoaded,
      isTrue,
      reason: 'Gemma 4 E2B must load in CompanionScreen',
    );

    final settingsNotifier = container.read(searchSettingsProvider.notifier);
    await settingsNotifier.updateSettings(
      const SearchSettings(
        isEnabled: true,
        routingMode: SearchRoutingMode.automatic,
        providerMode: SearchProviderMode.embeddedSearchMobExperimental,
        strictOnDeviceOnly: false,
        maxResults: 5,
      ),
    );

    final chat = container.read(companionChatProvider.notifier);

    Future<void> waitIdle() async {
      final deadline = DateTime.now().add(const Duration(seconds: 120));
      while (DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 250));
        if (!container.read(companionChatProvider).isGenerating) return;
      }
      fail('Timed out waiting for Gemma generation to finish');
    }

    // 1. Local knowledge (must NOT search)
    await chat.sendMessage('Explain photosynthesis.');
    await waitIdle();
    final localMsg = container.read(companionChatProvider).messages.last;
    // ignore: avoid_print
    print('P90_E2E[LOCAL] text=[${localMsg.text}] sources=${localMsg.searchSources?.length ?? 0}');
    expect(localMsg.text.trim(), isNotEmpty);
    expect(localMsg.searchSources, isNull);

    // 2. Current officeholder (must search via real SearchMob + answer with citations)
    await chat.sendMessage('Who is the current Chief Minister of Tamil Nadu?');
    await waitIdle();
    final cmMsg = container.read(companionChatProvider).messages.last;
    // ignore: avoid_print
    print('P90_E2E[CM] text=[${cmMsg.text}] sources=${cmMsg.searchSources?.length ?? 0}');
    expect(cmMsg.text.trim(), isNotEmpty);

    // 3. Weather + follow-up
    await chat.sendMessage("What's the weather in Chennai right now?");
    await waitIdle();
    final weatherMsg = container.read(companionChatProvider).messages.last;
    // ignore: avoid_print
    print('P90_E2E[WEATHER] text=[${weatherMsg.text}] sources=${weatherMsg.searchSources?.length ?? 0}');
    expect(weatherMsg.text.trim(), isNotEmpty);

    await chat.sendMessage('What about tomorrow?');
    await waitIdle();
    final followMsg = container.read(companionChatProvider).messages.last;
    // ignore: avoid_print
    print('P90_E2E[FOLLOWUP] text=[${followMsg.text}] sources=${followMsg.searchSources?.length ?? 0}');
    expect(followMsg.text.trim(), isNotEmpty);

    // 4. Greeting + live price
    await chat.sendMessage("Hello Aria, what's today's gold price?");
    await waitIdle();
    final goldMsg = container.read(companionChatProvider).messages.last;
    // ignore: avoid_print
    print('P90_E2E[GOLD] text=[${goldMsg.text}] sources=${goldMsg.searchSources?.length ?? 0}');
    expect(goldMsg.text.trim(), isNotEmpty);

    final diags = container.read(searchDiagnosticsProvider);
    expect(diags.length, greaterThanOrEqualTo(4));
    for (final d in diags) {
      // ignore: avoid_print
      print(
        'P90_DIAG query=[${d.userQuery}] shouldSearch=${d.shouldSearch} '
        'source=${d.decisionSource} planned=[${d.primaryQuery}] '
        'provider=${d.providerInvoked} status=${d.searchMobStatus} '
        'results=${d.searchMobResultsCount} guard=${d.guardDecision?.name} '
        'failure=${d.failureCategory}',
      );
    }
    expect(
      diags.any((d) => d.intentType == SearchIntentType.localKnowledge && !d.shouldSearch),
      isTrue,
    );
    expect(
      diags.any((d) => d.shouldSearch && d.providerInvoked == 'embedded_searchmob'),
      isTrue,
    );
  });
}
