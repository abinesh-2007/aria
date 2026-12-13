import 'package:ai_companion/app/theme/theme_provider.dart';
import 'package:ai_companion/core/aria_core/aria_core.dart';
import 'package:ai_companion/core/constants/app_constants.dart';
import 'package:ai_companion/core/theme/design_system.dart';
import 'package:ai_companion/features/ai_chat/presentation/screens/ai_chat_screen.dart';
import 'package:ai_companion/features/ai_models/presentation/screens/model_manager_screen.dart';
import 'package:ai_companion/features/companion/presentation/screens/companion_screen.dart';
import 'package:ai_companion/features/help/presentation/screens/setup_help_screen.dart';
import 'package:ai_companion/features/memory/presentation/screens/memory_manager_screen.dart';
import 'package:ai_companion/features/navigation/presentation/main_shell.dart';
import 'package:ai_companion/features/onboarding/presentation/controllers/onboarding_controller.dart';
import 'package:ai_companion/features/onboarding/presentation/screens/onboarding_screen.dart';
import 'package:ai_companion/features/robot/presentation/screens/bluetooth_companion_screen.dart';
import 'package:ai_companion/features/settings/presentation/screens/appearance_studio_screen.dart';
import 'package:ai_companion/features/settings/presentation/screens/companion_customization_screen.dart';
import 'package:ai_companion/features/settings/presentation/screens/profile_screen.dart';
import 'package:ai_companion/features/settings/presentation/screens/settings_screen.dart';
import 'package:ai_companion/features/voice/presentation/screens/voice_studio_screen.dart';
import 'package:ai_companion/shared/widgets/app_voice_activity_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Widget _buildThemedApp({
  required Widget home,
  required ThemeData theme,
  double textScale = 1.0,
}) {
  return ProviderScope(
    child: MaterialApp(
      theme: theme,
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: home,
    ),
  );
}

Widget _buildDynamicThemedApp({
  required Widget home,
  double textScale = 1.0,
  bool disableAnimations = false,
  void Function(ProviderContainer container)? onContainer,
}) {
  return ProviderScope(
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

        return MaterialApp(
          theme: AriaTheme.forPreset(activeLightPreset),
          darkTheme: AriaTheme.forPreset(activeDarkPreset),
          themeMode: themeMode,
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(
                textScaler: TextScaler.linear(textScale),
                disableAnimations: disableAnimations,
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: home,
        );
      },
    ),
  );
}

