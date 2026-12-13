import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/app_constants.dart';
import '../core/theme/aria_motion.dart';
import '../core/theme/aria_theme.dart';
import '../core/theme/aria_theme_preset.dart';
import '../features/ai_models/presentation/controllers/model_manager_controller.dart';
import '../features/navigation_map/domain/nav_models.dart';
import '../features/navigation_map/presentation/controllers/navigation_controller.dart';
import '../features/robot/presentation/controllers/companion_ai_sync_bridge.dart';
import 'router.dart';
import 'theme/theme_provider.dart';

/// Root Application Widget.
class AICompanionApp extends ConsumerStatefulWidget {
  const AICompanionApp({super.key});

  @override
  ConsumerState<AICompanionApp> createState() => _AICompanionAppState();
}

class _AICompanionAppState extends ConsumerState<AICompanionApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Trigger ModelManagerNotifier & NavigationController initialization on cold
    // startup so existing models load and shared Maps intents / auto sync work.
    Future.microtask(() {
      if (mounted) {
        ref.read(modelManagerProvider);
        ref.read(navigationControllerProvider);
        ref.read(companionAiSyncBridgeProvider);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      ref.read(modelManagerProvider.notifier).handleAppResumed();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<SharedDestinationPayload?>(
      navigationControllerProvider.select((s) => s.pendingSharedDestination),
      (prev, next) {
        if (next == null) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final currentPath =
              appRouter.routerDelegate.currentConfiguration.uri.path;
          if (currentPath == AppConstants.routeSplash ||
              currentPath == AppConstants.routeOnboarding ||
              currentPath == AppConstants.routeNavigation) {
            return;
          }
          appRouter.push(AppConstants.routeNavigation);
        });
      },
    );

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
      themeAnimationDuration: AriaMotion.duration(context, AriaMotion.medium),
      themeAnimationCurve: AriaMotion.curve(context, AriaMotion.standardCurve),
      routerConfig: appRouter,
    );
  }
}
