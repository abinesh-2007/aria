import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/theme/theme_provider.dart';
import '../../../../core/ai/companion_personality.dart';
import '../../../../core/aria_core/aria_core.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/services/gemma_engine.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../core/voice/audio_permission_service.dart';
import '../../../../core/voice/audio_recording_service.dart';
import '../../../../core/voice/stt_interface.dart';
import '../../../../core/voice/tts_model_manager.dart';
import '../../../../core/voice/voice_pack_manager_controller.dart';
import '../../../../core/voice/voice_state_manager.dart';
import '../../../../core/voice/voice_state_models.dart';
import '../../../../shared/models/user_profile.dart';
import '../../../../shared/providers/shared_providers.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../../ai_models/domain/download_state.dart';
import '../../../ai_models/presentation/controllers/model_manager_controller.dart';
import '../../../robot/presentation/controllers/companion_controller.dart';
import '../controllers/onboarding_controller.dart';

/// Shared living 3D ARIA Core stage that smoothly increases in atmospheric
/// energy across the 7 onboarding steps and reflects genuine step state.
class _OnboardingCoreStage extends ConsumerWidget {
  final int stepNumber;
  final AriaCoreVisualState state;
  final String statusLabel;
  final StatusType statusType;
  final double size;
  final double amplitude;
  final double? progress;
  final bool celebration;

  const _OnboardingCoreStage({
    required this.stepNumber,
    required this.state,
    required this.statusLabel,
    this.statusType = StatusType.localAI,
    this.size = 112,
    this.amplitude = 0.0,
    this.progress,
    this.celebration = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AriaThemeTokens.of(context);
    final userQuality = ref.watch(ariaCoreQualityProvider);
    final effectiveQuality = Platform.environment.containsKey('FLUTTER_TEST')
        ? AriaCoreQuality.staticFallback
        : userQuality;

    // Gradually builds atmospheric luminescence from Step 1 to Step 7.
    final energy = (stepNumber / kOnboardingTotalSteps).clamp(0.14, 1.0);
    final auraSize = size + 20 + (energy * 14);
    final auraAlpha = (0.10 + (energy * 0.18)).clamp(0.0, 0.30);

    final core = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: auraSize,
              height: auraSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    tokens.coreGlow.withValues(alpha: auraAlpha),
                    tokens.coreGlow.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
            AriaCore(
              state: state,
              sizePreset: AriaCoreSizePreset.lightweightOnboarding,
              size: size,
              quality: effectiveQuality,
              amplitude: amplitude,
              progress: progress,
              interactive: true,
              semanticLabel: 'ARIA Core: $statusLabel',
            ),
          ],
        ),
        const SizedBox(height: AriaSpacing.xs),
        AppStatusBadge(
          label: statusLabel,
          type: statusType,
        ),
      ],
    );

    if (!celebration) {
      return Center(child: core);
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AriaSpacing.lg,
        vertical: AriaSpacing.md,
      ),
      decoration: BoxDecoration(
        gradient: tokens.heroGradient,
        borderRadius: AriaRadius.card,
        border: Border.all(color: tokens.luminousBorder, width: 1),
      ),
      child: Center(child: core),
    );
  }
}

