import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/search/domain/search_result.dart';
import '../../core/theme/design_system.dart';
import '../../core/utils/safe_url_launcher.dart';
import '../models/chat_message.dart';
import 'app_markdown_text.dart';

/// Reusable chat bubble component for user, companion, and AI assistant dialogues.
///
/// Adapts across all 4 ARIA Living Intelligence themes with luminous 1px hairline
/// borders, clean unobtrusive collapsible citations (`>=48dp` targets), guarded
/// Listen / Copy / Retry actions, optional custom leading avatar (e.g. live 3D
/// compact [LiveAriaCore] during streaming), and a subtle completion accent
/// settle when live token generation finishes.
class AppChatBubble extends StatefulWidget {
  final ChatMessage message;
  final String? companionName;
  final IconData? companionIcon;
  final Widget? leadingAvatar;
  final VoidCallback? onSpeak;
  final VoidCallback? onRetry;
  final bool isSpeaking;
  final bool isStreaming;
  final bool initiallyExpandedSources;

  const AppChatBubble({
    super.key,
    required this.message,
    this.companionName,
    this.companionIcon,
    this.leadingAvatar,
    this.onSpeak,
    this.onRetry,
    this.isSpeaking = false,
    this.isStreaming = false,
    this.initiallyExpandedSources = false,
  });

  @override
  State<AppChatBubble> createState() => _AppChatBubbleState();
}

