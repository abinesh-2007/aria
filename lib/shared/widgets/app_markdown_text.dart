import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/design_system.dart';

/// A lightweight, robust, zero-dependency Markdown renderer for Aria chat messages.
///
/// Converts common Markdown formatting into native Flutter [Text.rich], [TextSpan],
/// and structured block widgets without requiring external packages.
///
/// Supported formatting:
/// - **Bold**: `**text**` and `__text__`
/// - *Italic*: `*text*` and `_text_`
/// - ***Bold Italic***: `***text***`
/// - Inline Code: `` `code` ``
/// - Strikethrough: `~~text~~`
/// - Code Blocks: ```` ```lang ... ``` ```` with dark background, monospaced font,
///   and horizontal scrolling
/// - Bullet Lists: `* `, `- `, `+ `, `• ` with hanging indentation
/// - Numbered Lists: `1. `, `2. ` with hanging indentation
/// - Headings: `# `, `## `, `### `
/// - Blockquotes: `> quote` with vertical accent border
/// - Malformed or unclosed Markdown is handled safely without throwing exceptions
/// - Preserves Tamil, Devanagari, English, and Emoji Unicode rendering
class AppMarkdownText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final bool isUser;
  final TextAlign textAlign;

  const AppMarkdownText({
    super.key,
    required this.text,
    this.style,
    this.isUser = false,
    this.textAlign = TextAlign.start,
  });

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final isIndic = AriaTypography.containsIndicScript(text);
    final rawBaseStyle =
        style ??
        theme.textTheme.bodyMedium?.copyWith(
          color: isUser ? colors.onPrimary : colors.onSurface,
        );
    final baseStyle = AriaTypography.multilingualBody(
      rawBaseStyle,
      isIndic: isIndic,
    );

    final blocks = _parseBlocks(text);

    if (blocks.isEmpty) {
      return const SizedBox.shrink();
    }

    if (blocks.length == 1 && blocks.first is _ParagraphBlock) {
      final p = blocks.first as _ParagraphBlock;
      return Text.rich(
        TextSpan(
          children: _parseInlineSpans(
            p.text,
            baseStyle,
            colors: colors,
            isDark: isDark,
            isUser: isUser,
          ),
        ),
        textAlign: textAlign,
        textHeightBehavior: AriaTypography.multilingualHeightBehavior,
        style: baseStyle,
      );
    }

    return Column(
      crossAxisAlignment: isUser
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < blocks.length; i++) ...[
          if (i > 0) const SizedBox(height: AriaSpacing.xs + 2),
          _buildBlockWidget(context, blocks[i], baseStyle),
        ],
      ],
    );
  }

  Widget _buildBlockWidget(
    BuildContext context,
    _MarkdownBlock block,
    TextStyle? baseStyle,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    switch (block) {
      case _ParagraphBlock():
        return Text.rich(
          TextSpan(
            children: _parseInlineSpans(
              block.text,
              baseStyle,
              colors: colors,
              isDark: isDark,
              isUser: isUser,
            ),
          ),
          textAlign: textAlign,
          textHeightBehavior: AriaTypography.multilingualHeightBehavior,
          style: baseStyle,
        );

      case _HeadingBlock():
        double sizeFactor = 1.15;
        FontWeight weight = FontWeight.w600;
        if (block.level == 1) {
          sizeFactor = 1.3;
          weight = FontWeight.bold;
        } else if (block.level == 2) {
          sizeFactor = 1.2;
          weight = FontWeight.bold;
        }

        final headingStyle = baseStyle?.copyWith(
          fontSize: (baseStyle.fontSize ?? 15) * sizeFactor,
          fontWeight: weight,
          height: 1.36,
          leadingDistribution: TextLeadingDistribution.even,
        );

        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2),
          child: Text.rich(
            TextSpan(
              children: _parseInlineSpans(
                block.text,
                headingStyle,
                colors: colors,
                isDark: isDark,
                isUser: isUser,
              ),
            ),
            textAlign: textAlign,
            textHeightBehavior: AriaTypography.multilingualHeightBehavior,
            style: headingStyle,
          ),
        );

      case _BulletItemBlock():
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8, top: 1),
                child: Text(
                  '•',
                  textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                  style: baseStyle?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: isUser ? baseStyle.color : colors.primary,
                  ),
                ),
              ),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    children: _parseInlineSpans(
                      block.text,
                      baseStyle,
                      colors: colors,
                      isDark: isDark,
                      isUser: isUser,
                    ),
                  ),
                  textAlign: textAlign,
                  textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                  style: baseStyle,
                ),
              ),
            ],
          ),
        );

      case _NumberedItemBlock():
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8, top: 1),
                child: Text(
                  '${block.number}.',
                  textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                  style: baseStyle?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: isUser ? baseStyle.color : colors.primary,
                  ),
                ),
              ),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    children: _parseInlineSpans(
                      block.text,
                      baseStyle,
                      colors: colors,
                      isDark: isDark,
                      isUser: isUser,
                    ),
                  ),
                  textAlign: textAlign,
                  textHeightBehavior: AriaTypography.multilingualHeightBehavior,
                  style: baseStyle,
                ),
              ),
            ],
          ),
        );

      case _CodeBlockBlock():
        return _MarkdownCodeBlock(
          code: block.code,
          language: block.language,
        );

      case _BlockquoteBlock():
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
          decoration: BoxDecoration(
            color: isUser
                ? colors.onPrimary.withValues(alpha: 0.08)
                : colors.surfaceContainerHighest.withValues(
                    alpha: isDark ? 0.32 : 0.42,
                  ),
            borderRadius: const BorderRadius.only(
              topRight: Radius.circular(AriaRadius.xs),
              bottomRight: Radius.circular(AriaRadius.xs),
            ),
            border: Border(
              left: BorderSide(
                color: isUser
                    ? colors.onPrimary.withValues(alpha: 0.72)
                    : colors.primary,
                width: 3,
              ),
            ),
          ),
          child: Text.rich(
            TextSpan(
              children: _parseInlineSpans(
                block.text,
                baseStyle?.copyWith(fontStyle: FontStyle.italic),
                colors: colors,
                isDark: isDark,
                isUser: isUser,
              ),
            ),
            textAlign: textAlign,
            textHeightBehavior: AriaTypography.multilingualHeightBehavior,
            style: baseStyle?.copyWith(fontStyle: FontStyle.italic),
          ),
        );

      case _TableBlock():
        final headerStyle = baseStyle?.copyWith(
          fontWeight: FontWeight.bold,
          color: isUser ? baseStyle.color : colors.primary,
        );
        final tableBorderColor = isUser
            ? colors.onPrimary.withValues(alpha: 0.24)
            : tokens.subtleBorder;
        final innerDividerColor = isUser
            ? colors.onPrimary.withValues(alpha: 0.16)
            : tokens.subtleBorder.withValues(alpha: 0.75);

        return Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AriaRadius.sm),
            border: Border.all(color: tableBorderColor),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              border: TableBorder(
                horizontalInside: BorderSide(
                  color: innerDividerColor,
                  width: 1,
                ),
                verticalInside: BorderSide(
                  color: innerDividerColor,
                  width: 1,
                ),
              ),
              children: [
                TableRow(
                  decoration: BoxDecoration(
                    color: isUser
                        ? colors.onPrimary.withValues(alpha: 0.14)
                        : colors.surfaceContainerHighest.withValues(
                            alpha: isDark ? 0.75 : 0.85,
                          ),
                  ),
                  children: [
                    for (int c = 0; c < block.columnCount; c++)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Text.rich(
                          TextSpan(
                            children: _parseInlineSpans(
                              c < block.headers.length ? block.headers[c] : '',
                              headerStyle,
                              colors: colors,
                              isDark: isDark,
                              isUser: isUser,
                            ),
                          ),
                          textAlign: c < block.alignments.length
                              ? block.alignments[c]
                              : TextAlign.left,
                          style: headerStyle,
                        ),
                      ),
                  ],
                ),
                for (int r = 0; r < block.rows.length; r++)
                  TableRow(
                    decoration: BoxDecoration(
                      color: r.isOdd
                          ? (isUser
                                ? colors.onPrimary.withValues(alpha: 0.06)
                                : colors.surfaceContainerHighest.withValues(
                                    alpha: isDark ? 0.28 : 0.36,
                                  ))
                          : Colors.transparent,
                    ),
                    children: [
                      for (int c = 0; c < block.columnCount; c++)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Text.rich(
                            TextSpan(
                              children: _parseInlineSpans(
                                c < block.rows[r].length
                                    ? block.rows[r][c]
                                    : '',
                                baseStyle,
                                colors: colors,
                                isDark: isDark,
                                isUser: isUser,
                              ),
                            ),
                            textAlign: c < block.alignments.length
                                ? block.alignments[c]
                                : TextAlign.left,
                            style: baseStyle,
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
    }
  }

  /// Parses raw text into discrete Markdown block elements.
  static List<_MarkdownBlock> _parseBlocks(String input) {
    final lines = input.split('\n');
    final blocks = <_MarkdownBlock>[];

    bool inCode = false;
    String codeLang = '';
    final codeLines = <String>[];
    final currentParagraphLines = <String>[];

    void flushParagraph() {
      if (currentParagraphLines.isNotEmpty) {
        final pText = currentParagraphLines.join('\n');
        if (pText.trim().isNotEmpty) {
          blocks.add(_ParagraphBlock(pText));
        }
        currentParagraphLines.clear();
      }
    }

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trim();

      if (inCode) {
        if (trimmed.startsWith('```')) {
          inCode = false;
          blocks.add(
            _CodeBlockBlock(code: codeLines.join('\n'), language: codeLang),
          );
          codeLines.clear();
          codeLang = '';
        } else {
          codeLines.add(line);
        }
        continue;
      }

      if (trimmed.startsWith('```')) {
        flushParagraph();
        inCode = true;
        codeLang = trimmed.substring(3).trim();
        codeLines.clear();
        continue;
      }

      if (trimmed.isEmpty) {
        flushParagraph();
        continue;
      }

      // Heading: #, ##, ###
      final headingMatch = RegExp(r'^(#{1,3})\s+(.*)$').firstMatch(line);
      if (headingMatch != null) {
        flushParagraph();
        final level = headingMatch.group(1)!.length;
        final text = headingMatch.group(2)!;
        blocks.add(_HeadingBlock(level: level, text: text));
        continue;
      }

      // Blockquote: > text
      if (trimmed.startsWith('> ') || trimmed == '>') {
        flushParagraph();
        final quoteText = trimmed.length > 2 ? trimmed.substring(2) : '';
        blocks.add(_BlockquoteBlock(quoteText));
        continue;
      }

      // Bullet item: *, -, +, •
      final bulletMatch = RegExp(r'^(\*|\-|\+|•)\s+(.*)$').firstMatch(trimmed);
      if (bulletMatch != null) {
        flushParagraph();
        blocks.add(_BulletItemBlock(bulletMatch.group(2)!));
        continue;
      }

      // Numbered item: 1. text or 1) text
      final numMatch = RegExp(r'^(\d+)[\.\)]\s+(.*)$').firstMatch(trimmed);
      if (numMatch != null) {
        flushParagraph();
        blocks.add(
          _NumberedItemBlock(
            number: numMatch.group(1)!,
            text: numMatch.group(2)!,
          ),
        );
        continue;
      }

      // Table: header line with '|' and next line is a delimiter row
      if (line.contains('|') && i + 1 < lines.length) {
        final nextLine = lines[i + 1].trim();
        if (nextLine.contains('-')) {
          final possibleDelimiters = _splitTableRow(nextLine);
          if (_isDelimiterRow(possibleDelimiters)) {
            flushParagraph();
            final headers = _splitTableRow(line);
            final alignments = <TextAlign>[];
            final colCount = possibleDelimiters.length > headers.length
                ? possibleDelimiters.length
                : headers.length;

            for (int d = 0; d < colCount; d++) {
              if (d < possibleDelimiters.length) {
                final cell = possibleDelimiters[d];
                final leftColon = cell.startsWith(':');
                final rightColon = cell.endsWith(':');
                if (leftColon && rightColon) {
                  alignments.add(TextAlign.center);
                } else if (rightColon) {
                  alignments.add(TextAlign.right);
                } else {
                  alignments.add(TextAlign.left);
                }
              } else {
                alignments.add(TextAlign.left);
              }
            }

            final rows = <List<String>>[];
            i += 2; // skip header and delimiter

            while (i < lines.length) {
              final rowLine = lines[i];
              final trimmedRow = rowLine.trim();
              if (trimmedRow.isEmpty ||
                  trimmedRow.startsWith('```') ||
                  !trimmedRow.contains('|')) {
                break;
              }
              rows.add(_splitTableRow(rowLine));
              i++;
            }

            blocks.add(
              _TableBlock(headers: headers, alignments: alignments, rows: rows),
            );

            i--; // decrement because loop will increment i
            continue;
          }
        }
      }

      // Normal paragraph line
      currentParagraphLines.add(line);
    }

    // Safely emit any unclosed code block or trailing paragraph
    if (inCode) {
      blocks.add(
        _CodeBlockBlock(code: codeLines.join('\n'), language: codeLang),
      );
    } else {
      flushParagraph();
    }

    return blocks;
  }

  /// Master regular expression for inline markdown tokens.
  ///
  /// Group 1: Inline code `...`
  /// Group 2: Bold-Italic ***...***
  /// Group 3: Bold **...**
  /// Group 4: Bold __...__
  /// Group 5: Italic *...*
  /// Group 6: Italic _..._
  /// Group 7: Strikethrough ~~...~~
  static final RegExp _inlineTokenRegex = RegExp(
    r'(`[^`\n]+`)|'
    r'(\*\*\*[^\s*](?:[^*\n]*[^\s*])?\*\*\*)|'
    r'(\*\*[^\s*](?:[^*\n]*[^\s*])?\*\*)|'
    r'(__[^\s_](?:[^_\n]*[^\s_])?__)|'
    r'(\*[^\s*](?:[^*\n]*[^\s*])?\*)|'
    r'(_[^\s_](?:[^_\n]*[^\s_])?_)|'
    r'(~~[^\s~](?:[^~\n]*[^\s~])?~~)',
  );

  /// Parses inline formatting into a list of [TextSpan]s.
  static List<InlineSpan> _parseInlineSpans(
    String text,
    TextStyle? baseStyle, {
    required ColorScheme colors,
    required bool isDark,
    bool isUser = false,
  }) {
    if (text.isEmpty) return const [];

    final inlineCodeBg = isUser
        ? colors.onPrimary.withValues(alpha: 0.16)
        : colors.surfaceContainerHighest.withValues(
            alpha: isDark ? 0.85 : 0.82,
          );
    final inlineCodeFg = isUser ? colors.onPrimary : colors.onSurface;

    final spans = <InlineSpan>[];
    int lastIndex = 0;

    for (final match in _inlineTokenRegex.allMatches(text)) {
      if (match.start > lastIndex) {
        spans.add(
          TextSpan(
            text: text.substring(lastIndex, match.start),
            style: baseStyle,
          ),
        );
      }

      final matchedString = match.group(0)!;

      if (match.group(1) != null) {
        // Inline code
        final codeContent = matchedString.substring(
          1,
          matchedString.length - 1,
        );
        spans.add(
          TextSpan(
            text: codeContent,
            style: baseStyle?.copyWith(
              fontFamily: 'monospace',
              fontSize: (baseStyle.fontSize ?? 14) * 0.92,
              fontWeight: FontWeight.w500,
              color: inlineCodeFg,
              backgroundColor: inlineCodeBg,
            ),
          ),
        );
      } else if (match.group(2) != null) {
        // Bold-Italic ***
        final content = matchedString.substring(3, matchedString.length - 3);
        spans.add(
          TextSpan(
            text: content,
            style: baseStyle?.copyWith(
              fontWeight: FontWeight.bold,
              fontStyle: FontStyle.italic,
            ),
          ),
        );
      } else if (match.group(3) != null || match.group(4) != null) {
        // Bold ** or __
        final content = matchedString.substring(2, matchedString.length - 2);
        spans.add(
          TextSpan(
            text: content,
            style: baseStyle?.copyWith(fontWeight: FontWeight.bold),
          ),
        );
      } else if (match.group(5) != null || match.group(6) != null) {
        // Italic * or _
        final content = matchedString.substring(1, matchedString.length - 1);
        spans.add(
          TextSpan(
            text: content,
            style: baseStyle?.copyWith(fontStyle: FontStyle.italic),
          ),
        );
      } else if (match.group(7) != null) {
        // Strikethrough ~~
        final content = matchedString.substring(2, matchedString.length - 2);
        spans.add(
          TextSpan(
            text: content,
            style: baseStyle?.copyWith(decoration: TextDecoration.lineThrough),
          ),
        );
      }

      lastIndex = match.end;
    }

    if (lastIndex < text.length) {
      spans.add(TextSpan(text: text.substring(lastIndex), style: baseStyle));
    }

    return spans;
  }

  /// Splits a markdown table row into trimmed cell contents.
  static List<String> _splitTableRow(String row) {
    var trimmed = row.trim();
    if (trimmed.startsWith('|')) {
      trimmed = trimmed.substring(1);
    }
    if (trimmed.endsWith('|')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed.split('|').map((c) => c.trim()).toList();
  }

  /// Validates whether a list of cells forms a markdown table delimiter row (e.g. :---, :---:, ---:).
  static bool _isDelimiterRow(List<String> cells) {
    if (cells.isEmpty) return false;
    for (final cell in cells) {
      if (cell.isEmpty) return false;
      if (!RegExp(r'^:?-+:?$').hasMatch(cell)) {
        return false;
      }
    }
    return true;
  }
}

