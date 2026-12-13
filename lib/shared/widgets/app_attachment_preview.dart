import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/multimodal/media_models.dart';
import '../../core/multimodal/video_processing_service.dart';
import '../../core/theme/design_system.dart';

/// Reusable attachment preview strip rendered above chat composers.
class AppAttachmentPreview extends StatelessWidget {
  final List<MediaAttachment> attachments;
  final bool isProcessing;
  final String? processingMessage;
  final String? errorMessage;
  final void Function(String attachmentId) onRemove;
  final void Function(MediaAttachment attachment)? onTapAttachment;

  const AppAttachmentPreview({
    super.key,
    required this.attachments,
    this.isProcessing = false,
    this.processingMessage,
    this.errorMessage,
    required this.onRemove,
    this.onTapAttachment,
  });

  @override
  Widget build(BuildContext context) {
    if (attachments.isEmpty && !isProcessing && errorMessage == null) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AriaSpacing.md,
        vertical: AriaSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(top: BorderSide(color: tokens.luminousBorder)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (errorMessage != null) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 6.0),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 16,
                    color: tokens.error.color,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      errorMessage!,
                      textHeightBehavior:
                          AriaTypography.multilingualHeightBehavior,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: tokens.error.color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (isProcessing) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 6.0),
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
                      processingMessage ??
                          'Processing media (downscaling & EXIF normalization)...',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (attachments.isNotEmpty) ...[
            SizedBox(
              height: 124,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: attachments.length,
                separatorBuilder: (context, index) => const SizedBox(width: 4),
                itemBuilder: (context, index) {
                  final item = attachments[index];
                  final sizeKb = (item.fileSizeBytes / 1024).round();
                  final sizeLabel = sizeKb >= 1024
                      ? '${(item.fileSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB'
                      : '$sizeKb KB';
                  final isPdf = item.type == MediaType.documentPdf;
                  final isTextDoc = item.type == MediaType.documentText;
                  final isDoc = isPdf || isTextDoc;
                  final isVideo = item.type == MediaType.video;

                  return Padding(
                    padding: const EdgeInsets.only(top: 16, right: 16),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        if (isVideo)
                          Container(
                            width: 240,
                            height: 104,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surface,
                              borderRadius: BorderRadius.circular(
                                AriaRadius.md,
                              ),
                              border: Border.all(color: tokens.luminousBorder),
                            ),
                            child: Row(
                              children: [
                                Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        AriaRadius.xs,
                                      ),
                                      child: SizedBox(
                                        width: 56,
                                        height: 56,
                                        child: Image.file(
                                          File(item.normalizedPath),
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Container(
                                            color: colors.primaryContainer,
                                            child: Icon(
                                              Icons.videocam_rounded,
                                              color: colors.onPrimaryContainer,
                                              size: 26,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: colors.scrim.withValues(
                                          alpha: 0.62,
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.play_arrow_rounded,
                                        color: Colors.white,
                                        size: 16,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        item.fileName ?? 'video.mp4',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                              color: colors.onSurface,
                                            ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${DefaultVideoProcessingService.formatDuration(item.duration ?? Duration.zero)} • $sizeLabel',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                            ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${item.videoKeyframes?.length ?? 0} keyframes ready',
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: colors.primary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (isDoc)
                          AriaTactileScale(
                            enabled: onTapAttachment != null,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(AriaRadius.md),
                              onTap: onTapAttachment != null
                                  ? () => onTapAttachment!(item)
                                  : null,
                              child: Container(
                                width: 240,
                                height: 104,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.surface,
                                  borderRadius: BorderRadius.circular(
                                    AriaRadius.md,
                                  ),
                                  border: Border.all(
                                    color: tokens.luminousBorder,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 56,
                                      decoration: BoxDecoration(
                                        color: isPdf
                                            ? tokens.error.container
                                            : tokens.info.container,
                                        borderRadius: BorderRadius.circular(
                                          AriaRadius.xs,
                                        ),
                                        border: Border.all(
                                          color:
                                              (isPdf
                                                      ? tokens.error.color
                                                      : tokens.info.color)
                                                  .withAlpha(90),
                                        ),
                                      ),
                                      child: Center(
                                        child: Icon(
                                          isPdf
                                              ? Icons.picture_as_pdf_rounded
                                              : Icons.description_rounded,
                                          color: isPdf
                                              ? tokens.error.onContainer
                                              : tokens.info.onContainer,
                                          size: 24,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            item.fileName ??
                                                (isPdf
                                                    ? 'document.pdf'
                                                    : 'notes.txt'),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.labelMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                  color: colors.onSurface,
                                                ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            isPdf
                                                ? '${item.pageCount ?? 0} pages • $sizeKb KB'
                                                : '${item.pageCount ?? 1} section(s) • $sizeKb KB',
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                                  color:
                                                      colors.onSurfaceVariant,
                                                ),
                                          ),
                                          if (item.selectedStartPage != null ||
                                              item.selectedEndPage != null) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              'Range: p.${item.selectedStartPage ?? 1}–${item.selectedEndPage ?? item.pageCount ?? 1}',
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                    color: colors.primary,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                          ] else if (item.isScannedPdf) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              'Scanned Document',
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                    color: colors.primary,
                                                  ),
                                            ),
                                          ] else if (onTapAttachment !=
                                              null) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              'Tap to preview text',
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                    color: colors.primary,
                                                  ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        else ...[
                          Container(
                            width: 76,
                            height: 76,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                AriaRadius.md,
                              ),
                              border: Border.all(color: tokens.luminousBorder),
                              color: colors.surfaceContainerHigh,
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(
                                AriaRadius.md - 1,
                              ),
                              child: Image.file(
                                File(item.normalizedPath),
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    Center(
                                      child: Icon(
                                        Icons.image_outlined,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: 2,
                            left: 2,
                            right: 2,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: colors.scrim.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '$sizeKb KB',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                        Positioned(
                          top: -16,
                          right: -16,
                          child: AriaTactileScale(
                            child: AriaTouchTarget(
                              onTap: () => onRemove(item.id),
                              semanticLabel: 'Remove attachment',
                              tooltip: 'Remove attachment',
                              borderRadius: BorderRadius.circular(24),
                              child: Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: colors.error,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: colors.surface,
                                    width: 1.5,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: tokens.coreShadow.withValues(
                                        alpha: 0.28,
                                      ),
                                      blurRadius: 6,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Icon(
                                  Icons.close,
                                  size: 14,
                                  color: colors.onError,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Modal bottom sheet displaying extracted document text preview and an optional
/// page-range selector for large PDFs or multi-section text files before sending.
Future<void> showDocumentPreviewSheet({
  required BuildContext context,
  required MediaAttachment attachment,
  void Function(int? startPage, int? endPage)? onPageRangeChanged,
}) {
  final totalPages = attachment.pageCount ?? 1;
  final pages = attachment.documentPages ?? const [];
  var startPage = attachment.selectedStartPage ?? 1;
  var endPage = attachment.selectedEndPage ?? totalPages;

  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: AriaRadius.sheet),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          final theme = Theme.of(ctx);
          final colors = theme.colorScheme;
          final tokens = AriaThemeTokens.of(ctx);
          final filteredPages = pages.where(
            (p) => p.pageNumber >= startPage && p.pageNumber <= endPage,
          );
          final previewBuffer = StringBuffer();
          for (final p in filteredPages) {
            if (previewBuffer.length > 3500) break;
            final txt = p.text.trim();
            if (txt.isEmpty) continue;
            previewBuffer.writeln('--- [Page ${p.pageNumber}] ---');
            previewBuffer.writeln(txt);
            previewBuffer.writeln();
          }
          final previewText = previewBuffer.isEmpty
              ? (attachment.extractedText?.trim().isNotEmpty == true
                    ? attachment.extractedText!.trim()
                    : 'No digital text extracted (scanned or image-based pages).')
              : previewBuffer.toString().trim();

          return DraggableScrollableSheet(
            initialChildSize: 0.72,
            minChildSize: 0.45,
            maxChildSize: 0.92,
            expand: false,
            builder: (_, scrollController) {
              return Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  8,
                  20,
                  AriaLayout.bottomSafeInset(ctx, extra: 16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: attachment.type == MediaType.documentPdf
                                ? tokens.error.container
                                : tokens.info.container,
                            borderRadius: BorderRadius.circular(AriaRadius.md),
                          ),
                          child: Icon(
                            attachment.type == MediaType.documentPdf
                                ? Icons.picture_as_pdf_rounded
                                : Icons.description_rounded,
                            color: attachment.type == MediaType.documentPdf
                                ? tokens.error.onContainer
                                : tokens.info.onContainer,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                attachment.fileName ?? 'Document',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '$totalPages page(s)/section(s) • ${(attachment.fileSizeBytes / 1024).round()} KB',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    if (totalPages > 1 && onPageRangeChanged != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(AriaRadius.md),
                          border: Border.all(color: tokens.subtleBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Page Range: $startPage – $endPage (of $totalPages)',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                TextButton(
                                  onPressed: () {
                                    setModalState(() {
                                      startPage = 1;
                                      endPage = totalPages;
                                    });
                                    onPageRangeChanged(null, null);
                                  },
                                  child: const Text('All Pages'),
                                ),
                              ],
                            ),
                            RangeSlider(
                              values: RangeValues(
                                startPage.toDouble(),
                                endPage.toDouble(),
                              ),
                              min: 1,
                              max: totalPages.toDouble(),
                              divisions: totalPages > 1 ? totalPages - 1 : 1,
                              labels: RangeLabels('$startPage', '$endPage'),
                              onChanged: (values) {
                                setModalState(() {
                                  startPage = values.start.round();
                                  endPage = values.end.round();
                                });
                                onPageRangeChanged(startPage, endPage);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      'Extracted Text Preview',
                      style: theme.textTheme.labelLarge,
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(AriaRadius.md),
                          border: Border.all(color: tokens.subtleBorder),
                        ),
                        child: SingleChildScrollView(
                          controller: scrollController,
                          child: SelectableText(
                            previewText,
                            style: AriaTypography.multilingualBody(
                              theme.textTheme.bodySmall,
                              isIndic: AriaTypography.containsIndicScript(
                                previewText,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
    },
  );
}