class _AppChatBubbleState extends State<AppChatBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _settleController;
  late final Animation<double> _settleCurve;

  @override
  void initState() {
    super.initState();
    _settleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
    _settleCurve = CurvedAnimation(
      parent: _settleController,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void didUpdateWidget(covariant AppChatBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Play a single gentle accent settle when real token streaming completes.
    if (oldWidget.isStreaming && !widget.isStreaming) {
      if (!AriaMotion.isReducedMotion(context) &&
          !widget.message.id.contains('_err_') &&
          widget.message.text.trim().isNotEmpty) {
        _settleController.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _settleController.dispose();
    super.dispose();
  }

  static String _cleanDisplayPrefix(String text, String? companionName) {
    if (text.isEmpty) return text;
    final name = companionName?.trim();
    final nameRegex = (name != null && name.isNotEmpty)
        ? 'aria|assistant|gemma|model|${RegExp.escape(name)}'
        : 'aria|assistant|gemma|model';
    final regExp = RegExp('^\\s*($nameRegex)\\s*:\\s*', caseSensitive: false);
    return text.replaceFirst(regExp, '');
  }

  /// Never allow TTS on error, rejected, or empty assistant messages.
  bool get _isSpeakableContent {
    if (widget.message.sender == ChatSender.user) return false;
    if (widget.message.id.contains('_err_')) return false;
    final status = (widget.message.conversionStatus ?? '').toLowerCase();
    if (status == 'rejected' || status == 'unvalidated') return false;
    return widget.message.text.trim().isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final message = widget.message;
    final isUser = message.sender == ChatSender.user;
    final isCompanion = message.sender == ChatSender.companion;
    final displayText = isUser
        ? message.text
        : _cleanDisplayPrefix(message.text, widget.companionName);
    final isIndic = AriaTypography.containsIndicScript(displayText);

    final bubbleBg = isUser
        ? colors.primary
        : isCompanion
        ? colors.secondaryContainer.withValues(alpha: isDark ? 0.78 : 0.84)
        : colors.surfaceContainerLow;

    final restingBorderColor = isUser
        ? colors.onPrimary.withValues(alpha: 0.14)
        : isCompanion
        ? colors.secondary.withValues(alpha: isDark ? 0.32 : 0.28)
        : tokens.luminousBorder;

    final activeAccentColor = isCompanion ? colors.secondary : colors.primary;

    final textColor = isUser
        ? colors.onPrimary
        : isCompanion
        ? colors.onSecondaryContainer
        : colors.onSurface;

    final subtleMetaColor = isUser
        ? colors.onPrimary.withValues(alpha: 0.80)
        : textColor.withValues(alpha: 0.74);

    final timeString =
        '${message.timestamp.hour.toString().padLeft(2, '0')}:${message.timestamp.minute.toString().padLeft(2, '0')}';

    final canSpeak =
        !isUser && !widget.isStreaming && widget.onSpeak != null && _isSpeakableContent;
    final canCopy = !widget.isStreaming && displayText.trim().isNotEmpty;
    final canRetry = !isUser && !widget.isStreaming && widget.onRetry != null;

    final bubbleRadius = BorderRadius.only(
      topLeft: const Radius.circular(AriaRadius.xl),
      topRight: const Radius.circular(AriaRadius.xl),
      bottomLeft: Radius.circular(isUser ? AriaRadius.xl : AriaSpacing.xs),
      bottomRight: Radius.circular(isUser ? AriaSpacing.xs : AriaRadius.xl),
    );

    final bubbleContent = Column(
      crossAxisAlignment: isUser
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (!isUser && isCompanion && widget.companionName != null) ...[
          Text(
            widget.companionName!,
            textHeightBehavior: AriaTypography.multilingualHeightBehavior,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.secondary,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: AriaSpacing.xs),
        ],

        // Video attachment badge
        if ((message.attachmentName ?? '').toLowerCase().contains('.mp4') ||
            (message.attachmentName ?? '').toLowerCase().contains('.mov')) ...[
          Container(
            margin: const EdgeInsets.only(bottom: AriaSpacing.sm),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isUser
                  ? colors.onPrimary.withValues(alpha: 0.12)
                  : colors.primaryContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(AriaRadius.sm),
              border: Border.all(
                color: isUser
                    ? colors.onPrimary.withValues(alpha: 0.28)
                    : colors.primary.withValues(alpha: 0.36),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.videocam_rounded,
                  size: 22,
                  color: isUser ? colors.onPrimary : colors.primary,
                ),
                const SizedBox(width: AriaSpacing.sm),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        message.attachmentName ?? 'Video',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: textColor,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (message.allAttachmentPaths.isNotEmpty)
                        Text(
                          '${message.allAttachmentPaths.length} keyframes analyzed',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: subtleMetaColor,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],

        // PDF document attachment badge
        if (message.isPdfDocument) ...[
          Container(
            margin: const EdgeInsets.only(bottom: AriaSpacing.sm),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isUser
                  ? colors.onPrimary.withValues(alpha: 0.12)
                  : tokens.error.container.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(AriaRadius.sm),
              border: Border.all(
                color: isUser
                    ? colors.onPrimary.withValues(alpha: 0.28)
                    : tokens.error.color.withValues(alpha: 0.38),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.picture_as_pdf_rounded,
                  size: 22,
                  color: isUser ? colors.onPrimary : tokens.error.color,
                ),
                const SizedBox(width: AriaSpacing.sm),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        message.attachmentName ?? 'Document.pdf',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: textColor,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (message.documentPageCount != null)
                        Text(
                          '${message.documentPageCount} pages',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: subtleMetaColor,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],

        // Local image attachments
        if (message.allAttachmentPaths.isNotEmpty &&
            !(message.attachmentName ?? '').toLowerCase().contains('.mp4') &&
            !(message.attachmentName ?? '').toLowerCase().contains('.mov')) ...[
          for (final path in message.allAttachmentPaths) ...[
            if (!path.toLowerCase().endsWith('.pdf'))
              Padding(
                padding: const EdgeInsets.only(bottom: AriaSpacing.sm),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AriaRadius.md),
                  child: Container(
                    constraints: const BoxConstraints(
                      maxHeight: 200,
                      maxWidth: 260,
                    ),
                    color: colors.surfaceContainerHigh,
                    child: Image.file(
                      File(path),
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => Container(
                        padding: const EdgeInsets.all(8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.broken_image_outlined,
                              size: 16,
                              color: textColor,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Image',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: textColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ] else if (message.attachmentName != null &&
            !message.isPdfDocument) ...[
          Container(
            margin: const EdgeInsets.only(bottom: AriaSpacing.sm),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isUser
                  ? colors.onPrimary.withValues(alpha: 0.12)
                  : colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(AriaRadius.xs),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.attach_file_rounded, size: 16, color: textColor),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    message.attachmentName!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: textColor,
                      fontStyle: FontStyle.italic,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ],

        // Main message text (rendered immediately with zero artificial delay)
        AppMarkdownText(
          text: displayText,
          style: AriaTypography.multilingualBody(
            theme.textTheme.bodyMedium?.copyWith(color: textColor),
            isIndic: isIndic,
          ),
          isUser: isUser,
        ),

        // Search query / insufficient evidence notice
        if (!isUser && message.searchNotice != null) ...[
          const SizedBox(height: AriaSpacing.sm),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: tokens.info.container.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(AriaRadius.xs),
              border: Border.all(
                color: tokens.info.color.withValues(alpha: 0.30),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 14,
                  color: tokens.info.onContainer,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    message.searchNotice!,
                    key: const Key('search_query_notice'),
                    textHeightBehavior:
                        AriaTypography.multilingualHeightBehavior,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: tokens.info.onContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        // Collapsible Citations
        if (!isUser &&
            message.searchSources != null &&
            message.searchSources!.isNotEmpty) ...[
          _CollapsibleSearchSources(
            sources: message.searchSources!,
            textColor: textColor,
            initiallyExpanded: widget.initiallyExpandedSources,
          ),
        ],

        // Accessible footer bar (Listen, Copy, Retry, timestamp)
        Padding(
          padding: const EdgeInsets.only(top: AriaSpacing.xs),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AriaSpacing.xs,
            runSpacing: 0,
            children: [
              if (canSpeak)
                AriaTactileScale(
                  child: AriaTouchTarget(
                    onTap: widget.onSpeak,
                    semanticLabel: widget.isSpeaking
                        ? 'Stop reading message aloud'
                        : 'Listen to message',
                    tooltip: widget.isSpeaking ? 'Stop speaking' : 'Listen',
                    borderRadius: BorderRadius.circular(AriaRadius.xs),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            widget.isSpeaking
                                ? Icons.stop_circle_outlined
                                : Icons.volume_up_outlined,
                            size: 16,
                            color: widget.isSpeaking
                                ? colors.primary
                                : subtleMetaColor,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            widget.isSpeaking ? 'Stop' : 'Listen',
                            textHeightBehavior:
                                AriaTypography.multilingualHeightBehavior,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: widget.isSpeaking
                                  ? colors.primary
                                  : subtleMetaColor,
                              fontWeight: widget.isSpeaking
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (canCopy)
                _CopyMessageAction(
                  textToCopy: displayText,
                  color: subtleMetaColor,
                ),
              if (canRetry)
                AriaTactileScale(
                  child: AriaTouchTarget(
                    onTap: widget.onRetry,
                    semanticLabel: 'Retry prompt',
                    tooltip: 'Retry',
                    borderRadius: BorderRadius.circular(AriaRadius.xs),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.refresh_rounded,
                            size: 15,
                            color: subtleMetaColor,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Retry',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: subtleMetaColor,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text(
                  timeString,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: subtleMetaColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final avatarWidget =
        widget.leadingAvatar ??
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: isCompanion
                ? colors.secondaryContainer
                : colors.primaryContainer,
            shape: BoxShape.circle,
            border: Border.all(
              color: isCompanion
                  ? colors.secondary.withValues(alpha: 0.34)
                  : colors.primary.withValues(alpha: 0.30),
              width: 1,
            ),
          ),
          child: Icon(
            isCompanion
                ? (widget.companionIcon ?? Icons.auto_awesome_rounded)
                : Icons.psychology_rounded,
            size: 17,
            color: isCompanion
                ? colors.onSecondaryContainer
                : colors.onPrimaryContainer,
          ),
        );

    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: AriaSpacing.sm - 2,
        horizontal: AriaSpacing.lg,
      ),
      child: Row(
        mainAxisAlignment: isUser
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isUser) ...[
            avatarWidget,
            const SizedBox(width: AriaSpacing.sm),
          ],
          Flexible(
            child: AnimatedBuilder(
              animation: _settleCurve,
              builder: (context, child) {
                // Bell-shaped subtle accent pulse peaking right after completion
                // and smoothly settling back to the resting hairline border.
                final settlePulse = _settleController.isAnimating
                    ? (1.0 - (2.0 * _settleCurve.value - 1.0).abs())
                    : 0.0;

                final borderColor = widget.isStreaming
                    ? activeAccentColor.withValues(alpha: isDark ? 0.62 : 0.48)
                    : Color.lerp(
                        restingBorderColor,
                        activeAccentColor.withValues(
                          alpha: isDark ? 0.72 : 0.56,
                        ),
                        settlePulse,
                      )!;

                final glowAlpha = widget.isStreaming
                    ? (isDark ? 0.16 : 0.10)
                    : settlePulse * (isDark ? 0.22 : 0.14);

                return Container(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.84,
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  decoration: BoxDecoration(
                    color: bubbleBg,
                    border: Border.all(
                      color: borderColor,
                      width: (widget.isStreaming || settlePulse > 0.15)
                          ? 1.25
                          : 1.0,
                    ),
                    borderRadius: bubbleRadius,
                    boxShadow: glowAlpha > 0.01
                        ? [
                            BoxShadow(
                              color: activeAccentColor.withValues(
                                alpha: glowAlpha,
                              ),
                              blurRadius: 14,
                              spreadRadius: 0,
                              blurStyle: BlurStyle.outer,
                            ),
                          ]
                        : null,
                  ),
                  child: child,
                );
              },
              child: bubbleContent,
            ),
          ),
        ],
      ),
    );
  }
}

class _CopyMessageAction extends StatefulWidget {
  final String textToCopy;
  final Color color;

  const _CopyMessageAction({required this.textToCopy, required this.color});

  @override
  State<_CopyMessageAction> createState() => _CopyMessageActionState();
}

class _CopyMessageActionState extends State<_CopyMessageAction> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.textToCopy));
    if (!mounted) return;
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AriaThemeTokens.of(context);
    return AriaTactileScale(
      child: AriaTouchTarget(
        onTap: _copy,
        semanticLabel: _copied ? 'Message copied' : 'Copy message',
        tooltip: _copied ? 'Copied' : 'Copy',
        borderRadius: BorderRadius.circular(AriaRadius.xs),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Icon(
            _copied ? Icons.check_rounded : Icons.content_copy_rounded,
            size: 15,
            color: _copied ? tokens.success.color : widget.color,
          ),
        ),
      ),
    );
  }
}

/// Compact, collapsible search sources component.
/// Kept collapsed by default to prioritize the assistant's answer while allowing
/// instant expansion on user tap with >=48dp touch targets.
class _CollapsibleSearchSources extends StatefulWidget {
  final List<SearchResult> sources;
  final Color textColor;
  final bool initiallyExpanded;

  const _CollapsibleSearchSources({
    required this.sources,
    required this.textColor,
    this.initiallyExpanded = false,
  });

  @override
  State<_CollapsibleSearchSources> createState() =>
      _CollapsibleSearchSourcesState();
}

class _CollapsibleSearchSourcesState extends State<_CollapsibleSearchSources> {
  late bool _isExpanded;

  @override
  void initState() {
    super.initState();
    _isExpanded = widget.initiallyExpanded;
  }

  String? _formatDate(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    final parsed = DateTime.tryParse(trimmed);
    if (parsed != null) {
      final y = parsed.year.toString().padLeft(4, '0');
      final m = parsed.month.toString().padLeft(2, '0');
      final d = parsed.day.toString().padLeft(2, '0');
      return '$y-$m-$d';
    }
    return trimmed.length > 24 ? '${trimmed.substring(0, 24)}…' : trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final count = widget.sources.length;

    return Container(
      margin: const EdgeInsets.only(top: AriaSpacing.sm, bottom: 2),
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(AriaRadius.md),
        border: Border.all(color: tokens.luminousBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AriaTactileScale(
            child: InkWell(
              key: const Key('sources_toggle_button'),
              borderRadius: BorderRadius.circular(AriaRadius.md),
              onTap: () {
                setState(() {
                  _isExpanded = !_isExpanded;
                });
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AriaSpacing.minTouchTarget,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.travel_explore_rounded,
                        size: 16,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Sources ($count)',
                        textHeightBehavior:
                            AriaTypography.multilingualHeightBehavior,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _isExpanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: colors.primary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: AriaMotion.duration(context, AriaMotion.fast),
            curve: AriaMotion.curve(context, AriaMotion.standardCurve),
            alignment: Alignment.topCenter,
            child: _isExpanded
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Divider(height: 1, color: tokens.subtleBorder),
                      Padding(
                        padding: const EdgeInsets.all(AriaSpacing.sm),
                        child: Column(
                          children: [
                            for (final source in widget.sources)
                              _buildSourceCard(context, source),
                          ],
                        ),
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildSourceCard(BuildContext context, SearchResult source) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final dateStr = _formatDate(source.publishedDate);

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: AriaTactileScale(
        pressedScale: 0.985,
        child: InkWell(
          key: Key('source_card_${source.index}'),
          borderRadius: BorderRadius.circular(AriaRadius.xs),
          onTap: () async {
            final opened = await SafeUrlLauncher.openUrl(source.url);
            if (!opened && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Cannot open source link: ${source.url}'),
                  duration: const Duration(seconds: 2),
                ),
              );
            }
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AriaSpacing.minTouchTarget,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AriaRadius.xs),
                border: Border.all(color: tokens.subtleBorder),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '[${source.index}]',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: AriaSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                source.domain,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: colors.primary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (dateStr != null) ...[
                              const SizedBox(width: 6),
                              Text(
                                dateStr,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                            const SizedBox(width: 4),
                            Icon(
                              Icons.open_in_new_rounded,
                              size: 13,
                              color: colors.primary.withValues(alpha: 0.78),
                            ),
                          ],
                        ),
                        if (source.attributionText != null &&
                            source.attributionText!.trim().isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            source.attributionText!,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        const SizedBox(height: 2),
                        Text(
                          source.title,
                          textHeightBehavior:
                              AriaTypography.multilingualHeightBehavior,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: colors.onSurface,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (source.snippet.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            source.snippet,
                            textHeightBehavior:
                                AriaTypography.multilingualHeightBehavior,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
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
