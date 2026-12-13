import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/aria_core/aria_core.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/design_system.dart';
import '../../../ai_models/presentation/controllers/model_manager_controller.dart';
import '../../../navigation_map/presentation/controllers/navigation_controller.dart';
import '../controllers/onboarding_controller.dart';

/// Branded ARIA Living Intelligence launch screen that awakens the 3D
/// [AriaCore] while checking persisted onboarding completion and real local
/// model readiness before routing users to Companion or the 7-step wizard.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _scaleAnimation;
  late Animation<double> _fadeAnimation;
  bool _navigated = false;
  bool _startedBootstrap = false;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );

    _scaleAnimation = Tween<double>(begin: 0.92, end: 1.0).animate(
      CurvedAnimation(
        parent: _animController,
        curve: AriaMotion.standardCurve,
      ),
    );

    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _animController, curve: Curves.easeOut));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_startedBootstrap) return;
    _startedBootstrap = true;

    final reducedMotion = AriaMotion.isReducedMotion(context);
    if (reducedMotion) {
      _animController.value = 1.0;
    } else {
      _animController.forward();
    }

    unawaited(_bootstrapAndNavigate(reducedMotion: reducedMotion));
  }

  Future<void> _bootstrapAndNavigate({required bool reducedMotion}) async {
    final minDelay = reducedMotion
        ? const Duration(milliseconds: 200)
        : const Duration(milliseconds: 700);

    try {
      await Future.wait<void>([
        Future<void>.delayed(minDelay),
        _checkModelFilesSafely(),
      ]);
    } catch (_) {}

    if (!mounted || _navigated) return;

    final modelState = ref.read(modelManagerProvider);
    final hasExistingModel =
        modelState.isAnyModelLoaded ||
        modelState.models.any((m) => m.isDownloaded);

    final shouldSkipWizard = await ref
        .read(onboardingSetupProvider.notifier)
        .resolveShouldSkipWizard(hasExistingModel: hasExistingModel);

    if (!mounted || _navigated) return;
    _navigated = true;

    final targetRoute = shouldSkipWizard
        ? AppConstants.routeCompanion
        : AppConstants.routeOnboarding;

    final hasPendingShare =
        ref.read(navigationControllerProvider).pendingSharedDestination != null;

    try {
      context.go(targetRoute);
      if (hasPendingShare && shouldSkipWizard && mounted) {
        context.push(AppConstants.routeNavigation);
      }
    } catch (_) {}
  }

  Future<void> _checkModelFilesSafely() async {
    try {
      await ref
          .read(modelManagerProvider.notifier)
          .checkLocalModelFiles()
          .timeout(const Duration(milliseconds: 900));
    } catch (_) {}
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final isModelBusy = ref.watch(
      modelManagerProvider.select((m) => m.isLoading || m.isDownloading),
    );
    final userQuality = ref.watch(ariaCoreQualityProvider);
    final effectiveQuality = Platform.environment.containsKey('FLUTTER_TEST')
        ? AriaCoreQuality.staticFallback
        : userQuality;

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: tokens.surfaceGradient),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: AriaSpacing.xxl,
                vertical: AriaSpacing.lg,
              ),
              child: FadeTransition(
                opacity: _fadeAnimation,
                child: ScaleTransition(
                  scale: _scaleAnimation,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            width: 184,
                            height: 184,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  tokens.coreGlow.withValues(alpha: 0.24),
                                  tokens.coreGlow.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                          AriaCore(
                            state: isModelBusy
                                ? AriaCoreVisualState.modelLoading
                                : AriaCoreVisualState.idle,
                            sizePreset: AriaCoreSizePreset.lightweightOnboarding,
                            size: 148,
                            quality: effectiveQuality,
                            interactive: false,
                            semanticLabel: 'ARIA Living Intelligence core',
                          ),
                        ],
                      ),
                      const SizedBox(height: AriaSpacing.lg),
                      Text(
                        AppConstants.appName,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.4,
                        ),
                      ),
                      const SizedBox(height: AriaSpacing.xs),
                      Text(
                        AppConstants.appTagline,
                        textHeightBehavior:
                            AriaTypography.multilingualHeightBehavior,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AriaSpacing.xl),
                      Semantics(
                        label: 'Checking local AI readiness',
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: colors.primary,
                              ),
                            ),
                            const SizedBox(width: AriaSpacing.sm),
                            Flexible(
                              child: Text(
                                isModelBusy
                                    ? 'Preparing local model...'
                                    : 'Checking on-device readiness...',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
