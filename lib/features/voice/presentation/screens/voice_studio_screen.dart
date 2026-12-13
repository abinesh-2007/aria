import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/ai/ai_mode.dart';
import '../../../../core/aria_core/aria_core.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/design_system.dart';
import '../../../../core/voice/audio_permission_service.dart';
import '../../../../core/voice/voice_conversation_controller.dart';
import '../../../../core/voice/voice_pack_manager_controller.dart';
import '../../../../core/voice/voice_state_manager.dart';
import '../../../../core/voice/voice_state_models.dart';
import '../../../../shared/models/chat_message.dart';
import '../../../../shared/widgets/app_voice_settings_sheet.dart';
import '../../../../shared/widgets/app_voice_turn_banner.dart';
import '../../../../shared/widgets/shared_widgets.dart';
import '../../../ai_chat/presentation/controllers/ai_chat_controller.dart';
import '../../../ai_models/presentation/controllers/model_manager_controller.dart';
import '../../../companion/presentation/controllers/companion_chat_controller.dart';

bool get _isFlutterTest =>
    !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

enum _StudioDisplayState {
  idle,
  preparingMic,
  listening,
  transcribing,
  thinking,
  generating,
  speaking,
  paused,
  error,
}

/// Cinematic, voice-first immersive experience for ARIA offline conversations.
///
/// Places the interactive 3D [LiveAriaCore] centerpiece at the heart of the
/// stage, reacting exclusively to real microphone, Whisper STT, LiteRT-LM,
/// and offline TTS states — never fabricated audio activity.
class VoiceStudioScreen extends ConsumerStatefulWidget {
  const VoiceStudioScreen({super.key});

  @override
  ConsumerState<VoiceStudioScreen> createState() => _VoiceStudioScreenState();
}

