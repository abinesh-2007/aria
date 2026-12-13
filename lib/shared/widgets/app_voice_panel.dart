import 'package:flutter/material.dart';

import '../../core/theme/design_system.dart';
import '../../core/voice/stt_interface.dart';
import '../../core/voice/voice_state_models.dart';
import 'app_voice_activity_indicator.dart';

/// Interactive UI panel displaying recording status, real-time duration,
/// real amplitude meter, offline transcription progress, editable transcript
/// preview, and send/retry/discard controls across all 4 ARIA themes.
class AppVoicePanel extends StatefulWidget {
  final VoiceState voiceState;
  final VoidCallback onStopRecording;
  final VoidCallback onCancelRecording;
  final VoidCallback onPlayRecordedAudio;
  final VoidCallback onPlaySpeakerTest;
  final VoidCallback onStopPlayback;
  final VoidCallback? onClearError;
  final VoidCallback? onSendTranscript;
  final VoidCallback? onDiscardTranscript;
  final VoidCallback? onRetryRecording;
  final ValueChanged<String>? onUpdateTranscript;
  final ValueChanged<SttLanguage>? onSelectLanguage;
  final VoidCallback? onStopSpeaking;
  final VoidCallback? onPauseSpeaking;
  final VoidCallback? onResumeSpeaking;

  const AppVoicePanel({
    super.key,
    required this.voiceState,
    required this.onStopRecording,
    required this.onCancelRecording,
    required this.onPlayRecordedAudio,
    required this.onPlaySpeakerTest,
    required this.onStopPlayback,
    this.onClearError,
    this.onSendTranscript,
    this.onDiscardTranscript,
    this.onRetryRecording,
    this.onUpdateTranscript,
    this.onSelectLanguage,
    this.onStopSpeaking,
    this.onPauseSpeaking,
    this.onResumeSpeaking,
  });

  @override
  State<AppVoicePanel> createState() => _AppVoicePanelState();
}

class _AppVoicePanelState extends State<AppVoicePanel> {
  late TextEditingController _transcriptController;

  @override
  void initState() {
    super.initState();
    _transcriptController = TextEditingController(
      text: widget.voiceState.pendingTranscript ?? '',
    );
  }