sealed class _MarkdownBlock {
  const _MarkdownBlock();
}

class _ParagraphBlock extends _MarkdownBlock {
  final String text;
  const _ParagraphBlock(this.text);
}

class _HeadingBlock extends _MarkdownBlock {
  final int level;
  final String text;
  const _HeadingBlock({required this.level, required this.text});
}

class _BulletItemBlock extends _MarkdownBlock {
  final String text;
  const _BulletItemBlock(this.text);
}

class _NumberedItemBlock extends _MarkdownBlock {
  final String number;
  final String text;
  const _NumberedItemBlock({required this.number, required this.text});
}

class _CodeBlockBlock extends _MarkdownBlock {
  final String code;
  final String language;
  const _CodeBlockBlock({required this.code, required this.language});
}

class _BlockquoteBlock extends _MarkdownBlock {
  final String text;
  const _BlockquoteBlock(this.text);
}

class _TableBlock extends _MarkdownBlock {
  final List<String> headers;
  final List<TextAlign> alignments;
  final List<List<String>> rows;

  const _TableBlock({
    required this.headers,
    required this.alignments,
    required this.rows,
  });

  int get columnCount {
    int count = headers.length;
    for (final row in rows) {
      if (row.length > count) count = row.length;
    }
    return count;
  }
}

