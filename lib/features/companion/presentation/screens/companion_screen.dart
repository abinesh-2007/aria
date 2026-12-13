import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/ai/ai_mode.dart';
import '../../../../core/ai/ai_prompt_manager.dart';
import '../../../../core/ai/companion_personality.dart';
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
import '../../../../shared/providers/shared_providers.dart';
import '../../../../shared/widgets/app_attachment_preview.dart';
import '../../../../shared/widgets/app_chat_bubble.dart';
import '../../../../shared/widgets/app_search_status_indicator.dart';
import '../../../../shared/widgets/app_voice_panel.dart';
import '../../../../shared/widgets/app_voice_settings_sheet.dart';
import '../../../../shared/widgets/app_voice_turn_banner.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../../ai_models/presentation/controllers/model_manager_controller.dart';
import '../controllers/companion_chat_controller.dart';

/// Dedicated Companion Mode chat and interaction screen — ARIA's warm emotional center.
///
/// Uses the shared on-device Gemma 4 E2B engine with Companion-specific
/// system prompts, personality styling, and isolated conversation history.
class CompanionScreen extends ConsumerStatefulWidget {
  const CompanionScreen({super.key});

  @override
  ConsumerState<CompanionScreen> createState() => _CompanionScreenState();
}

class _CompanionScreenState extends ConsumerState<CompanionScreen>
    with WidgetsBindingObserver {
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  bool _manualSearchActive = false;
  bool _readinessExpanded = false;
  bool _showScrollToBottom = false;
  String? _lastAutoSpokenMessageId;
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
      if (mounted) {
        ref
            .read(companionVoiceConversationProvider.notifier)
            .handleAppBackgrounded();
        ref.read(companionVoiceProvider.notifier).stopSpeaking();
        ref.read(companionChatProvider.notifier).flushPendingPersist();
      } else {
        _ttsService?.stop();
      }
    } else if (state == AppLifecycleState.resumed && mounted) {
      ref.read(companionChatProvider.notifier).syncRuntimeLifecycleOnResume();
      ref.read(modelManagerProvider.notifier).syncLoadedStateFromRuntime();
      final chatState = ref.read(companionChatProvider);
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
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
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

  void _handleSend([String? overrideText]) {
    final text = overrideText ?? _inputController.text;
    final chatState = ref.read(companionChatProvider);
    if (text.trim().isEmpty && chatState.pendingAttachments.isEmpty) return;
    // Interrupt any active TTS playback immediately when the user sends a new message
    if (ref.read(companionVoiceProvider).isTtsSpeaking) {
      ref.read(companionVoiceProvider.notifier).stopSpeaking();
    }
    final forceSearch = _manualSearchActive;
    if (_manualSearchActive) {
      setState(() => _manualSearchActive = false);
    }
    if (overrideText == null) {
      _inputController.clear();
    }
    ref
        .read(companionChatProvider.notifier)
        .sendMessage(text, forceSearch: forceSearch);
    _scrollToBottom(force: true);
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

  IconData _resolveCompanionAvatarIcon(String? avatarPref) {
    final lower = (avatarPref ?? '').toLowerCase();
    if (lower.contains('bot') || lower.contains('android')) {
      return Icons.smart_toy_rounded;
    }
    if (lower.contains('sphere') ||
        lower.contains('energy') ||
        lower.contains('orb')) {
      return Icons.blur_circular_rounded;
    }
    if (lower.contains('mask') || lower.contains('minimal')) {
      return Icons.face_retouching_natural_rounded;
    }
    if (lower.contains('fox') || lower.contains('pet')) {
      return Icons.pets_rounded;
    }
    return Icons.auto_awesome_rounded;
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

  void _showAttachmentPicker(String companionName) {
    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final tokens = AriaThemeTokens.of(ctx);
        final colors = Theme.of(ctx).colorScheme;
        return AppBottomSheet(
          title: 'Share Media with $companionName',
          subtitle: 'Photos, documents, and short clips stay on your device.',
          icon: Icons.add_photo_alternate_rounded,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _AttachmentOptionTile(
                icon: Icons.camera_alt_outlined,
                iconBg: colors.primaryContainer,
                iconFg: colors.onPrimaryContainer,
                title: 'Take Photo',
                subtitle: 'Capture a moment to share with $companionName',
                onTap: () async {
                  Navigator.pop(ctx);
                  final picker = ref.read(mediaPickerServiceProvider);
                  final input = await picker.captureImageWithCamera();
                  if (input != null && mounted) {
                    await ref
                        .read(companionChatProvider.notifier)
                        .attachMedia(input);
                  }
                },
              ),
              _AttachmentOptionTile(
                icon: Icons.photo_library_outlined,
                iconBg: colors.secondaryContainer,
                iconFg: colors.onSecondaryContainer,
                title: 'Choose from Gallery',
                subtitle: 'Select a saved picture from your device',
                onTap: () async {
                  Navigator.pop(ctx);
                  final picker = ref.read(mediaPickerServiceProvider);
                  final input = await picker.pickImageFromGallery();
                  if (input != null && mounted) {
                    await ref
                        .read(companionChatProvider.notifier)
                        .attachMedia(input);
                  }
                },
              ),
              _AttachmentOptionTile(
                icon: Icons.picture_as_pdf_rounded,
                iconBg: tokens.error.container,
                iconFg: tokens.error.onContainer,
                title: 'Attach PDF Document',
                subtitle: 'Explore a PDF together on-device',
                onTap: () async {
                  Navigator.pop(ctx);
                  final picker = ref.read(mediaPickerServiceProvider);
                  final input = await picker.pickPdfDocument();
                  if (input != null && mounted) {
                    await ref
                        .read(companionChatProvider.notifier)
                        .attachMedia(input);
                  }
                },
              ),
              _AttachmentOptionTile(
                icon: Icons.description_rounded,
                iconBg: tokens.info.container,
                iconFg: tokens.info.onContainer,
                title: 'Attach Text File (TXT / MD)',
                subtitle: 'Share notes or text files with $companionName',
                onTap: () async {
                  Navigator.pop(ctx);
                  final picker = ref.read(mediaPickerServiceProvider);
                  final input = await picker.pickTextDocument();
                  if (input != null && mounted) {
                    await ref
                        .read(companionChatProvider.notifier)
                        .attachMedia(input);
                  }
                },
              ),
              _AttachmentOptionTile(
                icon: Icons.videocam_rounded,
                iconBg: colors.tertiaryContainer,
                iconFg: colors.onTertiaryContainer,
                title: 'Attach Video (MP4 / MOV)',
                subtitle: 'Share a short video (up to 120s) to talk about',
                onTap: () async {
                  Navigator.pop(ctx);
                  final picker = ref.read(mediaPickerServiceProvider);
                  try {
                    final input = await picker.pickVideoFile();
                    if (input != null && mounted) {
                      await ref
                          .read(companionChatProvider.notifier)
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

  void _showCompanionHistory(String companionName) {
    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) {
        return Consumer(
          builder: (context, sheetRef, _) {
            final state = sheetRef.watch(companionChatProvider);
            final sessions = state.conversations;
            final colors = Theme.of(context).colorScheme;
            final tokens = AriaThemeTokens.of(context);

            return AppBottomSheet(
              title: '$companionName\'s Conversations',
              subtitle:
                  '${sessions.length} saved session${sessions.length == 1 ? '' : 's'} on this device',
              icon: Icons.history_rounded,
              footer: AppButton(
                label: 'Start New Conversation',
                icon: Icons.add_comment_outlined,
                width: double.infinity,
                onPressed: () {
                  sheetRef.read(companionChatProvider.notifier).startNewChat();
                  Navigator.pop(ctx);
                },
              ),
              child: sessions.isEmpty
                  ? const AppEmptyState(
                      icon: Icons.forum_outlined,
                      title: 'No Conversations Yet',
                      subtitle:
                          'Your chats with your companion will appear here automatically.',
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
                                      ? colors.secondary
                                      : tokens.subtleBorder,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  onTap: () {
                                    sheetRef
                                        .read(companionChatProvider.notifier)
                                        .selectConversation(session.id);
                                    Navigator.pop(ctx);
                                  },
                                  leading: CircleAvatar(
                                    radius: 18,
                                    backgroundColor: isActive
                                        ? colors.secondary
                                        : colors.surfaceContainerHigh,
                                    child: Icon(
                                      isActive
                                          ? Icons.chat_bubble_rounded
                                          : Icons.chat_bubble_outline_rounded,
                                      size: 16,
                                      color: isActive
                                          ? colors.onSecondary
                                          : colors.onSurfaceVariant,
                                    ),
                                  ),
                                  title: session.title,
                                  subtitle:
                                      '${session.messages.length} messages • ${_formatTimestamp(session.updatedAt)}',
                                  trailing: IconButton(
                                    tooltip: 'Delete conversation',
                                    icon: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 20,
                                      color: colors.error,
                                    ),
                                    onPressed: () async {
                                      final confirmed =
                                          await AppConfirmDialog.show(
                                            context: ctx,
                                            title: 'Delete Conversation?',
                                            content:
                                                'Remove "${session.title}" from this device?',
                                            confirmLabel: 'Delete',
                                            isDestructive: true,
                                          );
                                      if (confirmed == true) {
                                        sheetRef
                                            .read(
                                              companionChatProvider.notifier,
                                            )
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
        );
      },
    );
  }

  /// Derives a single, honest real-time status summary for the header & status strip.
  /// Never fabricates listening or speaking activity when idle.
  ({String label, StatusType type, IconData icon}) _computeLiveStatus({
    required ModelManagerState modelState,
    required VoiceState voiceState,
    required VoiceConversationState voiceConversation,
    required bool isGenerating,
    required SearchExecutionState searchState,
    bool isOfflineOnly = false,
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
        icon: Icons.auto_awesome_rounded,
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
          label: isOfflineOnly ? 'Ready • Offline' : 'ARIA is ready',
          type: StatusType.success,
          icon: Icons.check_circle_outline_rounded,
        );
      case ModelReadinessStatus.loading:
        return (
          label: 'Loading AI model...',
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
          label: 'Model load failed • Retry',
          type: StatusType.error,
          icon: Icons.error_outline_rounded,
        );
      case ModelReadinessStatus.unavailable:
        if (!modelState.selectedModel.isDownloaded) {
          return (
            label: 'Model not installed',
            type: StatusType.warning,
            icon: Icons.download_for_offline_outlined,
          );
        }
        return (
          label: 'Model standby',
          type: StatusType.standby,
          icon: Icons.memory_rounded,
        );
    }
  }

  Widget _buildReadinessDrawer({
    required BuildContext context,
    required ModelManagerState modelState,
    required int pendingMemoryCount,
    required String companionName,
  }) {
    final selected = modelState.selectedModel;
    final status = modelState.readinessStatus;

    final String subtitle;
    final String? actionLabel;
    final VoidCallback? onAction;

    switch (status) {
      case ModelReadinessStatus.ready:
        subtitle = 'On-device AI is loaded and ready for $companionName.';
        actionLabel = 'Manage Models';
        onAction = () => context.push(AppConstants.routeModelManager);
      case ModelReadinessStatus.loading:
        subtitle = 'Preparing local weights on this device...';
        actionLabel = null;
        onAction = null;
      case ModelReadinessStatus.unloadedByPolicy:
        subtitle = 'Paused in background to save memory. Tap to reload.';
        actionLabel = 'Reload Model';
        onAction = () => ref
            .read(modelManagerProvider.notifier)
            .ensureModelLoadedForConversation(allowRetryAfterFailure: true);
      case ModelReadinessStatus.loadFailed:
        subtitle =
            'Could not load the local model. Retry or check Model Manager.';
        actionLabel = 'Retry Load';
        onAction = () => ref
            .read(modelManagerProvider.notifier)
            .ensureModelLoadedForConversation(allowRetryAfterFailure: true);
      case ModelReadinessStatus.unavailable:
        subtitle = selected.isDownloaded
            ? 'Model is downloaded on device. Load it to start chatting.'
            : 'Install an on-device AI model to chat offline with $companionName.';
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
                    showVoiceSettingsSheet(context, modeName: 'Companion'),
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
                avatar: const Icon(Icons.auto_awesome_outlined, size: 16),
                label: const Text('Persona'),
                onPressed: () =>
                    context.push(AppConstants.routeCompanionCustomization),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState({
    required BuildContext context,
    required String companionName,
    required String? userName,
    required CompanionPersonality personality,
    required ModelManagerState modelState,
    required ({String label, StatusType type, IconData icon}) liveStatus,
    required String? seededGreeting,
    required AriaCoreQuality? coreQualityOverride,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isLoaded = modelState.selectedModel.isLoaded;
    final isDownloaded = modelState.selectedModel.isDownloaded;
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final coreSize = viewportHeight < 680 ? 172.0 : null;
    final reducedMotion = AriaMotion.isReducedMotion(context);

    final cleanUser = userName?.trim() ?? '';
    final hasPersonalizedName =
        cleanUser.isNotEmpty && cleanUser.toLowerCase() != 'user';
    final greetingHeadline = hasPersonalizedName
        ? 'Hey $cleanUser, I\'m $companionName'
        : 'Hi, I\'m $companionName';
    final warmSubtitle =
        (seededGreeting != null && seededGreeting.trim().isNotEmpty)
        ? seededGreeting.trim()
        : 'Your warm, private on-device companion for English, Tamil, Tanglish & Hindi.';

    final starters = <(IconData, String)>[
      (Icons.wb_sunny_outlined, 'Hey $companionName! How are you?'),
      (Icons.nights_stay_outlined, 'Help me unwind and plan my evening'),
      (Icons.auto_stories_outlined, 'எனக்கு ஒரு நல்ல கதை சொல்லு'),
      (Icons.explore_outlined, 'What can we explore together today?'),
    ];

    return Container(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.45),
          radius: 1.05,
          colors: [
            tokens.coreGlow.withValues(alpha: isDark ? 0.14 : 0.11),
            tokens.corePrimary.withValues(alpha: isDark ? 0.05 : 0.04),
            colors.surface.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.48, 1.0],
        ),
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: AriaLayout.horizontalGutter(context),
            vertical: AriaSpacing.lg,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Atmospheric 3D Living Intelligence Centerpiece
                Stack(
                  alignment: Alignment.center,
                  children: [
                    IgnorePointer(
                      child: Container(
                        width: (coreSize ?? AriaCoreSizePreset.heroLarge.diameter) +
                            28,
                        height:
                            (coreSize ?? AriaCoreSizePreset.heroLarge.diameter) +
                            28,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              tokens.corePrimary.withValues(
                                alpha: isDark ? 0.16 : 0.10,
                              ),
                              tokens.coreSecondary.withValues(
                                alpha: isDark ? 0.06 : 0.04,
                              ),
                              Colors.transparent,
                            ],
                            stops: const [0.0, 0.56, 1.0],
                          ),
                        ),
                      ),
                    ),
                    LiveAriaCore(
                      mode: AiMode.companion,
                      sizePreset: AriaCoreSizePreset.heroLarge,
                      size: coreSize,
                      interactive: true,
                      qualityOverride: coreQualityOverride,
                      onTap: () => setState(
                        () => _readinessExpanded = !_readinessExpanded,
                      ),
                    ),
                  ],
                ),
                if (!reducedMotion) ...[
                  const SizedBox(height: AriaSpacing.xs),
                  Text(
                    'Drag to orbit • Tap for status',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant.withValues(alpha: 0.78),
                      letterSpacing: 0.25,
                    ),
                  ),
                ],
                const SizedBox(height: AriaSpacing.md),
                Text(
                  greetingHeadline,
                  textAlign: TextAlign.center,
                  textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.25,
                  ),
                ),
                const SizedBox(height: AriaSpacing.sm),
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
                    AppStatusBadge(
                      label: '${personality.displayName} • On-device',
                      type: StatusType.localAI,
                      showDot: false,
                      icon: Icons.favorite_outline_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: AriaSpacing.md),
                Text(
                  warmSubtitle,
                  textAlign: TextAlign.center,
                  textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                  style: AriaTypography.multilingualBody(
                    theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                    isIndic: AriaTypography.containsIndicScript(warmSubtitle),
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
                        ? 'AI model is on standby'
                        : 'Install an offline AI model',
                    subtitle: isDownloaded
                        ? 'Load ${modelState.selectedModel.name} to start a conversation.'
                        : 'Download Gemma 4 E2B once to chat privately offline.',
                    child: Padding(
                      padding: const EdgeInsets.only(top: AriaSpacing.sm),
                      child: AppButton(
                        label:
                            modelState.readinessStatus ==
                                    ModelReadinessStatus.loadFailed ||
                                modelState.readinessStatus ==
                                    ModelReadinessStatus.unloadedByPolicy
                            ? 'Reload AI Model'
                            : 'Open Model Manager',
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
                    'Try saying',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                const SizedBox(height: AriaSpacing.sm),
                Wrap(
                  spacing: AriaSpacing.sm,
                  runSpacing: AriaSpacing.sm,
                  children: [
                    for (final starter in starters)
                      _StarterPromptChip(
                        icon: starter.$1,
                        label: starter.$2,
                        accentColor: colors.secondary,
                        onTap: () => _handleSend(starter.$2),
                      ),
                  ],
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
    final userProfile = ref.watch(currentUserProvider);
    final promptConfig = ref.watch(promptConfigurationProvider);
    final companionName = userProfile?.companionNickname ?? 'Aria';
    final companionIcon = _resolveCompanionAvatarIcon(
      userProfile?.companionAvatar,
    );
    final personality = promptConfig.companionPersonality;

    // Watch only non-message metadata in the outer Scaffold so 48 ms token
    // streaming ticks only rebuild the isolated message-list Consumer below.
    final voiceState = ref.watch(companionVoiceProvider);
    final voiceConversation = ref.watch(companionVoiceConversationProvider);
    final chatState = ref.watch(
      companionChatProvider.select(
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
    final isModelLoaded = modelState.selectedModel.isLoaded;
    final searchSettings = ref.watch(searchSettingsProvider);
    final isOfflineOnly =
        !searchSettings.isEnabled || searchSettings.strictOnDeviceOnly;
    final memoryState = ref.watch(memoryManagerProvider);
    final pendingMemoryCount = memoryState.pendingSuggestions.length;
    final pendingVisual = memoryState.pendingSuggestions
        .where((m) => m.isVisual)
        .firstOrNull;

    final liveStatus = _computeLiveStatus(
      modelState: modelState,
      voiceState: voiceState,
      voiceConversation: voiceConversation,
      isGenerating: chatState.isGenerating,
      searchState: chatState.searchState,
      isOfflineOnly: isOfflineOnly,
    );

    // Coordinate real-time interruption on conversation switch and guarded
    // auto-speech when a newly generated Companion response completes.
    ref.listen(companionChatProvider, (prev, next) {
      if (prev != null &&
          prev.activeConversationId != next.activeConversationId) {
        if (ref.read(companionVoiceProvider).isTtsSpeaking) {
          ref.read(companionVoiceProvider.notifier).stopSpeaking();
        }
        return;
      }

      if (prev?.isGenerating == true && !next.isGenerating) {
        final currentTurn = ref.read(companionVoiceConversationProvider);
        if (currentTurn.phase == VoiceTurnPhase.thinking ||
            currentTurn.phase == VoiceTurnPhase.speaking) {
          return; // VoiceConversationController handles spoken reply for voice turns
        }
        final currentVoice = ref.read(companionVoiceProvider);
        final autoSpeak =
            currentVoice.ttsVoiceConfig?.autoSpeakResponses ?? false;
        if (!autoSpeak || currentVoice.isRecording) return;
        if (next.messages.isEmpty) return;

        final lastMsg = next.messages.last;
        final hasValidatedSpeechText =
            lastMsg.speechText != null && lastMsg.speechText!.trim().isNotEmpty;
        if (lastMsg.sender != ChatSender.companion ||
            !hasValidatedSpeechText ||
            lastMsg.id == _lastAutoSpokenMessageId ||
            lastMsg.id.contains('_err_')) {
          return;
        }

        _lastAutoSpokenMessageId = lastMsg.id;
        ref
            .read(companionVoiceProvider.notifier)
            .speakMessage(
              lastMsg.speechText!,
              speechMetadata: lastMsg.speechMetadata,
              messageId: lastMsg.id,
              detectedLanguage: lastMsg.detectedLanguage,
              hasFactualSearchSources:
                  lastMsg.searchSources != null &&
                  lastMsg.searchSources!.isNotEmpty,
            );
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
                Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    if (chatState.hasUserMessages)
                      LiveAriaCore(
                        mode: AiMode.companion,
                        sizePreset: AriaCoreSizePreset.compactChat,
                        size: 36,
                        interactive: false,
                        excludeSemantics: true,
                        qualityOverride: coreQualityOverride,
                      )
                    else
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: colors.secondaryContainer,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: colors.secondary.withValues(alpha: 0.36),
                            width: 1,
                          ),
                        ),
                        child: Icon(
                          companionIcon,
                          size: 19,
                          color: colors.onSecondaryContainer,
                        ),
                      ),
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: isModelLoaded
                            ? tokens.success.color
                            : tokens.warning.color,
                        shape: BoxShape.circle,
                        border: Border.all(color: colors.surface, width: 2),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              companionName,
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.secondaryContainer,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              personality.shortLabel,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onSecondaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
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
            tooltip: 'Companion History',
            icon: const Icon(Icons.history_rounded),
            onPressed: () => _showCompanionHistory(companionName),
          ),
          IconButton(
            tooltip: 'New Companion Chat',
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: () {
              ref.read(companionChatProvider.notifier).startNewChat();
            },
          ),
          PopupMenuButton<String>(
            tooltip: 'More options',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (val) {
              if (val == 'clear') {
                AppConfirmDialog.show(
                  context: context,
                  title: 'Clear Companion Chat?',
                  content:
                      'This will reset the active dialogue with $companionName.',
                  confirmLabel: 'Clear',
                  isDestructive: true,
                ).then((confirmed) {
                  if (confirmed == true) {
                    ref.read(companionVoiceProvider.notifier).stopSpeaking();
                    ref
                        .read(companionChatProvider.notifier)
                        .clearCurrentConversation();
                  }
                });
              } else if (val == 'persona') {
                context.push(AppConstants.routeCompanionCustomization);
              } else if (val == 'memory') {
                context.push(AppConstants.routeMemory);
              } else if (val == 'voice') {
                showVoiceSettingsSheet(context, modeName: 'Companion');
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
                value: 'persona',
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome_outlined, size: 20),
                    SizedBox(width: 10),
                    Text('Customize Persona'),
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
              PopupMenuItem(
                value: 'clear',
                child: Row(
                  children: [
                    Icon(
                      Icons.delete_outline_rounded,
                      size: 20,
                      color: colors.error,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Clear Conversation',
                      style: TextStyle(color: colors.error),
                    ),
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
            // Consolidated, compact priority status strip (never stacks 6+ banners)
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
                                        'Preparing AI model for $companionName...',
                                      ModelReadinessStatus.unloadedByPolicy =>
                                        'Model paused to save memory. Tap to reload.',
                                      ModelReadinessStatus.loadFailed =>
                                        'Couldn\'t load AI model. Tap to retry.',
                                      ModelReadinessStatus.unavailable =>
                                        modelState.selectedModel.isDownloaded
                                            ? '${modelState.selectedModel.name} is standby. Tap to load.'
                                            : 'Install an offline AI model to chat.',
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
                companionName: companionName,
              ),
            ),

            // Chat Message List (isolated Consumer so streaming ticks do not rebuild Scaffold)
            Expanded(
              child: Stack(
                children: [
                  Consumer(
                    builder: (context, listRef, _) {
                      final messages = listRef.watch(
                        companionChatProvider.select((s) => s.messages),
                      );
                      final isGenerating = listRef.watch(
                        companionChatProvider.select((s) => s.isGenerating),
                      );
                      final voiceState = listRef.watch(companionVoiceProvider);

                      listRef.listen(
                        companionChatProvider.select(
                          (s) => s.messages.isEmpty ? '' : s.messages.last.text,
                        ),
                        (prev, next) {
                          if (prev != next && _isNearBottom()) {
                            _scrollToBottom(immediate: true);
                          }
                        },
                      );

                      final isFreshHeroState = messages.every(
                        (m) => m.sender != ChatSender.user,
                      );
                      final seededGreeting =
                          messages.isNotEmpty &&
                              messages.first.sender == ChatSender.companion
                          ? messages.first.text
                          : null;

                      if (isFreshHeroState) {
                        return _buildEmptyState(
                          context: context,
                          companionName: companionName,
                          userName: userProfile?.displayName,
                          personality: personality,
                          modelState: modelState,
                          liveStatus: liveStatus,
                          seededGreeting: seededGreeting,
                          coreQualityOverride: coreQualityOverride,
                        );
                      }

                      return ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.only(top: 12, bottom: 16),
                        itemCount: messages.length,
                        itemBuilder: (context, index) {
                          final msg = messages[index];
                          final isStreamingCurrent =
                              isGenerating && index == messages.length - 1;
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
                            companionName: companionName,
                            companionIcon: companionIcon,
                            isStreaming: isStreamingCurrent,
                            onSpeak: isStreamingCurrent
                                ? null
                                : () {
                                    if (isSpk) {
                                      listRef
                                          .read(companionVoiceProvider.notifier)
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
                                          .read(companionVoiceProvider.notifier)
                                          .speakMessage(
                                            toSpeak,
                                            speechMetadata: msg.speechMetadata,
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
                          heroTag: 'companion_scroll_bottom',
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
                  ? () => ref
                        .read(companionChatProvider.notifier)
                        .retryLastSearch()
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

            // Generating status strip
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
                        color: colors.secondary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$companionName is replying...',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontStyle: FontStyle.italic,
                          color: colors.secondary,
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
                          ref
                              .read(companionChatProvider.notifier)
                              .cancelGeneration();
                        },
                        child: const Text('Stop'),
                      ),
                    ),
                  ],
                ),
              ),

            // Visual Memory Approval Prompt (when user shares a memorable photo)
            if (pendingVisual != null)
              Container(
                margin: const EdgeInsets.symmetric(
                  horizontal: AriaSpacing.md,
                  vertical: AriaSpacing.xs,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: colors.secondaryContainer.withAlpha(130),
                  borderRadius: BorderRadius.circular(AriaRadius.md),
                  border: Border.all(color: colors.secondary.withAlpha(90)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.photo_camera_back_rounded,
                          size: 18,
                          color: colors.secondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Save Visual Memory?',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: colors.secondary,
                                ),
                              ),
                              Text(
                                pendingVisual.content,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => ref
                              .read(memoryManagerProvider.notifier)
                              .rejectSuggestion(pendingVisual.id),
                          child: const Text('Dismiss'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: () => ref
                              .read(memoryManagerProvider.notifier)
                              .approveSuggestion(pendingVisual.id),
                          child: const Text('Save'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

            // Voice Turn Status Banner
            AppVoiceTurnBanner(
              conversationState: voiceConversation,
              onCancelTurn: () => ref
                  .read(companionVoiceConversationProvider.notifier)
                  .cancelTurn(),
              onStopSpeaking: () => ref
                  .read(companionVoiceConversationProvider.notifier)
                  .stopSpeaking(),
              onOpenModelManager: () =>
                  context.push(AppConstants.routeModelManager),
              onDismiss: () => ref
                  .read(companionVoiceConversationProvider.notifier)
                  .clearStatus(),
            ),

            // Voice State & Live Recording Panel
            AppVoicePanel(
              voiceState: voiceState,
              onStopRecording: () => ref
                  .read(companionVoiceConversationProvider.notifier)
                  .stopAndTranscribeTurn(),
              onCancelRecording: () => ref
                  .read(companionVoiceConversationProvider.notifier)
                  .cancelTurn(),
              onPlayRecordedAudio: () =>
                  ref.read(companionVoiceProvider.notifier).playRecordedAudio(),
              onPlaySpeakerTest: () => ref
                  .read(companionVoiceProvider.notifier)
                  .playSpeakerTestTone(),
              onStopPlayback: () =>
                  ref.read(companionVoiceProvider.notifier).stopPlayback(),
              onClearError: () =>
                  ref.read(companionVoiceProvider.notifier).clearError(),
              onSendTranscript: () => ref
                  .read(companionVoiceConversationProvider.notifier)
                  .submitPendingTranscript(),
              onDiscardTranscript: () => ref
                  .read(companionVoiceConversationProvider.notifier)
                  .cancelTurn(),
              onRetryRecording: () => ref
                  .read(companionVoiceConversationProvider.notifier)
                  .startVoiceTurn(),
              onUpdateTranscript: (newText) => ref
                  .read(companionVoiceProvider.notifier)
                  .updatePendingTranscript(newText),
              onStopSpeaking: () => ref
                  .read(companionVoiceConversationProvider.notifier)
                  .stopSpeaking(),
            ),

            // Media Attachment Preview Strip
            AppAttachmentPreview(
              attachments: chatState.pendingAttachments,
              isProcessing: chatState.isProcessingAttachment,
              processingMessage: chatState.processingMessage,
              errorMessage: chatState.attachmentError,
              onRemove: (id) => ref
                  .read(companionChatProvider.notifier)
                  .removePendingAttachment(id),
              onTapAttachment: (attachment) {
                showDocumentPreviewSheet(
                  context: context,
                  attachment: attachment,
                  onPageRangeChanged: (start, end) {
                    ref
                        .read(companionChatProvider.notifier)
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

            // Luminous Multi-line Composer with AriaFocusGlow & AriaTactileScale (>=48dp targets)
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
                        Icons.add_circle_outline_rounded,
                        color: colors.secondary,
                      ),
                      tooltip: 'Share Media with $companionName',
                      onPressed: () => _showAttachmentPicker(companionName),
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
                      focusedBorderColor: _manualSearchActive
                          ? colors.primary
                          : colors.secondary,
                      glowColor: _manualSearchActive
                          ? tokens.focusGlow
                          : colors.secondary,
                      backgroundColor: _manualSearchActive
                          ? colors.primaryContainer.withValues(alpha: 0.28)
                          : colors.surfaceContainerLow,
                      child: TextField(
                        controller: _inputController,
                        focusNode: _inputFocusNode,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _handleSend(),
                        decoration: InputDecoration(
                          hintText: _manualSearchActive
                              ? 'Search web with $companionName...'
                              : 'Talk to $companionName...',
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
                          : 'Talk with $companionName (Voice Input)',
                      onPressed: () => ref
                          .read(companionVoiceConversationProvider.notifier)
                          .toggleMicTurn(),
                    ),
                  ),
                  const SizedBox(width: 4),
                  AriaAnimatedSwitcher(
                    duration: AriaMotion.fast,
                    child: chatState.isGenerating
                        ? AriaTactileScale(
                            key: const ValueKey('companion_stop_btn'),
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
                                      .read(companionChatProvider.notifier)
                                      .cancelGeneration();
                                },
                              ),
                            ),
                          )
                        : AriaTactileScale(
                            key: const ValueKey('companion_send_btn'),
                            enabled: !modelState.isLoading,
                            child: SizedBox(
                              width: AriaSpacing.minTouchTarget,
                              height: AriaSpacing.minTouchTarget,
                              child: IconButton.filled(
                                tooltip: 'Send message',
                                icon: const Icon(Icons.send_rounded, size: 20),
                                onPressed: modelState.isLoading
                                    ? null
                                    : _handleSend,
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

class _StarterPromptChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color accentColor;
  final VoidCallback onTap;

  const _StarterPromptChip({
    required this.icon,
    required this.label,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);

    return AriaTactileScale(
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
            constraints: const BoxConstraints(
              minHeight: AriaSpacing.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 17, color: accentColor),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: AriaTypography.multilingualBody(
                        theme.textTheme.labelLarge?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                        isIndic: AriaTypography.containsIndicScript(label),
                      ),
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

class _AttachmentOptionTile extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final Color iconFg;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _AttachmentOptionTile({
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