  @override
  void didUpdateWidget(covariant AppVoicePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.voiceState.pendingTranscript !=
            oldWidget.voiceState.pendingTranscript &&
        widget.voiceState.pendingTranscript != _transcriptController.text) {
      _transcriptController.text = widget.voiceState.pendingTranscript ?? '';
    }
  }

  @override
  void dispose() {
    _transcriptController.dispose();
    super.dispose();
  }

  String _formatDuration(int ms) {
    final totalSec = ms ~/ 1000;
    final min = totalSec ~/ 60;
    final sec = totalSec % 60;
    return '${min.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final isDark = theme.brightness == Brightness.dark;
    final voiceState = widget.voiceState;

    // 1. Error Banner
    if (voiceState.errorMessage != null &&
        (voiceState.recordingStatus == VoiceRecordingStatus.error ||
            voiceState.recordingStatus ==
                VoiceRecordingStatus.permissionDenied ||
            voiceState.recordingStatus ==
                VoiceRecordingStatus.permissionPermanentlyDenied)) {
      return Container(
        margin: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.md,
          vertical: AriaSpacing.xs,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.md,
          vertical: AriaSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: tokens.error.container,
          borderRadius: BorderRadius.circular(AriaRadius.md),
          border: Border.all(
            color: tokens.error.color.withValues(alpha: isDark ? 0.42 : 0.32),
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.error_outline_rounded,
              color: tokens.error.color,
              size: 20,
            ),
            const SizedBox(width: AriaSpacing.sm),
            Expanded(
              child: Text(
                voiceState.errorMessage!,
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: tokens.error.onContainer,
                ),
              ),
            ),
            if (widget.onClearError != null)
              AriaTactileScale(
                child: IconButton(
                  icon: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: tokens.error.onContainer,
                  ),
                  tooltip: 'Dismiss voice error',
                  constraints: const BoxConstraints(
                    minWidth: AriaSpacing.minTouchTarget,
                    minHeight: AriaSpacing.minTouchTarget,
                  ),
                  onPressed: widget.onClearError,
                ),
              ),
          ],
        ),
      );
    }

    // 1.5. Active Speaking Indicator Bar
    if (voiceState.isTtsSpeaking) {
      return Container(
        margin: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.md,
          vertical: AriaSpacing.xs,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.md,
          vertical: AriaSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: tokens.success.container.withValues(
            alpha: isDark ? 0.78 : 0.92,
          ),
          borderRadius: BorderRadius.circular(AriaRadius.xl),
          border: Border.all(
            color: tokens.success.color.withValues(alpha: isDark ? 0.42 : 0.34),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: tokens.coreShadow.withValues(
                alpha: tokens.cardElevationShadowOpacity * 0.4,
              ),
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            Icon(Icons.volume_up, color: tokens.success.color, size: 20),
            const SizedBox(width: AriaSpacing.sm),
            AppVoiceActivityIndicator(
              phase: VoiceActivityPhase.speaking,
              barCount: 4,
              maxBarHeight: 18,
              barWidth: 3,
              color: tokens.success.color,
            ),
            const SizedBox(width: AriaSpacing.sm),
            Expanded(
              child: Text(
                'Speaking response...',
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: tokens.success.onContainer,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            AriaTactileScale(
              child: IconButton.filledTonal(
                style: IconButton.styleFrom(
                  minimumSize: const Size(
                    AriaSpacing.minTouchTarget,
                    AriaSpacing.minTouchTarget,
                  ),
                ),
                icon: const Icon(Icons.stop, size: 20),
                tooltip: 'Stop speaking',
                onPressed: widget.onStopSpeaking ?? widget.onStopPlayback,
              ),
            ),
          ],
        ),
      );
    }

    // 2. Active Recording Bar
    if (voiceState.isRecording) {
      final durationStr = _formatDuration(voiceState.recordingDurationMs);
      final liveAmp = voiceState.recordingAmplitude.clamp(0.05, 1.0);
      return Container(
        margin: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.md,
          vertical: AriaSpacing.xs,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.md,
          vertical: AriaSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: tokens.error.container.withValues(alpha: isDark ? 0.72 : 0.90),
          borderRadius: BorderRadius.circular(AriaRadius.xl),
          border: Border.all(
            color: tokens.error.color.withValues(alpha: isDark ? 0.46 : 0.36),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: tokens.error.color.withValues(alpha: isDark ? 0.14 : 0.08),
              blurRadius: 14,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          children: [
            AppVoiceActivityIndicator(
              phase: VoiceActivityPhase.listening,
              amplitude: liveAmp,
              barCount: 4,
              maxBarHeight: 18,
              barWidth: 3,
              color: tokens.error.color,
            ),
            const SizedBox(width: AriaSpacing.sm),
            Flexible(
              flex: 0,
              child: Text(
                'Listening ($durationStr)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: tokens.error.onContainer,
                ),
              ),
            ),
            const SizedBox(width: AriaSpacing.sm),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AriaRadius.pill),
                child: LinearProgressIndicator(
                  value: liveAmp,
                  backgroundColor: tokens.error.color.withValues(alpha: 0.18),
                  color: tokens.error.color,
                  minHeight: 6,
                ),
              ),
            ),
            const SizedBox(width: AriaSpacing.sm),
            AriaTactileScale(
              child: IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: tokens.error.color,
                  foregroundColor: tokens.error.onColor,
                  minimumSize: const Size(
                    AriaSpacing.minTouchTarget,
                    AriaSpacing.minTouchTarget,
                  ),
                ),
                icon: const Icon(Icons.stop_rounded, size: 20),
                tooltip: 'Stop & Transcribe',
                onPressed: widget.onStopRecording,
              ),
            ),
            const SizedBox(width: AriaSpacing.xs),
            AriaTactileScale(
              child: IconButton.filledTonal(
                style: IconButton.styleFrom(
                  minimumSize: const Size(
                    AriaSpacing.minTouchTarget,
                    AriaSpacing.minTouchTarget,
                  ),
                ),
                icon: const Icon(Icons.close_rounded, size: 20),
                tooltip: 'Cancel & Discard Recording',
                onPressed: widget.onCancelRecording,
              ),
            ),
          ],
        ),
      );
    }

    // 3. Transcribing / Processing Bar
    if (voiceState.isTranscribing) {
      return Container(
        margin: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.md,
          vertical: AriaSpacing.xs,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.md,
          vertical: AriaSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: tokens.info.container.withValues(alpha: isDark ? 0.78 : 0.92),
          borderRadius: BorderRadius.circular(AriaRadius.lg),
          border: Border.all(
            color: tokens.info.color.withValues(alpha: isDark ? 0.36 : 0.28),
            width: 1,
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: tokens.info.color,
              ),
            ),
            const SizedBox(width: AriaSpacing.md),
            Expanded(
              child: Text(
                'Transcribing speech locally (Whisper)...',
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: tokens.info.onContainer,
                ),
              ),
            ),
            AriaTactileScale(
              child: IconButton(
                icon: Icon(
                  Icons.close_rounded,
                  size: 20,
                  color: tokens.info.onContainer,
                ),
                tooltip: 'Cancel Transcription',
                constraints: const BoxConstraints(
                  minWidth: AriaSpacing.minTouchTarget,
                  minHeight: AriaSpacing.minTouchTarget,
                ),
                onPressed: widget.onCancelRecording,
              ),
            ),
          ],
        ),
      );
    }

    // 4. Transcription Preview & Approval Card (Edit, Retry, Discard, Send)
    if (voiceState.hasPendingTranscript || voiceState.isPreviewingTranscript) {
      final detectedLang = voiceState.detectedLanguage ?? '';
      return Container(
        margin: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.md,
          vertical: AriaSpacing.xs + 2,
        ),
        padding: const EdgeInsets.all(AriaSpacing.md),
        decoration: BoxDecoration(
          gradient: tokens.surfaceGradient,
          borderRadius: BorderRadius.circular(AriaRadius.lg),
          border: Border.all(
            color: colors.primary.withValues(alpha: isDark ? 0.42 : 0.30),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: tokens.coreShadow.withValues(
                alpha: tokens.cardElevationShadowOpacity * 0.55,
              ),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  Icons.record_voice_over_rounded,
                  size: 18,
                  color: colors.primary,
                ),
                const SizedBox(width: AriaSpacing.sm),
                Flexible(
                  child: Text(
                    'Voice Transcription',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colors.primary,
                    ),
                  ),
                ),
                if (detectedLang.isNotEmpty) ...[
                  const SizedBox(width: AriaSpacing.sm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AriaSpacing.sm,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(AriaRadius.xs),
                      border: Border.all(
                        color: colors.primary.withValues(alpha: 0.28),
                        width: 1,
                      ),
                    ),
                    child: Text(
                      'Lang: $detectedLang',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                AriaTactileScale(
                  child: IconButton(
                    icon: const Icon(
                      Icons.play_circle_outline_rounded,
                      size: 22,
                    ),
                    tooltip: 'Listen to recorded audio',
                    constraints: const BoxConstraints(
                      minWidth: AriaSpacing.minTouchTarget,
                      minHeight: AriaSpacing.minTouchTarget,
                    ),
                    onPressed: widget.onPlayRecordedAudio,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AriaSpacing.xs),
            AriaFocusGlow(
              borderRadius: BorderRadius.circular(AriaRadius.md),
              drawBorder: false,
              child: TextFormField(
                controller: _transcriptController,
                maxLines: 3,
                minLines: 1,
                style: theme.textTheme.bodyMedium,
                onChanged: widget.onUpdateTranscript,
                decoration: InputDecoration(
                  hintText: 'Edit transcribed text before sending...',
                  filled: true,
                  fillColor: colors.surface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AriaSpacing.md,
                    vertical: AriaSpacing.sm + 2,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AriaRadius.md),
                    borderSide: BorderSide(color: tokens.luminousBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AriaRadius.md),
                    borderSide: BorderSide(color: tokens.luminousBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AriaRadius.md),
                    borderSide: BorderSide(color: colors.primary, width: 1.5),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AriaSpacing.sm),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: AriaSpacing.xs,
              runSpacing: AriaSpacing.xs,
              children: [
                if (widget.onDiscardTranscript != null)
                  AriaTactileScale(
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: tokens.error.color,
                        minimumSize: const Size(0, AriaSpacing.minTouchTarget),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AriaSpacing.md,
                        ),
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('Discard'),
                      onPressed: widget.onDiscardTranscript,
                    ),
                  ),
                if (widget.onRetryRecording != null)
                  AriaTactileScale(
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, AriaSpacing.minTouchTarget),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AriaSpacing.md,
                        ),
                      ),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Retry'),
                      onPressed: widget.onRetryRecording,
                    ),
                  ),
                if (widget.onSendTranscript != null)
                  AriaTactileScale(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, AriaSpacing.minTouchTarget),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AriaSpacing.lg,
                        ),
                      ),
                      icon: const Icon(Icons.send_rounded, size: 18),
                      label: const Text('Send'),
                      onPressed: widget.onSendTranscript,
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    // 5. Audio Playback Active Bar
    if (voiceState.isPlaying) {
      return Container(
        margin: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.md,
          vertical: AriaSpacing.xs,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.md,
          vertical: AriaSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          borderRadius: BorderRadius.circular(AriaRadius.lg),
          border: Border.all(
            color: colors.primary.withValues(alpha: 0.30),
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Icon(Icons.volume_up_rounded, color: colors.primary, size: 20),
            const SizedBox(width: AriaSpacing.sm),
            Expanded(
              child: Text(
                'Playing recorded audio...',
                textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colors.onPrimaryContainer,
                ),
              ),
            ),
            AriaTactileScale(
              child: IconButton(
                icon: Icon(
                  Icons.stop_rounded,
                  size: 20,
                  color: colors.onPrimaryContainer,
                ),
                tooltip: 'Stop Playback',
                constraints: const BoxConstraints(
                  minWidth: AriaSpacing.minTouchTarget,
                  minHeight: AriaSpacing.minTouchTarget,
                ),
                onPressed: widget.onStopPlayback,
              ),
            ),
          ],
        ),
      );
    }

    // 6. Recorded Audio Ready Chip (when not previewing or transcribing)
    if (voiceState.lastRecordingResult != null) {
      final rec = voiceState.lastRecordingResult!;
      final durationStr = _formatDuration(rec.durationMs);
      return Container(
        margin: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.md,
          vertical: AriaSpacing.xs,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AriaSpacing.md,
          vertical: AriaSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(AriaRadius.lg),
          border: Border.all(color: tokens.luminousBorder, width: 1),
        ),
        child: Row(
          children: [
            Icon(Icons.mic_rounded, size: 18, color: colors.primary),
            const SizedBox(width: AriaSpacing.sm),
            Flexible(
              child: Text(
                'Voice Note ($durationStr)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: AriaSpacing.xs),
            AriaTactileScale(
              child: IconButton(
                icon: const Icon(Icons.play_arrow_rounded, size: 22),
                tooltip: 'Play Recorded Audio',
                constraints: const BoxConstraints(
                  minWidth: AriaSpacing.minTouchTarget,
                  minHeight: AriaSpacing.minTouchTarget,
                ),
                onPressed: widget.onPlayRecordedAudio,
              ),
            ),
            const Spacer(),
            AriaTactileScale(
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, AriaSpacing.minTouchTarget),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AriaSpacing.sm,
                  ),
                ),
                icon: const Icon(Icons.hearing_rounded, size: 18),
                label: const Text('Test Speaker'),
                onPressed: widget.onPlaySpeakerTest,
              ),
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }
}

