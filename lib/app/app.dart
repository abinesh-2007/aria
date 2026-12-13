import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/app_constants.dart';
import '../core/theme/aria_motion.dart';
import '../core/theme/aria_theme.dart';
import '../core/theme/aria_theme_preset.dart';
import '../features/ai_models/presentation/controllers/model_manager_controller.dart';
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
    // Trigger ModelManagerNotifier initialization on cold startup so existing models load.
    Future.microtask(() {
      if (mounted) {
        ref.read(modelManagerProvider);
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