/// Code block renderer with language header and accessible (>=48dp) Copy button.
class _MarkdownCodeBlock extends StatefulWidget {
  final String code;
  final String language;

  const _MarkdownCodeBlock({required this.code, required this.language});

  @override
  State<_MarkdownCodeBlock> createState() => _MarkdownCodeBlockState();
}

class _MarkdownCodeBlockState extends State<_MarkdownCodeBlock> {
  bool _copied = false;

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = AriaThemeTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final headerLabel = widget.language.isNotEmpty ? widget.language : 'code';

    final bodyBg = isDark
        ? colors.surfaceContainerLowest
        : colors.surfaceContainerHighest;
    final headerBg = isDark
        ? colors.surfaceContainerHighest.withValues(alpha: 0.72)
        : colors.surfaceContainerHigh;
    final borderColor = tokens.subtleBorder;
    final headerTextColor = colors.onSurfaceVariant;
    final codeTextColor = colors.onSurface;
    final copyAccent = _copied ? tokens.success.color : colors.onSurfaceVariant;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: bodyBg,
        borderRadius: BorderRadius.circular(AriaRadius.sm),
        border: Border.all(color: borderColor, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.only(left: 12, right: 4),
            decoration: BoxDecoration(
              color: headerBg,
              border: Border(bottom: BorderSide(color: borderColor, width: 1)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    headerLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 11.5,
                      fontFamily: 'monospace',
                      color: headerTextColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                AriaTactileScale(
                  child: AriaTouchTarget(
                    onTap: _copyCode,
                    semanticLabel: _copied ? 'Code copied' : 'Copy code',
                    tooltip: _copied ? 'Copied' : 'Copy code',
                    borderRadius: BorderRadius.circular(AriaRadius.xs),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _copied
                                ? Icons.check_rounded
                                : Icons.content_copy_rounded,
                            size: 14,
                            color: copyAccent,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _copied ? 'Copied' : 'Copy',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: copyAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(12),
            child: Text(
              widget.code,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12.5,
                color: codeTextColor,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