class _VoiceStudioScreenState extends ConsumerState<VoiceStudioScreen>
    with WidgetsBindingObserver {
  AiMode _activeMode = AiMode.companion;
  bool _isPaused = false;
  bool _isHoldToTalkActive = false;
  AudioPermissionStatus _micPermissionStatus =
      AudioPermissionStatus.undetermined;

  String get _modeLabel =>
      _activeMode == AiMode.companion ? 'Companion' : 'AI Chat';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!_isFlutterTest && !kIsWeb && Platform.isAndroid) {
      unawaited(_refreshMicPermission());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      final convProvider = _activeMode == AiMode.companion
          ? companionVoiceConversationProvider
          : aiChatVoiceConversationProvider;
      unawaited(ref.read(convProvider.notifier).handleAppBackgrounded());
      if (mounted && (_isPaused || _isHoldToTalkActive)) {
        setState(() {
          _isPaused = false;
          _isHoldToTalkActive = false;
        });
      }
    } else if (state == AppLifecycleState.resumed) {
      if (!_isFlutterTest && !kIsWeb && Platform.isAndroid) {
        unawaited(_refreshMicPermission());
      }
    }
  }

  Future<void> _refreshMicPermission() async {
    final status = await ref
        .read(audioPermissionServiceProvider)
        .checkPermission();
    if (!mounted) return;
    if (_micPermissionStatus != status) {
      setState(() => _micPermissionStatus = status);
    }
  }

  Future<void> _requestMicPermissionAndRetry(
    VoiceConversationController convCtrl,
  ) async {
    final status = await ref
        .read(audioPermissionServiceProvider)
        .requestPermission();
    if (!mounted) return;
    setState(() => _micPermissionStatus = status);
    if (status == AudioPermissionStatus.granted) {
      await convCtrl.startVoiceTurn();
    }
  }

  static ChatMessage? _findLastBotMessage(
    List<ChatMessage> messages,
    ChatSender botSender,
  ) {
    for (int i = messages.length - 1; i >= 0; i--) {
      if (messages[i].sender == botSender &&
          messages[i].text.trim().isNotEmpty) {
        return messages[i];
      }
    }
    return null;
  }

  _StudioDisplayState _resolveDisplayState({
    required VoiceConversationState convState,
    required VoiceState voiceState,
    required bool isChatGenerating,
    required bool isChatStreamingTokens,
  }) {
    if (convState.phase == VoiceTurnPhase.error ||
        convState.phase == VoiceTurnPhase.missingModel ||
        voiceState.recordingStatus == VoiceRecordingStatus.error ||
        voiceState.recordingStatus == VoiceRecordingStatus.permissionDenied ||
        voiceState.recordingStatus ==
            VoiceRecordingStatus.permissionPermanentlyDenied) {
      return _StudioDisplayState.error;
    }
    if (convState.phase == VoiceTurnPhase.preparing ||
        voiceState.recordingStatus ==
            VoiceRecordingStatus.requestingPermission) {
      return _StudioDisplayState.preparingMic;
    }
    if (convState.phase == VoiceTurnPhase.listening || voiceState.isRecording) {
      return _StudioDisplayState.listening;
    }
    if (convState.phase == VoiceTurnPhase.transcribing ||
        voiceState.isTranscribing) {
      return _StudioDisplayState.transcribing;
    }
    if (isChatGenerating && isChatStreamingTokens) {
      return _StudioDisplayState.generating;
    }
    if (convState.phase == VoiceTurnPhase.thinking || isChatGenerating) {
      return _StudioDisplayState.thinking;
    }
    if (_isPaused &&
        (convState.phase == VoiceTurnPhase.speaking ||
            voiceState.isTtsSpeaking ||
            voiceState.playbackStatus == AudioPlaybackStatus.paused)) {
      return _StudioDisplayState.paused;
    }
    if (convState.phase == VoiceTurnPhase.speaking ||
        voiceState.isTtsSpeaking) {
      return _StudioDisplayState.speaking;
    }
    return _StudioDisplayState.idle;
  }

  VoiceActivityPhase _mapIndicatorPhase(_StudioDisplayState state) {
    return switch (state) {
      _StudioDisplayState.listening => VoiceActivityPhase.listening,
      _StudioDisplayState.preparingMic ||
      _StudioDisplayState.transcribing ||
      _StudioDisplayState.thinking ||
      _StudioDisplayState.generating => VoiceActivityPhase.thinking,
      _StudioDisplayState.speaking => VoiceActivityPhase.speaking,
      _StudioDisplayState.error => VoiceActivityPhase.muted,
      _StudioDisplayState.idle ||
      _StudioDisplayState.paused => VoiceActivityPhase.idle,
    };
  }

  (String title, String subtitle, StatusType badgeType) _stateCopy(
    _StudioDisplayState state,
    VoiceConversationState convState,
    VoiceState voiceState,
  ) {
    return switch (state) {
      _StudioDisplayState.idle => (
        'Ready to listen',
        'Tap or hold to speak offline in English, Tamil, or Hindi.',
        StatusType.localAI,
      ),
      _StudioDisplayState.preparingMic => (
        'Preparing microphone...',
        'Checking offline speech engine and microphone access.',
        StatusType.info,
      ),
      _StudioDisplayState.listening => (
        'Listening',
        'Speak naturally — tap Stop & Send or release when finished.',
        StatusType.error,
      ),
      _StudioDisplayState.transcribing => (
        'Transcribing...',
        'Converting your speech privately on-device with Whisper.',
        StatusType.info,
      ),
      _StudioDisplayState.thinking => (
        'Thinking...',
        'Understanding your voice turn locally with ARIA.',
        StatusType.info,
      ),
      _StudioDisplayState.generating => (
        'Generating...',
        'Streaming an offline reply from ARIA.',
        StatusType.localAI,
      ),
      _StudioDisplayState.speaking => (
        'Speaking',
        convState.statusDetail ?? 'Reading ARIA\'s response aloud offline.',
        StatusType.success,
      ),
      _StudioDisplayState.paused => (
        'Paused',
        'Voice playback is paused. Tap Resume, Start, or Interrupt.',
        StatusType.warning,
      ),
      _StudioDisplayState.error => (
        'Voice unavailable',
        convState.errorMessage ??
            voiceState.errorMessage ??
            'Check microphone permission or offline speech packs.',
        StatusType.error,
      ),
    };
  }

  String _formatDuration(int ms) {
    final totalSec = ms ~/ 1000;
    final min = totalSec ~/ 60;
    final sec = totalSec % 60;
    return '${min.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
  }

  String _sttLanguageLabel(String code) {
    return switch (code.toLowerCase()) {
      'en' => 'English',
      'ta' => 'Tamil / Tanglish',
      'hi' => 'Hindi / Hinglish',
      _ => 'Auto-detect',
    };
  }

  void _returnToText(BuildContext context) {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    context.go(
      _activeMode == AiMode.companion
          ? AppConstants.routeCompanion
          : AppConstants.routeChat,
    );
  }

  void _handlePrimaryVoiceAction(
    VoiceConversationController convCtrl,
    bool isListening,
  ) {
    if (!AriaMotion.isReducedMotion(context)) {
      unawaited(HapticFeedback.mediumImpact());
    }
    setState(() {
      _isPaused = false;
      _isHoldToTalkActive = false;
    });
    if (isListening) {
      unawaited(convCtrl.stopAndTranscribeTurn());
    } else {
      unawaited(convCtrl.startVoiceTurn());
    }
  }

  void _handleHoldStart(
    VoiceConversationController convCtrl,
    bool isListening,
    bool canStart,
  ) {
    if (isListening || !canStart) return;
    if (!AriaMotion.isReducedMotion(context)) {
      unawaited(HapticFeedback.mediumImpact());
    }
    setState(() {
      _isPaused = false;
      _isHoldToTalkActive = true;
    });
    unawaited(convCtrl.startVoiceTurn());
  }

  void _handleHoldEnd(VoiceConversationController convCtrl, bool isListening) {
    if (!_isHoldToTalkActive) return;
    setState(() => _isHoldToTalkActive = false);
    if (isListening) {
      unawaited(convCtrl.stopAndTranscribeTurn());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final isDark = theme.brightness == Brightness.dark;

    final convProvider = _activeMode == AiMode.companion
        ? companionVoiceConversationProvider
        : aiChatVoiceConversationProvider;
    final voiceProvider = _activeMode == AiMode.companion
        ? companionVoiceProvider
        : aiChatVoiceProvider;
    final chatProvider = _activeMode == AiMode.companion
        ? companionChatProvider
        : aiChatProvider;
    final botSender = _activeMode == AiMode.companion
        ? ChatSender.companion
        : ChatSender.assistant;

    final convState = ref.watch(convProvider);
    final convCtrl = ref.read(convProvider.notifier);
    final voiceState = ref.watch(voiceProvider);
    final voiceCtrl = ref.read(voiceProvider.notifier);

    // Targeted .select() watches avoid rebuilding Voice Studio chrome on every
    // unrelated chat or storage mutation.
    final isChatGenerating = ref.watch(
      chatProvider.select((s) => s.isGenerating),
    );
    final isChatStreamingTokens = ref.watch(
      chatProvider.select(
        (s) =>
            s.isGenerating &&
            s.messages.isNotEmpty &&
            s.messages.last.sender == botSender &&
            s.messages.last.text.trim().isNotEmpty,
      ),
    );
    final lastAssistantMessage = ref.watch(
      chatProvider.select((s) => _findLastBotMessage(s.messages, botSender)),
    );
    final modelReadiness = ref.watch(
      modelManagerProvider.select(
        (s) => (
          isAnyModelLoaded: s.isAnyModelLoaded,
          isSelectedDownloaded: s.selectedModel.isDownloaded,
          selectedName: s.selectedModel.name,
        ),
      ),
    );
    final sttPackSummary = ref.watch(
      voicePackManagerProvider.select(
        (s) => (
          isLoading: s.isLoading,
          totalStt: s.sttPacks.length,
          installedStt: s.sttPacks.where((p) => p.isInstalled).length,
        ),
      ),
    );

    final displayState = _resolveDisplayState(
      convState: convState,
      voiceState: voiceState,
      isChatGenerating: isChatGenerating,
      isChatStreamingTokens: isChatStreamingTokens,
    );
    final indicatorPhase = _mapIndicatorPhase(displayState);
    final (headline, subtitle, badgeType) = _stateCopy(
      displayState,
      convState,
      voiceState,
    );

    final voiceConfig = voiceState.ttsVoiceConfig;
    final activeVoiceName = voiceConfig?.voiceName ?? 'Offline Voice';
    final activeLangLabel = _sttLanguageLabel(
      voiceConfig?.sttLanguage ?? 'auto',
    );
    final isListening = displayState == _StudioDisplayState.listening;
    final isSpeaking = displayState == _StudioDisplayState.speaking;
    final isProcessing =
        displayState == _StudioDisplayState.preparingMic ||
        displayState == _StudioDisplayState.transcribing ||
        displayState == _StudioDisplayState.thinking ||
        displayState == _StudioDisplayState.generating;
    final isBusy = isListening || isSpeaking || isProcessing;

    // Strictly pass real measured mic amplitude ONLY when actively listening.
    final double? realAmplitude = isListening
        ? voiceState.recordingAmplitude.clamp(0.05, 1.0)
        : null;

    final isMicPermanentlyDenied =
        voiceState.recordingStatus ==
            VoiceRecordingStatus.permissionPermanentlyDenied ||
        _micPermissionStatus == AudioPermissionStatus.permanentlyDenied;
    final isMicDenied =
        voiceState.recordingStatus == VoiceRecordingStatus.permissionDenied ||
        (!_isFlutterTest &&
            !kIsWeb &&
            Platform.isAndroid &&
            _micPermissionStatus == AudioPermissionStatus.denied);
    final showMicPermissionCard = isMicDenied || isMicPermanentlyDenied;

    final showSttPackMissingCard =
        convState.phase != VoiceTurnPhase.missingModel &&
        !sttPackSummary.isLoading &&
        sttPackSummary.totalStt > 0 &&
        sttPackSummary.installedStt == 0;

    final hasReplayableAudio =
        lastAssistantMessage != null || voiceState.lastRecordingResult != null;

    final modeSwitcher = AriaTactileScale(
      enabled: !isBusy,
      pressedScale: 0.985,
      child: SegmentedButton<AiMode>(
        segments: const [
          ButtonSegment(
            value: AiMode.companion,
            label: Text('Companion'),
            icon: Icon(Icons.auto_awesome_outlined, size: 18),
          ),
          ButtonSegment(
            value: AiMode.aiChat,
            label: Text('AI Chat'),
            icon: Icon(Icons.forum_outlined, size: 18),
          ),
        ],
        selected: {_activeMode},
        onSelectionChanged: isBusy
            ? null
            : (selection) {
                if (selection.isNotEmpty) {
                  setState(() {
                    _activeMode = selection.first;
                    _isPaused = false;
                    _isHoldToTalkActive = false;
                  });
                }
              },
      ),
    );

    final statusNotices = <Widget>[
      if (showMicPermissionCard) ...[
        AppPermissionRationaleCard(
          icon: Icons.mic_off_rounded,
          title: 'Microphone Permission Required',
          rationale: isMicPermanentlyDenied
              ? 'Microphone access is blocked in Android settings. Enable Microphone permission for ARIA in App Settings to use offline voice turns.'
              : 'ARIA uses your microphone strictly when you tap or hold to speak, transcribing audio locally on-device with Whisper.',
          privacyNote:
              '100% private on-device capture — audio never leaves your phone and is deleted after transcription.',
          status: isMicPermanentlyDenied
              ? PermissionCardStatus.permanentlyDenied
              : PermissionCardStatus.notGranted,
          grantLabel: 'Allow Microphone',
          openSettingsLabel: 'Check Permission Again',
          onRequestPermission: () => _requestMicPermissionAndRetry(convCtrl),
          onOpenSettings: () => _requestMicPermissionAndRetry(convCtrl),
          secondaryLabel: 'Return to Text',
          onSecondary: () => _returnToText(context),
        ),
        const SizedBox(height: AriaSpacing.md),
      ],
      if (showSttPackMissingCard) ...[
        AppTooltipHelpTile(
          title: 'Offline speech pack not installed',
          body:
              'Download a Whisper speech recognition pack (~57–181 MB) once to enable private voice input. Text chat works anytime.',
          tone: HelpTileTone.warning,
          icon: Icons.download_for_offline_outlined,
          actionLabel: 'Set Up Voice Packs',
          onAction: () => showVoiceSettingsSheet(context, modeName: _modeLabel),
        ),
        const SizedBox(height: AriaSpacing.md),
      ],
      if (!modelReadiness.isAnyModelLoaded) ...[
        AppTooltipHelpTile(
          title: modelReadiness.isSelectedDownloaded
              ? 'AI brain not loaded yet'
              : 'AI model not installed',
          body: modelReadiness.isSelectedDownloaded
              ? 'ARIA can load ${modelReadiness.selectedName} automatically when you speak, or you can load it now in Model Manager.'
              : 'Download an on-device model in Model Manager to answer voice turns offline.',
          tone: HelpTileTone.info,
          actionLabel: 'Open Model Manager',
          onAction: () => context.push(AppConstants.routeModelManager),
        ),
        const SizedBox(height: AriaSpacing.md),
      ],
    ];

    final turnBanner = AppVoiceTurnBanner(
      conversationState: convState,
      modeName: _modeLabel,
      onCancelTurn: () {
        setState(() {
          _isPaused = false;
          _isHoldToTalkActive = false;
        });
        convCtrl.cancelTurn();
      },
      onStopSpeaking: () {
        setState(() => _isPaused = false);
        convCtrl.stopSpeaking();
      },
      onOpenModelManager: () => context.push(AppConstants.routeModelManager),
      onDismiss: () {
        convCtrl.clearStatus();
        voiceCtrl.clearError();
      },
    );

    Widget buildCinematicStage({required double coreSize}) {
      final Color stageBorderColor = switch (displayState) {
        _StudioDisplayState.listening => tokens.error.color.withValues(
          alpha: isDark ? 0.55 : 0.45,
        ),
        _StudioDisplayState.speaking => tokens.success.color.withValues(
          alpha: isDark ? 0.55 : 0.45,
        ),
        _StudioDisplayState.error => tokens.error.color.withValues(
          alpha: isDark ? 0.50 : 0.40,
        ),
        _StudioDisplayState.generating ||
        _StudioDisplayState.thinking ||
        _StudioDisplayState.transcribing => colors.primary.withValues(
          alpha: isDark ? 0.46 : 0.34,
        ),
        _ => tokens.luminousBorder,
      };

      final LinearGradient stageGradient = switch (displayState) {
        _StudioDisplayState.listening ||
        _StudioDisplayState.speaking ||
        _StudioDisplayState.generating ||
        _StudioDisplayState.thinking ||
        _StudioDisplayState.transcribing => tokens.heroGradient,
        _ => tokens.surfaceGradient,
      };

      final Color auraColor = switch (displayState) {
        _StudioDisplayState.listening => tokens.error.color,
        _StudioDisplayState.speaking => tokens.success.color,
        _StudioDisplayState.error => tokens.error.color,
        _ => tokens.corePrimary,
      };

      return AnimatedContainer(
        duration: AriaMotion.duration(context, AriaMotion.standard),
        curve: AriaMotion.curve(context, AriaMotion.standardCurve),
        padding: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.lg,
          vertical: AriaSpacing.xl,
        ),
        decoration: BoxDecoration(
          gradient: stageGradient,
          borderRadius: BorderRadius.circular(AriaRadius.xxl),
          border: Border.all(color: stageBorderColor, width: 1),
          boxShadow: [
            BoxShadow(
              color: tokens.coreShadow.withValues(
                alpha: tokens.cardElevationShadowOpacity * 0.7,
              ),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Live Status Badge + Real Acoustic Micro-Waveform Telemetry Pill
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AriaSpacing.sm,
              runSpacing: AriaSpacing.xs,
              children: [
                AppStatusBadge(label: headline, type: badgeType),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AriaSpacing.sm + 2,
                    vertical: AriaSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface.withValues(
                      alpha: isDark ? 0.65 : 0.85,
                    ),
                    borderRadius: AriaRadius.badge,
                    border: Border.all(color: tokens.subtleBorder, width: 1),
                  ),
                  child: AppVoiceActivityIndicator(
                    phase: indicatorPhase,
                    amplitude: realAmplitude,
                    barCount: 5,
                    maxBarHeight: 16,
                    barWidth: 3,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AriaSpacing.md),

            // Dramatic Interactive 3D ARIA Core Centerpiece
            Semantics(
              label:
                  '$headline. $subtitle. Tap to ${isListening ? 'stop and send' : 'start speaking'}.',
              liveRegion: isBusy,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Soft atmospheric halo behind the 3D Core
                  IgnorePointer(
                    child: AnimatedContainer(
                      duration: AriaMotion.duration(
                        context,
                        AriaMotion.emphasized,
                      ),
                      width: coreSize * 0.88,
                      height: coreSize * 0.88,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            auraColor.withValues(
                              alpha: isBusy
                                  ? (isDark ? 0.24 : 0.14)
                                  : (isDark ? 0.11 : 0.06),
                            ),
                            auraColor.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                  LiveAriaCore(
                    mode: _activeMode,
                    sizePreset: AriaCoreSizePreset.immersiveVoice,
                    size: coreSize,
                    interactive: true,
                    qualityOverride: _isFlutterTest
                        ? AriaCoreQuality.staticFallback
                        : null,
                    onTap: isProcessing
                        ? null
                        : () =>
                              _handlePrimaryVoiceAction(convCtrl, isListening),
                  ),
                ],
              ),
            ),

            // Live measured microphone input bar ONLY while actually listening
            if (isListening && realAmplitude != null) ...[
              const SizedBox(height: AriaSpacing.sm),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: Column(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AriaRadius.pill),
                      child: LinearProgressIndicator(
                        value: realAmplitude,
                        minHeight: 6,
                        backgroundColor: tokens.error.color.withValues(
                          alpha: 0.18,
                        ),
                        color: tokens.error.color,
                      ),
                    ),
                    const SizedBox(height: AriaSpacing.xs),
                    Text(
                      'Live mic • ${_formatDuration(voiceState.recordingDurationMs)}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: tokens.error.color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: AriaSpacing.md),
            Text(
              isListening
                  ? 'Listening • ${_formatDuration(voiceState.recordingDurationMs)}'
                  : headline,
              textAlign: TextAlign.center,
              textHeightBehavior: AriaTypography.multilingualHeightBehavior,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: AriaSpacing.xs),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              textHeightBehavior: AriaTypography.multilingualHeightBehavior,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AriaSpacing.md),

            // Active Voice & Language summary chips (tactile shortcut to settings)
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AriaSpacing.sm,
              runSpacing: AriaSpacing.xs,
              children: [
                _StageInfoPill(
                  icon: Icons.record_voice_over_outlined,
                  label: activeVoiceName,
                  onTap: () =>
                      showVoiceSettingsSheet(context, modeName: _modeLabel),
                ),
                _StageInfoPill(
                  icon: Icons.translate_rounded,
                  label: activeLangLabel,
                  onTap: () =>
                      showVoiceSettingsSheet(context, modeName: _modeLabel),
                ),
              ],
            ),
          ],
        ),
      );
    }

    Widget buildControlsAndContext() {
      final textScale = MediaQuery.textScalerOf(context).scale(1.0);

      final primaryButton = GestureDetector(
        onLongPressStart: isProcessing
            ? null
            : (_) => _handleHoldStart(convCtrl, isListening, !isProcessing),
        onLongPressEnd: (_) => _handleHoldEnd(convCtrl, isListening),
        onLongPressCancel: () {
          if (_isHoldToTalkActive) {
            setState(() => _isHoldToTalkActive = false);
          }
        },
        child: AppButton(
          label: isListening
              ? (_isHoldToTalkActive ? 'Release to Send' : 'Stop & Send')
              : 'Start',
          icon: isListening ? Icons.stop_rounded : Icons.mic_rounded,
          variant: isListening
              ? AppButtonVariant.danger
              : AppButtonVariant.primary,
          width: double.infinity,
          onPressed: isProcessing
              ? null
              : () => _handlePrimaryVoiceAction(convCtrl, isListening),
        ),
      );

      final interruptButton = AppButton(
        label: isSpeaking ? 'Interrupt / Mute' : 'Stop',
        icon: isSpeaking ? Icons.volume_off_rounded : Icons.close_rounded,
        variant: AppButtonVariant.outlined,
        width: double.infinity,
        onPressed: isBusy || _isPaused
            ? () {
                setState(() {
                  _isPaused = false;
                  _isHoldToTalkActive = false;
                });
                if (isSpeaking) {
                  unawaited(convCtrl.stopSpeaking());
                } else {
                  unawaited(convCtrl.cancelTurn());
                }
              }
            : null,
      );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Primary Accessible (>=48dp) Tactile Controls
          LayoutBuilder(
            builder: (context, constraints) {
              final stackPrimary =
                  constraints.maxWidth < 340 && textScale >= 1.2;
              if (stackPrimary) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    primaryButton,
                    const SizedBox(height: AriaSpacing.sm),
                    interruptButton,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: primaryButton),
                  const SizedBox(width: AriaSpacing.md),
                  Expanded(child: interruptButton),
                ],
              );
            },
          ),
          const SizedBox(height: AriaSpacing.md),

          // Secondary Accessible (>=48dp) Audio Controls
          Wrap(
            spacing: AriaSpacing.sm,
            runSpacing: AriaSpacing.sm,
            alignment: WrapAlignment.center,
            children: [
              if (isSpeaking || _isPaused)
                AppButton(
                  label: _isPaused ? 'Resume' : 'Pause',
                  icon: _isPaused
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded,
                  variant: AppButtonVariant.tonal,
                  compact: true,
                  onPressed: () {
                    if (_isPaused) {
                      setState(() => _isPaused = false);
                      unawaited(voiceCtrl.resumeSpeaking());
                    } else {
                      setState(() => _isPaused = true);
                      unawaited(voiceCtrl.pauseSpeaking());
                    }
                  },
                ),
              AppButton(
                label: 'Replay',
                icon: Icons.replay_rounded,
                variant: AppButtonVariant.tonal,
                compact: true,
                onPressed: (hasReplayableAudio && !isBusy)
                    ? () {
                        if (lastAssistantMessage != null) {
                          final msg = lastAssistantMessage;
                          final text =
                              (msg.speechText?.trim().isNotEmpty == true)
                              ? msg.speechText!.trim()
                              : msg.text.trim();
                          unawaited(
                            voiceCtrl.speakMessage(
                              text,
                              speechMetadata: msg.speechMetadata,
                              messageId: msg.id,
                              detectedLanguage: msg.detectedLanguage,
                              hasFactualSearchSources:
                                  msg.searchSources != null &&
                                  msg.searchSources!.isNotEmpty,
                            ),
                          );
                        } else if (voiceState.lastRecordingResult != null) {
                          unawaited(voiceCtrl.playRecordedAudio());
                        }
                      }
                    : null,
              ),
              AppButton(
                label: 'Voice & Language',
                icon: Icons.record_voice_over_rounded,
                variant: AppButtonVariant.outlined,
                compact: true,
                onPressed: () =>
                    showVoiceSettingsSheet(context, modeName: _modeLabel),
              ),
              AppButton(
                label: 'Return to Text',
                icon: Icons.keyboard_return_rounded,
                variant: AppButtonVariant.ghost,
                compact: true,
                onPressed: () => _returnToText(context),
              ),
            ],
          ),

          // Live Transcript & Latest ARIA Reply Cards
          if ((convState.recognizedTranscript?.trim().isNotEmpty ?? false) ||
              lastAssistantMessage != null) ...[
            const SizedBox(height: AriaSpacing.xl),
            if (convState.recognizedTranscript?.trim().isNotEmpty ?? false)
              Padding(
                padding: const EdgeInsets.only(bottom: AriaSpacing.md),
                child: AppCard(
                  variant: AppCardVariant.outlined,
                  leading: Icon(Icons.hearing_rounded, color: colors.primary),
                  title: 'You said',
                  child: Text(
                    convState.recognizedTranscript!.trim(),
                    textHeightBehavior:
                        AriaTypography.multilingualHeightBehavior,
                    style: AriaTypography.multilingualBody(
                      theme.textTheme.bodyMedium,
                      isIndic: AriaTypography.containsIndicScript(
                        convState.recognizedTranscript!,
                      ),
                    ),
                  ),
                ),
              ),
            if (lastAssistantMessage != null)
              AppCard(
                variant: AppCardVariant.tonal,
                leading: Icon(
                  Icons.auto_awesome_rounded,
                  color: colors.secondary,
                ),
                title: 'Latest ARIA reply',
                child: Text(
                  lastAssistantMessage.text.trim(),
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                  textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                  style: AriaTypography.multilingualBody(
                    theme.textTheme.bodyMedium,
                    isIndic: AriaTypography.containsIndicScript(
                      lastAssistantMessage.text,
                    ),
                  ),
                ),
              ),
          ],
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Voice Studio'),
        actions: [
          AppIconButton(
            tooltip: 'Change Voice & Language',
            icon: Icons.tune_rounded,
            onPressed: () =>
                showVoiceSettingsSheet(context, modeName: _modeLabel),
          ),
          AppIconButton(
            tooltip: 'Return to Text',
            icon: Icons.chat_bubble_outline_rounded,
            onPressed: () => _returnToText(context),
          ),
        ],
      ),
      body: AriaSafeContent(
        maxWidth: 920,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isLandscapeSplit =
                constraints.maxWidth >= 600 &&
                constraints.maxHeight < constraints.maxWidth;

            if (isLandscapeSplit) {
              final landscapeCoreSize = math
                  .min(244.0, constraints.maxHeight * 0.46)
                  .clamp(132.0, 244.0);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 5,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        vertical: AriaSpacing.sm,
                      ),
                      child: buildCinematicStage(coreSize: landscapeCoreSize),
                    ),
                  ),
                  const SizedBox(width: AriaSpacing.xl),
                  Expanded(
                    flex: 6,
                    child: ListView(
                      padding: const EdgeInsets.only(
                        top: AriaSpacing.sm,
                        bottom: AriaSpacing.xxl,
                      ),
                      children: [
                        modeSwitcher,
                        const SizedBox(height: AriaSpacing.md),
                        turnBanner,
                        ...statusNotices,
                        const SizedBox(height: AriaSpacing.sm),
                        buildControlsAndContext(),
                      ],
                    ),
                  ),
                ],
              );
            }

            final portraitCoreSize = constraints.maxWidth >= 300
                ? 220.0
                : math.max(168.0, constraints.maxWidth - 48.0);

            return ListView(
              padding: const EdgeInsets.only(
                top: AriaSpacing.sm,
                bottom: AriaSpacing.xxxl,
              ),
              children: [
                modeSwitcher,
                const SizedBox(height: AriaSpacing.md),
                buildCinematicStage(coreSize: portraitCoreSize),
                const SizedBox(height: AriaSpacing.md),
                turnBanner,
                buildControlsAndContext(),
                if (statusNotices.isNotEmpty) ...[
                  const SizedBox(height: AriaSpacing.md),
                  ...statusNotices,
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StageInfoPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _StageInfoPill({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;

    return AriaTactileScale(
      child: Material(
        color: colors.surface.withValues(alpha: 0.78),
        shape: RoundedRectangleBorder(
          borderRadius: AriaRadius.badge,
          side: BorderSide(color: tokens.luminousBorder, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: AriaRadius.badge,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AriaSpacing.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AriaSpacing.md,
                vertical: AriaSpacing.xs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: colors.primary),
                  const SizedBox(width: AriaSpacing.xs + 2),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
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
