import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/aria_core/aria_core.dart';
import '../../core/theme/design_system.dart';
import '../../core/voice/voice_conversation_controller.dart';
import 'app_voice_settings_sheet.dart';

bool get _isFlutterTest =>
    !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

/// Compact Living Intelligence status banner for active [VoiceConversationState]
/// phases not already rendered by [AppVoicePanel] (preparing, thinking, speaking,
/// missingModel, and turn-level errors/status notes).
///
/// Embeds a compact sculptural [AriaCore] orb during genuine thinking and
/// speaking phases — never faking audio activity.
class AppVoiceTurnBanner extends StatelessWidget {
  final VoiceConversationState conversationState;
  final VoidCallback onCancelTurn;
  final VoidCallback onStopSpeaking;
  final VoidCallback onOpenModelManager;
  final VoidCallback onDismiss;
  final String modeName;

  const AppVoiceTurnBanner({
    super.key,
    required this.conversationState,
    required this.onCancelTurn,
    required this.onStopSpeaking,
    required this.onOpenModelManager,
    required this.onDismiss,
    this.modeName = 'Companion',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.ariaTokens;
    final isDark = theme.brightness == Brightness.dark;
    final phase = conversationState.phase;
    final coreQuality = _isFlutterTest
        ? AriaCoreQuality.staticFallback
        : AriaCoreQuality.balanced;

    if (phase == VoiceTurnPhase.preparing) {
      return _BannerShell(
        backgroundColor: tokens.info.container.withValues(
          alpha: isDark ? 0.78 : 0.92,
        ),
        borderColor: tokens.info.color.withValues(alpha: isDark ? 0.36 : 0.28),
        foregroundColor: tokens.info.onContainer,
        leading: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: tokens.info.color,
          ),
        ),
        title: 'Preparing offline microphone...',
        action: AriaTactileScale(
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: tokens.info.onContainer,
              minimumSize: const Size(0, AriaSpacing.minTouchTarget),
            ),
            onPressed: onCancelTurn,
            child: const Text('Cancel'),
          ),
        ),
      );
    }

    if (phase == VoiceTurnPhase.thinking) {
      final transcript = conversationState.recognizedTranscript ?? '';
      return _BannerShell(
        backgroundColor: colors.primaryContainer.withValues(
          alpha: isDark ? 0.72 : 0.88,
        ),
        borderColor: colors.primary.withValues(alpha: isDark ? 0.42 : 0.30),
        foregroundColor: colors.onPrimaryContainer,
        leading: AriaCore(
          state: AriaCoreVisualState.thinking,
          sizePreset: AriaCoreSizePreset.compactChat,
          size: 32,
          quality: coreQuality,
          interactive: false,
          excludeSemantics: true,
        ),
        title: transcript.isNotEmpty
            ? 'Thinking on "$transcript"'
            : 'Thinking...',
        action: AriaTactileScale(
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: colors.onPrimaryContainer,
              minimumSize: const Size(0, AriaSpacing.minTouchTarget),
            ),
            onPressed: onCancelTurn,
            child: const Text('Cancel'),
          ),
        ),
      );
    }

    if (phase == VoiceTurnPhase.speaking) {
      return _BannerShell(
        backgroundColor: tokens.success.container.withValues(
          alpha: isDark ? 0.78 : 0.92,
        ),
        borderColor: tokens.success.color.withValues(
          alpha: isDark ? 0.42 : 0.32,
        ),
        foregroundColor: tokens.success.onContainer,
        leading: AriaCore(
          state: AriaCoreVisualState.speaking,
          sizePreset: AriaCoreSizePreset.compactChat,
          size: 32,
          quality: coreQuality,
          interactive: false,
          excludeSemantics: true,
        ),
        title: conversationState.statusDetail ?? 'Speaking offline reply...',
        stackActionsOnCompact: true,
        action: AriaTactileScale(
          child: FilledButton.tonalIcon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, AriaSpacing.minTouchTarget),
            ),
            onPressed: onStopSpeaking,
            icon: const Icon(Icons.stop_rounded, size: 18),
            label: const Text('Stop'),
          ),
        ),
      );
    }

    if (phase == VoiceTurnPhase.missingModel) {
      return _BannerShell(
        backgroundColor: tokens.warning.container.withValues(
          alpha: isDark ? 0.82 : 0.94,
        ),
        borderColor: tokens.warning.color.withValues(
          alpha: isDark ? 0.42 : 0.34,
        ),
        foregroundColor: tokens.warning.onContainer,
        leading: Icon(
          Icons.download_for_offline_outlined,
          size: 20,
          color: tokens.warning.color,
        ),
        title:
            conversationState.errorMessage ??
            'Offline Whisper speech pack (~181 MB) needed for voice. Text chat still works.',
        stackActionsOnCompact: true,
        action: Wrap(
          spacing: AriaSpacing.xs,
          runSpacing: AriaSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AriaTactileScale(
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: tokens.warning.onContainer,
                  minimumSize: const Size(0, AriaSpacing.minTouchTarget),
                ),
                onPressed: () =>
                    showVoiceSettingsSheet(context, modeName: modeName),
                child: const Text('Set Up'),
              ),
            ),
            AriaTactileScale(
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: tokens.warning.onContainer,
                  minimumSize: const Size(0, AriaSpacing.minTouchTarget),
                ),
                onPressed: onOpenModelManager,
                child: const Text('Models'),
              ),
            ),
            AriaTactileScale(
              child: IconButton(
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: tokens.warning.onContainer,
                ),
                tooltip: 'Dismiss',
                constraints: const BoxConstraints(
                  minWidth: AriaSpacing.minTouchTarget,
                  minHeight: AriaSpacing.minTouchTarget,
                ),
                onPressed: onDismiss,
              ),
            ),
          ],
        ),
      );
    }

    if (phase == VoiceTurnPhase.error &&
        conversationState.errorMessage != null) {
      return _BannerShell(
        backgroundColor: tokens.error.container,
        borderColor: tokens.error.color.withValues(alpha: isDark ? 0.42 : 0.34),
        foregroundColor: tokens.error.onContainer,
        leading: Icon(
          Icons.error_outline_rounded,
          size: 20,
          color: tokens.error.color,
        ),
        title: conversationState.errorMessage!,
        action: AriaTactileScale(
          child: IconButton(
            icon: Icon(
              Icons.close_rounded,
              size: 18,
              color: tokens.error.onContainer,
            ),
            tooltip: 'Dismiss error',
            constraints: const BoxConstraints(
              minWidth: AriaSpacing.minTouchTarget,
              minHeight: AriaSpacing.minTouchTarget,
            ),
            onPressed: onDismiss,
          ),
        ),
      );
    }

    if (phase == VoiceTurnPhase.idle &&
        conversationState.statusDetail != null &&
        conversationState.statusDetail!.isNotEmpty) {
      return _BannerShell(
        backgroundColor: colors.surfaceContainerHigh,
        borderColor: tokens.luminousBorder,
        foregroundColor: colors.onSurface,
        leading: Icon(
          Icons.info_outline_rounded,
          size: 18,
          color: colors.onSurfaceVariant,
        ),
        title: conversationState.statusDetail!,
        action: AriaTactileScale(
          child: IconButton(
            icon: Icon(
              Icons.close_rounded,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
            tooltip: 'Dismiss notice',
            constraints: const BoxConstraints(
              minWidth: AriaSpacing.minTouchTarget,
              minHeight: AriaSpacing.minTouchTarget,
            ),
            onPressed: onDismiss,
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }
}

class _BannerShell extends StatelessWidget {
  final Color backgroundColor;
  final Color borderColor;
  final Color foregroundColor;
  final Widget leading;
  final String title;
  final Widget action;
  final bool stackActionsOnCompact;

  const _BannerShell({
    required this.backgroundColor,
    required this.borderColor,
    required this.foregroundColor,
    required this.leading,
    required this.title,
    required this.action,
    this.stackActionsOnCompact = false,
  });

  @override
  Widget build(BuildContext context) {
    final textStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: foregroundColor,
      fontWeight: FontWeight.w500,
    );

    return Container(
      margin: const EdgeInsets.symmetric(
        horizontal: AriaSpacing.md,
        vertical: AriaSpacing.xs,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AriaSpacing.md,
        vertical: AriaSpacing.xs + 2,
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AriaRadius.md),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (stackActionsOnCompact && constraints.maxWidth < 460) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(padding: const EdgeInsets.only(top: 2), child: leading),
                    const SizedBox(width: AriaSpacing.sm + 2),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textHeightBehavior:
                            AriaTypography.multilingualHeightBehavior,
                        style: textStyle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AriaSpacing.xs),
                Align(alignment: Alignment.centerRight, child: action),
              ],
            );
          }

          return Row(
            children: [
              leading,
              const SizedBox(width: AriaSpacing.sm + 2),
              Expanded(
                child: Text(
                  title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                  style: textStyle,
                ),
              ),
              const SizedBox(width: AriaSpacing.sm),
              action,
            ],
          );
        },
      ),
    );
  }
}