/// A responsive >=48dp tactile microphone button that reflects current
/// recording, transcribing, and permission status across all 4 ARIA themes.
class AppVoiceMicButton extends StatelessWidget {
  final VoiceState voiceState;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;
  final String tooltip;

  const AppVoiceMicButton({
    super.key,
    required this.voiceState,
    required this.onPressed,
    this.onLongPress,
    this.tooltip = 'Voice Input',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;

    if (voiceState.isRecording) {
      return AriaTactileScale(
        child: IconButton.filled(
          style: IconButton.styleFrom(
            backgroundColor: tokens.error.color,
            foregroundColor: tokens.error.onColor,
            minimumSize: const Size(
              AriaSpacing.minTouchTarget,
              AriaSpacing.minTouchTarget,
            ),
          ),
          icon: const Icon(Icons.mic_rounded, size: 22),
          tooltip: 'Recording... Tap to stop & transcribe',
          onPressed: onPressed,
        ),
      );
    }

    if (voiceState.isTranscribing ||
        voiceState.recordingStatus ==
            VoiceRecordingStatus.requestingPermission) {
      return SizedBox(
        width: AriaSpacing.minTouchTarget,
        height: AriaSpacing.minTouchTarget,
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: colors.primary,
            ),
          ),
        ),
      );
    }

    return AriaTactileScale(
      child: IconButton(
        constraints: const BoxConstraints(
          minWidth: AriaSpacing.minTouchTarget,
          minHeight: AriaSpacing.minTouchTarget,
        ),
        icon: Icon(
          Icons.mic_none_rounded,
          color: voiceState.hasPendingTranscript
              ? colors.primary
              : colors.secondary,
        ),
        tooltip: tooltip,
        onPressed: onPressed,
      ),
    );
  }
}
