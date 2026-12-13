import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/logging/app_logger.dart';

/// Total number of steps in ARIA's first-time setup wizard.
const int kOnboardingTotalSteps = 7;

@immutable
class OnboardingSetupState {
  final bool isCompleted;
  final bool isHydrated;
  final int currentStep;
  final String selectedLanguage; // 'en', 'ta', 'hi', 'auto'
  final String selectedPersonality; // 'cheerful', 'calm', 'analytical', 'playful'
  final bool skippedOptionalFeatures;
  final DateTime? completedAt;

  const OnboardingSetupState({
    this.isCompleted = false,
    this.isHydrated = false,
    this.currentStep = 0,
    this.selectedLanguage = 'en',
    this.selectedPersonality = 'cheerful',
    this.skippedOptionalFeatures = false,
    this.completedAt,
  });

  OnboardingSetupState copyWith({
    bool? isCompleted,
    bool? isHydrated,
    int? currentStep,
    String? selectedLanguage,
    String? selectedPersonality,
    bool? skippedOptionalFeatures,
    DateTime? completedAt,
    bool clearCompletedAt = false,
  }) {
    return OnboardingSetupState(
      isCompleted: isCompleted ?? this.isCompleted,
      isHydrated: isHydrated ?? this.isHydrated,
      currentStep: currentStep ?? this.currentStep,
      selectedLanguage: selectedLanguage ?? this.selectedLanguage,
      selectedPersonality: selectedPersonality ?? this.selectedPersonality,
      skippedOptionalFeatures:
          skippedOptionalFeatures ?? this.skippedOptionalFeatures,
      completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
    );
  }

  Map<String, dynamic> toJson() => {
    'isCompleted': isCompleted,
    'currentStep': currentStep,
    'selectedLanguage': selectedLanguage,
    'selectedPersonality': selectedPersonality,
    'skippedOptionalFeatures': skippedOptionalFeatures,
    'completedAt': completedAt?.toIso8601String(),
  };

  factory OnboardingSetupState.fromJson(Map<String, dynamic> map) {
    final rawStep = (map['currentStep'] as num?)?.toInt() ?? 0;
    final clampedStep = rawStep.clamp(0, kOnboardingTotalSteps - 1);
    final rawCompletedAt = map['completedAt'] as String?;
    return OnboardingSetupState(
      isCompleted: (map['isCompleted'] as bool?) ?? false,
      isHydrated: true,
      currentStep: clampedStep,
      selectedLanguage: (map['selectedLanguage'] as String?) ?? 'en',
      selectedPersonality:
          (map['selectedPersonality'] as String?) ?? 'cheerful',
      skippedOptionalFeatures:
          (map['skippedOptionalFeatures'] as bool?) ?? false,
      completedAt: rawCompletedAt != null
          ? DateTime.tryParse(rawCompletedAt)
          : null,
    );
  }
}

/// Persisted setup-wizard progress and completion controller.
final onboardingSetupProvider =
    NotifierProvider<OnboardingSetupNotifier, OnboardingSetupState>(() {
      return OnboardingSetupNotifier();
    });

class OnboardingSetupNotifier extends Notifier<OnboardingSetupState> {
  static const String _tag = 'OnboardingSetup';
  bool _loadStarted = false;
  Future<void>? _inFlightLoad;

  @override
  OnboardingSetupState build() {
    if (!Platform.isAndroid || Platform.environment.containsKey('FLUTTER_TEST')) {
      return OnboardingSetupState(
        isHydrated: true,
        isCompleted: Platform.environment.containsKey('FLUTTER_TEST'),
      );
    }
    if (!_loadStarted) {
      _loadStarted = true;
      _inFlightLoad = Future<void>.microtask(_loadFromDisk);
    }
    return const OnboardingSetupState();
  }

  File? _resolveStorageFile() {
    try {
      if (!Platform.isAndroid ||
          Platform.environment.containsKey('FLUTTER_TEST')) {
        return null;
      }
      final dir = Directory(
        '/data/user/0/com.aicompanion.app.ai_companion/files/settings',
      );
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      return File('${dir.path}/onboarding_state.json');
    } catch (e) {
      AppLogger.w('Onboarding persistence unavailable: $e', tag: _tag);
      return null;
    }
  }

