import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../core/constants/app_constants.dart';
import '../core/theme/design_system.dart';
import '../features/ai_chat/presentation/screens/ai_chat_screen.dart';
import '../features/ai_models/presentation/screens/model_manager_screen.dart';
import '../features/ai_tools/presentation/screens/ai_tools_screen.dart';
import '../features/companion/presentation/screens/companion_screen.dart';
import '../features/contacts/presentation/screens/contacts_screen.dart';
import '../features/help/presentation/screens/setup_help_screen.dart';
import '../features/home/presentation/screens/home_screen.dart';
import '../features/memory/presentation/screens/memory_manager_screen.dart';
import '../features/navigation/presentation/main_shell.dart';
import '../features/navigation_map/presentation/screens/navigation_screen.dart';
import '../features/onboarding/presentation/screens/onboarding_screen.dart';
import '../features/onboarding/presentation/screens/splash_screen.dart';
import '../features/robot/presentation/screens/aria_link_screen.dart';
import '../features/robot/presentation/screens/bluetooth_companion_screen.dart';
import '../features/robot/presentation/screens/sentient_expression_studio_screen.dart';
import '../features/settings/presentation/screens/appearance_studio_screen.dart';
import '../features/settings/presentation/screens/companion_customization_screen.dart';
import '../features/settings/presentation/screens/profile_screen.dart';
import '../features/settings/presentation/screens/settings_screen.dart';
import '../features/voice/presentation/screens/voice_studio_screen.dart';
import '../shared/widgets/app_empty_state.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'root',
);

/// Builds a smooth, reduced-motion-safe page transition for root routes.
CustomTransitionPage<void> _buildAriaPage({
  required GoRouterState state,
  required Widget child,
}) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: AriaMotion.standard,
    reverseTransitionDuration: AriaMotion.fast,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (AriaMotion.isReducedMotion(context)) {
        return child;
      }
      final curved = CurvedAnimation(
        parent: animation,
        curve: AriaMotion.standardCurve,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(opacity: curved, child: child);
    },
  );
}

/// GoRouter application navigation graph with stateful shell bottom navigation.
final GoRouter appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: AppConstants.routeSplash,
  debugLogDiagnostics: false,
  errorBuilder: (context, state) => Scaffold(
    appBar: AppBar(title: const Text('Page Not Found')),
    body: AppEmptyState(
      icon: Icons.explore_off_outlined,
      title: 'We could not open that screen',
      subtitle: 'Return to ARIA Companion to continue your conversation.',
      actionLabel: 'Back to ARIA',
      onAction: () => context.go(AppConstants.routeCompanion),
    ),
  ),
  routes: [
    // Splash Route
    GoRoute(
      path: AppConstants.routeSplash,
      name: 'splash',
      pageBuilder: (context, state) =>
          _buildAriaPage(state: state, child: const SplashScreen()),
    ),

    // First-Time Setup Wizard
    GoRoute(
      path: AppConstants.routeOnboarding,
      name: 'onboarding',
      pageBuilder: (context, state) =>
          _buildAriaPage(state: state, child: const OnboardingScreen()),
    ),

    // Re-runnable Setup Wizard (launched from Settings / Help)
    GoRoute(
      path: AppConstants.routeSetup,
      name: 'setup',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) => _buildAriaPage(
        state: state,
        child: const OnboardingScreen(isRerun: true),
      ),
    ),

    // Built-in User Guide & Troubleshooting (/help)
    GoRoute(
      path: AppConstants.routeHelp,
      name: 'help',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          _buildAriaPage(state: state, child: const SetupHelpScreen()),
    ),

    // AI Model Manager (/models)
    GoRoute(
      path: AppConstants.routeModelManager,
      name: 'modelManager',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          _buildAriaPage(state: state, child: const ModelManagerScreen()),
    ),

    // Appearance Studio (/appearance-studio)
    GoRoute(
      path: AppConstants.routeAppearanceStudio,
      name: 'appearanceStudio',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          _buildAriaPage(state: state, child: const AppearanceStudioScreen()),
    ),

    // Live MiniMap Navigation (/navigation)
    GoRoute(
      path: AppConstants.routeNavigation,
      name: 'navigation',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          _buildAriaPage(state: state, child: const NavigationScreen()),
    ),

    // Stateful Bottom Navigation Shell (preserves state via IndexedStack)
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) {
        return MainShell(navigationShell: navigationShell);
      },
      branches: [
        // Tab 0: Companion
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppConstants.routeCompanion,
              name: 'companion',
              builder: (context, state) => const CompanionScreen(),
            ),
          ],
        ),
        // Tab 1: AI Chat
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppConstants.routeChat,
              name: 'chat',
              builder: (context, state) => const AIChatScreen(),
            ),
          ],
        ),
        // Tab 2: Voice Studio
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppConstants.routeVoiceStudio,
              name: 'voiceStudio',
              builder: (context, state) => const VoiceStudioScreen(),
            ),
          ],
        ),
        // Tab 3: Memory & History
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppConstants.routeMemory,
              name: 'memoryManager',
              builder: (context, state) => const MemoryManagerScreen(),
            ),
          ],
        ),
        // Tab 4: Settings (with root-pushed sub-routes)
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppConstants.routeSettings,
              name: 'settings',
              builder: (context, state) => const SettingsScreen(),
              routes: [
                GoRoute(
                  path: 'profile',
                  name: 'profile',
                  parentNavigatorKey: rootNavigatorKey,
                  pageBuilder: (context, state) => _buildAriaPage(
                    state: state,
                    child: const ProfileScreen(),
                  ),
                ),
                GoRoute(
                  path: 'companion',
                  name: 'companionCustomization',
                  parentNavigatorKey: rootNavigatorKey,
                  pageBuilder: (context, state) => _buildAriaPage(
                    state: state,
                    child: const CompanionCustomizationScreen(),
                  ),
                ),
                GoRoute(
                  path: 'bluetooth-companion',
                  name: 'bluetoothCompanion',
                  parentNavigatorKey: rootNavigatorKey,
                  pageBuilder: (context, state) => _buildAriaPage(
                    state: state,
                    child: const BluetoothCompanionScreen(),
                  ),
                ),
                GoRoute(
                  path: 'aria-link',
                  name: 'ariaLink',
                  parentNavigatorKey: rootNavigatorKey,
                  pageBuilder: (context, state) => _buildAriaPage(
                    state: state,
                    child: const AriaLinkScreen(),
                  ),
                ),
                GoRoute(
                  path: 'expression-studio',
                  name: 'expressionStudio',
                  parentNavigatorKey: rootNavigatorKey,
                  pageBuilder: (context, state) => _buildAriaPage(
                    state: state,
                    child: const SentientExpressionStudioScreen(),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    ),

    // Secondary routes kept clean outside primary bottom tabs
    GoRoute(
      path: AppConstants.routeHome,
      name: 'home',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          _buildAriaPage(state: state, child: const HomeScreen()),
    ),
    GoRoute(
      path: AppConstants.routeTools,
      name: 'tools',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          _buildAriaPage(state: state, child: const AIToolsScreen()),
    ),
    GoRoute(
      path: AppConstants.routeContacts,
      name: 'contacts',
      parentNavigatorKey: rootNavigatorKey,
      pageBuilder: (context, state) =>
          _buildAriaPage(state: state, child: const ContactsScreen()),
    ),
  ],
);
