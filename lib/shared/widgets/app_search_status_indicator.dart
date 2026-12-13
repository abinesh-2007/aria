import 'package:flutter/material.dart';
import '../../core/search/domain/search_result.dart';
import '../../core/search/domain/search_state.dart';
import '../../core/theme/design_system.dart';

/// Real-time banner/badge widget showing grounded web search execution stages
/// in chat screens with accessible (>=48dp) recovery actions.
///
/// Only renders genuine runtime states from [SearchExecutionState],
/// [processingMessage], and [isGenerating] — never fabricated search progress.
class AppSearchStatusIndicator extends StatelessWidget {
  final SearchExecutionState searchState;
  final List<SearchResult>? searchSources;
  final String? detailMessage;
  final String? processingMessage;
  final bool isGenerating;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenSearchMob;
  final VoidCallback? onDismiss;
  final bool showCompletedBanner;

  const AppSearchStatusIndicator({
    super.key,
    required this.searchState,
    this.searchSources,
    this.detailMessage,
    this.processingMessage,
    this.isGenerating = false,
    this.onRetry,
    this.onOpenSearchMob,
    this.onDismiss,
    this.showCompletedBanner = false,
  });

  String? _resolveActiveSearchStageLabel(String? procMsg) {
    final lower = (procMsg ?? '').toLowerCase();
    if (lower.contains('check') || lower.contains('prepar')) {
      return 'Checking';
    }
    if (lower.contains('review') ||
        lower.contains('reading') ||
        lower.contains('finding') ||
        lower.contains('source')) {
      return 'Reviewing results';
    }
    return 'Searching';
  }

