import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:ai_companion/app/theme/theme_provider.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/conversation_session.dart';
import 'package:ai_companion/core/ai/mode_chat_state.dart';
import 'package:ai_companion/core/aria_core/aria_core.dart';
import 'package:ai_companion/core/constants/app_constants.dart';
import 'package:ai_companion/core/search/domain/search_diagnostics.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/search/domain/search_state.dart';
import 'package:ai_companion/core/search/presentation/search_settings_controller.dart';
import 'package:ai_companion/core/theme/design_system.dart';
import 'package:ai_companion/core/voice/voice_conversation_controller.dart';
import 'package:ai_companion/core/voice/voice_state_manager.dart';
import 'package:ai_companion/core/voice/voice_state_models.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_chat/presentation/screens/ai_chat_screen.dart';
import 'package:ai_companion/features/ai_models/domain/download_state.dart';
import 'package:ai_companion/features/ai_models/domain/model_metadata.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/ai_models/presentation/screens/model_manager_screen.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:ai_companion/features/companion/presentation/screens/companion_screen.dart';
import 'package:ai_companion/features/help/presentation/screens/setup_help_screen.dart';
import 'package:ai_companion/features/memory/presentation/screens/memory_manager_screen.dart';
import 'package:ai_companion/features/navigation/presentation/main_shell.dart';
import 'package:ai_companion/features/onboarding/presentation/screens/onboarding_screen.dart';
import 'package:ai_companion/features/robot/presentation/screens/bluetooth_companion_screen.dart';
import 'package:ai_companion/features/settings/presentation/screens/appearance_studio_screen.dart';
import 'package:ai_companion/features/settings/presentation/screens/companion_customization_screen.dart';
import 'package:ai_companion/features/settings/presentation/screens/profile_screen.dart';
import 'package:ai_companion/features/settings/presentation/screens/settings_screen.dart';
import 'package:ai_companion/features/voice/presentation/screens/voice_studio_screen.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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

Future<Directory> _resolveScreenshotDir() async {
  const primaryPath = '/sdcard/Download/aria_p10_screens';
  const fallbackPath =
      '/sdcard/Android/data/com.aicompanion.app.ai_companion/files/aria_p10_screens';
  for (final candidatePath in const [primaryPath, fallbackPath]) {
    try {
      final dir = Directory(candidatePath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final probe = File('${dir.path}/.probe');
      await probe.writeAsString('ok', flush: true);
      await probe.delete();
      // ignore: avoid_print
      print('P10_SCREENSHOT_DIR=${dir.path}');
      return dir;
    } catch (_) {
      // Try fallback under scoped storage if /sdcard/Download is restricted.
    }
  }
  final localFallback = Directory(
    '/data/user/0/com.aicompanion.app.ai_companion/files/aria_p10_screens',
  );
  if (!await localFallback.exists()) {
    await localFallback.create(recursive: true);
  }
  // ignore: avoid_print
  print('P10_SCREENSHOT_DIR=${localFallback.path}');
  return localFallback;
}

Future<void> _saveScreenshot(
  WidgetTester tester,
  GlobalKey captureKey,
  Directory outDir,
  String name, {
  Set<String>? capturedNames,
}) async {
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 60));

  final renderObj = captureKey.currentContext?.findRenderObject();
  if (renderObj is! RenderRepaintBoundary) {
    // ignore: avoid_print
    print('P10_SHOT[$name] skipped: RenderRepaintBoundary not found');
    return;
  }

  final bytes = await tester.runAsync(() async {
    final image = await renderObj.toImage(pixelRatio: 2.0);
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  });

  if (bytes == null || bytes.isEmpty) {
    // ignore: avoid_print
    print('P10_SHOT[$name] skipped: empty PNG byte buffer');
    return;
  }

  final outFile = File('${outDir.path}/$name.png');
  await tester.runAsync(() => outFile.writeAsBytes(bytes, flush: true));
  capturedNames?.add(name);
  // ignore: avoid_print
  print('P10_SHOT[$name] path=${outFile.path} bytes=${bytes.length}');
}

