import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/ai/ai_mode.dart';
import '../../../../core/ai/speech_formatter.dart';
import '../../../../core/aria_core/aria_core.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/memory/memory_manager.dart';
import '../../../../core/multimodal/media_picker_service.dart';
import '../../../../core/search/data/search_mob_client.dart';
import '../../../../core/search/domain/search_settings.dart';
import '../../../../core/search/domain/search_state.dart';
import '../../../../core/search/presentation/search_settings_controller.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../core/utils/safe_url_launcher.dart';
import '../../../../core/voice/tts_service.dart';
import '../../../../core/voice/voice_conversation_controller.dart';
import '../../../../core/voice/voice_state_manager.dart';
import '../../../../core/voice/voice_state_models.dart';
import '../../../../shared/models/chat_message.dart';
import '../../../../shared/widgets/app_attachment_preview.dart';
import '../../../../shared/widgets/app_chat_bubble.dart';
import '../../../../shared/widgets/app_search_status_indicator.dart';
import '../../../../shared/widgets/app_voice_panel.dart';
import '../../../../shared/widgets/app_voice_settings_sheet.dart';
import '../../../../shared/widgets/app_voice_turn_banner.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../../ai_models/presentation/controllers/model_manager_controller.dart';
import '../controllers/ai_chat_controller.dart';

/// Focused AI Assistant workspace screen connected to the on-device Gemma 4 E2B runtime.
class AIChatScreen extends ConsumerStatefulWidget {
  const AIChatScreen({super.key});

  @override
  ConsumerState<AIChatScreen> createState() => _AIChatScreenState();
}