  Future<void> _loadFromDisk() async {
    final file = _resolveStorageFile();
    if (file == null) {
      // Under tests or non-Android desktop, mark hydrated without forcing wizard.
      final defaultCompleted = Platform.environment.containsKey('FLUTTER_TEST');
      if (ref.mounted) {
        state = state.copyWith(
          isHydrated: true,
          isCompleted: state.isCompleted || defaultCompleted,
        );
      }
      return;
    }

    try {
      if (!await file.exists()) {
        if (ref.mounted) {
          state = state.copyWith(isHydrated: true);
        }
        return;
      }
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        if (ref.mounted) {
          state = state.copyWith(isHydrated: true);
        }
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && ref.mounted) {
        state = OnboardingSetupState.fromJson(decoded);
      } else if (ref.mounted) {
        state = state.copyWith(isHydrated: true);
      }
    } catch (e) {
      AppLogger.w('Failed to read onboarding state: $e', tag: _tag);
      if (ref.mounted) {
        state = state.copyWith(isHydrated: true);
      }
    }
  }

  Future<void> _persistToDisk(OnboardingSetupState value) async {
    final file = _resolveStorageFile();
    if (file == null) return;
    try {
      await file.writeAsString(jsonEncode(value.toJson()), flush: true);
    } catch (e) {
      AppLogger.w('Failed to persist onboarding state: $e', tag: _tag);
    }
  }

  /// Ensures persisted state is loaded and resolves whether onboarding should
  /// be auto-skipped (already completed OR an AI model is already installed/loaded).
  Future<bool> resolveShouldSkipWizard({
    required bool hasExistingModel,
  }) async {
    if (_inFlightLoad != null) {
      await _inFlightLoad;
    }
    if (!ref.mounted) return true;

    if (state.isCompleted) {
      return true;
    }

    if (hasExistingModel) {
      // Never force existing users with an installed model through setup again.
      final next = state.copyWith(
        isCompleted: true,
        isHydrated: true,
        completedAt: DateTime.now(),
      );
      state = next;
      unawaited(_persistToDisk(next));
      return true;
    }

    return false;
  }

  void setStep(int step) {
    final clamped = step.clamp(0, kOnboardingTotalSteps - 1);
    if (clamped == state.currentStep) return;
    final next = state.copyWith(currentStep: clamped, isHydrated: true);
    state = next;
    unawaited(_persistToDisk(next));
  }

  void nextStep() {
    setStep(state.currentStep + 1);
  }

  void previousStep() {
    setStep(state.currentStep - 1);
  }

  void setSelectedLanguage(String languageCode) {
    final next = state.copyWith(
      selectedLanguage: languageCode,
      isHydrated: true,
    );
    state = next;
    unawaited(_persistToDisk(next));
  }

  void setSelectedPersonality(String personalityId) {
    final next = state.copyWith(
      selectedPersonality: personalityId,
      isHydrated: true,
    );
    state = next;
    unawaited(_persistToDisk(next));
  }

  void setSkippedOptionalFeatures(bool skipped) {
    final next = state.copyWith(
      skippedOptionalFeatures: skipped,
      isHydrated: true,
    );
    state = next;
    unawaited(_persistToDisk(next));
  }

  void completeOnboarding() {
    final next = state.copyWith(
      isCompleted: true,
      isHydrated: true,
      currentStep: kOnboardingTotalSteps - 1,
      completedAt: DateTime.now(),
    );
    state = next;
    unawaited(_persistToDisk(next));
  }

  void resetOnboarding() {
    final next = state.copyWith(
      isCompleted: false,
      isHydrated: true,
      currentStep: 0,
      skippedOptionalFeatures: false,
      clearCompletedAt: true,
    );
    state = next;
    unawaited(_persistToDisk(next));
  }
}

/// Backwards-compatible boolean provider for onboarding completion status.
final onboardingCompletedProvider =
    NotifierProvider<OnboardingCompletedNotifier, bool>(() {
      return OnboardingCompletedNotifier();
    });

class OnboardingCompletedNotifier extends Notifier<bool> {
  @override
  bool build() {
    return ref.watch(onboardingSetupProvider.select((s) => s.isCompleted));
  }

  void completeOnboarding() {
    ref.read(onboardingSetupProvider.notifier).completeOnboarding();
    state = true;
  }

  void resetOnboarding() {
    ref.read(onboardingSetupProvider.notifier).resetOnboarding();
    state = false;
  }
}