GoRouter _buildIntegrationRouter({
  String initialLocation = AppConstants.routeOnboarding,
}) {
  final rootKey = GlobalKey<NavigatorState>(debugLabel: 'p10IntegrationRoot');
  return GoRouter(
    navigatorKey: rootKey,
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: AppConstants.routeOnboarding,
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: AppConstants.routeHelp,
        parentNavigatorKey: rootKey,
        builder: (context, state) => const SetupHelpScreen(),
      ),
      GoRoute(
        path: AppConstants.routeModelManager,
        parentNavigatorKey: rootKey,
        builder: (context, state) => const ModelManagerScreen(),
      ),
      GoRoute(
        path: AppConstants.routeAppearanceStudio,
        parentNavigatorKey: rootKey,
        builder: (context, state) => const AppearanceStudioScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            MainShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppConstants.routeCompanion,
                builder: (context, state) => const CompanionScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppConstants.routeChat,
                builder: (context, state) => const AIChatScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppConstants.routeVoiceStudio,
                builder: (context, state) => const VoiceStudioScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppConstants.routeMemory,
                builder: (context, state) => const MemoryManagerScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppConstants.routeSettings,
                builder: (context, state) => const SettingsScreen(),
                routes: [
                  GoRoute(
                    path: 'profile',
                    parentNavigatorKey: rootKey,
                    builder: (context, state) => const ProfileScreen(),
                  ),
                  GoRoute(
                    path: 'companion',
                    parentNavigatorKey: rootKey,
                    builder: (context, state) =>
                        const CompanionCustomizationScreen(),
                  ),
                  GoRoute(
                    path: 'bluetooth-companion',
                    parentNavigatorKey: rootKey,
                    builder: (context, state) =>
                        const BluetoothCompanionScreen(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

Widget _buildCapturedApp({
  required GlobalKey captureKey,
  required GoRouter router,
  void Function(ProviderContainer container)? onContainer,
}) {
  return RepaintBoundary(
    key: captureKey,
    child: ProviderScope(
      child: Consumer(
        builder: (context, ref, _) {
          onContainer?.call(ProviderScope.containerOf(context));
          final themeMode = ref.watch(themeModeProvider);
          final selectedPreset = ref.watch(ariaThemePresetProvider);
          final preferredDarkPreset = ref.watch(ariaDarkThemePresetProvider);

          final activeLightPreset = selectedPreset.isLight
              ? selectedPreset
              : AriaThemePreset.porcelainVoltage;
          final activeDarkPreset = selectedPreset.isDark
              ? selectedPreset
              : preferredDarkPreset;

          return MaterialApp.router(
            title: AppConstants.appName,
            debugShowCheckedModeBanner: false,
            theme: AriaTheme.forPreset(activeLightPreset),
            darkTheme: AriaTheme.forPreset(activeDarkPreset),
            themeMode: themeMode,
            themeAnimationDuration: AriaMotion.duration(
              context,
              AriaMotion.medium,
            ),
            themeAnimationCurve: AriaMotion.curve(
              context,
              AriaMotion.standardCurve,
            ),
            routerConfig: router,
          );
        },
      ),
    ),
  );
}

({double avgMs, double p95Ms, double maxMs}) _summarizeDurationsMs(
  List<Duration> durations,
) {
  if (durations.isEmpty) {
    return (avgMs: 0.0, p95Ms: 0.0, maxMs: 0.0);
  }
  final ms = durations
      .map((d) => d.inMicroseconds / 1000.0)
      .toList(growable: false)
    ..sort();
  final total = ms.fold<double>(0.0, (sum, v) => sum + v);
  final p95Index = ((ms.length - 1) * 0.95).round();
  return (avgMs: total / ms.length, p95Ms: ms[p95Index], maxMs: ms.last);
}

class _FixedModelManagerNotifier extends ModelManagerNotifier {
  final ModelManagerState fixedState;
  _FixedModelManagerNotifier(this.fixedState);

  @override
  ModelManagerState build() => fixedState;
}

class _FixedCompanionChatNotifier extends CompanionChatNotifier {
  final ModeChatState fixedState;
  _FixedCompanionChatNotifier(this.fixedState);

  @override
  ModeChatState build() => fixedState;
}

class _FixedVoiceStateManager extends VoiceStateManager {
  final VoiceState fixedState;
  _FixedVoiceStateManager(this.fixedState) : super('Companion');

  @override
  VoiceState build() => fixedState;
}

class _FixedVoiceConversationController extends VoiceConversationController {
  final VoiceConversationState fixedState;
  _FixedVoiceConversationController(this.fixedState)
      : super(AiMode.companion);

  @override
  VoiceConversationState build() => fixedState;
}

class _FixedSearchSettingsNotifier extends SearchSettingsNotifier {
  final SearchSettings fixedState;
  _FixedSearchSettingsNotifier(this.fixedState);

  @override
  SearchSettings build() => fixedState;
}

ModelMetadata _gemmaMeta({bool isDownloaded = true, bool isLoaded = false}) {
  return ModelMetadata(
    id: 'gemma-4-e2b',
    name: 'Gemma 4 E2B Mobile',
    version: '4.0.1',
    fileName: 'gemma-4-E2B-it.litertlm',
    downloadUrl:
        'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm',
    sizeBytes: 2576980377,
    quantization: 'Int4 Q4_K_M',
    description: 'Official Google on-device model for ARIA.',
    requiredRamMb: 3600,
    isDownloaded: isDownloaded,
    isLoaded: isLoaded,
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'P10 Living Intelligence: 7-Step Onboarding, Performance Benchmark (Gemma Loaded), Real Gemma+SearchMob E2E & 20 Visual Screens',
    (WidgetTester tester) async {
      await _ensureGemmaModelPresent();
      final screenshotDir = await _resolveScreenshotDir();
      final capturedNames = <String>{};

      final captureKey = GlobalKey();
      final router = _buildIntegrationRouter(
        initialLocation: AppConstants.routeOnboarding,
      );
      addTearDown(router.dispose);
      late ProviderContainer container;

      await tester.pumpWidget(
        _buildCapturedApp(
          captureKey: captureKey,
          router: router,
          onContainer: (c) => container = c,
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      // Ensure consistent default dark preset at start
      container
          .read(ariaThemePresetProvider.notifier)
          .setPreset(AriaThemePreset.solarForge);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      // -----------------------------------------------------------------------
      // 1. 7-Step Onboarding Visual Journey (01..06)
      // -----------------------------------------------------------------------
      expect(find.textContaining('Step 1 of 7'), findsOneWidget);
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '01_welcome_step1',
        capturedNames: capturedNames,
      );

      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.textContaining('Step 2 of 7'), findsOneWidget);
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '02_language_step2',
        capturedNames: capturedNames,
      );

      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.textContaining('Step 3 of 7'), findsOneWidget);
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '03_readiness_step3',
        capturedNames: capturedNames,
      );

      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.textContaining('Step 4 of 7'), findsOneWidget);
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '04_model_setup_step4',
        capturedNames: capturedNames,
      );

      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.textContaining('Step 5 of 7'), findsOneWidget);
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '05_voice_setup_step5',
        capturedNames: capturedNames,
      );

      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.textContaining('Step 6 of 7'), findsOneWidget);

      final step6Scrollable = find.byType(Scrollable).last;
      await tester.scrollUntilVisible(
        find.text('Skip / Set Up Later'),
        200,
        scrollable: step6Scrollable,
      );
      await tester.drag(step6Scrollable, const Offset(0, -280));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.ensureVisible(find.text('Skip / Set Up Later'));
      await tester.tap(find.text('Skip / Set Up Later'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.textContaining('Step 7 of 7'), findsOneWidget);
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '06_setup_complete_step7',
        capturedNames: capturedNames,
      );

      final openAriaBtn = find.widgetWithText(ElevatedButton, 'Open ARIA').last;
      await tester.ensureVisible(openAriaBtn);
      await tester.tap(openAriaBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(CompanionScreen), findsOneWidget);

      // -----------------------------------------------------------------------
      // 2. Load Real Gemma 4 E2B Model on Emulator
      // -----------------------------------------------------------------------
      final loadDeadline = DateTime.now().add(const Duration(seconds: 150));
      var manualTriggered = false;
      var capturedLoadingLive = false;
      while (DateTime.now().isBefore(loadDeadline)) {
        await tester.pump(const Duration(milliseconds: 500));
        final m = container.read(modelManagerProvider);
        if (m.isLoading && !capturedLoadingLive) {
          capturedLoadingLive = true;
          await _saveScreenshot(
            tester,
            captureKey,
            screenshotDir,
            'state_ai_loading',
            capturedNames: capturedNames,
          );
        }
        if (m.selectedModel.isLoaded) break;
        if (!manualTriggered && m.selectedModel.isDownloaded && !m.isLoading) {
          manualTriggered = true;
          unawaited(
            container.read(modelManagerProvider.notifier).loadModel('gemma-4-e2b'),
          );
        }
      }
      expect(
        container.read(modelManagerProvider).selectedModel.isLoaded,
        isTrue,
        reason: 'Gemma 4 E2B must load cleanly on emulator-5554',
      );

      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '07_companion_solar_forge',
        capturedNames: capturedNames,
      );

      // -----------------------------------------------------------------------
      // 3. Performance Benchmark (40 frames x 16ms) with Gemma Loaded
      // -----------------------------------------------------------------------
      final recordedTimings = <ui.FrameTiming>[];
      void timingsListener(List<ui.FrameTiming> timings) {
        recordedTimings.addAll(timings);
      }

      WidgetsBinding.instance.addTimingsCallback(timingsListener);
      addTearDown(
        () => WidgetsBinding.instance.removeTimingsCallback(timingsListener),
      );

      router.push(AppConstants.routeAppearanceStudio);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(AppearanceStudioScreen), findsOneWidget);

      for (final quality in const [
        AriaCoreQuality.staticFallback,
        AriaCoreQuality.reduced,
        AriaCoreQuality.balanced,
        AriaCoreQuality.high,
      ]) {
        container.read(ariaCoreQualityProvider.notifier).setQuality(quality);
        await tester.pump(const Duration(milliseconds: 80));
        recordedTimings.clear();

        for (var frame = 0; frame < 40; frame++) {
          SchedulerBinding.instance.scheduleFrame();
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 180)),
        );
        await tester.pump(const Duration(milliseconds: 32));

        final buildStats = _summarizeDurationsMs(
          recordedTimings.map((t) => t.buildDuration).toList(growable: false),
        );
        final rasterStats = _summarizeDurationsMs(
          recordedTimings.map((t) => t.rasterDuration).toList(growable: false),
        );

        // ignore: avoid_print
        print(
          'P10_PERF[quality=${quality.name}] frames=${recordedTimings.length} '
          'buildAvgMs=${buildStats.avgMs.toStringAsFixed(2)} '
          'buildP95Ms=${buildStats.p95Ms.toStringAsFixed(2)} '
          'buildMaxMs=${buildStats.maxMs.toStringAsFixed(2)} '
          'rasterAvgMs=${rasterStats.avgMs.toStringAsFixed(2)} '
          'rasterP95Ms=${rasterStats.p95Ms.toStringAsFixed(2)} '
          'rasterMaxMs=${rasterStats.maxMs.toStringAsFixed(2)}',
        );
      }

      // Restore balanced quality and capture Appearance Studio + all 4 themes
      container
          .read(ariaCoreQualityProvider.notifier)
          .setQuality(AriaCoreQuality.balanced);
      await tester.pump(const Duration(milliseconds: 80));
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '14_appearance_studio',
        capturedNames: capturedNames,
      );

      final themeCaptureMap = <AriaThemePreset, String>{
        AriaThemePreset.solarForge: '17_theme_solar_forge',
        AriaThemePreset.abyssBloom: '18_theme_abyss_bloom',
        AriaThemePreset.porcelainVoltage: '19_theme_porcelain_voltage',
        AriaThemePreset.velvetPlasma: '20_theme_velvet_plasma',
      };
      for (final entry in themeCaptureMap.entries) {
        container.read(ariaThemePresetProvider.notifier).setPreset(entry.key);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await _saveScreenshot(
          tester,
          captureKey,
          screenshotDir,
          entry.value,
          capturedNames: capturedNames,
        );
      }

      // Porcelain Voltage light theme on Companion (16)
      container
          .read(ariaThemePresetProvider.notifier)
          .setPreset(AriaThemePreset.porcelainVoltage);
      router.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '16_companion_porcelain_light',
        capturedNames: capturedNames,
      );

      // Restore Solar Forge for Companion & AI Chat real SearchMob run
      container
          .read(ariaThemePresetProvider.notifier)
          .setPreset(AriaThemePreset.solarForge);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      // -----------------------------------------------------------------------
      // 4. Real Gemma + SearchMob Companion & AI Chat Verification
      // -----------------------------------------------------------------------
      await container.read(searchSettingsProvider.notifier).updateSettings(
        const SearchSettings(
          isEnabled: true,
          routingMode: SearchRoutingMode.automatic,
          providerMode: SearchProviderMode.embeddedSearchMobExperimental,
          strictOnDeviceOnly: false,
          maxResults: 5,
        ),
      );

      Future<void> waitChatIdle({
        required bool Function() isGenerating,
        required AriaCoreVisualState Function() readCoreState,
      }) async {
        final deadline = DateTime.now().add(const Duration(seconds: 240));
        while (DateTime.now().isBefore(deadline)) {
          await tester.pump(const Duration(milliseconds: 60));
          final coreState = readCoreState();
          if (coreState == AriaCoreVisualState.searching &&
              !capturedNames.contains('state_searching')) {
            await _saveScreenshot(
              tester,
              captureKey,
              screenshotDir,
              'state_searching',
              capturedNames: capturedNames,
            );
          } else if (coreState == AriaCoreVisualState.thinking &&
              !capturedNames.contains('state_thinking')) {
            await _saveScreenshot(
              tester,
              captureKey,
              screenshotDir,
              'state_thinking',
              capturedNames: capturedNames,
            );
          }
          if (!isGenerating()) return;
        }
        fail('Timed out waiting for Gemma response');
      }

      // 4a. Companion real query
      final companionInput = find.byType(TextField).first;
      await tester.enterText(
        companionInput,
        "Hello Aria, what's today's gold price?",
      );
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.byKey(const ValueKey('companion_send_btn')));
      await tester.pump(const Duration(milliseconds: 100));

      final companionStatesSeen = <AriaCoreVisualState>{};
      await waitChatIdle(
        isGenerating: () {
          final snap = container.read(
            ariaCoreLiveStateForModeProvider(AiMode.companion),
          );
          companionStatesSeen.add(snap.state);
          return container.read(companionChatProvider).isGenerating;
        },
        readCoreState: () => container
            .read(ariaCoreLiveStateForModeProvider(AiMode.companion))
            .state,
      );

      final companionMsg = container.read(companionChatProvider).messages.last;
      final companionDiags = container.read(searchDiagnosticsProvider);
      final companionDiag = companionDiags.isNotEmpty ? companionDiags.last : null;
      // ignore: avoid_print
      print(
        'P10_COMPANION states=$companionStatesSeen '
        'smStatus=${companionDiag?.searchMobStatus} '
        'sources=${companionMsg.searchSources?.length ?? 0} '
        'text=[${companionMsg.text.replaceAll('\n', ' ')}]',
      );
      expect(companionMsg.text.trim(), isNotEmpty);

      // Expand citations if present and capture 09_search_citations_expanded
      final sourcesToggle = find.byKey(const Key('sources_toggle_button'));
      if (sourcesToggle.evaluate().isNotEmpty) {
        await tester.ensureVisible(sourcesToggle.last);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(sourcesToggle.last);
        await tester.pump(const Duration(milliseconds: 250));
      }
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '09_search_citations_expanded',
        capturedNames: capturedNames,
      );

      // 4b. Switch to AI Chat and ask real SearchMob + Gemma query
      Future<void> tapMainTab(String label) async {
        final navTarget = find.byType(NavigationBar).evaluate().isNotEmpty
            ? find.descendant(
                of: find.byType(NavigationBar),
                matching: find.text(label),
              )
            : find.descendant(
                of: find.byType(NavigationRail),
                matching: find.text(label),
              );
        await tester.tap(navTarget.first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
      }

      await tapMainTab('AI Chat');
      expect(find.byType(AIChatScreen), findsOneWidget);

      final aiChatInput = find.byType(TextField).first;
      await tester.enterText(
        aiChatInput,
        'Who is the current Prime Minister of India?',
      );
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.byKey(const ValueKey('aichat_send_btn')));
      await tester.pump(const Duration(milliseconds: 100));

      var maxTokenPulseObserved = 0;
      await waitChatIdle(
        isGenerating: () {
          final snap = container.read(
            ariaCoreLiveStateForModeProvider(AiMode.aiChat),
          );
          if (snap.tokenPulseCount > maxTokenPulseObserved) {
            maxTokenPulseObserved = snap.tokenPulseCount;
          }
          return container.read(aiChatProvider).isGenerating;
        },
        readCoreState: () => container
            .read(ariaCoreLiveStateForModeProvider(AiMode.aiChat))
            .state,
      );

      final aiChatMsg = container.read(aiChatProvider).messages.last;
      // ignore: avoid_print
      print(
        'P10_AICHAT_SEARCH sources=${aiChatMsg.searchSources?.length ?? 0} '
        'text=[${aiChatMsg.text.replaceAll('\n', ' ')}]',
      );
      expect(aiChatMsg.text.trim(), isNotEmpty);

      final aiSourcesToggle = find.byKey(const Key('sources_toggle_button'));
      if (aiSourcesToggle.evaluate().isNotEmpty) {
        await tester.ensureVisible(aiSourcesToggle.last);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(aiSourcesToggle.last);
        await tester.pump(const Duration(milliseconds: 200));
      }
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '08_ai_chat_response',
        capturedNames: capturedNames,
      );

      // 4c. Real unbuffered Gemma streaming turn on AI Chat to verify tokenPulseCount > 0
      await tester.enterText(
        find.byType(TextField).first,
        'Explain photosynthesis in three short bullet points.',
      );
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.byKey(const ValueKey('aichat_send_btn')));
      await tester.pump(const Duration(milliseconds: 60));

      maxTokenPulseObserved = 0;
      await waitChatIdle(
        isGenerating: () {
          final snap = container.read(
            ariaCoreLiveStateForModeProvider(AiMode.aiChat),
          );
          if (snap.tokenPulseCount > maxTokenPulseObserved) {
            maxTokenPulseObserved = snap.tokenPulseCount;
          }
          return container.read(aiChatProvider).isGenerating;
        },
        readCoreState: () => container
            .read(ariaCoreLiveStateForModeProvider(AiMode.aiChat))
            .state,
      );
      final streamMsg = container.read(aiChatProvider).messages.last;
      // ignore: avoid_print
      print(
        'P10_AICHAT maxTokenPulse=$maxTokenPulseObserved '
        'len=${streamMsg.text.length} '
        'text=[${streamMsg.text.replaceAll('\n', ' ')}]',
      );
      expect(streamMsg.text.trim(), isNotEmpty);
      expect(maxTokenPulseObserved, greaterThan(0));

      // -----------------------------------------------------------------------
      // 5. Remaining Required Views (10..15b)
      // -----------------------------------------------------------------------
      await tapMainTab('Voice');
      expect(find.byType(VoiceStudioScreen), findsOneWidget);
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '10_voice_studio',
        capturedNames: capturedNames,
      );

      await tapMainTab('Settings');
      expect(find.byType(SettingsScreen), findsOneWidget);
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '13_settings',
        capturedNames: capturedNames,
      );

      router.push(AppConstants.routeModelManager);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(ModelManagerScreen), findsOneWidget);
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '11_model_manager',
        capturedNames: capturedNames,
      );
      router.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      router.push(AppConstants.routeBluetoothCompanion);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(BluetoothCompanionScreen), findsOneWidget);
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '12_bluetooth_setup',
        capturedNames: capturedNames,
      );
      router.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      router.push(AppConstants.routeHelp);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(SetupHelpScreen), findsOneWidget);
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '15_help_en',
        capturedNames: capturedNames,
      );

      await tester.tap(find.text('தமிழ் (Tamil)'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('வழிகாட்டி & உதவி'), findsOneWidget);
      await _saveScreenshot(
        tester,
        captureKey,
        screenshotDir,
        '15b_help_ta',
        capturedNames: capturedNames,
      );
    },
  );

  testWidgets(
    'P10 Special States Visual Capture Suite (Loading, Thinking, Listening, Speaking, Searching, Missing Model, Download Error, Offline)',
    (WidgetTester tester) async {
      final screenshotDir = await _resolveScreenshotDir();
      final captureKey = GlobalKey();
      final now = DateTime(2026, 12, 3, 12, 0);

      Future<void> captureSpecial({
        required String filename,
        required Widget home,
        List<dynamic> overrides = const [],
      }) async {
        await tester.pumpWidget(
          RepaintBoundary(
            key: captureKey,
            child: ProviderScope(
              key: ValueKey('scope_$filename'),
              overrides: overrides.cast(),
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AriaTheme.solarForge,
                home: home,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 160));
        await _saveScreenshot(tester, captureKey, screenshotDir, filename);
      }

      // 1. state_ai_loading
      await captureSpecial(
        filename: 'state_ai_loading',
        home: const ModelManagerScreen(),
        overrides: [
          modelManagerProvider.overrideWith(
            () => _FixedModelManagerNotifier(
              ModelManagerState(
                selectedModelId: 'gemma-4-e2b',
                isLoading: true,
                statusMessage: 'Loading Gemma 4 E2B Mobile into memory...',
                models: [_gemmaMeta(isDownloaded: true, isLoaded: false)],
              ),
            ),
          ),
        ],
      );

      // 2. state_missing_model
      await captureSpecial(
        filename: 'state_missing_model',
        home: const ModelManagerScreen(),
        overrides: [
          modelManagerProvider.overrideWith(
            () => _FixedModelManagerNotifier(
              ModelManagerState(
                selectedModelId: 'gemma-4-e2b',
                statusMessage: 'No on-device AI model downloaded yet.',
                models: [_gemmaMeta(isDownloaded: false, isLoaded: false)],
              ),
            ),
          ),
        ],
      );

      // 3. state_download_error
      await captureSpecial(
        filename: 'state_download_error',
        home: const ModelManagerScreen(),
        overrides: [
          modelManagerProvider.overrideWith(
            () => _FixedModelManagerNotifier(
              ModelManagerState(
                selectedModelId: 'gemma-4-e2b',
                statusMessage: 'Download failed: Network connection lost.',
                downloadState: const ModelDownloadState(
                  modelId: 'gemma-4-e2b',
                  status: DownloadStatus.failed,
                  downloadedBytes: 512 * 1024 * 1024,
                  totalBytes: 2576980377,
                  lastError: 'Network connection interrupted. Tap Retry.',
                ),
                models: [_gemmaMeta(isDownloaded: false, isLoaded: false)],
              ),
            ),
          ),
        ],
      );

      // 4. state_thinking
      await captureSpecial(
        filename: 'state_thinking',
        home: const CompanionScreen(),
        overrides: [
          modelManagerProvider.overrideWith(
            () => _FixedModelManagerNotifier(
              ModelManagerState(
                selectedModelId: 'gemma-4-e2b',
                models: [_gemmaMeta(isDownloaded: true, isLoaded: true)],
              ),
            ),
          ),
          companionChatProvider.overrideWith(
            () => _FixedCompanionChatNotifier(
              ModeChatState(
                mode: AiMode.companion,
                activeConversationId: 'c_think',
                isGenerating: true,
                processingMessage: 'Thinking on-device...',
                conversations: [
                  ConversationSession(
                    id: 'c_think',
                    mode: AiMode.companion,
                    title: 'Thinking',
                    createdAt: now,
                    updatedAt: now,
                    messages: [
                      ChatMessage(
                        id: 'u1',
                        text: 'Summarize how offline AI protects my privacy.',
                        sender: ChatSender.user,
                        timestamp: now,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      );

      // 5. state_searching
      await captureSpecial(
        filename: 'state_searching',
        home: const CompanionScreen(),
        overrides: [
          modelManagerProvider.overrideWith(
            () => _FixedModelManagerNotifier(
              ModelManagerState(
                selectedModelId: 'gemma-4-e2b',
                models: [_gemmaMeta(isDownloaded: true, isLoaded: true)],
              ),
            ),
          ),
          companionChatProvider.overrideWith(
            () => _FixedCompanionChatNotifier(
              ModeChatState(
                mode: AiMode.companion,
                activeConversationId: 'c_search',
                isGenerating: true,
                searchState: SearchExecutionState.searchingWeb,
                processingMessage: 'Searching live sources via SearchMob...',
                conversations: [
                  ConversationSession(
                    id: 'c_search',
                    mode: AiMode.companion,
                    title: 'Searching',
                    createdAt: now,
                    updatedAt: now,
                    messages: [
                      ChatMessage(
                        id: 'u2',
                        text: "What's today's gold price?",
                        sender: ChatSender.user,
                        timestamp: now,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      );

      // 6. state_listening
      await captureSpecial(
        filename: 'state_listening',
        home: const VoiceStudioScreen(),
        overrides: [
          modelManagerProvider.overrideWith(
            () => _FixedModelManagerNotifier(
              ModelManagerState(
                selectedModelId: 'gemma-4-e2b',
                models: [_gemmaMeta(isDownloaded: true, isLoaded: true)],
              ),
            ),
          ),
          companionVoiceProvider.overrideWith(
            () => _FixedVoiceStateManager(
              const VoiceState(
                recordingStatus: VoiceRecordingStatus.recording,
                recordingAmplitude: 0.72,
              ),
            ),
          ),
          companionVoiceConversationProvider.overrideWith(
            () => _FixedVoiceConversationController(
              const VoiceConversationState(phase: VoiceTurnPhase.listening),
            ),
          ),
        ],
      );

      // 7. state_speaking
      await captureSpecial(
        filename: 'state_speaking',
        home: const VoiceStudioScreen(),
        overrides: [
          modelManagerProvider.overrideWith(
            () => _FixedModelManagerNotifier(
              ModelManagerState(
                selectedModelId: 'gemma-4-e2b',
                models: [_gemmaMeta(isDownloaded: true, isLoaded: true)],
              ),
            ),
          ),
          companionVoiceProvider.overrideWith(
            () => _FixedVoiceStateManager(
              const VoiceState(
                isTtsSpeaking: true,
                playbackStatus: AudioPlaybackStatus.playing,
              ),
            ),
          ),
          companionVoiceConversationProvider.overrideWith(
            () => _FixedVoiceConversationController(
              const VoiceConversationState(
                phase: VoiceTurnPhase.speaking,
                statusDetail:
                    'Speaking softly from your private on-device voice engine.',
              ),
            ),
          ),
        ],
      );

      // 8. state_offline_mode
      await captureSpecial(
        filename: 'state_offline_mode',
        home: const CompanionScreen(),
        overrides: [
          modelManagerProvider.overrideWith(
            () => _FixedModelManagerNotifier(
              ModelManagerState(
                selectedModelId: 'gemma-4-e2b',
                models: [_gemmaMeta(isDownloaded: true, isLoaded: true)],
              ),
            ),
          ),
          searchSettingsProvider.overrideWith(
            () => _FixedSearchSettingsNotifier(
              const SearchSettings(
                isEnabled: false,
                strictOnDeviceOnly: true,
              ),
            ),
          ),
        ],
      );
    },
  );
}