/// Step 1: Welcome — ARIA awakens + live 4-theme swatch preview + offline privacy clarity.
class WelcomeSetupStep extends ConsumerWidget {
  const WelcomeSetupStep({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final activePreset = ref.watch(ariaThemePresetProvider);

    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: AriaLayout.horizontalGutter(context),
        vertical: AriaSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _OnboardingCoreStage(
            stepNumber: 1,
            state: AriaCoreVisualState.idle,
            statusLabel: 'Awakening • Drag to rotate',
            size: 108,
          ),
          const SizedBox(height: AriaSpacing.sm),
          Text(
            'Welcome to ARIA',
            textHeightBehavior: AriaTypography.multilingualHeightBehavior,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AriaSpacing.xs),
          Text(
            'Your private, multilingual AI companion that runs directly on your phone. Let\'s check your device and bring ARIA to life.',
            textHeightBehavior: AriaTypography.multilingualHeightBehavior,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AriaSpacing.md),

          AppCard(
            variant: AppCardVariant.outlined,
            leading: CircleAvatar(
              backgroundColor: tokens.success.container,
              child: Icon(
                Icons.offline_bolt_rounded,
                color: tokens.success.onContainer,
              ),
            ),
            title: 'Works 100% Offline',
            subtitle: 'Once set up, no internet or cloud account is required.',
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _BulletLine('On-device Gemma AI chat & companion dialogue'),
                _BulletLine('Private local memory & conversation history'),
                _BulletLine(
                  'Offline voice recognition & English/Tamil/Hindi TTS',
                ),
                _BulletLine('Local image, video, and PDF/document analysis'),
              ],
            ),
          ),
          const SizedBox(height: AriaSpacing.md),
          AppCard(
            variant: AppCardVariant.tonal,
            leading: CircleAvatar(
              backgroundColor: tokens.info.container,
              child: Icon(
                Icons.cloud_download_outlined,
                color: tokens.info.onContainer,
              ),
            ),
            title: 'Optional Online Features',
            subtitle: 'You control when ARIA touches the network.',
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _BulletLine(
                  'One-time download of the AI model (~2.4 GB) & optional voice packs',
                ),
                _BulletLine(
                  'Optional SearchMob live web search (can be turned off anytime)',
                ),
              ],
            ),
          ),
          const SizedBox(height: AriaSpacing.md),

          // Optional 4-Theme Swatch Preview (live morphs entire wizard + 3D Core)
          AppCard(
            variant: AppCardVariant.outlined,
            leading: Icon(Icons.palette_outlined, color: colors.primary),
            title: 'Preview Living Themes (Optional)',
            subtitle:
                'Tap any theme to preview it live, or customize later in Appearance Studio.',
            child: Wrap(
              spacing: AriaSpacing.sm,
              runSpacing: AriaSpacing.sm,
              children: AriaThemePreset.values.map((preset) {
                final selected = activePreset == preset;
                return _ThemeSwatchPill(
                  preset: preset,
                  selected: selected,
                  onTap: () {
                    ref.read(ariaThemePresetProvider.notifier).setPreset(preset);
                  },
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Step 2: Language & Personality with aligned Settings language strings and
/// real installed voice-pack status.
class LanguageSetupStep extends ConsumerWidget {
  const LanguageSetupStep({super.key});

  // Language strings strictly aligned with SettingsScreen._languages so the
  // selection persists identically across Onboarding, Profile, and Settings.
  static const List<_LanguageChoice> _languages = [
    _LanguageChoice(
      code: 'en',
      title: 'English (US)',
      settingsLanguage: 'English (US)',
      nativeSubtitle: 'English conversations & Android/offline voice',
      sttLanguage: SttLanguage.english,
    ),
    _LanguageChoice(
      code: 'ta',
      title: 'Tamil (தமிழ்)',
      settingsLanguage: 'Tamil (தமிழ்)',
      nativeSubtitle: 'தமிழ் உரையாடல் & offline Tamil voice support',
      sttLanguage: SttLanguage.tamil,
    ),
    _LanguageChoice(
      code: 'hi',
      title: 'Hindi (हिन्दी)',
      settingsLanguage: 'Hindi (हिन्दी)',
      nativeSubtitle: 'हिन्दी बातचीत & offline Hindi voice support',
      sttLanguage: SttLanguage.hindi,
    ),
    _LanguageChoice(
      code: 'auto',
      title: 'Tanglish',
      settingsLanguage: 'Tanglish',
      nativeSubtitle: 'Multilingual auto-detect for English, Tamil & Hindi',
      sttLanguage: SttLanguage.auto,
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final setup = ref.watch(onboardingSetupProvider);
    final voicePacks = ref.watch(voicePackManagerProvider);
    final profile = ref.watch(currentUserProvider);

    final hasStt = voicePacks.sttPacks.any((p) => p.isInstalled);
    final activePersonality = CompanionPersonality.fromString(
      profile?.companionPersonality ?? setup.selectedPersonality,
    );

    return ListView(
      padding: EdgeInsets.symmetric(
        horizontal: AriaLayout.horizontalGutter(context),
        vertical: AriaSpacing.md,
      ),
      children: [
        _OnboardingCoreStage(
          stepNumber: 2,
          state: AriaCoreVisualState.idle,
          statusLabel: '${activePersonality.shortLabel} Persona',
          size: 96,
        ),
        const SizedBox(height: AriaSpacing.md),
        Text(
          'Choose Your Primary Language',
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: AriaSpacing.xs),
        Text(
          'ARIA can converse in English, Tamil, Hindi, and mixed Tanglish. You can switch languages anytime in Settings.',
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AriaSpacing.lg),
        for (final lang in _languages) ...[
          _buildLanguageCard(
            context,
            ref,
            lang: lang,
            selected: setup.selectedLanguage == lang.code,
            packStatus: _resolvePackStatus(lang.code, voicePacks),
          ),
          const SizedBox(height: AriaSpacing.sm),
        ],
        const SizedBox(height: AriaSpacing.md),

        // Companion Personality selector (synced with CompanionCustomizationScreen)
        AppCard(
          variant: AppCardVariant.outlined,
          leading: Icon(Icons.auto_awesome_rounded, color: colors.primary),
          title: 'Companion Personality',
          subtitle: 'Shapes ARIA\'s tone in Companion Mode (changeable anytime).',
          child: Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.sm,
            children: CompanionPersonality.values.map((personality) {
              final selected = activePersonality == personality;
              return AriaTactileScale(
                child: ChoiceChip(
                  label: Text(personality.shortLabel),
                  selected: selected,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (_) {
                    ref
                        .read(onboardingSetupProvider.notifier)
                        .setSelectedPersonality(personality.id);
                    final current = ref.read(currentUserProvider);
                    final updated =
                        (current ??
                                const UserProfile(
                                  id: 'usr_1',
                                  displayName: 'User',
                                ))
                            .copyWith(companionPersonality: personality.id);
                    ref
                        .read(currentUserProvider.notifier)
                        .updateProfile(updated);
                  },
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: AriaSpacing.md),

        AppCard(
          variant: AppCardVariant.tonal,
          leading: Icon(
            hasStt ? Icons.check_circle_outline_rounded : Icons.info_outline,
            color: colors.primary,
          ),
          title: hasStt
              ? 'Offline speech recognition installed'
              : 'Offline speech recognition pack not yet installed',
          subtitle: hasStt
              ? 'Whisper offline STT is already present on this device.'
              : 'You can type in any language immediately, or install the Whisper speech pack (~181 MB) in Voice Setup.',
        ),
      ],
    );
  }

  Widget _buildLanguageCard(
    BuildContext context,
    WidgetRef ref, {
    required _LanguageChoice lang,
    required bool selected,
    required (String, StatusType) packStatus,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      label: '${lang.title}, ${packStatus.$1}',
      child: AppCard(
        variant: selected ? AppCardVariant.tonal : AppCardVariant.outlined,
        borderColor: selected ? colors.primary : null,
        onTap: () {
          ref
              .read(onboardingSetupProvider.notifier)
              .setSelectedLanguage(lang.code);
          ref
              .read(companionVoiceProvider.notifier)
              .setTargetLanguage(lang.sttLanguage);
          ref
              .read(aiChatVoiceProvider.notifier)
              .setTargetLanguage(lang.sttLanguage);
          final currentProfile = ref.read(currentUserProvider);
          final updated =
              (currentProfile ??
                      const UserProfile(id: 'usr_1', displayName: 'User'))
                  .copyWith(preferredLanguage: lang.settingsLanguage);
          ref.read(currentUserProvider.notifier).updateProfile(updated);
        },
        leading: Icon(
          selected
              ? Icons.radio_button_checked_rounded
              : Icons.radio_button_unchecked_rounded,
          color: selected ? colors.primary : colors.onSurfaceVariant,
        ),
        title: lang.title,
        subtitle: lang.nativeSubtitle,
        trailing: AppStatusBadge(
          label: packStatus.$1,
          type: packStatus.$2,
        ),
      ),
    );
  }

  (String, StatusType) _resolvePackStatus(
    String langCode,
    VoicePackManagerState packs,
  ) {
    if (packs.isLoading) {
      return ('Checking', StatusType.info);
    }
    final ttsInstalled = packs.ttsPacks.any(
      (p) =>
          p.isInstalled &&
          !p.isBuiltInOffline &&
          (langCode == 'auto' ||
              p.id.contains('_$langCode') ||
              p.languageDisplayName.toLowerCase().contains(
                _langKeyword(langCode),
              )),
    );
    if (ttsInstalled) {
      return ('Neural Ready', StatusType.success);
    }
    if (langCode == 'en' || langCode == 'ta' || langCode == 'auto') {
      return ('System Voice', StatusType.localAI);
    }
    return ('Downloadable', StatusType.standby);
  }

  String _langKeyword(String code) {
    return switch (code) {
      'ta' => 'tamil',
      'hi' => 'hindi',
      _ => 'english',
    };
  }
}

/// Step 3: Real device readiness checks (ABI, storage, model, permissions).
class DeviceReadinessSetupStep extends ConsumerStatefulWidget {
  const DeviceReadinessSetupStep({super.key});

  @override
  ConsumerState<DeviceReadinessSetupStep> createState() =>
      _DeviceReadinessSetupStepState();
}

class _DeviceReadinessSetupStepState
    extends ConsumerState<DeviceReadinessSetupStep> {
  bool _checking = true;
  AudioPermissionStatus _micStatus = AudioPermissionStatus.denied;
  Map<String, dynamic> _resourceProfile = const {};

  @override
  void initState() {
    super.initState();
    Future.microtask(_runRealChecks);
  }

  Future<void> _runRealChecks() async {
    if (mounted) setState(() => _checking = true);
    try {
      await ref.read(modelManagerProvider.notifier).checkLocalModelFiles();
      final mic = await ref
          .read(audioPermissionServiceProvider)
          .checkPermission();
      final runtime = ref.read(aiRuntimeServiceProvider);
      Map<String, dynamic> profile = const {};
      if (runtime is GemmaEngine) {
        profile = await runtime.getResourceProfile();
      }
      if (!mounted) return;
      setState(() {
        _micStatus = mic;
        _resourceProfile = profile;
        _checking = false;
      });
    } catch (_) {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final modelState = ref.watch(modelManagerProvider);

    final freeBytes = modelState.availableStorageBytes;
    final totalBytes = modelState.totalStorageBytes;
    final hasEnoughStorage = freeBytes == 0 || freeBytes >= 3000000000;
    final hasAnyModel =
        modelState.isAnyModelLoaded ||
        modelState.models.any((m) => m.isDownloaded);

    final osSummary = _formatDeviceRuntimeSummary();
    final thermalStatus = _formatThermalPolicy();

    final coreState = _checking
        ? AriaCoreVisualState.thinking
        : !hasEnoughStorage
        ? AriaCoreVisualState.error
        : AriaCoreVisualState.idle;
    final coreStatusLabel = _checking
        ? 'Inspecting device...'
        : !hasEnoughStorage
        ? 'Low storage detected'
        : 'Device checks complete';
    final coreStatusType = _checking
        ? StatusType.info
        : !hasEnoughStorage
        ? StatusType.warning
        : StatusType.success;

    return ListView(
      padding: EdgeInsets.symmetric(
        horizontal: AriaLayout.horizontalGutter(context),
        vertical: AriaSpacing.md,
      ),
      children: [
        _OnboardingCoreStage(
          stepNumber: 3,
          state: coreState,
          statusLabel: coreStatusLabel,
          statusType: coreStatusType,
          size: 98,
        ),
        const SizedBox(height: AriaSpacing.md),
        Row(
          children: [
            Expanded(
              child: Text(
                'Device Readiness Check',
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Re-run device checks',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: _checking ? null : _runRealChecks,
            ),
          ],
        ),
        const SizedBox(height: AriaSpacing.xs),
        Text(
          'Live hardware and storage checks on this device — no estimated or placeholder numbers.',
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AriaSpacing.lg),

        // Architecture / Runtime
        _CheckRowCard(
          icon: Icons.developer_board_rounded,
          title: 'Device Platform & Runtime',
          subtitle: '$osSummary • $thermalStatus',
          badgeLabel: Platform.isAndroid ? 'Android' : Platform.operatingSystem,
          badgeType: StatusType.localAI,
        ),
        const SizedBox(height: AriaSpacing.sm),

        // Real Storage Check
        _CheckRowCard(
          icon: Icons.storage_rounded,
          title: 'Available Storage',
          subtitle: freeBytes > 0
              ? '${_formatBytes(freeBytes)} free of ${_formatBytes(totalBytes)}'
                    '${hasEnoughStorage ? ' (enough for Gemma 4 E2B)' : ' (recommend >= 3.0 GB free)'}'
              : 'Storage check pending or unavailable on this platform.',
          badgeLabel: freeBytes == 0
              ? 'Checking'
              : hasEnoughStorage
              ? 'Ready'
              : 'Low Space',
          badgeType: freeBytes == 0
              ? StatusType.info
              : hasEnoughStorage
              ? StatusType.success
              : StatusType.warning,
        ),
        const SizedBox(height: AriaSpacing.sm),

        // Real Existing Model Check
        _CheckRowCard(
          icon: Icons.memory_rounded,
          title: 'On-Device AI Model',
          subtitle: modelState.isAnyModelLoaded
              ? '${modelState.selectedModel.name} is loaded and ready in RAM.'
              : hasAnyModel
              ? '${modelState.selectedModel.name} is already downloaded on disk.'
              : 'No model installed yet. You can download or import one in the next step.',
          badgeLabel: modelState.isAnyModelLoaded
              ? 'Loaded'
              : hasAnyModel
              ? 'Installed'
              : 'Next Step',
          badgeType: hasAnyModel ? StatusType.success : StatusType.standby,
        ),
        const SizedBox(height: AriaSpacing.sm),

        // Real Microphone Permission Check
        _CheckRowCard(
          icon: Icons.mic_none_rounded,
          title: 'Microphone Permission',
          subtitle: _micStatus == AudioPermissionStatus.granted
              ? 'Granted for offline voice input.'
              : 'Not granted yet (optional — you can allow it in Voice Setup).',
          badgeLabel: _checking
              ? 'Checking'
              : _micStatus == AudioPermissionStatus.granted
              ? 'Granted'
              : 'Optional',
          badgeType: _checking
              ? StatusType.info
              : _micStatus == AudioPermissionStatus.granted
              ? StatusType.success
              : StatusType.standby,
        ),
      ],
    );
  }

  String _formatDeviceRuntimeSummary() {
    final version = Platform.version;
    final abiHint = version.contains('arm64')
        ? 'arm64-v8a'
        : version.contains('x64')
        ? 'x86_64'
        : version.contains('arm')
        ? 'armeabi-v7a'
        : Platform.operatingSystem;
    final availMb = (_resourceProfile['availableMemoryMb'] as num?)?.toInt();
    if (availMb != null && availMb > 0) {
      return 'ABI: $abiHint • Free RAM: ${(availMb / 1024).toStringAsFixed(1)} GB';
    }
    return 'ABI: $abiHint • LiteRT-LM runtime';
  }

  String _formatThermalPolicy() {
    final policy = _resourceProfile['policyState'] as String?;
    if (policy == 'RESOURCE_CONSTRAINED') {
      return 'Resource saver active';
    }
    final batterySaver = _resourceProfile['isBatterySaverEnabled'] == true;
    if (batterySaver) return 'Battery saver on';
    return 'Normal thermal state';
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    final gb = bytes / (1024 * 1024 * 1024);
    if (gb >= 1.0) return '${gb.toStringAsFixed(1)} GB';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(0)} MB';
  }
}

/// Step 4: Real AI Model Setup reacting dynamically to `modelManagerProvider`.
class AiModelSetupStep extends ConsumerWidget {
  const AiModelSetupStep({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final modelState = ref.watch(modelManagerProvider);
    final notifier = ref.read(modelManagerProvider.notifier);
    final selected = modelState.selectedModel;
    final dl = modelState.downloadState;

    final isInstalled = selected.isDownloaded || modelState.isAnyModelLoaded;
    final isDownloadingOrPaused =
        dl.isActive ||
        dl.status == DownloadStatus.paused ||
        dl.status == DownloadStatus.failed;

    final AriaCoreVisualState coreState;
    final String coreLabel;
    final StatusType coreStatusType;
    if (modelState.isLoading || modelState.isDownloading) {
      coreState = AriaCoreVisualState.modelLoading;
      coreLabel = modelState.isDownloading
          ? 'Downloading ${dl.formattedProgressPercentage}'
          : 'Loading local model...';
      coreStatusType = StatusType.info;
    } else if (modelState.readinessStatus == ModelReadinessStatus.loadFailed ||
        dl.status == DownloadStatus.failed) {
      coreState = AriaCoreVisualState.error;
      coreLabel = 'Attention needed';
      coreStatusType = StatusType.error;
    } else if (modelState.isAnyModelLoaded) {
      coreState = AriaCoreVisualState.idle;
      coreLabel = 'Neural Engine Loaded';
      coreStatusType = StatusType.success;
    } else if (isInstalled) {
      coreState = AriaCoreVisualState.idle;
      coreLabel = 'Model Installed Locally';
      coreStatusType = StatusType.success;
    } else {
      coreState = AriaCoreVisualState.idle;
      coreLabel = 'Ready to Install Model';
      coreStatusType = StatusType.localAI;
    }

    return ListView(
      padding: EdgeInsets.symmetric(
        horizontal: AriaLayout.horizontalGutter(context),
        vertical: AriaSpacing.md,
      ),
      children: [
        _OnboardingCoreStage(
          stepNumber: 4,
          state: coreState,
          statusLabel: coreLabel,
          statusType: coreStatusType,
          size: 104,
          progress: modelState.isDownloading
              ? modelState.downloadProgress.clamp(0.0, 1.0)
              : null,
        ),
        const SizedBox(height: AriaSpacing.md),
        Text(
          'AI Model Setup',
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: AriaSpacing.xs),
        Text(
          isInstalled
              ? 'An on-device AI model is already installed — no duplicate download is needed.'
              : 'Download ${selected.name} (${selected.formattedSize}) once so ARIA works completely offline.',
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AriaSpacing.lg),

        // Real Model Status Panel
        AppModelStatusPanel(
          modelName: selected.name,
          statusLabel: switch (modelState.readinessStatus) {
            ModelReadinessStatus.ready => 'Loaded & Ready',
            ModelReadinessStatus.loading => 'Loading...',
            ModelReadinessStatus.loadFailed => 'Load Failed',
            ModelReadinessStatus.unloadedByPolicy => 'Paused',
            ModelReadinessStatus.unavailable =>
              selected.isDownloaded ? 'Installed' : 'Not Installed',
          },
          statusType: switch (modelState.readinessStatus) {
            ModelReadinessStatus.ready => StatusType.localAI,
            ModelReadinessStatus.loading => StatusType.info,
            ModelReadinessStatus.loadFailed => StatusType.error,
            ModelReadinessStatus.unloadedByPolicy => StatusType.warning,
            ModelReadinessStatus.unavailable =>
              selected.isDownloaded ? StatusType.success : StatusType.standby,
          },
          subtitle: modelState.statusMessage,
          metadataChips: [
            selected.formattedSize,
            selected.quantization,
            '~${(selected.requiredRamMb / 1000).toStringAsFixed(1)} GB RAM',
          ],
          actionLabel: isInstalled && !modelState.isAnyModelLoaded
              ? (modelState.isLoading ? 'Loading...' : 'Load Model Now')
              : null,
          onAction:
              isInstalled &&
                  !modelState.isAnyModelLoaded &&
                  !modelState.isLoading
              ? () => notifier.loadModel(selected.id)
              : null,
        ),
        const SizedBox(height: AriaSpacing.md),

        // Real Download / Verification / Recovery Card
        if (!isInstalled || isDownloadingOrPaused)
          AppDownloadProgressCard(
            title: selected.name,
            subtitle: isDownloadingOrPaused
                ? 'Foreground background download (resumes safely if interrupted)'
                : 'One-time download • Verified locally after transfer',
            progress: dl.totalBytes > 0 ? dl.progress : null,
            progressDetail: dl.totalBytes > 0
                ? '${dl.formattedDownloadedSize} / ${dl.formattedTotalSize} (${dl.formattedProgressPercentage})'
                : 'Size: ${selected.formattedSize}',
            state: _mapDownloadState(dl.status, isInstalled),
            errorMessage: dl.lastError,
            primaryActionLabel: dl.status == DownloadStatus.failed
                ? 'Retry Download'
                : !isInstalled && !dl.isActive
                ? 'Download (${selected.formattedSize})'
                : null,
            onPrimaryAction:
                (!isInstalled && !dl.isActive) ||
                    dl.status == DownloadStatus.failed
                ? () => notifier.startDownload(selected.id)
                : null,
            onPauseOrResume: dl.status == DownloadStatus.downloading
                ? notifier.pauseDownload
                : dl.status == DownloadStatus.paused
                ? notifier.resumeDownload
                : null,
            onCancel: dl.isActive || dl.status == DownloadStatus.paused
                ? notifier.cancelDownload
                : null,
          ),

        const SizedBox(height: AriaSpacing.md),

        // Wi-Fi Only preference + Model Manager shortcut
        AppSettingsSection(
          title: 'Download & Import Options',
          children: [
            AppToggleRow(
              icon: Icons.wifi_rounded,
              title: 'Wi-Fi Only Downloads',
              subtitle: 'Prevent large model transfers over mobile data.',
              value: modelState.wifiOnly,
              onChanged: notifier.setWifiOnly,
            ),
            AppSettingsRow(
              icon: Icons.folder_open_rounded,
              title: 'Import Existing Model or Pick Another',
              subtitle: 'Open Model Manager to import a local .litertlm file.',
              onTap: () => GoRouter.maybeOf(
                context,
              )?.push(AppConstants.routeModelManager),
            ),
          ],
        ),
      ],
    );
  }

  DownloadVisualState _mapDownloadState(
    DownloadStatus status,
    bool isInstalled,
  ) {
    if (isInstalled && status == DownloadStatus.notStarted) {
      return DownloadVisualState.completed;
    }
    return switch (status) {
      DownloadStatus.notStarted => DownloadVisualState.idle,
      DownloadStatus.queued ||
      DownloadStatus.downloading ||
      DownloadStatus.retrying ||
      DownloadStatus.waitingForNetwork => DownloadVisualState.downloading,
      DownloadStatus.validating => DownloadVisualState.verifying,
      DownloadStatus.paused => DownloadVisualState.paused,
      DownloadStatus.completed => DownloadVisualState.completed,
      DownloadStatus.failed => DownloadVisualState.failed,
      DownloadStatus.cancelled => DownloadVisualState.idle,
    };
  }
}

/// Step 5: Real Voice Setup — mic permission, offline STT/TTS checks,
/// live 3D Core reaction during real mic/TTS test, and Android System TTS note.
class VoiceSetupStep extends ConsumerStatefulWidget {
  const VoiceSetupStep({super.key});

  @override
  ConsumerState<VoiceSetupStep> createState() => _VoiceSetupStepState();
}

class _VoiceSetupStepState extends ConsumerState<VoiceSetupStep> {
  AudioPermissionStatus _micStatus = AudioPermissionStatus.denied;
  bool _testingMic = false;
  double _liveAmplitude = 0.0;
  double _peakAmplitude = 0.0;
  String? _micTestResult;
  StreamSubscription<AudioProgressEvent>? _ampSub;

  @override
  void initState() {
    super.initState();
    Future.microtask(_refreshMicPermission);
  }

  @override
  void dispose() {
    _ampSub?.cancel();
    super.dispose();
  }

  Future<void> _refreshMicPermission() async {
    final status = await ref
        .read(audioPermissionServiceProvider)
        .checkPermission();
    if (mounted) setState(() => _micStatus = status);
  }

  Future<void> _requestMicPermission() async {
    final status = await ref
        .read(audioPermissionServiceProvider)
        .requestPermission();
    if (mounted) setState(() => _micStatus = status);
  }

  Future<void> _runRealMicTest() async {
    if (_testingMic) return;
    if (_micStatus != AudioPermissionStatus.granted) {
      await _requestMicPermission();
      if (_micStatus != AudioPermissionStatus.granted) {
        if (mounted) {
          setState(() {
            _micTestResult = 'Grant microphone permission first to test audio.';
          });
        }
        return;
      }
    }

    final recorder = ref.read(audioRecordingServiceProvider);
    setState(() {
      _testingMic = true;
      _liveAmplitude = 0.0;
      _peakAmplitude = 0.0;
      _micTestResult = 'Listening for 2 seconds — say "Hello ARIA"...';
    });

    _ampSub?.cancel();
    _ampSub = recorder.progressStream.listen((event) {
      if (!mounted) return;
      final clamped = event.amplitude.clamp(0.0, 1.0);
      setState(() {
        _liveAmplitude = clamped;
        if (clamped > _peakAmplitude) {
          _peakAmplitude = clamped;
        }
      });
    });

    try {
      await recorder.startRecording(maxDurationSeconds: 3);
      await Future<void>.delayed(const Duration(seconds: 2));
      final result = await recorder.stopRecording();
      if (!mounted) return;
      if (result != null && result.filePath.isNotEmpty) {
        try {
          final file = File(result.filePath);
          if (file.existsSync()) file.deleteSync();
        } catch (_) {}
      }
      setState(() {
        _testingMic = false;
        _liveAmplitude = 0.0;
        _micTestResult = _peakAmplitude > 0.02
            ? 'Microphone working! Audio level detected.'
            : 'Microphone active (quiet room — speak closer to test level).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testingMic = false;
        _liveAmplitude = 0.0;
        _micTestResult = 'Microphone test unavailable on this device: $e';
      });
    } finally {
      await _ampSub?.cancel();
      _ampSub = null;
    }
  }

  Future<void> _runRealVoiceTest(String languageCode) async {
    final packCtrl = ref.read(voicePackManagerProvider.notifier);
    final packState = ref.read(voicePackManagerProvider);
    if (packState.isPreviewPlaying || packState.isPreviewLoading) {
      await packCtrl.stopPreview();
      return;
    }

    final TtsVoiceInfo voice = switch (languageCode) {
      'ta' => TtsVoiceCatalog.tamilNative,
      'hi' => TtsVoiceCatalog.systemDefault,
      _ => TtsVoiceCatalog.systemDefault,
    };

    await packCtrl.previewVoice(
      previewKey: 'setup_preview_${voice.id}',
      voice: voice,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final setup = ref.watch(onboardingSetupProvider);
    final packState = ref.watch(voicePackManagerProvider);

    final installedStt = packState.sttPacks.where((p) => p.isInstalled).length;
    final installedTts = packState.ttsPacks.where((p) => p.isInstalled).length;
    final isPreviewActive =
        packState.isPreviewPlaying || packState.isPreviewLoading;

    final AriaCoreVisualState coreState;
    final String coreLabel;
    final StatusType coreStatusType;
    if (_testingMic) {
      coreState = AriaCoreVisualState.listening;
      coreLabel = 'Listening to Microphone';
      coreStatusType = StatusType.info;
    } else if (isPreviewActive) {
      coreState = AriaCoreVisualState.speaking;
      coreLabel = 'Speaking Voice Preview';
      coreStatusType = StatusType.success;
    } else if (packState.previewError != null) {
      coreState = AriaCoreVisualState.error;
      coreLabel = 'Voice Preview Needs Attention';
      coreStatusType = StatusType.error;
    } else {
      coreState = AriaCoreVisualState.idle;
      coreLabel = _micStatus == AudioPermissionStatus.granted
          ? 'Acoustic Channel Ready'
          : 'Tap Test Voice or Test Mic';
      coreStatusType = _micStatus == AudioPermissionStatus.granted
          ? StatusType.success
          : StatusType.localAI;
    }

    return ListView(
      padding: EdgeInsets.symmetric(
        horizontal: AriaLayout.horizontalGutter(context),
        vertical: AriaSpacing.md,
      ),
      children: [
        _OnboardingCoreStage(
          stepNumber: 5,
          state: coreState,
          statusLabel: coreLabel,
          statusType: coreStatusType,
          size: 108,
          amplitude: _testingMic ? _liveAmplitude : 0.0,
        ),
        const SizedBox(height: AriaSpacing.md),
        Text(
          'Offline Voice Setup',
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: AriaSpacing.xs),
        Text(
          'Allow microphone access for hands-free speech and test ARIA\'s offline voice output.',
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AriaSpacing.lg),

        AppPermissionRationaleCard(
          icon: Icons.mic_rounded,
          title: 'Microphone Access',
          rationale:
              'Used only when you tap the microphone to talk to ARIA. Audio is transcribed locally on your device.',
          privacyNote: 'Audio never leaves your phone for speech recognition.',
          status: switch (_micStatus) {
            AudioPermissionStatus.granted => PermissionCardStatus.granted,
            AudioPermissionStatus.permanentlyDenied =>
              PermissionCardStatus.permanentlyDenied,
            _ => PermissionCardStatus.notGranted,
          },
          grantLabel: 'Allow Microphone',
          onRequestPermission: _requestMicPermission,
          onOpenSettings: () =>
              ref.read(companionControllerProvider.notifier).openAppInfoSettings(),
        ),
        const SizedBox(height: AriaSpacing.md),

        // Real Offline Speech Packs & Live Test Controls
        AppCard(
          leading: Icon(Icons.graphic_eq_rounded, color: colors.primary),
          title: 'Offline Speech & Voice Status',
          subtitle:
              'Speech recognition packs: $installedStt installed • Voice packs: $installedTts ready',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AriaSpacing.sm,
                runSpacing: AriaSpacing.sm,
                children: [
                  AppButton(
                    label: isPreviewActive ? 'Stop Voice Test' : 'Test Voice',
                    icon: isPreviewActive
                        ? Icons.stop_rounded
                        : Icons.volume_up_rounded,
                    variant: AppButtonVariant.tonal,
                    compact: true,
                    onPressed: () => _runRealVoiceTest(setup.selectedLanguage),
                  ),
                  AppButton(
                    label: _testingMic ? 'Listening...' : 'Test Mic',
                    icon: Icons.mic_none_rounded,
                    variant: AppButtonVariant.secondary,
                    compact: true,
                    isLoading: _testingMic,
                    onPressed: _testingMic ? null : _runRealMicTest,
                  ),
                ],
              ),
              if (_micTestResult != null) ...[
                const SizedBox(height: AriaSpacing.sm),
                Text(
                  _micTestResult!,
                  textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              if (packState.previewError != null) ...[
                const SizedBox(height: AriaSpacing.sm),
                Text(
                  packState.previewError!,
                  textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AriaThemeTokens.of(context).error.color,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AriaSpacing.md),

        // Android System TTS offline asset note
        const AppTooltipHelpTile(
          icon: Icons.record_voice_over_outlined,
          title: 'Android System TTS Offline Voices',
          expandable: true,
          body:
              'For offline Tamil, Hindi, or English via Android System Voice, open Android Settings → Accessibility (or System) → Text-to-speech output → Preferred engine settings → Install voice data, then download English, Tamil, or Hindi. You can also download ARIA\'s built-in neural voice packs in Settings → AI Models.',
        ),
      ],
    );
  }
}

/// Step 6: Optional Phone Features (Bluetooth, Companion Device, Notification Access).
class OptionalFeaturesSetupStep extends ConsumerWidget {
  final VoidCallback onSkipOptional;

  const OptionalFeaturesSetupStep({
    super.key,
    required this.onSkipOptional,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final companionState = ref.watch(companionControllerProvider);
    final companionCtrl = ref.read(companionControllerProvider.notifier);

    final coreState = companionState.isBusy
        ? AriaCoreVisualState.searching
        : AriaCoreVisualState.idle;
    final coreLabel = companionState.isConnected
        ? 'Connected to ${companionState.connectedDeviceName ?? 'ARIA-Orbit'}'
        : companionState.isBusy
        ? 'Searching for ARIA-Orbit...'
        : 'Optional Companion Link';
    final coreStatusType = companionState.isConnected
        ? StatusType.success
        : companionState.isBusy
        ? StatusType.info
        : StatusType.standby;

    return ListView(
      padding: EdgeInsets.symmetric(
        horizontal: AriaLayout.horizontalGutter(context),
        vertical: AriaSpacing.md,
      ),
      children: [
        _OnboardingCoreStage(
          stepNumber: 6,
          state: coreState,
          statusLabel: coreLabel,
          statusType: coreStatusType,
          size: 96,
        ),
        const SizedBox(height: AriaSpacing.md),
        Text(
          'Optional Phone & Hardware Features',
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: AriaSpacing.xs),
        Text(
          'Everything here is completely optional. Skip this step if you only want on-device AI chat and voice.',
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AriaSpacing.lg),

        AppPermissionRationaleCard(
          icon: Icons.bluetooth_connected_rounded,
          title: 'Bluetooth Companion (ARIA-Orbit)',
          rationale:
              'Pair with an optional ESP32-C3 ARIA-Orbit OLED companion desk device to sync phone battery and media info over BLE.',
          privacyNote:
              'Bluetooth is only used for nearby companion hardware — no location tracking.',
          status: companionState.hasBluetoothPermissions
              ? PermissionCardStatus.granted
              : PermissionCardStatus.notGranted,
          grantLabel: 'Allow Bluetooth',
          onRequestPermission: companionCtrl.requestBluetoothPermissions,
          secondaryLabel: 'Open Pairing Screen',
          onSecondary: () => GoRouter.maybeOf(
            context,
          )?.push(AppConstants.routeBluetoothCompanion),
        ),
        const SizedBox(height: AriaSpacing.md),

        // Accurate manual Android 13+ sideloaded Restricted Notification Access guide
        AppCard(
          leading: Icon(
            Icons.notifications_active_outlined,
            color: colors.primary,
          ),
          title: 'Notification Access (Optional Music Sync)',
          subtitle: companionState.hasNotificationAccess
              ? 'Enabled — media playback info can sync to ARIA-Orbit.'
              : 'Needed only to display currently playing music on an ARIA-Orbit OLED screen.',
          trailing: AppStatusBadge(
            label: companionState.hasNotificationAccess
                ? 'Enabled'
                : 'Optional',
            type: companionState.hasNotificationAccess
                ? StatusType.success
                : StatusType.standby,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sideloaded APK on Android 13+:',
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: AriaSpacing.xs),
              const _BulletLine(
                '1. Tap "Open App Info" below, then tap the ⋮ menu (top-right).',
              ),
              const _BulletLine(
                '2. Select "Allow restricted settings" and confirm.',
              ),
              const _BulletLine(
                '3. Return here, tap "Notification Access", and toggle ARIA on.',
              ),
              const SizedBox(height: AriaSpacing.md),
              Wrap(
                spacing: AriaSpacing.sm,
                runSpacing: AriaSpacing.sm,
                children: [
                  AppButton(
                    label: 'Open App Info',
                    icon: Icons.info_outline_rounded,
                    variant: AppButtonVariant.secondary,
                    compact: true,
                    onPressed: companionCtrl.openAppInfoSettings,
                  ),
                  AppButton(
                    label: 'Notification Access',
                    icon: Icons.notifications_outlined,
                    variant: AppButtonVariant.tonal,
                    compact: true,
                    onPressed: companionCtrl.openNotificationAccessSettings,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AriaSpacing.lg),

        AppButton(
          label: 'Skip / Set Up Later',
          variant: AppButtonVariant.ghost,
          width: double.infinity,
          onPressed: onSkipOptional,
        ),
      ],
    );
  }
}

/// Step 7: Meet ARIA readiness celebration with starter actions and accurate
/// `Settings → AI Models` navigation.
class ReadyToStartSetupStep extends ConsumerWidget {
  final VoidCallback onFinish;
  final ValueChanged<String>? onStartAction;

  const ReadyToStartSetupStep({
    super.key,
    required this.onFinish,
    this.onStartAction,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final setup = ref.watch(onboardingSetupProvider);
    final modelState = ref.watch(modelManagerProvider);
    final voicePacks = ref.watch(voicePackManagerProvider);
    final companionState = ref.watch(companionControllerProvider);

    final modelReady =
        modelState.isAnyModelLoaded || modelState.selectedModel.isDownloaded;
    final sttInstalled = voicePacks.sttPacks.any((p) => p.isInstalled);

    final coreState = modelState.isLoading || modelState.isDownloading
        ? AriaCoreVisualState.modelLoading
        : modelState.readinessStatus == ModelReadinessStatus.loadFailed
        ? AriaCoreVisualState.error
        : AriaCoreVisualState.idle;
    final coreStatusLabel = modelState.isAnyModelLoaded
        ? 'Meet ARIA • Fully Awake'
        : modelState.isDownloading
        ? 'Downloading ${modelState.downloadState.formattedProgressPercentage}'
        : 'Meet ARIA • Ready on Device';

    void launchStarter(String route) {
      if (onStartAction != null) {
        onStartAction!(route);
      } else {
        onFinish();
        GoRouter.maybeOf(context)?.go(route);
      }
    }

    return ListView(
      padding: EdgeInsets.symmetric(
        horizontal: AriaLayout.horizontalGutter(context),
        vertical: AriaSpacing.md,
      ),
      children: [
        _OnboardingCoreStage(
          stepNumber: 7,
          state: coreState,
          statusLabel: coreStatusLabel,
          statusType: modelReady ? StatusType.success : StatusType.localAI,
          size: 140,
          progress: modelState.isDownloading
              ? modelState.downloadProgress.clamp(0.0, 1.0)
              : null,
          celebration: true,
        ),
        const SizedBox(height: AriaSpacing.lg),
        Text(
          'You\'re Ready to Start',
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AriaSpacing.xs),
        Text(
          'Meet ARIA — here is your real device readiness summary. Anything marked "Later" can be finished anytime in Settings → AI Models.',
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AriaSpacing.lg),

        _CheckRowCard(
          icon: Icons.memory_rounded,
          title: 'On-Device AI Model',
          subtitle: modelState.isAnyModelLoaded
              ? '${modelState.selectedModel.name} is loaded and ready.'
              : modelReady
              ? '${modelState.selectedModel.name} is installed on disk.'
              : modelState.isDownloading
              ? 'Downloading in background (${modelState.downloadState.formattedProgressPercentage}).'
              : 'Not downloaded yet — open Settings → AI Models anytime.',
          badgeLabel: modelState.isAnyModelLoaded
              ? 'Ready'
              : modelReady
              ? 'Installed'
              : modelState.isDownloading
              ? 'Downloading'
              : 'Later',
          badgeType: modelReady
              ? StatusType.success
              : modelState.isDownloading
              ? StatusType.info
              : StatusType.standby,
          onTap: () => GoRouter.maybeOf(
            context,
          )?.push(AppConstants.routeModelManager),
        ),
        if (!modelReady && !modelState.isDownloading) ...[
          const SizedBox(height: AriaSpacing.xs),
          Align(
            alignment: Alignment.centerRight,
            child: AppButton(
              label: 'Open AI Models',
              icon: Icons.memory_rounded,
              variant: AppButtonVariant.tonal,
              compact: true,
              onPressed: () => GoRouter.maybeOf(
                context,
              )?.push(AppConstants.routeModelManager),
            ),
          ),
        ],
        const SizedBox(height: AriaSpacing.sm),

        _CheckRowCard(
          icon: Icons.translate_rounded,
          title: 'Language & Offline Voice',
          subtitle:
              'Primary: ${_languageLabel(setup.selectedLanguage)} • '
              '${sttInstalled ? 'Offline Whisper STT installed' : 'Typing ready (install STT pack anytime)'}',
          badgeLabel: sttInstalled ? 'Voice Ready' : 'Text Ready',
          badgeType: sttInstalled ? StatusType.success : StatusType.localAI,
        ),
        const SizedBox(height: AriaSpacing.sm),

        _CheckRowCard(
          icon: Icons.bluetooth_connected_rounded,
          title: 'Optional Hardware Companion',
          subtitle: companionState.isConnected
              ? 'Connected to ${companionState.connectedDeviceName ?? 'ARIA-Orbit'}.'
              : setup.skippedOptionalFeatures
              ? 'Skipped for now — available anytime in Settings.'
              : 'Ready to pair whenever you have an ARIA-Orbit device.',
          badgeLabel: companionState.isConnected ? 'Connected' : 'Optional',
          badgeType: companionState.isConnected
              ? StatusType.success
              : StatusType.standby,
        ),
        const SizedBox(height: AriaSpacing.lg),

        // Quick Starter Actions
        Text(
          'Jump Straight Into ARIA',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AriaSpacing.sm),
        LayoutBuilder(
          builder: (context, constraints) {
            final useTwoCols = constraints.maxWidth >= 340;
            final actions = [
              _StarterActionData(
                icon: Icons.auto_awesome_rounded,
                title: 'Talk to ARIA',
                subtitle: 'Warm Companion',
                onTap: () => launchStarter(AppConstants.routeCompanion),
              ),
              _StarterActionData(
                icon: Icons.graphic_eq_rounded,
                title: 'Try Voice',
                subtitle: 'Voice Studio',
                onTap: () => launchStarter(AppConstants.routeVoiceStudio),
              ),
              _StarterActionData(
                icon: Icons.forum_rounded,
                title: 'Ask a Question',
                subtitle: 'AI Chat & Docs',
                onTap: () => launchStarter(AppConstants.routeChat),
              ),
              _StarterActionData(
                icon: Icons.tune_rounded,
                title: 'Explore Settings',
                subtitle: 'Themes & Models',
                onTap: () => launchStarter(AppConstants.routeSettings),
              ),
            ];

            if (!useTwoCols) {
              return Column(
                children: [
                  for (final action in actions) ...[
                    _StarterActionTile(data: action),
                    const SizedBox(height: AriaSpacing.sm),
                  ],
                ],
              );
            }

            final itemWidth = (constraints.maxWidth - AriaSpacing.sm) / 2;
            return Wrap(
              spacing: AriaSpacing.sm,
              runSpacing: AriaSpacing.sm,
              children: actions
                  .map(
                    (action) => SizedBox(
                      width: itemWidth,
                      child: _StarterActionTile(data: action),
                    ),
                  )
                  .toList(),
            );
          },
        ),
        const SizedBox(height: AriaSpacing.lg),

        AppButton(
          label: 'Open ARIA',
          icon: Icons.auto_awesome_rounded,
          width: double.infinity,
          onPressed: onFinish,
        ),
        const SizedBox(height: AriaSpacing.sm),
        AppButton(
          label: 'Read Built-In Setup & Help Guide',
          icon: Icons.help_outline_rounded,
          variant: AppButtonVariant.ghost,
          width: double.infinity,
          onPressed: () =>
              GoRouter.maybeOf(context)?.push(AppConstants.routeHelp),
        ),
      ],
    );
  }

  String _languageLabel(String code) {
    return switch (code) {
      'ta' => 'Tamil (தமிழ்)',
      'hi' => 'Hindi (हिन्दी)',
      'auto' => 'Tanglish',
      _ => 'English (US)',
    };
  }
}

class _ThemeSwatchPill extends StatelessWidget {
  final AriaThemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  const _ThemeSwatchPill({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);

    return Semantics(
      button: true,
      selected: selected,
      label: '${preset.displayName} theme',
      child: AriaTactileScale(
        child: Material(
          color: selected
              ? colors.primaryContainer.withValues(alpha: 0.7)
              : colors.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AriaRadius.md),
            side: BorderSide(
              color: selected ? colors.primary : tokens.subtleBorder,
              width: selected ? 1.5 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AriaSpacing.minTouchTarget,
                minWidth: AriaSpacing.minTouchTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AriaSpacing.md,
                  vertical: AriaSpacing.sm,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _MiniSwatchDots(preset: preset),
                    const SizedBox(width: AriaSpacing.sm),
                    Flexible(
                      child: Text(
                        preset.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: selected
                              ? colors.onPrimaryContainer
                              : colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniSwatchDots extends StatelessWidget {
  final AriaThemePreset preset;

  const _MiniSwatchDots({required this.preset});

  @override
  Widget build(BuildContext context) {
    final borderColor = AriaThemeTokens.of(context).luminousBorder;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _dot(preset.previewBackground, borderColor),
        const SizedBox(width: 2),
        _dot(preset.previewPrimary, borderColor),
        const SizedBox(width: 2),
        _dot(preset.previewSecondary, borderColor),
      ],
    );
  }

  Widget _dot(Color color, Color borderColor) {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: borderColor, width: 0.75),
      ),
    );
  }
}

class _StarterActionData {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _StarterActionData({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
}

class _StarterActionTile extends StatelessWidget {
  final _StarterActionData data;

  const _StarterActionTile({required this.data});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);

    return AriaTactileScale(
      child: Material(
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AriaRadius.md),
          side: BorderSide(color: tokens.subtleBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: data.onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AriaSpacing.md,
                vertical: AriaSpacing.sm,
              ),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(AriaRadius.sm),
                    ),
                    child: Icon(
                      data.icon,
                      size: 18,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: AriaSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          data.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          data.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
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
    );
  }
}

class _LanguageChoice {
  final String code;
  final String title;
  final String settingsLanguage;
  final String nativeSubtitle;
  final SttLanguage sttLanguage;

  const _LanguageChoice({
    required this.code,
    required this.title,
    required this.settingsLanguage,
    required this.nativeSubtitle,
    required this.sttLanguage,
  });
}

class _CheckRowCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String badgeLabel;
  final StatusType badgeType;
  final VoidCallback? onTap;

  const _CheckRowCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.badgeLabel,
    required this.badgeType,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AriaSpacing.md),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: colors.primaryContainer.withAlpha(150),
          borderRadius: BorderRadius.circular(AriaRadius.md),
        ),
        child: Icon(icon, size: 20, color: colors.onPrimaryContainer),
      ),
      title: title,
      subtitle: subtitle,
      trailing: AppStatusBadge(label: badgeLabel, type: badgeType),
    );
  }
}

class _BulletLine extends StatelessWidget {
  final String text;

  const _BulletLine(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AriaSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '• ',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.primary,
            ),
          ),
          Expanded(
            child: Text(
              text,
              textHeightBehavior: AriaTypography.multilingualHeightBehavior,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