  @override
  Widget build(BuildContext context) {
    final isSynthesizingGroundedAnswer =
        searchState == SearchExecutionState.searchCompleted && isGenerating;

    if (searchState == SearchExecutionState.idle ||
        (searchState == SearchExecutionState.searchCompleted &&
            !showCompletedBanner &&
            !isSynthesizingGroundedAnswer)) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final sourceCount = searchSources?.length ?? 0;

    final IconData icon;
    final Color fgColor;
    final Color bgColor;
    final Color borderColor;
    final String message;
    final String? stageBadge;
    final String? secondaryBadge;
    var isLoading = false;

    switch (searchState) {
      case SearchExecutionState.searchingWeb:
        icon = Icons.travel_explore_rounded;
        fgColor = tokens.info.onContainer;
        bgColor = tokens.info.container;
        borderColor = tokens.info.color.withValues(alpha: isDark ? 0.42 : 0.34);
        stageBadge = _resolveActiveSearchStageLabel(processingMessage);
        secondaryBadge = null;
        message = 'Searching the web...';
        isLoading = true;
      case SearchExecutionState.searchCompleted:
        if (isSynthesizingGroundedAnswer) {
          icon = Icons.auto_awesome_rounded;
          fgColor = colors.onPrimaryContainer;
          bgColor = colors.primaryContainer;
          borderColor = colors.primary.withValues(alpha: isDark ? 0.42 : 0.32);
          stageBadge = 'Generating answer';
          secondaryBadge = sourceCount > 0
              ? 'Sources available ($sourceCount)'
              : null;
          message = (processingMessage != null &&
                  processingMessage!.trim().isNotEmpty)
              ? processingMessage!.trim()
              : 'Generating grounded answer...';
          isLoading = true;
        } else {
          icon = Icons.check_circle_outline_rounded;
          fgColor = tokens.success.onContainer;
          bgColor = tokens.success.container;
          borderColor = tokens.success.color.withValues(
            alpha: isDark ? 0.42 : 0.34,
          );
          stageBadge = sourceCount > 0 ? 'Sources available' : null;
          secondaryBadge = null;
          message = sourceCount > 0
              ? 'Found $sourceCount sources'
              : 'Search completed';
        }
      case SearchExecutionState.noUsefulResults:
        icon = Icons.search_off_rounded;
        fgColor = tokens.warning.onContainer;
        bgColor = tokens.warning.container;
        borderColor = tokens.warning.color.withValues(
          alpha: isDark ? 0.44 : 0.36,
        );
        stageBadge = 'Unable to verify';
        secondaryBadge = null;
        message = 'No useful search results were found.';
      case SearchExecutionState.searchUnavailable:
        icon = Icons.cloud_off_rounded;
        fgColor = tokens.error.onContainer;
        bgColor = tokens.error.container;
        borderColor = tokens.error.color.withValues(
          alpha: isDark ? 0.46 : 0.38,
        );
        stageBadge = 'Unable to verify';
        secondaryBadge = null;
        message = (detailMessage != null && detailMessage!.trim().isNotEmpty)
            ? detailMessage!.trim()
            : 'Live search is temporarily unavailable. Check your connection or search settings.';
      case SearchExecutionState.blockedByStrictPrivacy:
        icon = Icons.lock_outline_rounded;
        fgColor = colors.onPrimaryContainer;
        bgColor = colors.primaryContainer;
        borderColor = colors.primary.withValues(alpha: isDark ? 0.40 : 0.32);
        stageBadge = 'On-device only';
        secondaryBadge = null;
        message =
            'Online search is blocked because Strict On-Device Only is enabled.';
      case SearchExecutionState.searchCancelled:
        icon = Icons.cancel_outlined;
        fgColor = colors.onSurfaceVariant;
        bgColor = tokens.neutralContainer;
        borderColor = tokens.luminousBorder;
        stageBadge = null;
        secondaryBadge = null;
        message = 'Search cancelled';
      case SearchExecutionState.searchDisabled:
        icon = Icons.search_off_rounded;
        fgColor = colors.onSurfaceVariant;
        bgColor = tokens.neutralContainer;
        borderColor = tokens.luminousBorder;
        stageBadge = 'Unable to verify';
        secondaryBadge = null;
        message = 'Search disabled';
      case SearchExecutionState.idle:
        return const SizedBox.shrink();
    }

    final hasRecoveryActions =
        searchState == SearchExecutionState.searchUnavailable &&
        (onRetry != null || onOpenSearchMob != null);

    return Container(
      key: const Key('search_status_indicator'),
      margin: const EdgeInsets.symmetric(
        horizontal: AriaSpacing.lg,
        vertical: AriaSpacing.xs,
      ),
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AriaRadius.lg),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (isLoading)
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: fgColor,
                  ),
                )
              else
                Icon(icon, size: 17, color: fgColor),
              const SizedBox(width: AriaSpacing.sm),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (stageBadge != null || secondaryBadge != null) ...[
                      Wrap(
                        spacing: AriaSpacing.xs,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (stageBadge != null)
                            _StagePill(label: stageBadge, fgColor: fgColor),
                          if (secondaryBadge != null)
                            _StagePill(
                              label: secondaryBadge,
                              fgColor: fgColor,
                              subtle: true,
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                    ],
                    Text(
                      message,
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: fgColor,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (onDismiss != null && !isLoading) ...[
                const SizedBox(width: AriaSpacing.xs),
                AriaTactileScale(
                  child: AriaTouchTarget(
                    onTap: onDismiss,
                    semanticLabel: 'Dismiss search status',
                    tooltip: 'Dismiss',
                    borderRadius: BorderRadius.circular(AriaRadius.sm),
                    child: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: fgColor,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (hasRecoveryActions) ...[
            const SizedBox(height: AriaSpacing.xs),
            Wrap(
              spacing: AriaSpacing.xs,
              runSpacing: 0,
              children: [
                if (onRetry != null)
                  AriaTactileScale(
                    child: AriaTouchTarget(
                      key: const Key('search_status_retry_button'),
                      onTap: onRetry,
                      semanticLabel: 'Retry web search',
                      tooltip: 'Retry search',
                      borderRadius: BorderRadius.circular(AriaRadius.sm),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.refresh_rounded,
                              size: 16,
                              color: fgColor,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Retry',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: fgColor,
                                fontWeight: FontWeight.w700,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (onOpenSearchMob != null)
                  AriaTactileScale(
                    child: AriaTouchTarget(
                      key: const Key('search_status_open_searchmob_button'),
                      onTap: onOpenSearchMob,
                      semanticLabel: 'Open SearchMob app',
                      tooltip: 'Open SearchMob',
                      borderRadius: BorderRadius.circular(AriaRadius.sm),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.open_in_new_rounded,
                              size: 15,
                              color: fgColor,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Open SearchMob',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: fgColor,
                                fontWeight: FontWeight.w700,
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StagePill extends StatelessWidget {
  final String label;
  final Color fgColor;
  final bool subtle;

  const _StagePill({
    required this.label,
    required this.fgColor,
    this.subtle = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: fgColor.withValues(alpha: subtle ? 0.08 : 0.14),
        borderRadius: AriaRadius.badge,
        border: Border.all(
          color: fgColor.withValues(alpha: subtle ? 0.18 : 0.28),
          width: 1,
        ),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: fgColor,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}
