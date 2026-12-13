import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../controllers/onboarding_controller.dart';
import '../widgets/setup_wizard_steps.dart';

/// Complete 7-Step Living Intelligence Setup Wizard for ARIA.
///
/// Supports both initial launch (`/onboarding`) and re-running from Settings
/// (`/setup` with [isRerun] = true), awakening ARIA step-by-step with real
/// hardware, model, voice, and optional BLE checks.
class OnboardingScreen extends ConsumerStatefulWidget {
  final bool isRerun;

  const OnboardingScreen({super.key, this.isRerun = false});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  late final PageController _pageController;
  int _currentStep = 0;

  static const List<String> _stepTitles = [
    'Welcome',
    'Language',
    'Device Check',
    'AI Model',
    'Voice Setup',
    'Optional Features',
    'Ready',
  ];

  @override
  void initState() {
    super.initState();
    final savedStep = widget.isRerun
        ? 0
        : ref.read(onboardingSetupProvider).currentStep;
    _currentStep = savedStep.clamp(0, kOnboardingTotalSteps - 1);
    _pageController = PageController(initialPage: _currentStep);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToStep(int step) {
    final target = step.clamp(0, kOnboardingTotalSteps - 1);
    setState(() => _currentStep = target);
    ref.read(onboardingSetupProvider.notifier).setStep(target);

    final duration = AriaMotion.duration(context, AriaMotion.standard);
    if (duration == Duration.zero) {
      _pageController.jumpToPage(target);
    } else {
      _pageController.animateToPage(
        target,
        duration: duration,
        curve: AriaMotion.standardCurve,
      );
    }
  }

  void _finishWizard({String? targetRoute}) {
    ref.read(onboardingSetupProvider.notifier).completeOnboarding();
    if (widget.isRerun &&
        targetRoute == null &&
        Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    GoRouter.maybeOf(context)?.go(targetRoute ?? AppConstants.routeCompanion);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final progress = (_currentStep + 1) / kOnboardingTotalSteps;
    final isLastStep = _currentStep == kOnboardingTotalSteps - 1;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: widget.isRerun
            ? IconButton(
                tooltip: 'Close setup wizard',
                icon: const Icon(Icons.close_rounded),
                onPressed: () {
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  } else {
                    GoRouter.maybeOf(context)?.go(AppConstants.routeSettings);
                  }
                },
              )
            : null,
        title: Semantics(
          label:
              'Step ${_currentStep + 1} of $kOnboardingTotalSteps: ${_stepTitles[_currentStep]}',
          child: Text(
            'Step ${_currentStep + 1} of $kOnboardingTotalSteps • ${_stepTitles[_currentStep]}',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        actions: [
          if (!isLastStep)
            TextButton(
              onPressed: () => _finishWizard(),
              style: TextButton.styleFrom(
                minimumSize: const Size(
                  AriaSpacing.minTouchTarget,
                  AriaSpacing.minTouchTarget,
                ),
              ),
              child: const Text('Skip'),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: progress),
            duration: AriaMotion.duration(context, AriaMotion.standard),
            curve: AriaMotion.standardCurve,
            builder: (context, value, _) {
              return LinearProgressIndicator(
                value: value,
                minHeight: 4,
                backgroundColor: colors.surfaceContainerHighest,
                color: colors.primary,
              );
            },
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (index) {
                  if (_currentStep != index) {
                    setState(() => _currentStep = index);
                    ref.read(onboardingSetupProvider.notifier).setStep(index);
                  }
                },
                children: [
                  const WelcomeSetupStep(),
                  const LanguageSetupStep(),
                  const DeviceReadinessSetupStep(),
                  const AiModelSetupStep(),
                  const VoiceSetupStep(),
                  OptionalFeaturesSetupStep(
                    onSkipOptional: () {
                      ref
                          .read(onboardingSetupProvider.notifier)
                          .setSkippedOptionalFeatures(true);
                      _goToStep(_currentStep + 1);
                    },
                  ),
                  ReadyToStartSetupStep(
                    onFinish: () => _finishWizard(),
                    onStartAction: (route) =>
                        _finishWizard(targetRoute: route),
                  ),
                ],
              ),
            ),

            // Bottom Navigation Bar for Wizard
            Container(
              padding: const EdgeInsets.fromLTRB(
                AriaSpacing.lg,
                AriaSpacing.md,
                AriaSpacing.lg,
                AriaSpacing.lg,
              ),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                border: Border(
                  top: BorderSide(color: tokens.subtleBorder, width: 1),
                ),
              ),
              child: Row(
                children: [
                  if (_currentStep > 0) ...[
                    AppButton(
                      label: 'Back',
                      variant: AppButtonVariant.secondary,
                      onPressed: () => _goToStep(_currentStep - 1),
                    ),
                    const SizedBox(width: AriaSpacing.md),
                  ],
                  Expanded(
                    child: AppButton(
                      label: isLastStep ? 'Open ARIA' : 'Continue',
                      icon: isLastStep
                          ? Icons.auto_awesome_rounded
                          : Icons.arrow_forward_rounded,
                      width: double.infinity,
                      onPressed: isLastStep
                          ? () => _finishWizard()
                          : () => _goToStep(_currentStep + 1),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
