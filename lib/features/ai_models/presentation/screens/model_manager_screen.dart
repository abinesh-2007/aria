import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/aria_core/aria_core.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../core/voice/voice_pack_manager_controller.dart';
import '../../../../shared/widgets/app_voice_settings_sheet.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../domain/download_state.dart';
import '../../domain/model_metadata.dart';
import '../controllers/model_manager_controller.dart';

bool get _isFlutterTest =>
    !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

enum _ModelManagerViewMode { basic, advanced }

/// AI Model & Voice Pack Management Screen aligned with all 4 ARIA Living
/// Intelligence themes and connected to real Android LiteRT-LM runtime and
/// offline speech pack managers.
class ModelManagerScreen extends ConsumerStatefulWidget {
  const ModelManagerScreen({super.key});

  @override
  ConsumerState<ModelManagerScreen> createState() => _ModelManagerScreenState();
}

class _ModelManagerScreenState extends ConsumerState<ModelManagerScreen> {
  _ModelManagerViewMode _viewMode = _ModelManagerViewMode.basic;

  Future<void> _showImportSheet(BuildContext context) async {
    final pathController = TextEditingController();
    try {
      await showAppBottomSheet<void>(
        context: context,
        builder: (ctx) => AppBottomSheet(
          title: 'Import Model File',
          subtitle: 'Copy a local .litertlm file into ARIA private storage',
          icon: Icons.file_upload_outlined,
          footer: AppButton(
            label: 'Import Model',
            icon: Icons.file_download_done_rounded,
            width: double.infinity,
            onPressed: () {
              final path = pathController.text.trim();
              if (path.isNotEmpty) {
                Navigator.of(ctx).pop();
                ref.read(modelManagerProvider.notifier).importModelFile(path);
              }
            },
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AppTooltipHelpTile(
                title: 'Manual .litertlm import',
                body:
                    'Enter the absolute path of a downloaded LiteRT-LM model file '
                    '(for example in /sdcard/Download/). ARIA validates the file '
                    'after copying it into private app storage.',
                tone: HelpTileTone.info,
              ),
              const SizedBox(height: AriaSpacing.lg),
              AppTextField(
                controller: pathController,
                labelText: 'Absolute File Path',
                hintText: '/sdcard/Download/gemma-4-E2B-it.litertlm',
                prefixIcon: const Icon(Icons.folder_open_rounded),
                textInputAction: TextInputAction.done,
                onSubmitted: (val) {
                  final path = val.trim();
                  if (path.isNotEmpty) {
                    Navigator.of(ctx).pop();
                    ref
                        .read(modelManagerProvider.notifier)
                        .importModelFile(path);
                  }
                },
              ),
            ],
          ),
        ),
      );
    } finally {
      pathController.dispose();
    }
  }

  Future<void> _confirmDeleteModel(
    BuildContext context,
    ModelMetadata model,
  ) async {
    final confirmed = await AppConfirmDialog.show(
      context: context,
      title: 'Delete ${model.name}?',
      content:
          'This removes ${model.name} (${model.formattedSize}) from on-device '
          'storage. You can download it again later on Wi-Fi.',
      confirmLabel: 'Delete',
      isDestructive: true,
    );
    if (confirmed == true && mounted) {
      await ref.read(modelManagerProvider.notifier).deleteModel(model.id);
    }
  }

  Future<void> _confirmCancelDownload(BuildContext context) async {
    final confirmed = await AppConfirmDialog.show(
      context: context,
      title: 'Cancel Download?',
      content:
          'This stops the background download and removes temporary partial '
          'download files.',
      confirmLabel: 'Cancel Download',
      isDestructive: true,
    );
    if (confirmed == true && mounted) {
      await ref.read(modelManagerProvider.notifier).cancelDownload();
    }
  }

  DownloadVisualState _mapDownloadVisualState(ModelDownloadState dl) {
    return switch (dl.status) {
      DownloadStatus.downloading ||
      DownloadStatus.queued ||
      DownloadStatus.retrying => DownloadVisualState.downloading,
      DownloadStatus.paused ||
      DownloadStatus.waitingForNetwork => DownloadVisualState.paused,
      DownloadStatus.validating => DownloadVisualState.verifying,
      DownloadStatus.completed => DownloadVisualState.completed,
      DownloadStatus.failed => DownloadVisualState.failed,
      DownloadStatus.notStarted ||
      DownloadStatus.cancelled => DownloadVisualState.idle,
    };
  }

  AriaCoreVisualState _resolveCoreVisualState(ModelManagerState state) {
    if (state.isLoading ||
        state.isDownloading ||
        state.downloadState.status == DownloadStatus.validating) {
      return AriaCoreVisualState.modelLoading;
    }
    if (state.lastLoadFailed || state.downloadState.isFailed) {
      return AriaCoreVisualState.error;
    }
    return AriaCoreVisualState.idle;
  }

  String _friendlyReadinessLabel(ModelManagerState state) {
    final model = state.selectedModel;
    final dl = state.downloadState;
    if (dl.status == DownloadStatus.validating) return 'Verifying';
    if (dl.status == DownloadStatus.waitingForNetwork ||
        dl.status == DownloadStatus.queued) {
      return 'Waiting';
    }
    if (dl.status == DownloadStatus.downloading ||
        dl.status == DownloadStatus.retrying) {
      return 'Downloading';
    }
    if (dl.isFailed) return 'Error';
    if (model.isLoaded) return 'Ready offline';
    if (state.isLoading) return 'Loading...';
    if (state.lastLoadFailed) return 'Load issue';
    if (state.lastPolicyUnloadReason != null &&
        state.lastPolicyUnloadReason!.isNotEmpty) {
      return 'Paused for RAM';
    }
    if (model.isDownloaded) return 'Installed';
    return 'Not installed';
  }

  StatusType _readinessStatusType(ModelManagerState state) {
    final model = state.selectedModel;
    final dl = state.downloadState;
    if (dl.status == DownloadStatus.validating) return StatusType.localAI;
    if (dl.status == DownloadStatus.waitingForNetwork ||
        dl.status == DownloadStatus.queued) {
      return StatusType.warning;
    }
    if (dl.status == DownloadStatus.downloading ||
        dl.status == DownloadStatus.retrying) {
      return StatusType.info;
    }
    if (dl.isFailed || state.lastLoadFailed) return StatusType.error;
    if (model.isLoaded) return StatusType.success;
    if (state.isLoading) return StatusType.info;
    if (state.lastPolicyUnloadReason != null &&
        state.lastPolicyUnloadReason!.isNotEmpty) {
      return StatusType.warning;
    }
    if (model.isDownloaded) return StatusType.localAI;
    return StatusType.offline;
  }

  String _downloadStageDetail(ModelDownloadState dl) {
    return switch (dl.status) {
      DownloadStatus.queued => 'Waiting in download queue...',
      DownloadStatus.waitingForNetwork =>
        'Waiting for Wi-Fi connection (progress preserved)',
      DownloadStatus.retrying =>
        'Reconnecting automatically • ${dl.formattedProgressPercentage}',
      DownloadStatus.validating =>
        'Verifying atomic staging & file checksum...',
      DownloadStatus.paused =>
        'Paused at ${dl.formattedProgressPercentage} • Tap Resume anytime',
      DownloadStatus.completed => 'Download verified & stored safely on device',
      DownloadStatus.failed =>
        dl.lastError ?? 'Interrupted — progress preserved when supported',
      DownloadStatus.downloading => '${dl.formattedSpeed} • ${dl.formattedEta}',
      DownloadStatus.notStarted || DownloadStatus.cancelled => '',
    };
  }

  String _formatBytesCompact(int bytes) {
    if (bytes <= 0) return '0 MB';
    final gb = bytes / (1024 * 1024 * 1024);
    if (gb >= 1.0) return '${gb.toStringAsFixed(1)} GB';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(0)} MB';
  }

  bool _isLowStorageForModel(ModelManagerState state, ModelMetadata model) {
    if (model.isDownloaded || state.availableStorageBytes <= 0) return false;
    // Require ~300 MB safety headroom above model size for atomic staging.
    return state.availableStorageBytes < (model.sizeBytes + 300 * 1024 * 1024);
  }

  String _classifyRecoveryGuidance(ModelManagerState state) {
    final dlErr = (state.downloadState.lastError ?? '').toLowerCase();
    final msg = state.statusMessage.toLowerCase();
    final combined = '$dlErr $msg';

    if (combined.contains('space') ||
        combined.contains('storage') ||
        combined.contains('enospc') ||
        _isLowStorageForModel(state, state.selectedModel)) {
      return 'Not enough free storage for this AI model. Free up at least '
          '${state.selectedModel.formattedSize} (plus 300 MB headroom), then retry.';
    }
    if (combined.contains('checksum') ||
        combined.contains('corrupt') ||
        combined.contains('invalid') ||
        combined.contains('hash')) {
      return 'The downloaded model file appears incomplete or damaged. '
          'Use Repair / Re-download to replace it safely.';
    }
    if (combined.contains('not found') || combined.contains('missing')) {
      return 'The model file is missing from device storage. Refresh storage '
          'or download the model again.';
    }
    if (state.downloadState.isFailed ||
        state.downloadState.isWaitingForNetwork) {
      return state.downloadState.isWaitingForNetwork
          ? 'Download is waiting for Wi-Fi. Connect to Wi-Fi or turn off the '
                'Wi-Fi-only preference below to continue.'
          : 'The download was interrupted. Your progress is preserved when '
                'supported — tap Resume / Retry to continue.';
    }
    if (state.lastLoadFailed) {
      return 'The on-device AI engine could not load this model into memory. '
          'Close heavy background apps or try reloading on CPU mode.';
    }
    if (state.lastPolicyUnloadReason != null &&
        state.lastPolicyUnloadReason!.isNotEmpty) {
      return 'ARIA paused the AI brain to protect device memory or temperature. '
          'Tap Load when you are ready to resume.';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final state = ref.watch(modelManagerProvider);
    final voicePackState = ref.watch(voicePackManagerProvider);
    final coreQuality = ref.watch(ariaCoreQualityProvider);
    final selectedModel = state.selectedModel;
    final isAdvanced = _viewMode == _ModelManagerViewMode.advanced;

    final coreState = _resolveCoreVisualState(state);
    final coreProgress = state.isDownloading
        ? state.downloadProgress.clamp(0.0, 1.0)
        : null;

    final recoveryGuidance = _classifyRecoveryGuidance(state);
    final showRecoveryBanner =
        recoveryGuidance.isNotEmpty &&
        (state.lastLoadFailed ||
            state.downloadState.isFailed ||
            state.downloadState.isWaitingForNetwork ||
            (state.lastPolicyUnloadReason != null &&
                state.lastPolicyUnloadReason!.isNotEmpty) ||
            _isLowStorageForModel(state, selectedModel));

    final showStatusNotice =
        state.statusMessage.trim().isNotEmpty &&
        state.statusMessage != 'Model system initialized.';

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Model Manager'),
        actions: [
          AppIconButton(
            tooltip: 'Refresh storage & model files',
            icon: Icons.refresh_rounded,
            onPressed: () {
              ref.read(modelManagerProvider.notifier).checkLocalModelFiles();
              ref.read(voicePackManagerProvider.notifier).refreshAll();
            },
          ),
          if (isAdvanced)
            AppIconButton(
              tooltip: 'Import Custom Model',
              icon: Icons.file_upload_outlined,
              onPressed: () => _showImportSheet(context),
            ),
        ],
      ),
      body: AriaSafeContent(
        child: ListView(
          padding: const EdgeInsets.only(
            top: AriaSpacing.sm,
            bottom: AriaSpacing.xxxl,
          ),
          children: [
            // Basic / Advanced Segmented Toggle
            Semantics(
              label: 'Model manager detail level',
              child: AriaTactileScale(
                pressedScale: 0.985,
                child: SegmentedButton<_ModelManagerViewMode>(
                  segments: const [
                    ButtonSegment(
                      value: _ModelManagerViewMode.basic,
                      label: Text('Basic'),
                      icon: Icon(Icons.auto_awesome_rounded, size: 18),
                    ),
                    ButtonSegment(
                      value: _ModelManagerViewMode.advanced,
                      label: Text('Advanced'),
                      icon: Icon(Icons.tune_rounded, size: 18),
                    ),
                  ],
                  selected: {_viewMode},
                  onSelectionChanged: (selection) {
                    if (selection.isNotEmpty) {
                      setState(() => _viewMode = selection.first);
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: AriaSpacing.md),

            // Live status strip (semantic Living Intelligence styling)
            if (showStatusNotice) ...[
              _StatusNoticeBar(
                message: state.statusMessage,
                isError:
                    state.lastLoadFailed ||
                    state.downloadState.isFailed ||
                    state.statusMessage.toLowerCase().contains('failed') ||
                    state.statusMessage.toLowerCase().contains('invalid'),
                isSuccess: selectedModel.isLoaded && !state.lastLoadFailed,
                isBusy: state.isLoading || state.isDownloading,
              ),
              const SizedBox(height: AriaSpacing.md),
            ],

            // Recovery Guidance Card (interrupted download, low storage, corrupt file, load failure)
            if (showRecoveryBanner) ...[
              AppTooltipHelpTile(
                title: state.lastLoadFailed
                    ? 'Engine load recovery'
                    : state.downloadState.isFailed
                    ? 'Download interrupted'
                    : _isLowStorageForModel(state, selectedModel)
                    ? 'Low device storage'
                    : 'Attention needed',
                body: recoveryGuidance,
                tone: HelpTileTone.warning,
                actionLabel: state.downloadState.isFailed
                    ? 'Retry Download'
                    : state.lastLoadFailed && selectedModel.isDownloaded
                    ? 'Repair / Verify Files'
                    : null,
                onAction: state.downloadState.isFailed
                    ? () => ref
                          .read(modelManagerProvider.notifier)
                          .resumeDownload()
                    : state.lastLoadFailed && selectedModel.isDownloaded
                    ? () => ref
                          .read(modelManagerProvider.notifier)
                          .checkLocalModelFiles()
                    : null,
              ),
              const SizedBox(height: AriaSpacing.md),
            ],

            // Section 1: AI Brain — Hero Status Card with live 3D AriaCore (56dp)
            _SectionHeading(
              title: 'AI Brain',
              subtitle: 'Private on-device language & vision intelligence',
              trailing: AppStatusBadge(
                label: _friendlyReadinessLabel(state),
                type: _readinessStatusType(state),
              ),
            ),
            _AiBrainHeroCard(
              state: state,
              selectedModel: selectedModel,
              coreState: coreState,
              coreQuality: _isFlutterTest
                  ? AriaCoreQuality.staticFallback
                  : coreQuality,
              coreProgress: coreProgress,
              isAdvanced: isAdvanced,
              statusLabel: _friendlyReadinessLabel(state),
              statusType: _readinessStatusType(state),
              onDownload: () => ref
                  .read(modelManagerProvider.notifier)
                  .startDownload(selectedModel.id),
              onLoadCpu: () => ref
                  .read(modelManagerProvider.notifier)
                  .loadModel(selectedModel.id, backend: 'CPU'),
              onLoadGpu: () => ref
                  .read(modelManagerProvider.notifier)
                  .loadModel(selectedModel.id, backend: 'GPU'),
              onUnload: () =>
                  ref.read(modelManagerProvider.notifier).unloadModel(),
            ),
            const SizedBox(height: AriaSpacing.md),

            // Active RAM Loading / Initialization Progress Indicator
            if (state.isLoading) ...[
              AppCard(
                variant: AppCardVariant.tonal,
                title: 'Preparing ${selectedModel.name}',
                subtitle: state.statusMessage,
                leading: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: colors.primary,
                    backgroundColor: colors.primary.withValues(alpha: 0.18),
                  ),
                ),
                trailing: const AppStatusBadge(
                  label: 'Loading',
                  type: StatusType.info,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AriaRadius.pill),
                  child: LinearProgressIndicator(
                    minHeight: 7,
                    color: colors.primary,
                    backgroundColor: colors.surfaceContainerHighest,
                  ),
                ),
              ),
              const SizedBox(height: AriaSpacing.md),
            ],

            // Persistent Background Download Progress Card (Waiting / Downloading / Verifying / Ready / Error)
            if (state.downloadState.status != DownloadStatus.notStarted) ...[
              AppDownloadProgressCard(
                title: 'Downloading ${selectedModel.name}',
                subtitle:
                    '${state.downloadState.formattedDownloadedSize} of '
                    '${state.downloadState.formattedTotalSize} '
                    '(${state.downloadState.formattedProgressPercentage})',
                progress:
                    state.downloadState.status == DownloadStatus.validating ||
                        state.downloadState.status == DownloadStatus.queued
                    ? null
                    : state.downloadState.progress,
                progressDetail: _downloadStageDetail(state.downloadState),
                state: _mapDownloadVisualState(state.downloadState),
                errorMessage: state.downloadState.lastError,
                onPauseOrResume:
                    state.downloadState.status == DownloadStatus.downloading
                    ? () => ref
                          .read(modelManagerProvider.notifier)
                          .pauseDownload()
                    : (state.downloadState.isPaused ||
                          state.downloadState.isWaitingForNetwork)
                    ? () => ref
                          .read(modelManagerProvider.notifier)
                          .resumeDownload()
                    : null,
                primaryActionLabel: state.downloadState.isFailed
                    ? 'Retry'
                    : null,
                onPrimaryAction: state.downloadState.isFailed
                    ? () => ref
                          .read(modelManagerProvider.notifier)
                          .resumeDownload()
                    : null,
                onCancel: () => _confirmCancelDownload(context),
              ),
              const SizedBox(height: AriaSpacing.md),
            ],

            // Available On-Device AI Models Selector
            _SectionHeading(
              title: 'Available On-Device AI Models',
              trailing: isAdvanced
                  ? Text(
                      '${state.models.length} models',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    )
                  : null,
            ),
            RadioGroup<String>(
              groupValue: selectedModel.id,
              onChanged: (val) {
                if (val != null) {
                  ref.read(modelManagerProvider.notifier).selectModel(val);
                }
              },
              child: Column(
                children: state.models.map((model) {
                  final isSelected = model.id == selectedModel.id;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: AriaSpacing.md),
                    child: AppCard(
                      variant: isSelected
                          ? AppCardVariant.elevated
                          : AppCardVariant.outlined,
                      borderColor: isSelected ? colors.primary : null,
                      onTap: () => ref
                          .read(modelManagerProvider.notifier)
                          .selectModel(model.id),
                      leading: Radio<String>(value: model.id),
                      title: model.name,
                      subtitle: isAdvanced
                          ? '${model.formattedSize} • ${model.quantization} • ${model.fileName}'
                          : '${model.formattedSize} • ${model.isLoaded ? 'Active in memory' : model.isDownloaded ? 'Installed on device' : 'Available to download'}',
                      trailing: _buildModelRowTrailing(
                        context,
                        model: model,
                        isDownloading: state.isDownloading,
                        errorColor: tokens.error.color,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.only(top: AriaSpacing.xs),
                        child: Text(
                          model.description,
                          textHeightBehavior:
                              AriaTypography.multilingualHeightBehavior,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: AriaSpacing.sm),

            // Section 2: Speech Recognition (Offline Whisper STT Packs)
            _SpeechRecognitionSection(
              packState: voicePackState,
              formatBytes: _formatBytesCompact,
              onManagePacks: () =>
                  showVoiceSettingsSheet(context, modeName: 'Companion'),
            ),
            const SizedBox(height: AriaSpacing.lg),

            // Section 3: Voices (Offline TTS Packs & System Voices)
            _VoicesSection(
              packState: voicePackState,
              formatBytes: _formatBytesCompact,
              onManageVoices: () =>
                  showVoiceSettingsSheet(context, modeName: 'Companion'),
            ),
            const SizedBox(height: AriaSpacing.lg),

            // Section 4: On-Device Storage Allocation (CRITICAL exact title for tests)
            _StorageAndPreferencesSection(
              state: state,
              voicePackState: voicePackState,
              isAdvanced: isAdvanced,
              formatBytes: _formatBytesCompact,
              onToggleWifiOnly: (val) =>
                  ref.read(modelManagerProvider.notifier).setWifiOnly(val),
              onToggleAutoLoad: (val) => ref
                  .read(modelManagerProvider.notifier)
                  .setAutoLoadOnStartup(val),
            ),
            const SizedBox(height: AriaSpacing.lg),

            // Section 5: Repairs & Diagnostics
            _RepairsAndDiagnosticsSection(
              state: state,
              voicePackState: voicePackState,
              isAdvanced: isAdvanced,
              onImportPressed: () => _showImportSheet(context),
              onRefreshPressed: () {
                ref.read(modelManagerProvider.notifier).checkLocalModelFiles();
                ref.read(voicePackManagerProvider.notifier).refreshAll();
              },
              onManageVoicePacks: () =>
                  showVoiceSettingsSheet(context, modeName: 'Companion'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModelRowTrailing(
    BuildContext context, {
    required ModelMetadata model,
    required bool isDownloading,
    required Color errorColor,
  }) {
    if (model.isLoaded) {
      return const AppStatusBadge(
        label: 'Loaded',
        type: StatusType.success,
        showDot: false,
      );
    }
    if (model.isDownloaded) {
      return AppIconButton(
        icon: Icons.delete_outline_rounded,
        color: errorColor,
        tooltip: 'Delete ${model.name}',
        onPressed: () => _confirmDeleteModel(context, model),
      );
    }
    return AppIconButton(
      icon: Icons.cloud_download_outlined,
      tooltip: 'Download ${model.name}',
      onPressed: isDownloading
          ? null
          : () =>
                ref.read(modelManagerProvider.notifier).startDownload(model.id),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;

  const _SectionHeading({required this.title, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.only(
        left: AriaSpacing.xs,
        right: AriaSpacing.xs,
        bottom: AriaSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.primary,
                    letterSpacing: 0.25,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    textHeightBehavior:
                        AriaTypography.multilingualHeightBehavior,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AriaSpacing.sm),
            trailing!,
          ],
        ],
      ),
    );
  }
}

class _AiBrainHeroCard extends StatelessWidget {
  final ModelManagerState state;
  final ModelMetadata selectedModel;
  final AriaCoreVisualState coreState;
  final AriaCoreQuality coreQuality;
  final double? coreProgress;
  final bool isAdvanced;
  final String statusLabel;
  final StatusType statusType;
  final VoidCallback onDownload;
  final VoidCallback onLoadCpu;
  final VoidCallback onLoadGpu;
  final VoidCallback onUnload;

  const _AiBrainHeroCard({
    required this.state,
    required this.selectedModel,
    required this.coreState,
    required this.coreQuality,
    required this.coreProgress,
    required this.isAdvanced,
    required this.statusLabel,
    required this.statusType,
    required this.onDownload,
    required this.onLoadCpu,
    required this.onLoadGpu,
    required this.onUnload,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;

    final metadataChips = isAdvanced
        ? [
            'Format: ${selectedModel.quantization}',
            'RAM: ${selectedModel.requiredRamMb} MB',
            'Runtime: LiteRT-LM 0.19',
          ]
        : [
            '100% Offline',
            selectedModel.isDownloaded
                ? 'Stored on device'
                : 'Size: ${selectedModel.formattedSize}',
            if (selectedModel.isLoaded) 'Active in RAM',
          ];

    return AppCard(
      variant: AppCardVariant.hero,
      padding: const EdgeInsets.all(AriaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Live sculptural 3D ARIA Core reflecting real model state
              AriaCore(
                state: coreState,
                sizePreset: AriaCoreSizePreset.compactChat,
                size: 56,
                quality: coreQuality,
                progress: coreProgress,
                interactive: true,
                semanticLabel: 'ARIA AI Brain status: $statusLabel',
              ),
              const SizedBox(width: AriaSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      selectedModel.name,
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isAdvanced
                          ? 'v${selectedModel.version} • ${selectedModel.fileName} • ${selectedModel.formattedSize}'
                          : 'Private on-device AI brain • ${selectedModel.formattedSize}',
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AriaSpacing.md),

          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.xs,
            children: [
              for (final chip in metadataChips)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface.withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(AriaRadius.xs),
                    border: Border.all(color: tokens.luminousBorder, width: 1),
                  ),
                  child: Text(
                    chip,
                    textHeightBehavior:
                        AriaTypography.multilingualHeightBehavior,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AriaSpacing.lg),

          // Primary Model Action Controls
          if (!selectedModel.isDownloaded) ...[
            Text(
              'Download ${selectedModel.name} to chat offline without internet.',
              textHeightBehavior: AriaTypography.multilingualHeightBehavior,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AriaSpacing.md),
            AppButton(
              label: state.isDownloading
                  ? 'Downloading...'
                  : 'Download ${selectedModel.name}',
              icon: Icons.cloud_download_outlined,
              isLoading: state.isDownloading,
              width: double.infinity,
              onPressed: state.isDownloading ? null : onDownload,
            ),
          ] else if (selectedModel.isLoaded) ...[
            Text(
              'The AI brain is loaded in memory and ready for Companion, AI Chat, and Voice Studio.',
              textHeightBehavior: AriaTypography.multilingualHeightBehavior,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AriaSpacing.md),
            AppButton(
              label: 'Unload Model',
              variant: AppButtonVariant.outlined,
              icon: Icons.stop_circle_outlined,
              isLoading: state.isLoading,
              width: double.infinity,
              onPressed: state.isLoading ? null : onUnload,
            ),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    isAdvanced
                        ? 'Choose an execution backend for LiteRT-LM 0.19.'
                        : 'Model is stored on your device. Load it to start offline chat.',
                    textHeightBehavior:
                        AriaTypography.multilingualHeightBehavior,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                if (isAdvanced)
                  const AppInfoTooltipButton(
                    title: 'CPU vs GPU Backend',
                    explanation:
                        'CPU mode offers the widest compatibility and stability across '
                        'Android devices. GPU mode can accelerate token generation on '
                        'supported chipsets, though some devices may fall back to CPU '
                        'or use extra battery.',
                  ),
              ],
            ),
            const SizedBox(height: AriaSpacing.md),
            if (!isAdvanced)
              AppButton(
                label: state.isLoading ? 'Loading AI Brain...' : 'Load (CPU)',
                icon: Icons.play_arrow_rounded,
                isLoading: state.isLoading,
                width: double.infinity,
                onPressed: state.isLoading ? null : onLoadCpu,
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final stackButtons = constraints.maxWidth < 300;
                  if (stackButtons) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppButton(
                          label: 'Load (CPU)',
                          icon: Icons.play_arrow_rounded,
                          isLoading: state.isLoading,
                          onPressed: state.isLoading ? null : onLoadCpu,
                        ),
                        const SizedBox(height: AriaSpacing.sm),
                        AppButton(
                          label: 'Load (GPU)',
                          variant: AppButtonVariant.tonal,
                          icon: Icons.bolt_rounded,
                          onPressed: state.isLoading ? null : onLoadGpu,
                        ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(
                        child: AppButton(
                          label: 'Load (CPU)',
                          icon: Icons.play_arrow_rounded,
                          isLoading: state.isLoading,
                          onPressed: state.isLoading ? null : onLoadCpu,
                        ),
                      ),
                      const SizedBox(width: AriaSpacing.sm),
                      Expanded(
                        child: AppButton(
                          label: 'Load (GPU)',
                          variant: AppButtonVariant.tonal,
                          icon: Icons.bolt_rounded,
                          onPressed: state.isLoading ? null : onLoadGpu,
                        ),
                      ),
                    ],
                  );
                },
              ),
          ],
        ],
      ),
    );
  }
}

class _StatusNoticeBar extends StatelessWidget {
  final String message;
  final bool isError;
  final bool isSuccess;
  final bool isBusy;

  const _StatusNoticeBar({
    required this.message,
    required this.isError,
    required this.isSuccess,
    this.isBusy = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.ariaTokens;

    final (bg, fg, border, icon) = isError
        ? (
            tokens.error.container,
            tokens.error.onContainer,
            tokens.error.color.withValues(alpha: 0.36),
            Icons.error_outline_rounded,
          )
        : isSuccess
        ? (
            tokens.success.container,
            tokens.success.onContainer,
            tokens.success.color.withValues(alpha: 0.36),
            Icons.check_circle_outline_rounded,
          )
        : (
            tokens.info.container,
            tokens.info.onContainer,
            tokens.info.color.withValues(alpha: 0.32),
            Icons.info_outline_rounded,
          );

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AriaSpacing.md,
        vertical: AriaSpacing.sm + 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AriaRadius.md),
        border: Border.all(color: border, width: 1),
      ),
      child: Row(
        children: [
          if (isBusy)
            SizedBox(
              width: 17,
              height: 17,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: fg,
                backgroundColor: fg.withValues(alpha: 0.22),
              ),
            )
          else
            Icon(icon, color: fg, size: 19),
          const SizedBox(width: AriaSpacing.sm),
          Expanded(
            child: Text(
              message,
              textHeightBehavior: AriaTypography.multilingualHeightBehavior,
              style: theme.textTheme.bodySmall?.copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpeechRecognitionSection extends StatelessWidget {
  final VoicePackManagerState packState;
  final String Function(int) formatBytes;
  final VoidCallback onManagePacks;

  const _SpeechRecognitionSection({
    required this.packState,
    required this.formatBytes,
    required this.onManagePacks,
  });

  @override
  Widget build(BuildContext context) {
    final sttPacks = packState.sttPacks;
    final sttInstalled = sttPacks.where((p) => p.isInstalled).length;
    final sttBytes = sttPacks.fold<int>(
      0,
      (sum, p) => sum + p.installedSizeBytes,
    );

    return AppSettingsSection(
      title: 'Speech Recognition',
      subtitle: 'Offline Whisper models for English, Tamil, and Hindi voice',
      trailing: AppStatusBadge(
        label: sttInstalled > 0 ? '$sttInstalled Ready' : 'Setup Needed',
        type: sttInstalled > 0 ? StatusType.success : StatusType.warning,
        showDot: false,
      ),
      children: [
        if (sttPacks.isEmpty)
          AppSettingsRow(
            icon: Icons.hearing_rounded,
            title: 'Whisper Offline STT',
            subtitle: packState.isLoading
                ? 'Checking local Whisper speech packs...'
                : 'Tap to configure or download offline speech recognition.',
            onTap: onManagePacks,
          )
        else
          for (final pack in sttPacks)
            AppSettingsRow(
              icon: Icons.hearing_rounded,
              title: pack.name,
              subtitle: pack.isDownloading
                  ? (pack.statusMessage ??
                        'Downloading ${(pack.progress * 100).round()}%...')
                  : pack.isVerifying
                  ? 'Verifying checksum...'
                  : '${pack.languageDisplayName} • ${formatBytes(pack.isInstalled ? pack.installedSizeBytes : pack.downloadSizeBytes)}',
              trailing: AppStatusBadge(
                label: pack.isVerifying
                    ? 'Verifying'
                    : pack.isDownloading
                    ? '${(pack.progress * 100).round()}%'
                    : pack.errorMessage != null
                    ? 'Error'
                    : pack.isInstalled
                    ? 'Ready'
                    : 'Download',
                type: pack.isVerifying
                    ? StatusType.localAI
                    : pack.isDownloading
                    ? StatusType.info
                    : pack.errorMessage != null
                    ? StatusType.error
                    : pack.isInstalled
                    ? StatusType.success
                    : StatusType.offline,
                showDot: false,
              ),
              onTap: onManagePacks,
            ),
        AppSettingsRow(
          icon: Icons.tune_rounded,
          title: 'Manage Speech Recognition Packs',
          subtitle:
              'Installed: $sttInstalled • ${formatBytes(sttBytes)} stored offline',
          onTap: onManagePacks,
        ),
      ],
    );
  }
}

class _VoicesSection extends StatelessWidget {
  final VoicePackManagerState packState;
  final String Function(int) formatBytes;
  final VoidCallback onManageVoices;

  const _VoicesSection({
    required this.packState,
    required this.formatBytes,
    required this.onManageVoices,
  });

  @override
  Widget build(BuildContext context) {
    final ttsPacks = packState.ttsPacks;
    final ttsReady = ttsPacks
        .where((p) => p.isInstalled || p.isBuiltInOffline)
        .length;
    final ttsBytes = ttsPacks.fold<int>(
      0,
      (sum, p) => sum + p.installedSizeBytes,
    );

    return AppSettingsSection(
      title: 'Voices',
      subtitle: 'Offline speech synthesis voices & regional speakers',
      trailing: AppStatusBadge(
        label: ttsReady > 0 ? '$ttsReady Ready' : 'Built-in',
        type: ttsReady > 0 ? StatusType.success : StatusType.localAI,
        showDot: false,
      ),
      children: [
        AppSettingsRow(
          icon: Icons.record_voice_over_rounded,
          title: 'Offline Voices & Speakers',
          subtitle:
              'Voices ready: $ttsReady • Indic & Android offline TTS • ${formatBytes(ttsBytes)} packs',
          trailing: const AppStatusBadge(
            label: 'Configure',
            type: StatusType.localAI,
            showDot: false,
          ),
          onTap: onManageVoices,
        ),
      ],
    );
  }
}

class _StorageAndPreferencesSection extends StatelessWidget {
  final ModelManagerState state;
  final VoicePackManagerState voicePackState;
  final bool isAdvanced;
  final String Function(int) formatBytes;
  final ValueChanged<bool> onToggleWifiOnly;
  final ValueChanged<bool> onToggleAutoLoad;

  const _StorageAndPreferencesSection({
    required this.state,
    required this.voicePackState,
    required this.isAdvanced,
    required this.formatBytes,
    required this.onToggleWifiOnly,
    required this.onToggleAutoLoad,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final totalVoiceBytes = voicePackState.packs.values.fold<int>(
      0,
      (sum, p) => sum + p.installedSizeBytes,
    );
    final totalAriaBytes = state.modelsStorageBytes + totalVoiceBytes;
    final freeGb = (state.availableStorageBytes / (1024 * 1024 * 1024))
        .toStringAsFixed(1);
    final totalGb = (state.totalStorageBytes / (1024 * 1024 * 1024))
        .toStringAsFixed(1);
    final usageRatio = state.totalStorageBytes > 0
        ? ((state.totalStorageBytes - state.availableStorageBytes) /
                  state.totalStorageBytes)
              .clamp(0.0, 1.0)
        : 0.0;

    return AppSettingsSection(
      title: 'On-Device Storage Allocation',
      subtitle: 'Storage usage & download preferences',
      children: [
        Padding(
          padding: const EdgeInsets.all(AriaSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.storage_rounded, color: colors.primary, size: 20),
                  const SizedBox(width: AriaSpacing.sm),
                  Expanded(
                    child: Text(
                      'ARIA Offline Storage: ${formatBytes(totalAriaBytes)}',
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  const SizedBox(width: AriaSpacing.xs),
                  Text(
                    '$freeGb GB free',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AriaSpacing.sm),
              ClipRRect(
                borderRadius: BorderRadius.circular(AriaRadius.pill),
                child: LinearProgressIndicator(
                  value: usageRatio,
                  minHeight: 8,
                  backgroundColor: colors.surfaceContainerHighest,
                  color: colors.primary,
                ),
              ),
              const SizedBox(height: AriaSpacing.xs + 2),
              Text(
                'AI Models: ${formatBytes(state.modelsStorageBytes)} • '
                'Voice Packs: ${formatBytes(totalVoiceBytes)} • '
                'Device Total: $totalGb GB',
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        AppToggleRow(
          icon: Icons.wifi_rounded,
          title: 'Download models using Wi-Fi only',
          subtitle:
              'Wait for Wi-Fi before downloading large (~2.4 GB) AI model files',
          value: state.downloadState.wifiOnly,
          onChanged: onToggleWifiOnly,
        ),
        AppToggleRow(
          icon: Icons.bolt_rounded,
          title: 'Auto-load AI brain on startup',
          subtitle:
              'Automatically prepare your installed model when opening ARIA',
          value: state.autoLoadOnStartup,
          onChanged: onToggleAutoLoad,
        ),
      ],
    );
  }
}

class _RepairsAndDiagnosticsSection extends StatelessWidget {
  final ModelManagerState state;
  final VoicePackManagerState voicePackState;
  final bool isAdvanced;
  final VoidCallback onImportPressed;
  final VoidCallback onRefreshPressed;
  final VoidCallback onManageVoicePacks;

  const _RepairsAndDiagnosticsSection({
    required this.state,
    required this.voicePackState,
    required this.isAdvanced,
    required this.onImportPressed,
    required this.onRefreshPressed,
    required this.onManageVoicePacks,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final selected = state.selectedModel;
    final verifiedPacks = voicePackState.packs.values
        .where((p) => p.integrityVerified == true)
        .length;

    return AppSettingsSection(
      title: 'Repairs & Diagnostics',
      subtitle: isAdvanced
          ? 'Exact files, engine metadata, atomic integrity, and local import'
          : 'Verify local files, repair downloads, and check offline readiness',
      children: [
        if (isAdvanced)
          Padding(
            padding: const EdgeInsets.all(AriaSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _DiagLine(
                  label: 'Inference Engine',
                  value: 'LiteRT-LM 0.19',
                ),
                _DiagLine(label: 'Selected File', value: selected.fileName),
                _DiagLine(label: 'Quantization', value: selected.quantization),
                _DiagLine(
                  label: 'Estimated RAM',
                  value: '${selected.requiredRamMb} MB',
                ),
                _DiagLine(
                  label: 'Verified Speech Packs',
                  value: '$verifiedPacks / ${voicePackState.packs.length}',
                ),
                _DiagLine(
                  label: 'Models Directory',
                  value: state.modelsDirPath.isEmpty
                      ? 'Pending...'
                      : state.modelsDirPath,
                  monospace: true,
                ),
                if (state.lastPolicyUnloadReason != null)
                  _DiagLine(
                    label: 'Last Policy Event',
                    value: state.lastPolicyUnloadReason!,
                  ),
              ],
            ),
          ),
        AppSettingsRow(
          icon: Icons.verified_outlined,
          title: 'Re-scan & verify local files',
          subtitle:
              'Check model integrity, speech packs, and refresh free storage',
          iconColor: colors.secondary,
          onTap: onRefreshPressed,
        ),
        if (isAdvanced)
          AppSettingsRow(
            icon: Icons.file_upload_outlined,
            title: 'Import local .litertlm file',
            subtitle: 'Copy a pre-downloaded model from device storage',
            onTap: onImportPressed,
          ),
        AppSettingsRow(
          icon: Icons.shield_outlined,
          title: 'Atomic downloads & checksum protection',
          subtitle:
              'Downloads stage safely as partial files and verify before replacing active models.',
          showChevron: false,
          onTap: onManageVoicePacks,
        ),
      ],
    );
  }
}

class _DiagLine extends StatelessWidget {
  final String label;
  final String value;
  final bool monospace;

  const _DiagLine({
    required this.label,
    required this.value,
    this.monospace = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final stack = constraints.maxWidth < 290;
        if (stack) {
          return Padding(
            padding: const EdgeInsets.only(bottom: AriaSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: monospace ? 'monospace' : null,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: AriaSpacing.xs + 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 4,
                child: Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: AriaSpacing.sm),
              Expanded(
                flex: 6,
                child: Text(
                  value,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: monospace ? 'monospace' : null,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