class _AIChatScreenState extends ConsumerState<AIChatScreen>
    with WidgetsBindingObserver {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  bool _manualSearchActive = false;
  bool _readinessExpanded = false;
  bool _showScrollToBottom = false;
  TtsService? _ttsService;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ttsService = ref.read(ttsServiceProvider);
    _scrollController.addListener(_onScrollChanged);
  }

  void _onScrollChanged() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final shouldShow = (pos.maxScrollExtent - pos.pixels) > 220.0;
    if (shouldShow != _showScrollToBottom) {
      setState(() => _showScrollToBottom = shouldShow);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _ttsService?.stop();
      if (mounted) {
        ref
            .read(aiChatVoiceConversationProvider.notifier)
            .handleAppBackgrounded();
        ref.read(aiChatProvider.notifier).flushPendingPersist();
      }
    } else if (state == AppLifecycleState.resumed && mounted) {
      ref.read(aiChatProvider.notifier).syncRuntimeLifecycleOnResume();
      ref.read(modelManagerProvider.notifier).syncLoadedStateFromRuntime();
      final chatState = ref.read(aiChatProvider);
      final searchSettings = ref.read(searchSettingsProvider);
      if (chatState.searchState == SearchExecutionState.searchUnavailable &&
          searchSettings.isEnabled &&
          !searchSettings.strictOnDeviceOnly) {
        ref
            .read(searchConnectionProvider.notifier)
            .testConnection(searchSettings.port);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.removeListener(_onScrollChanged);
    _ttsService?.stop();
    _inputFocusNode.dispose();
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  AriaCoreQuality? _resolveLiveCoreQualityOverride(WidgetRef ref) {
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    final current = ref.watch(ariaCoreQualityProvider);
    return current == AriaCoreQuality.balanced
        ? AriaCoreQuality.staticFallback
        : null;
  }

  bool _scrollScheduled = false;

  bool _isNearBottom() {
    if (!_scrollController.hasClients) return true;
    final pos = _scrollController.position;
    return (pos.maxScrollExtent - pos.pixels) <= 120.0;
  }

  void _scrollToBottom({bool immediate = false, bool force = false}) {
    if (_scrollScheduled) return;
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      if (!_scrollController.hasClients) return;
      if (!force && !_isNearBottom()) return;
      final target = _scrollController.position.maxScrollExtent;
      if (immediate || AriaMotion.isReducedMotion(context)) {
        _scrollController.jumpTo(target);
      } else {
        _scrollController.animateTo(
          target,
          duration: AriaMotion.standard,
          curve: AriaMotion.standardCurve,
        );
      }
    });
  }

  void _sendMessage([String? overrideText]) {
    final text = overrideText ?? _textController.text;
    final chatState = ref.read(aiChatProvider);
    if (text.trim().isEmpty && chatState.pendingAttachments.isEmpty) {
      return;
    }

    // Interrupt active speech when the user sends a new prompt
    if (ref.read(aiChatVoiceProvider).isTtsSpeaking) {
      ref.read(aiChatVoiceProvider.notifier).stopSpeaking();
    }

    final forceSearch = _manualSearchActive;
    if (_manualSearchActive) {
      setState(() => _manualSearchActive = false);
    }

    if (overrideText == null) {
      _textController.clear();
    }

    ref.read(aiChatProvider.notifier).sendMessage(
          text,
          forceSearch: forceSearch,
        );
    _scrollToBottom(force: true);
  }

  String _formatTimestamp(DateTime dt) {
    final now = DateTime.now();
    final sameDay =
        now.year == dt.year && now.month == dt.month && now.day == dt.day;
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (sameDay) return '$hh:$mm';
    final mo = dt.month.toString().padLeft(2, '0');
    final da = dt.day.toString().padLeft(2, '0');
    return '$mo/$da $hh:$mm';
  }

  void _showAttachmentPicker() {
    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final tokens = AriaThemeTokens.of(ctx);
        final colors = Theme.of(ctx).colorScheme;
        return AppBottomSheet(
          title: 'Attach Input for AI Reasoning',
          subtitle:
              'Images, PDFs, notes, and videos are processed locally on-device.',
          icon: Icons.attach_file_rounded,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _AssistantAttachmentTile(
                icon: Icons.camera_alt_outlined,
                iconBg: tokens.info.container,
                iconFg: tokens.info.onContainer,
                title: 'Capture with Camera',
                subtitle: 'Analyze diagrams, code, or scenes from a photo',
                onTap: () async {
                  Navigator.pop(ctx);
                  final picker = ref.read(mediaPickerServiceProvider);
                  final input = await picker.captureImageWithCamera();
                  if (input != null && mounted) {
                    await ref.read(aiChatProvider.notifier).attachMedia(input);
                  }
                },
              ),
              _AssistantAttachmentTile(
                icon: Icons.photo_library_outlined,
                iconBg: colors.primaryContainer,
                iconFg: colors.onPrimaryContainer,
                title: 'Select from Gallery',
                subtitle: 'Choose an existing image for multimodal reasoning',
                onTap: () async {
                  Navigator.pop(ctx);
                  final picker = ref.read(mediaPickerServiceProvider);
                  final input = await picker.pickImageFromGallery();
                  if (input != null && mounted) {
                    await ref.read(aiChatProvider.notifier).attachMedia(input);
                  }
                },
              ),
              _AssistantAttachmentTile(
                icon: Icons.picture_as_pdf_rounded,
                iconBg: tokens.error.container,
                iconFg: tokens.error.onContainer,
                title: 'Attach PDF Document',
                subtitle: 'Extract summaries, answer questions, and cite pages',
                onTap: () async {
                  Navigator.pop(ctx);
                  final picker = ref.read(mediaPickerServiceProvider);
                  final input = await picker.pickPdfDocument();
                  if (input != null && mounted) {
                    await ref.read(aiChatProvider.notifier).attachMedia(input);
                  }
                },
              ),
              _AssistantAttachmentTile(
                icon: Icons.description_rounded,
                iconBg: colors.secondaryContainer,
                iconFg: colors.onSecondaryContainer,
                title: 'Attach Text File (TXT / MD)',
                subtitle: 'Analyze plain text notes, markdown, or logs',
                onTap: () async {
                  Navigator.pop(ctx);
                  final picker = ref.read(mediaPickerServiceProvider);
                  final input = await picker.pickTextDocument();
                  if (input != null && mounted) {
                    await ref.read(aiChatProvider.notifier).attachMedia(input);
                  }
                },
              ),
              _AssistantAttachmentTile(
                icon: Icons.videocam_rounded,
                iconBg: colors.tertiaryContainer,
                iconFg: colors.onTertiaryContainer,
                title: 'Attach Video (MP4 / MOV)',
                subtitle:
                    'Extract chronological keyframes (up to 120s) for analysis',
                onTap: () async {
                  Navigator.pop(ctx);
                  final picker = ref.read(mediaPickerServiceProvider);
                  try {
                    final input = await picker.pickVideoFile();
                    if (input != null && mounted) {
                      await ref
                          .read(aiChatProvider.notifier)
                          .attachMedia(input);
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(e.toString())));
                    }
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void _showChatHistory() {
    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => Consumer(
        builder: (context, sheetRef, _) {
          final state = sheetRef.watch(aiChatProvider);
          final sessions = state.conversations;
          final colors = Theme.of(context).colorScheme;
          final tokens = AriaThemeTokens.of(context);

          return AppBottomSheet(
            title: 'AI Assistant History',
            subtitle:
                '${sessions.length} session${sessions.length == 1 ? '' : 's'} stored locally',
            icon: Icons.history_rounded,
            footer: AppButton(
              label: 'New Workspace Session',
              icon: Icons.add_comment_outlined,
              width: double.infinity,
              onPressed: () {
                sheetRef.read(aiChatProvider.notifier).startNewChat();
                Navigator.pop(ctx);
              },
            ),
            child: sessions.isEmpty
                ? const AppEmptyState(
                    icon: Icons.psychology_outlined,
                    title: 'No Sessions Yet',
                    subtitle:
                        'Start asking questions or attach a document to create a session.',
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final session in sessions) ...[
                        Builder(
                          builder: (_) {
                            final isActive =
                                session.id == state.activeConversationId;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: AppCard(
                                variant: isActive
                                    ? AppCardVariant.tonal
                                    : AppCardVariant.outlined,
                                borderColor: isActive
                                    ? colors.primary
                                    : tokens.subtleBorder,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                onTap: () {
                                  sheetRef
                                      .read(aiChatProvider.notifier)
                                      .selectConversation(session.id);
                                  Navigator.pop(ctx);
                                },
                                leading: CircleAvatar(
                                  radius: 18,
                                  backgroundColor: isActive
                                      ? colors.primary
                                      : colors.surfaceContainerHigh,
                                  child: Icon(
                                    isActive
                                        ? Icons.psychology_rounded
                                        : Icons.history_rounded,
                                    size: 17,
                                    color: isActive
                                        ? colors.onPrimary
                                        : colors.onSurfaceVariant,
                                  ),
                                ),
                                title: session.title,
                                subtitle:
                                    '${session.messages.length} messages • ${_formatTimestamp(session.updatedAt)}',
                                trailing: IconButton(
                                  tooltip: 'Delete session',
                                  icon: Icon(
                                    Icons.delete_outline_rounded,
                                    size: 20,
                                    color: colors.error,
                                  ),
                                  onPressed: () async {
                                    final confirmed =
                                        await AppConfirmDialog.show(
                                          context: ctx,
                                          title: 'Delete Session?',
                                          content:
                                              'Remove "${session.title}" from this device?',
                                          confirmLabel: 'Delete',
                                          isDestructive: true,
                                        );
                                    if (confirmed == true) {
                                      sheetRef
                                          .read(aiChatProvider.notifier)
                                          .deleteConversation(session.id);
                                    }
                                  },
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
          );
        },
      ),
    );
  }

  ({String label, StatusType type, IconData icon}) _computeLiveStatus({
    required ModelManagerState modelState,
    required VoiceState voiceState,
    required VoiceConversationState voiceConversation,
    required bool isGenerating,
    required SearchExecutionState searchState,
  }) {
    if (voiceState.isRecording ||
        voiceConversation.phase == VoiceTurnPhase.listening) {
      return (
        label: 'Mic active',
        type: StatusType.info,
        icon: Icons.mic_rounded,
      );
    }
    if (voiceState.isTranscribing ||
        voiceConversation.phase == VoiceTurnPhase.transcribing) {
      return (
        label: 'Transcribing...',
        type: StatusType.info,
        icon: Icons.hearing_rounded,
      );
    }
    if (voiceState.isTtsSpeaking ||
        voiceConversation.phase == VoiceTurnPhase.speaking) {
      return (
        label: 'Speaking',
        type: StatusType.success,
        icon: Icons.volume_up_rounded,
      );
    }
    if (isGenerating) {
      return (
        label: 'Generating...',
        type: StatusType.localAI,
        icon: Icons.bolt_rounded,
      );
    }
    if (searchState == SearchExecutionState.searchingWeb) {
      return (
        label: 'Searching web...',
        type: StatusType.info,
        icon: Icons.travel_explore_rounded,
      );
    }

    switch (modelState.readinessStatus) {
      case ModelReadinessStatus.ready:
        return (
          label: '${modelState.selectedModel.name} • Ready',
          type: StatusType.localAI,
          icon: Icons.check_circle_outline_rounded,
        );
      case ModelReadinessStatus.loading:
        return (
          label: 'Loading model...',
          type: StatusType.standby,
          icon: Icons.hourglass_top_rounded,
        );
      case ModelReadinessStatus.unloadedByPolicy:
        return (
          label: 'Paused • Tap to reload',
          type: StatusType.warning,
          icon: Icons.pause_circle_outline_rounded,
        );
      case ModelReadinessStatus.loadFailed:
        return (
          label: 'Load failed • Retry',
          type: StatusType.error,
          icon: Icons.error_outline_rounded,
        );
      case ModelReadinessStatus.unavailable:
        return (
          label: modelState.selectedModel.isDownloaded
              ? 'Standby • Tap to load'
              : 'Model not installed',
          type: StatusType.warning,
          icon: Icons.download_for_offline_outlined,
        );
    }
  }

  Widget _buildReadinessDrawer({
    required BuildContext context,
    required ModelManagerState modelState,
    required int pendingMemoryCount,
  }) {
    final selected = modelState.selectedModel;
    final status = modelState.readinessStatus;

    final String subtitle;
    final String? actionLabel;
    final VoidCallback? onAction;

    switch (status) {
      case ModelReadinessStatus.ready:
        subtitle = 'On-device inference active with zero cloud dependency.';
        actionLabel = 'Manage Models';
        onAction = () => context.push(AppConstants.routeModelManager);
      case ModelReadinessStatus.loading:
        subtitle = 'Initializing local weights into memory...';
        actionLabel = null;
        onAction = null;
      case ModelReadinessStatus.unloadedByPolicy:
        subtitle = 'Unloaded in background to free RAM. Tap to reload.';
        actionLabel = 'Reload Model';
        onAction = () => ref
            .read(modelManagerProvider.notifier)
            .ensureModelLoadedForConversation(allowRetryAfterFailure: true);
      case ModelReadinessStatus.loadFailed:
        subtitle =
            'Model load failed. Retry loading or inspect Model Manager.';
        actionLabel = 'Retry Load';
        onAction = () => ref
            .read(modelManagerProvider.notifier)
            .ensureModelLoadedForConversation(allowRetryAfterFailure: true);
      case ModelReadinessStatus.unavailable:
        subtitle = selected.isDownloaded
            ? 'Weights are on device. Load the model to run prompts.'
            : 'Download an on-device model to start private AI reasoning.';
        actionLabel = selected.isDownloaded ? 'Load Model' : 'Open Model Setup';
        onAction = () => context.push(AppConstants.routeModelManager);
    }

    final liveBadge = switch (status) {
      ModelReadinessStatus.ready => ('Ready', StatusType.success),
      ModelReadinessStatus.loading => ('Loading', StatusType.standby),
      ModelReadinessStatus.unloadedByPolicy => ('Paused', StatusType.warning),
      ModelReadinessStatus.loadFailed => ('Error', StatusType.error),
      ModelReadinessStatus.unavailable => (
        selected.isDownloaded ? 'Standby' : 'Not Installed',
        StatusType.warning,
      ),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AriaSpacing.lg,
        AriaSpacing.xs,
        AriaSpacing.lg,
        AriaSpacing.sm,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppModelStatusPanel(
            compact: true,
            modelName: selected.name,
            statusLabel: liveBadge.$1,
            statusType: liveBadge.$2,
            subtitle: subtitle,
            actionLabel: actionLabel,
            onAction: onAction,
            onTap: () => context.push(AppConstants.routeModelManager),
          ),
          const SizedBox(height: AriaSpacing.sm),
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.xs,
            children: [
              ActionChip(
                avatar: const Icon(Icons.record_voice_over_outlined, size: 16),
                label: const Text('Voice Settings'),
                onPressed: () =>
                    showVoiceSettingsSheet(context, modeName: 'AI Chat'),
              ),
              ActionChip(
                avatar: const Icon(Icons.psychology_alt_outlined, size: 16),
                label: Text(
                  pendingMemoryCount > 0
                      ? 'Memory ($pendingMemoryCount pending)'
                      : 'Local Memory',
                ),
                onPressed: () => context.push(AppConstants.routeMemory),
              ),
              ActionChip(
                avatar: const Icon(Icons.attach_file_rounded, size: 16),
                label: const Text('Attach Document'),
                onPressed: _showAttachmentPicker,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyWorkspace({
    required BuildContext context,
    required ModelManagerState modelState,
    required ({String label, StatusType type, IconData icon}) liveStatus,
    required AriaCoreQuality? coreQualityOverride,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isLoaded = modelState.selectedModel.isLoaded;
    final isDownloaded = modelState.selectedModel.isDownloaded;

    final starters = <(IconData, String, String)>[
      (
        Icons.summarize_outlined,
        'Summarize a concept',
        'Explain how neural networks learn in 5 crisp bullet points.',
      ),
      (
        Icons.code_rounded,
        'Write code',
        'Write a clean Dart function to debounce search input.',
      ),
      (
        Icons.table_chart_outlined,
        'Compare options',
        'Compare SQLite vs JSON file storage in a concise table.',
      ),
      (
        Icons.bolt_outlined,
        'Quick intro',
        'Hello! Introduce yourself in one sentence.',
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            tokens.corePrimary.withValues(alpha: isDark ? 0.08 : 0.05),
            colors.surface.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.55],
        ),
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: AriaLayout.horizontalGutter(context),
            vertical: AriaSpacing.lg,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Editorial precision 3D ARIA Core frame (164dp)
                Container(
                  padding: const EdgeInsets.all(AriaSpacing.sm),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: tokens.luminousBorder,
                      width: 1,
                    ),
                    gradient: RadialGradient(
                      colors: [
                        tokens.corePrimary.withValues(
                          alpha: isDark ? 0.14 : 0.08,
                        ),
                        Colors.transparent,
                      ],
                    ),
                  ),
                  child: LiveAriaCore(
                    mode: AiMode.aiChat,
                    sizePreset: AriaCoreSizePreset.heroLarge,
                    size: 164,
                    interactive: true,
                    qualityOverride: coreQualityOverride,
                    onTap: () => setState(
                      () => _readinessExpanded = !_readinessExpanded,
                    ),
                  ),
                ),
                const SizedBox(height: AriaSpacing.md),
                Text(
                  'AI Assistant Workspace',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: AriaSpacing.xs),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: AriaSpacing.sm,
                  runSpacing: AriaSpacing.xs,
                  children: [
                    AriaTactileScale(
                      onTap: () => setState(
                        () => _readinessExpanded = !_readinessExpanded,
                      ),
                      child: AppStatusBadge(
                        label: liveStatus.label,
                        type: liveStatus.type,
                        showDot: true,
                      ),
                    ),
                    const AppStatusBadge(
                      label: 'Private On-Device',
                      type: StatusType.info,
                      showDot: false,
                      icon: Icons.verified_user_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: AriaSpacing.sm),
                Text(
                  'Focused on-device reasoning for code, documents, images, videos, and cited web search.',
                  textAlign: TextAlign.center,
                  textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (!isLoaded) ...[
                  const SizedBox(height: AriaSpacing.lg),
                  AppCard(
                    variant: AppCardVariant.tonal,
                    borderColor: tokens.luminousBorder,
                    padding: const EdgeInsets.all(AriaSpacing.md),
                    leading: Icon(
                      isDownloaded
                          ? Icons.memory_rounded
                          : Icons.download_for_offline_outlined,
                      color: colors.primary,
                    ),
                    title: isDownloaded
                        ? '${modelState.selectedModel.name} is not loaded'
                        : 'Install an on-device AI model',
                    subtitle: isDownloaded
                        ? 'Load weights to run private offline reasoning.'
                        : 'Download Gemma 4 E2B once in Model Manager.',
                    child: Padding(
                      padding: const EdgeInsets.only(top: AriaSpacing.sm),
                      child: AppButton(
                        label:
                            modelState.readinessStatus ==
                                    ModelReadinessStatus.loadFailed ||
                                modelState.readinessStatus ==
                                    ModelReadinessStatus.unloadedByPolicy
                            ? 'Reload Model'
                            : 'Go to Model Manager',
                        icon: Icons.tune_rounded,
                        compact: true,
                        width: double.infinity,
                        onPressed: () {
                          if (modelState.readinessStatus ==
                                  ModelReadinessStatus.loadFailed ||
                              modelState.readinessStatus ==
                                  ModelReadinessStatus.unloadedByPolicy) {
                            ref
                                .read(modelManagerProvider.notifier)
                                .ensureModelLoadedForConversation(
                                  allowRetryAfterFailure: true,
                                );
                          } else {
                            context.push(AppConstants.routeModelManager);
                          }
                        },
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AriaSpacing.xl),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Quick prompts',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                const SizedBox(height: AriaSpacing.sm),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final twoCol = constraints.maxWidth >= 340;
                    final tileWidth = twoCol
                        ? (constraints.maxWidth - AriaSpacing.sm) / 2
                        : constraints.maxWidth;
                    return Wrap(
                      spacing: AriaSpacing.sm,
                      runSpacing: AriaSpacing.sm,
                      children: [
                        for (final item in starters)
                          SizedBox(
                            width: tileWidth,
                            child: _EditorialPromptTile(
                              icon: item.$1,
                              title: item.$2,
                              promptPreview: item.$3,
                              onTap: () => _sendMessage(item.$3),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);

    // Watch only non-message metadata in the outer Scaffold so 48 ms token
    // streaming ticks only rebuild the isolated message-list Consumer below.
    final voiceState = ref.watch(aiChatVoiceProvider);
    final voiceConversation = ref.watch(aiChatVoiceConversationProvider);
    final chatState = ref.watch(
      aiChatProvider.select(
        (s) => (
          activeConversationId: s.activeConversationId,
          hasUserMessages: s.messages.any((m) => m.sender == ChatSender.user),
          isGenerating: s.isGenerating,
          searchState: s.searchState,
          lastSearchSources: s.lastSearchSources,
          lastSearchError: s.lastSearchError,
          lastFailedSearchQuery: s.lastFailedSearchQuery,
          pendingAttachments: s.pendingAttachments,
          isProcessingAttachment: s.isProcessingAttachment,
          processingMessage: s.processingMessage,
          attachmentError: s.attachmentError,
        ),
      ),
    );
    final coreQualityOverride = _resolveLiveCoreQualityOverride(ref);
    final modelState = ref.watch(modelManagerProvider);
    final selectedModel = modelState.selectedModel;
    final isModelLoaded = selectedModel.isLoaded;
    final pendingMemoryCount = ref
        .watch(memoryManagerProvider)
        .pendingSuggestions
        .length;

    final liveStatus = _computeLiveStatus(
      modelState: modelState,
      voiceState: voiceState,
      voiceConversation: voiceConversation,
      isGenerating: chatState.isGenerating,
      searchState: chatState.searchState,
    );

    // Stop active speech when switching AI Chat conversations
    ref.listen(aiChatProvider, (prev, next) {
      if (prev != null &&
          prev.activeConversationId != next.activeConversationId) {
        if (ref.read(aiChatVoiceProvider).isTtsSpeaking) {
          ref.read(aiChatVoiceProvider.notifier).stopSpeaking();
        }
      }
    });

    return Scaffold(
      appBar: AppBar(
        titleSpacing: AriaSpacing.md,
        title: InkWell(
          borderRadius: BorderRadius.circular(AriaRadius.md),
          onTap: () => setState(() => _readinessExpanded = !_readinessExpanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Row(
              children: [
                if (chatState.hasUserMessages && !chatState.isGenerating)
                  LiveAriaCore(
                    mode: AiMode.aiChat,
                    sizePreset: AriaCoreSizePreset.compactChat,
                    size: 34,
                    interactive: false,
                    excludeSemantics: true,
                    qualityOverride: coreQualityOverride,
                  )
                else
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: colors.primary.withValues(alpha: 0.34),
                        width: 1,
                      ),
                    ),
                    child: Icon(
                      Icons.psychology_rounded,
                      size: 19,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'AI Assistant',
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: AppStatusBadge(
                              label: liveStatus.label,
                              type: liveStatus.type,
                              showDot: true,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            _readinessExpanded
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Chat History',
            icon: const Icon(Icons.history_rounded),
            onPressed: _showChatHistory,
          ),
          IconButton(
            tooltip: 'New Chat',
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: () {
              AppConfirmDialog.show(
                context: context,
                title: 'Start New Chat?',
                content: 'This will start a fresh workspace conversation.',
                confirmLabel: 'Start New',
              ).then((confirmed) {
                if (confirmed == true) {
                  ref.read(aiChatProvider.notifier).startNewChat();
                }
              });
            },
          ),
          PopupMenuButton<String>(
            tooltip: 'More options',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (val) {
              if (val == 'voice') {
                showVoiceSettingsSheet(context, modeName: 'AI Chat');
              } else if (val == 'memory') {
                context.push(AppConstants.routeMemory);
              } else if (val == 'models') {
                context.push(AppConstants.routeModelManager);
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(
                value: 'voice',
                child: Row(
                  children: [
                    Icon(Icons.record_voice_over_outlined, size: 20),
                    SizedBox(width: 10),
                    Text('Voice & Speech Settings'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'memory',
                child: Row(
                  children: [
                    const Icon(Icons.psychology_alt_outlined, size: 20),
                    const SizedBox(width: 10),
                    Text(
                      pendingMemoryCount > 0
                          ? 'Local Memory ($pendingMemoryCount)'
                          : 'Local Memory',
                    ),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'models',
                child: Row(
                  children: [
                    Icon(Icons.memory_rounded, size: 20),
                    SizedBox(width: 10),
                    Text('AI Models'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Consolidated priority status strip
            if (!isModelLoaded || pendingMemoryCount > 0)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AriaSpacing.lg,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  border: Border(
                    bottom: BorderSide(color: tokens.subtleBorder),
                  ),
                ),
                child: Row(
                  children: [
                    if (!isModelLoaded)
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(AriaRadius.xs),
                          onTap: () {
                            if (modelState.readinessStatus ==
                                    ModelReadinessStatus.unloadedByPolicy ||
                                modelState.readinessStatus ==
                                    ModelReadinessStatus.loadFailed) {
                              ref
                                  .read(modelManagerProvider.notifier)
                                  .ensureModelLoadedForConversation(
                                    allowRetryAfterFailure: true,
                                  );
                            } else {
                              context.push(AppConstants.routeModelManager);
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Icon(
                                  liveStatus.icon,
                                  size: 16,
                                  color:
                                      modelState.readinessStatus ==
                                          ModelReadinessStatus.loadFailed
                                      ? tokens.error.color
                                      : tokens.warning.color,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    switch (modelState.readinessStatus) {
                                      ModelReadinessStatus.loading =>
                                        'Loading ${selectedModel.name}...',
                                      ModelReadinessStatus.unloadedByPolicy =>
                                        'Model paused to save RAM. Tap to reload.',
                                      ModelReadinessStatus.loadFailed =>
                                        'Couldn\'t load AI model. Tap to retry.',
                                      ModelReadinessStatus.unavailable =>
                                        selectedModel.isDownloaded
                                            ? '${selectedModel.name} is standby. Tap to load.'
                                            : 'Install an offline AI model to start.',
                                      ModelReadinessStatus.ready =>
                                        'ARIA is ready',
                                    },
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: colors.onSurface,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(AriaRadius.xs),
                          onTap: () => context.push(AppConstants.routeMemory),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.psychology_alt_outlined,
                                  size: 16,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '$pendingMemoryCount memory suggestion${pendingMemoryCount == 1 ? '' : 's'} awaiting approval',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: colors.onSurface,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ),
                                Text(
                                  'Review',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: colors.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (!isModelLoaded && pendingMemoryCount > 0) ...[
                      const SizedBox(width: 8),
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(
                          Icons.psychology_alt_outlined,
                          size: 14,
                        ),
                        label: Text('$pendingMemoryCount'),
                        onPressed: () => context.push(AppConstants.routeMemory),
                      ),
                    ],
                  ],
                ),
              ),

            // Expandable Readiness Drawer
            AriaAnimatedVisibility(
              visible: _readinessExpanded,
              child: _buildReadinessDrawer(
                context: context,
                modelState: modelState,
                pendingMemoryCount: pendingMemoryCount,
              ),
            ),

            // Messages View (isolated Consumer so streaming ticks do not rebuild Scaffold)
            Expanded(
              child: Stack(
                children: [
                  Consumer(
                    builder: (context, listRef, _) {
                      final messages = listRef.watch(
                        aiChatProvider.select((s) => s.messages),
                      );
                      final isGenerating = listRef.watch(
                        aiChatProvider.select((s) => s.isGenerating),
                      );
                      final voiceState = listRef.watch(aiChatVoiceProvider);

                      listRef.listen(
                        aiChatProvider.select(
                          (s) => s.messages.isEmpty ? '' : s.messages.last.text,
                        ),
                        (prev, next) {
                          if (prev != next && _isNearBottom()) {
                            _scrollToBottom(immediate: true);
                          }
                        },
                      );

                      final isFreshWorkspace = messages.every(
                        (m) => m.sender != ChatSender.user,
                      );

                      if (isFreshWorkspace) {
                        return _buildEmptyWorkspace(
                          context: context,
                          modelState: modelState,
                          liveStatus: liveStatus,
                          coreQualityOverride: coreQualityOverride,
                        );
                      }

                      final showPreTokenThinkingRow =
                          isGenerating &&
                          (messages.isEmpty ||
                              messages.last.sender != ChatSender.assistant);

                      return ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.only(top: 12, bottom: 16),
                        itemCount:
                            messages.length + (showPreTokenThinkingRow ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (showPreTokenThinkingRow &&
                              index == messages.length) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: AriaSpacing.sm - 2,
                                horizontal: AriaSpacing.lg,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  LiveAriaCore(
                                    mode: AiMode.aiChat,
                                    sizePreset: AriaCoreSizePreset.compactChat,
                                    size: 32,
                                    interactive: false,
                                    excludeSemantics: true,
                                    qualityOverride: coreQualityOverride,
                                  ),
                                  const SizedBox(width: AriaSpacing.sm),
                                  Flexible(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.surfaceContainerLow,
                                        borderRadius: BorderRadius.circular(
                                          AriaRadius.lg,
                                        ),
                                        border: Border.all(
                                          color: colors.primary.withValues(
                                            alpha: 0.42,
                                          ),
                                          width: 1,
                                        ),
                                      ),
                                      child: Text(
                                        chatState.processingMessage ??
                                            'Preparing on-device response...',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                              fontStyle: FontStyle.italic,
                                            ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }

                          final msg = messages[index];
                          final isStreamingCurrent =
                              isGenerating &&
                              index == messages.length - 1 &&
                              msg.sender == ChatSender.assistant;

                          // Offer Retry on the latest assistant reply when a retryable text prompt precedes it
                          String? retryPrompt;
                          if (!isGenerating &&
                              index == messages.length - 1 &&
                              msg.sender == ChatSender.assistant &&
                              index > 0 &&
                              messages[index - 1].sender == ChatSender.user &&
                              messages[index - 1].text.trim().isNotEmpty &&
                              messages[index - 1].allAttachmentPaths.isEmpty) {
                            retryPrompt = messages[index - 1].text;
                          }

                          final isSpk =
                              voiceState.isTtsSpeaking &&
                              (voiceState.currentSpokenMessageId != null
                                  ? voiceState.currentSpokenMessageId == msg.id
                                  : (voiceState.currentSpokenText ==
                                            msg.effectiveSpeechText ||
                                        voiceState.currentSpokenText ==
                                            msg.text ||
                                        (msg.speechText == null &&
                                            voiceState.currentSpokenText ==
                                                const MultilingualSpeechFormatter()
                                                    .formatResponse(msg.text)
                                                    .speechText)));
                          return AppChatBubble(
                            key: ValueKey(msg.id),
                            message: msg,
                            isStreaming: isStreamingCurrent,
                            leadingAvatar: isStreamingCurrent
                                ? LiveAriaCore(
                                    mode: AiMode.aiChat,
                                    sizePreset: AriaCoreSizePreset.compactChat,
                                    size: 32,
                                    interactive: false,
                                    excludeSemantics: true,
                                    qualityOverride: coreQualityOverride,
                                  )
                                : null,
                            onRetry: retryPrompt != null
                                ? () => _sendMessage(retryPrompt)
                                : null,
                            onSpeak: isStreamingCurrent
                                ? null
                                : () {
                                    if (isSpk) {
                                      listRef
                                          .read(aiChatVoiceProvider.notifier)
                                          .stopSpeaking();
                                    } else {
                                      final toSpeak =
                                          (msg.speechText != null &&
                                              msg.speechText!.isNotEmpty)
                                          ? msg.speechText!
                                          : const MultilingualSpeechFormatter()
                                                .formatResponse(msg.text)
                                                .speechText;
                                      listRef
                                          .read(aiChatVoiceProvider.notifier)
                                          .speakMessage(
                                            toSpeak,
                                            messageId: msg.id,
                                            detectedLanguage:
                                                msg.detectedLanguage,
                                            hasFactualSearchSources:
                                                msg.searchSources != null &&
                                                msg.searchSources!.isNotEmpty,
                                          );
                                    }
                                  },
                            isSpeaking: isSpk,
                          );
                        },
                      );
                    },
                  ),
                  if (_showScrollToBottom && chatState.hasUserMessages)
                    Positioned(
                      right: 16,
                      bottom: 12,
                      child: AriaTactileScale(
                        child: FloatingActionButton.small(
                          heroTag: 'aichat_scroll_bottom',
                          tooltip: 'Scroll to latest',
                          onPressed: () => _scrollToBottom(force: true),
                          child: const Icon(Icons.arrow_downward_rounded),
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // Live Search execution status banner
            AppSearchStatusIndicator(
              searchState: chatState.searchState,
              searchSources: chatState.lastSearchSources,
              detailMessage: chatState.lastSearchError,
              processingMessage: chatState.processingMessage,
              isGenerating: chatState.isGenerating,
              onRetry:
                  (!chatState.isGenerating &&
                      chatState.lastFailedSearchQuery != null)
                  ? () => ref.read(aiChatProvider.notifier).retryLastSearch()
                  : null,
              onOpenSearchMob:
                  ref.read(searchSettingsProvider).providerMode ==
                      SearchProviderMode.searchMobFallback
                  ? () async {
                      final launched = await SafeUrlLauncher.launchApp(
                        SearchMobClient.officialPackageName,
                      );
                      if (!launched && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'SearchMob app could not be opened. Please install or open SearchMob manually.',
                            ),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      }
                    }
                  : null,
            ),

            // Generating indicator
            if (chatState.isGenerating)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AriaSpacing.lg,
                  vertical: AriaSpacing.xs,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        chatState.processingMessage ??
                            '${selectedModel.name} generating on-device...',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontStyle: FontStyle.italic,
                          color: colors.primary,
                        ),
                      ),
                    ),
                    AriaTactileScale(
                      child: TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(
                            AriaSpacing.minTouchTarget,
                            AriaSpacing.minTouchTarget,
                          ),
                        ),
                        onPressed: () {
                          ref.read(aiChatProvider.notifier).cancelGeneration();
                        },
                        child: const Text('Stop'),
                      ),
                    ),
                  ],
                ),
              ),

            // Voice Turn Status Banner
            AppVoiceTurnBanner(
              conversationState: voiceConversation,
              onCancelTurn: () => ref
                  .read(aiChatVoiceConversationProvider.notifier)
                  .cancelTurn(),
              onStopSpeaking: () => ref
                  .read(aiChatVoiceConversationProvider.notifier)
                  .stopSpeaking(),
              onOpenModelManager: () =>
                  context.push(AppConstants.routeModelManager),
              onDismiss: () => ref
                  .read(aiChatVoiceConversationProvider.notifier)
                  .clearStatus(),
            ),

            // Voice State & Live Recording Panel
            AppVoicePanel(
              voiceState: voiceState,
              onStopRecording: () => ref
                  .read(aiChatVoiceConversationProvider.notifier)
                  .stopAndTranscribeTurn(),
              onCancelRecording: () => ref
                  .read(aiChatVoiceConversationProvider.notifier)
                  .cancelTurn(),
              onPlayRecordedAudio: () =>
                  ref.read(aiChatVoiceProvider.notifier).playRecordedAudio(),
              onPlaySpeakerTest: () =>
                  ref.read(aiChatVoiceProvider.notifier).playSpeakerTestTone(),
              onStopPlayback: () =>
                  ref.read(aiChatVoiceProvider.notifier).stopPlayback(),
              onClearError: () =>
                  ref.read(aiChatVoiceProvider.notifier).clearError(),
              onSendTranscript: () => ref
                  .read(aiChatVoiceConversationProvider.notifier)
                  .submitPendingTranscript(),
              onDiscardTranscript: () => ref
                  .read(aiChatVoiceConversationProvider.notifier)
                  .cancelTurn(),
              onRetryRecording: () => ref
                  .read(aiChatVoiceConversationProvider.notifier)
                  .startVoiceTurn(),
              onUpdateTranscript: (newText) => ref
                  .read(aiChatVoiceProvider.notifier)
                  .updatePendingTranscript(newText),
              onStopSpeaking: () => ref
                  .read(aiChatVoiceConversationProvider.notifier)
                  .stopSpeaking(),
            ),

            // Attachment Preview Strip
            AppAttachmentPreview(
              attachments: chatState.pendingAttachments,
              isProcessing: chatState.isProcessingAttachment,
              processingMessage: chatState.processingMessage,
              errorMessage: chatState.attachmentError,
              onRemove: (id) =>
                  ref.read(aiChatProvider.notifier).removePendingAttachment(id),
              onTapAttachment: (attachment) {
                showDocumentPreviewSheet(
                  context: context,
                  attachment: attachment,
                  onPageRangeChanged: (start, end) {
                    ref
                        .read(aiChatProvider.notifier)
                        .updateAttachmentPageRange(
                          attachment.id,
                          startPage: start,
                          endPage: end,
                          clearPageRange: start == null && end == null,
                        );
                  },
                );
              },
            ),

            // Editorial Multiline Assistant Composer with AriaFocusGlow & AriaTactileScale (>=48dp targets)
            Container(
              padding: const EdgeInsets.fromLTRB(
                AriaSpacing.sm,
                AriaSpacing.sm,
                AriaSpacing.md,
                AriaSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border(top: BorderSide(color: tokens.luminousBorder)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  AriaTactileScale(
                    child: IconButton(
                      constraints: const BoxConstraints(
                        minWidth: AriaSpacing.minTouchTarget,
                        minHeight: AriaSpacing.minTouchTarget,
                      ),
                      icon: Icon(
                        Icons.attach_file_rounded,
                        color: colors.primary,
                      ),
                      tooltip: 'Attach image, PDF, text, or video',
                      onPressed: _showAttachmentPicker,
                    ),
                  ),
                  AriaTactileScale(
                    child: IconButton(
                      key: const Key('manual_search_toggle_button'),
                      constraints: const BoxConstraints(
                        minWidth: AriaSpacing.minTouchTarget,
                        minHeight: AriaSpacing.minTouchTarget,
                      ),
                      style: _manualSearchActive
                          ? IconButton.styleFrom(
                              backgroundColor: colors.primaryContainer,
                            )
                          : null,
                      icon: Icon(
                        Icons.travel_explore_rounded,
                        color: _manualSearchActive
                            ? colors.onPrimaryContainer
                            : colors.onSurfaceVariant,
                      ),
                      tooltip: _manualSearchActive
                          ? 'Manual Web Search: ON (Tap to toggle)'
                          : 'Search Web',
                      onPressed: () {
                        setState(() {
                          _manualSearchActive = !_manualSearchActive;
                        });
                      },
                    ),
                  ),
                  Expanded(
                    child: AriaFocusGlow(
                      focusNode: _inputFocusNode,
                      borderRadius: BorderRadius.circular(AriaRadius.xxl),
                      backgroundColor: _manualSearchActive
                          ? colors.primaryContainer.withValues(alpha: 0.28)
                          : colors.surfaceContainerLow,
                      child: TextField(
                        controller: _textController,
                        focusNode: _inputFocusNode,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _sendMessage(),
                        decoration: InputDecoration(
                          hintText: _manualSearchActive
                              ? 'Search the web with local Gemma...'
                              : (isModelLoaded
                                    ? 'Ask anything on-device...'
                                    : 'Load model to start chatting...'),
                          filled: false,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  AriaTactileScale(
                    child: AppVoiceMicButton(
                      voiceState: voiceState,
                      tooltip: voiceState.isRecording
                          ? 'Stop Recording'
                          : 'Voice Input',
                      onPressed: () => ref
                          .read(aiChatVoiceConversationProvider.notifier)
                          .toggleMicTurn(),
                    ),
                  ),
                  const SizedBox(width: 4),
                  AriaAnimatedSwitcher(
                    duration: AriaMotion.fast,
                    child: chatState.isGenerating
                        ? AriaTactileScale(
                            key: const ValueKey('aichat_stop_btn'),
                            child: SizedBox(
                              width: AriaSpacing.minTouchTarget,
                              height: AriaSpacing.minTouchTarget,
                              child: IconButton.filled(
                                tooltip: 'Stop generating',
                                style: IconButton.styleFrom(
                                  backgroundColor: colors.error,
                                  foregroundColor: colors.onError,
                                ),
                                icon: const Icon(Icons.stop_rounded, size: 20),
                                onPressed: () {
                                  ref
                                      .read(aiChatProvider.notifier)
                                      .cancelGeneration();
                                },
                              ),
                            ),
                          )
                        : AriaTactileScale(
                            key: const ValueKey('aichat_send_btn'),
                            child: SizedBox(
                              width: AriaSpacing.minTouchTarget,
                              height: AriaSpacing.minTouchTarget,
                              child: IconButton.filled(
                                tooltip: 'Send prompt',
                                icon: const Icon(
                                  Icons.arrow_upward_rounded,
                                  size: 20,
                                ),
                                onPressed: _sendMessage,
                              ),
                            ),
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

class _EditorialPromptTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String promptPreview;
  final VoidCallback onTap;

  const _EditorialPromptTile({
    required this.icon,
    required this.title,
    required this.promptPreview,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);

    return AriaTactileScale(
      pressedScale: 0.98,
      child: Material(
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AriaRadius.lg),
          side: BorderSide(color: tokens.luminousBorder, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AriaRadius.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.all(AriaSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(icon, size: 17, color: colors.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    promptPreview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textHeightBehavior:
                        AriaTypography.multilingualHeightBehavior,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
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

class _AssistantAttachmentTile extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final Color iconFg;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _AssistantAttachmentTile({
    required this.icon,
    required this.iconBg,
    required this.iconFg,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AriaRadius.md),
      ),
      leading: CircleAvatar(
        backgroundColor: iconBg,
        child: Icon(icon, color: iconFg, size: 20),
      ),
      title: Text(title, style: Theme.of(context).textTheme.titleSmall),
      subtitle: Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
      onTap: onTap,
    );
  }
}