GoRouter _buildTestRouter({
  String initialLocation = AppConstants.routeCompanion,
}) {
  final rootKey = GlobalKey<NavigatorState>(debugLabel: 'p10TestRoot');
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
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  group('ARIA P10 Redesign UI, Accessibility & Responsive Tests', () {
    testWidgets(
      '1. 7-Step Setup Wizard progresses through all steps, Back works, and renders real readiness cards',
      (WidgetTester tester) async {
        _setViewport(tester, const Size(412, 915));

        await tester.pumpWidget(
          _buildThemedApp(
            home: const OnboardingScreen(),
            theme: AriaTheme.darkTheme,
          ),
        );
        await tester.pumpAndSettle();

        // Step 1: Welcome (online vs offline clarity)
        expect(find.textContaining('Step 1 of 7'), findsOneWidget);
        expect(find.text('Welcome to ARIA'), findsOneWidget);
        expect(find.text('Works 100% Offline'), findsOneWidget);
        expect(find.text('Optional Online Features'), findsOneWidget);

        // Step 2: Language Selection
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Step 2 of 7'), findsOneWidget);
        expect(find.text('Choose Your Primary Language'), findsOneWidget);
        expect(find.text('Tamil (தமிழ்)'), findsOneWidget);

        // Back to Step 1 and forward again
        await tester.tap(find.text('Back'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Step 1 of 7'), findsOneWidget);

        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tamil (தமிழ்)'));
        await tester.pumpAndSettle();

        // Step 3: Device Readiness
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Step 3 of 7'), findsOneWidget);
        expect(find.text('Device Readiness Check'), findsOneWidget);
        expect(find.text('Available Storage'), findsOneWidget);
        expect(find.text('On-Device AI Model'), findsOneWidget);

        // Step 4: AI Model Setup
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Step 4 of 7'), findsOneWidget);
        expect(find.text('AI Model Setup'), findsOneWidget);
        expect(find.text('Gemma 4 E2B Mobile'), findsWidgets);

        // Step 5: Voice Setup
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Step 5 of 7'), findsOneWidget);
        expect(find.text('Offline Voice Setup'), findsOneWidget);
        expect(find.text('Microphone Access'), findsOneWidget);
        expect(find.text('Test Voice'), findsOneWidget);
        expect(find.text('Test Mic'), findsOneWidget);

        // Step 6: Optional Phone Features -> Skip / Set Up Later advances to Step 7
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Step 6 of 7'), findsOneWidget);
        expect(find.text('Optional Phone & Hardware Features'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Skip / Set Up Later'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(find.text('Skip / Set Up Later'));
        await tester.pumpAndSettle();

        // Step 7: Ready to Start
        expect(find.textContaining('Step 7 of 7'), findsOneWidget);
        expect(find.text('You\'re Ready to Start'), findsOneWidget);
        expect(find.text('Open ARIA'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. SetupHelpScreen supports English/Tamil toggle and live search filter',
      (WidgetTester tester) async {
        _setViewport(tester, const Size(412, 915));

        await tester.pumpWidget(
          _buildThemedApp(
            home: const SetupHelpScreen(),
            theme: AriaTheme.lightTheme,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Setup Guide & Help'), findsOneWidget);
        expect(find.text('How Offline AI Works'), findsOneWidget);

        // Filter by Bluetooth
        await tester.enterText(find.byType(TextField).first, 'Bluetooth');
        await tester.pumpAndSettle();
        expect(
          find.text('Bluetooth Hardware Companion (ARIA-Orbit)'),
          findsOneWidget,
        );
        expect(find.text('How Offline AI Works'), findsNothing);

        // Clear filter
        await tester.tap(find.byIcon(Icons.clear_rounded));
        await tester.pumpAndSettle();
        expect(find.text('How Offline AI Works'), findsOneWidget);

        // Switch to Tamil
        await tester.tap(find.text('தமிழ் (Tamil)'));
        await tester.pumpAndSettle();
        expect(find.text('வழிகாட்டி & உதவி'), findsOneWidget);
        expect(find.text('ஆஃப்லைன் AI எப்படி செயல்படுகிறது'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. VoiceStudioScreen renders real idle state with >=48dp touch targets',
      (WidgetTester tester) async {
        _setViewport(tester, const Size(412, 915));

        await tester.pumpWidget(
          _buildThemedApp(
            home: const VoiceStudioScreen(),
            theme: AriaTheme.darkTheme,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Ready to listen'), findsWidgets);
        expect(find.byType(AppVoiceActivityIndicator), findsOneWidget);

        // Verify >= 48dp accessible touch target on primary buttons
        final startButton = find.byWidgetPredicate(
          (w) =>
              w is FilledButton ||
              w is ElevatedButton ||
              w is OutlinedButton ||
              w is IconButton,
        );
        expect(startButton, findsWidgets);
        for (final element in startButton.evaluate()) {
          final size = element.size;
          if (size != null) {
            expect(
              size.height,
              greaterThanOrEqualTo(48.0),
              reason: 'Interactive control should meet >=48dp min height',
            );
          }
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. ModelManagerScreen toggles cleanly between Basic and Advanced views',
      (WidgetTester tester) async {
        _setViewport(tester, const Size(412, 915));

        await tester.pumpWidget(
          _buildThemedApp(
            home: const ModelManagerScreen(),
            theme: AriaTheme.lightTheme,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Basic'), findsOneWidget);
        expect(find.text('Advanced'), findsOneWidget);
        expect(find.text('Gemma 4 E2B Mobile'), findsWidgets);
        expect(find.byTooltip('Import Custom Model'), findsNothing);

        await tester.tap(find.text('Advanced'));
        await tester.pumpAndSettle();

        expect(find.byTooltip('Import Custom Model'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '5. SettingsScreen displays consumer groups and filters cleanly via search',
      (WidgetTester tester) async {
        _setViewport(tester, const Size(412, 915));

        await tester.pumpWidget(
          _buildThemedApp(
            home: const SettingsScreen(),
            theme: AriaTheme.darkTheme,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Settings'), findsOneWidget);
        expect(find.text('AI and Models'), findsOneWidget);

        // Search for "Bluetooth"
        final searchField = find.byType(TextField).first;
        await tester.enterText(searchField, 'Bluetooth');
        await tester.pumpAndSettle();

        expect(find.text('Bluetooth and Device Connections'), findsOneWidget);
        expect(find.text('AI and Models'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '6. Compact 360x640 + 1.3x text scale renders Setup, Help, Voice, Models, and Settings with zero overflow in Light & Dark themes',
      (WidgetTester tester) async {
        _setViewport(tester, const Size(360, 640));

        final screens = <Widget>[
          const OnboardingScreen(),
          const SetupHelpScreen(),
          const VoiceStudioScreen(),
          const ModelManagerScreen(),
          const SettingsScreen(),
        ];

        for (final theme in [AriaTheme.lightTheme, AriaTheme.darkTheme]) {
          for (final screen in screens) {
            await tester.pumpWidget(
              _buildThemedApp(
                home: screen,
                theme: theme,
                textScale: 1.3,
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason:
                  'Unexpected overflow or exception on ${screen.runtimeType} (${theme.brightness})',
            );
          }
        }
      },
    );

    testWidgets(
      '7. AppearanceStudioScreen renders interactive 3D AriaCore, switches all 4 themes/brightness, state chips, quality tiers, and system toggle',
      (WidgetTester tester) async {
        _setViewport(tester, const Size(412, 915));
        late ProviderContainer container;

        await tester.pumpWidget(
          _buildDynamicThemedApp(
            home: const AppearanceStudioScreen(),
            onContainer: (c) => container = c,
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        // Interactive 3D AriaCore renders
        final coreFinder = find.byKey(const Key('appearance_studio_hero_core'));
        expect(coreFinder, findsOneWidget);

        // Switch through all 4 themes and verify Brightness
        final verticalScrollable = find.byType(Scrollable).first;
        for (final preset in AriaThemePreset.values) {
          final cardFinder = find.byKey(Key('theme_preset_card_${preset.id}'));
          await tester.scrollUntilVisible(
            cardFinder,
            250,
            scrollable: verticalScrollable,
          );
          await tester.ensureVisible(cardFinder);
          await tester.pump(const Duration(milliseconds: 60));
          await tester.tap(cardFinder);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pump(const Duration(milliseconds: 100));

          expect(container.read(ariaThemePresetProvider), preset);
          final ctx = tester.element(find.byType(AppearanceStudioScreen));
          expect(
            Theme.of(ctx).brightness,
            preset.brightness,
            reason: '${preset.displayName} should yield ${preset.brightness}',
          );
        }

        // Scroll back to top hero stage and test state-preview chips
        await tester.scrollUntilVisible(
          coreFinder,
          -300,
          scrollable: verticalScrollable,
        );
        await tester.ensureVisible(coreFinder);
        await tester.pump(const Duration(milliseconds: 80));

        final chipScrollView = find.byKey(
          const Key('appearance_state_preview_chips'),
        );
        await tester.ensureVisible(chipScrollView);
        await tester.pump(const Duration(milliseconds: 50));
        final horizontalScrollable = find.descendant(
          of: chipScrollView,
          matching: find.byType(Scrollable),
        );

        const statesToTest = <AriaCoreVisualState>[
          AriaCoreVisualState.listening,
          AriaCoreVisualState.thinking,
          AriaCoreVisualState.generating,
          AriaCoreVisualState.searching,
          AriaCoreVisualState.speaking,
          AriaCoreVisualState.error,
        ];
        for (final visualState in statesToTest) {
          final chipFinder = find.byKey(
            Key('preview_state_chip_${visualState.name}'),
          );
          await tester.scrollUntilVisible(
            chipFinder,
            150,
            scrollable: horizontalScrollable,
          );
          await tester.ensureVisible(chipFinder);
          await tester.pump(const Duration(milliseconds: 50));
          await tester.tap(chipFinder);
          await tester.pump(const Duration(milliseconds: 80));

          final coreWidget = tester.widget<AriaCore>(coreFinder);
          expect(
            coreWidget.state,
            visualState,
            reason: 'Tapping ${visualState.name} chip should update AriaCore state',
          );
        }

        // Test Core quality tiers (High, Balanced, Reduced, Static)
        for (final tier in AriaCoreQuality.values) {
          final tierFinder = find.byKey(Key('core_quality_${tier.name}'));
          await tester.scrollUntilVisible(
            tierFinder,
            250,
            scrollable: verticalScrollable,
          );
          await tester.ensureVisible(tierFinder);
          await tester.pump(const Duration(milliseconds: 50));
          await tester.tap(tierFinder);
          await tester.pump(const Duration(milliseconds: 80));

          expect(container.read(ariaCoreQualityProvider), tier);
        }

        // Toggle Follow System Light/Dark cleanly
        final systemToggle = find.byKey(
          const Key('appearance_follow_system_toggle'),
        );
        await tester.scrollUntilVisible(
          systemToggle,
          -250,
          scrollable: verticalScrollable,
        );
        await tester.ensureVisible(systemToggle);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(systemToggle);
        await tester.pump(const Duration(milliseconds: 100));
        expect(container.read(themeModeProvider), ThemeMode.system);

        await tester.tap(systemToggle);
        await tester.pump(const Duration(milliseconds: 100));
        expect(container.read(themeModeProvider), isNot(ThemeMode.system));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '8. All 12 screens render cleanly with ZERO RenderFlex overflow across all 4 themes at 360x640 + 1.3x text scale + Reduced Motion',
      (WidgetTester tester) async {
        _setViewport(tester, const Size(360, 640));

        final screenBuilders = <({String name, Widget Function() build})>[
          (name: 'CompanionScreen', build: () => const CompanionScreen()),
          (name: 'AIChatScreen', build: () => const AIChatScreen()),
          (name: 'VoiceStudioScreen', build: () => const VoiceStudioScreen()),
          (
            name: 'AppearanceStudioScreen',
            build: () => const AppearanceStudioScreen(),
          ),
          (
            name: 'BluetoothCompanionScreen',
            build: () => const BluetoothCompanionScreen(),
          ),
          (
            name: 'MemoryManagerScreen',
            build: () => const MemoryManagerScreen(),
          ),
          (name: 'SettingsScreen', build: () => const SettingsScreen()),
          (name: 'ModelManagerScreen', build: () => const ModelManagerScreen()),
          (name: 'OnboardingScreen', build: () => const OnboardingScreen()),
          (name: 'SetupHelpScreen', build: () => const SetupHelpScreen()),
          (name: 'ProfileScreen', build: () => const ProfileScreen()),
          (
            name: 'CompanionCustomizationScreen',
            build: () => const CompanionCustomizationScreen(),
          ),
        ];

        for (final preset in AriaThemePreset.values) {
          for (final entry in screenBuilders) {
            await tester.pumpWidget(
              ProviderScope(
                child: MaterialApp(
                  theme: AriaTheme.forPreset(preset),
                  builder: (context, child) {
                    final mq = MediaQuery.of(context);
                    return MediaQuery(
                      data: mq.copyWith(
                        textScaler: const TextScaler.linear(1.3),
                        disableAnimations: true,
                      ),
                      child: child ?? const SizedBox.shrink(),
                    );
                  },
                  home: entry.build(),
                ),
              ),
            );
            await tester.pump(const Duration(milliseconds: 100));
            await tester.pump(const Duration(milliseconds: 100));
            expect(
              tester.takeException(),
              isNull,
              reason:
                  'Unexpected overflow or exception on ${entry.name} (${preset.displayName}) at 360x640 + 1.3x + reducedMotion',
            );
          }
        }
      },
    );

    testWidgets(
      '9. Landscape 844x390 shows NavigationRail, preserves state across all 5 tabs, and renders Voice & Appearance Studios with zero overflow',
      (WidgetTester tester) async {
        _setViewport(tester, const Size(844, 390));
        final router = _buildTestRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp.router(
              theme: AriaTheme.solarForge,
              routerConfig: router,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));

        // MainShell uses NavigationRail on width >= 600dp (never bottom NavigationBar)
        expect(find.byType(NavigationRail), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
        expect(find.byType(CompanionScreen), findsOneWidget);

        // Enter text in Companion composer to verify tab state preservation
        final companionInput = find.byType(TextField).first;
        await tester.enterText(companionInput, 'Companion draft preserved');
        await tester.pump(const Duration(milliseconds: 80));

        // Switch across tabs: AI Chat -> Voice -> Memory -> Settings -> Companion
        await tester.tap(find.text('AI Chat'));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(AIChatScreen), findsOneWidget);
        final aiChatInput = find.byType(TextField).first;
        await tester.enterText(aiChatInput, 'AI Chat draft preserved');
        await tester.pump(const Duration(milliseconds: 80));

        await tester.tap(find.text('Voice'));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(VoiceStudioScreen), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Memory'));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(MemoryManagerScreen), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Settings'));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(SettingsScreen), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Return to Companion and AI Chat -> drafts are preserved by IndexedStack
        await tester.tap(find.text('Companion'));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.text('Companion draft preserved'), findsOneWidget);

        await tester.tap(find.text('AI Chat'));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.text('AI Chat draft preserved'), findsOneWidget);

        // Also verify AppearanceStudioScreen renders cleanly in landscape 844x390
        await tester.pumpWidget(
          _buildDynamicThemedApp(
            home: const AppearanceStudioScreen(),
            disableAnimations: true,
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byKey(const Key('appearance_studio_hero_core')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '10. End-to-End User Journey: 7-Step Onboarding (Tamil) -> Companion -> Appearance Studio (Velvet Plasma) -> Help (Tamil) -> Reduced Motion fallback',
      (WidgetTester tester) async {
        _setViewport(tester, const Size(412, 915));
        final router = _buildTestRouter(
          initialLocation: AppConstants.routeOnboarding,
        );
        addTearDown(router.dispose);

        var disableAnimations = false;
        late ProviderContainer container;
        StateSetter? setHostState;

        await tester.pumpWidget(
          ProviderScope(
            child: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return Consumer(
                  builder: (context, ref, _) {
                    container = ProviderScope.containerOf(context);
                    final themeMode = ref.watch(themeModeProvider);
                    final selectedPreset = ref.watch(ariaThemePresetProvider);
                    final preferredDarkPreset = ref.watch(
                      ariaDarkThemePresetProvider,
                    );
                    final activeLightPreset = selectedPreset.isLight
                        ? selectedPreset
                        : AriaThemePreset.porcelainVoltage;
                    final activeDarkPreset = selectedPreset.isDark
                        ? selectedPreset
                        : preferredDarkPreset;

                    return MaterialApp.router(
                      theme: AriaTheme.forPreset(activeLightPreset),
                      darkTheme: AriaTheme.forPreset(activeDarkPreset),
                      themeMode: themeMode,
                      routerConfig: router,
                      builder: (context, child) {
                        final mq = MediaQuery.of(context);
                        return MediaQuery(
                          data: mq.copyWith(
                            disableAnimations: disableAnimations,
                          ),
                          child: child ?? const SizedBox.shrink(),
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        // Step 1: Welcome -> Continue
        expect(find.textContaining('Step 1 of 7'), findsOneWidget);
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        // Step 2: Language -> Select Tamil -> Continue
        expect(find.textContaining('Step 2 of 7'), findsOneWidget);
        await tester.tap(find.text('Tamil (தமிழ்)'));
        await tester.pumpAndSettle();
        expect(container.read(onboardingSetupProvider).selectedLanguage, 'ta');
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        // Step 3: Device Readiness -> Continue
        expect(find.textContaining('Step 3 of 7'), findsOneWidget);
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        // Step 4: AI Model Setup -> Continue
        expect(find.textContaining('Step 4 of 7'), findsOneWidget);
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        // Step 5: Voice Setup -> Skip voice setup via Continue
        expect(find.textContaining('Step 5 of 7'), findsOneWidget);
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        // Step 6: Optional Features -> Skip / Set Up Later
        expect(find.textContaining('Step 6 of 7'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Skip / Set Up Later'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(find.text('Skip / Set Up Later'));
        await tester.pumpAndSettle();

        // Step 7: Meet ARIA -> Open ARIA -> lands on Companion
        expect(find.textContaining('Step 7 of 7'), findsOneWidget);
        expect(find.textContaining('Meet ARIA'), findsWidgets);
        final openAriaBtn = find.widgetWithText(ElevatedButton, 'Open ARIA').last;
        await tester.ensureVisible(openAriaBtn);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(openAriaBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          router.routeInformationProvider.value.uri.path,
          AppConstants.routeCompanion,
        );
        expect(find.byType(CompanionScreen), findsOneWidget);

        // Open Settings tab -> Appearance Studio -> select Velvet Plasma
        await tester.tap(find.text('Settings'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byType(SettingsScreen), findsOneWidget);

        final appearanceRow = find.byKey(
          const Key('open_appearance_studio_row'),
        );
        await tester.ensureVisible(appearanceRow);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(appearanceRow);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(AppearanceStudioScreen), findsOneWidget);

        final appearanceScrollable = find.descendant(
          of: find.byType(AppearanceStudioScreen),
          matching: find.byType(Scrollable),
        ).first;
        final velvetCard = find.byKey(
          const Key('theme_preset_card_velvetPlasma'),
        );
        await tester.scrollUntilVisible(
          velvetCard,
          250,
          scrollable: appearanceScrollable,
        );
        await tester.ensureVisible(velvetCard);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(velvetCard);
        await tester.pump(const Duration(milliseconds: 120));
        expect(
          container.read(ariaThemePresetProvider),
          AriaThemePreset.velvetPlasma,
        );

        // Verify reduced-motion fallback on Appearance Studio's AriaCore
        final coreFinder = find.byKey(const Key('appearance_studio_hero_core'));
        await tester.scrollUntilVisible(
          coreFinder,
          -300,
          scrollable: appearanceScrollable,
        );
        await tester.ensureVisible(coreFinder);
        await tester.pump(const Duration(milliseconds: 60));
        final coreStateBefore = tester.state<AriaCoreState>(coreFinder);
        expect(coreStateBefore.isTickerActive, isTrue);

        setHostState!(() {
          disableAnimations = true;
        });
        await tester.pump(const Duration(milliseconds: 120));
        final coreStateReduced = tester.state<AriaCoreState>(coreFinder);
        expect(coreStateReduced.isTickerActive, isFalse);
        final ctx = tester.element(find.byType(AppearanceStudioScreen));
        expect(AriaMotion.isReducedMotion(ctx), isTrue);
        expect(
          AriaMotion.duration(ctx, AriaMotion.standard),
          Duration.zero,
        );

        // Visit SetupHelpScreen and switch to Tamil
        router.push(AppConstants.routeHelp);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(SetupHelpScreen), findsOneWidget);
        await tester.tap(find.text('தமிழ் (Tamil)'));
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.text('வழிகாட்டி & உதவி'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
