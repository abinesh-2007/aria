/// Text Preprocessing and Speech Preparation Layer for Offline TTS.
///
/// Converts rich AI markdown text into natural, spoken phrasing without altering
/// the underlying response displayed in the chat interface.
///
/// Handles Companion Mode (warm, conversational, friendly pacing, emoji stripping)
/// and AI Chat Mode (clear, structured, code block summarization, list pacing).
library;

import 'spoken_text_preparer.dart';

class TtsTextPreprocessor {
  /// Regular expressions for markdown syntax cleanup.
  static final RegExp _markdownLinks = RegExp(r'\[([^\]]+)\]\([^\)]+\)');
  static final RegExp _markdownImage = RegExp(r'!\[([^\]]*)\]\([^\)]+\)');
  static final RegExp _codeBlock = RegExp(r'```[\s\S]*?```', multiLine: true);
  static final RegExp _inlineCode = RegExp(r'`([^`]+)`');
  static final RegExp _boldItalics = RegExp(r'(\*{1,3}|_{1,3})(.*?)\1');
  static final RegExp _headers = RegExp(r'^[#]{1,6}\s+', multiLine: true);
  static final RegExp _blockquotes = RegExp(r'^[>]\s+', multiLine: true);
  static final RegExp _horizontalRules = RegExp(r'^-{3,}$', multiLine: true);
  static final RegExp _strikethrough = RegExp(r'~~(.*?)~~');
  static final RegExp _bulletPoints = RegExp(r'^\s*[-*+]\s+', multiLine: true);
  static final RegExp _numberedList = RegExp(
    r'^\s*(\d+)\.\s+',
    multiLine: true,
  );
  static final RegExp _urlRegex = RegExp(
    r'https?:\/\/(www\.)?[-a-zA-Z0-9@:%._\+~#=]{1,256}\.[a-zA-Z0-9()]{1,6}\b([-a-zA-Z0-9()@:%_\+.~#?&//=]*)',
  );
  static final RegExp _citationRegex = RegExp(r'\s*\[\d+(?:\s*,\s*\d+)*\]');
  static final RegExp _internalBracketLabelRegex = RegExp(
    r'\[(?:Inference interrupted:[^\]]*|SEARCH EVIDENCE[^\]]*|END OF SEARCH EVIDENCE|Evidence truncated[^\]]*|Page\s+\d+)\]',
    caseSensitive: false,
  );
  static final RegExp _spaceBeforePunctRegex = RegExp(r'\s+([.,!?;:])');
  static final RegExp _multipleWhitespace = RegExp(r'\s{2,}');

  /// Common conversational emoji patterns to strip or translate so TTS doesn't
  /// speak mechanical unicode character names (e.g. "smiling face with smiling eyes").
  static final RegExp _emojiRegex = RegExp(
    r'[\u{1F600}-\u{1F64F}\u{1F300}-\u{1F5FF}\u{1F680}-\u{1F6FF}\u{1F700}-\u{1F77F}\u{1F780}-\u{1F7FF}\u{1F800}-\u{1F8FF}\u{1F900}-\u{1F9FF}\u{1FA00}-\u{1FA6F}\u{1FA70}-\u{1FAFF}\u{2600}-\u{26FF}\u{2700}-\u{27BF}\u{FE00}-\u{FE0F}]',
    unicode: true,
  );

  /// Common abbreviations mapped to their natural spoken expansions.
  static const Map<String, String> _abbreviations = {
    r'\be\.g\.(?=[\s,;!?]|$)': 'for example',
    r'\bi\.e\.(?=[\s,;!?]|$)': 'that is',
    r'\bDr\.(?=[\s,;!?]|$)': 'Doctor',
    r'\bMr\.(?=[\s,;!?]|$)': 'Mister',
    r'\bMrs\.(?=[\s,;!?]|$)': 'Missus',
    r'\bMs\.(?=[\s,;!?]|$)': 'Mizz',
    r'\bvs\.(?=[\s,;!?]|$)': 'versus',
    r'\bapprox\.(?=[\s,;!?]|$)': 'approximately',
    r'\betc\.(?=[\s,;!?]|$)': 'and so on',
    r'\bAPI\b': 'A P I',
    r'\bSDK\b': 'S D K',
    r'\bUI\b': 'U I',
    r'\bRAM\b': 'ram',
    r'\bWAV\b': 'wave',
    r'\bPCM\b': 'P C M',
  };

  /// Prepares text for Companion Mode voice delivery.
  ///
  /// Pacing is warm, friendly, and natural. Code blocks and technical formatting
  /// are stripped. Common emojis are removed so the engine doesn't read symbol names.
  static String preprocessForCompanion(String rawText) {
    if (rawText.trim().isEmpty) return '';

    String text = rawText;

    // 1. Remove code blocks entirely (conversations should remain intimate and natural)
    text = text.replaceAll(_codeBlock, '');

    // 2. Remove images and replace links with anchor text
    text = text.replaceAll(_markdownImage, '');
    text = text.replaceAllMapped(_markdownLinks, (m) => m.group(1) ?? '');

    // 3. Strip raw URLs, citations, and internal debug/status labels
    text = text.replaceAll(_urlRegex, '');
    text = text.replaceAll(_internalBracketLabelRegex, '');
    text = text.replaceAll(_citationRegex, '');

    // 4. Strip markdown formatting
    text = text.replaceAllMapped(_boldItalics, (m) => m.group(2) ?? '');
    text = text.replaceAllMapped(_inlineCode, (m) => m.group(1) ?? '');
    text = text.replaceAll(_headers, '');
    text = text.replaceAll(_blockquotes, '');
    text = text.replaceAll(_horizontalRules, '');
    text = text.replaceAll(_strikethrough, '');
    text = text.replaceAll(_bulletPoints, ', ');
    text = text.replaceAll(_numberedList, ', ');

    // 5. Expand abbreviations
    _abbreviations.forEach((pattern, replacement) {
      text = text.replaceAll(
        RegExp(pattern, caseSensitive: false),
        replacement,
      );
    });

    // 6. Clean emojis
    text = text.replaceAll(_emojiRegex, '');

    // 7. Normalize whitespace and punctuation spacing
    text = text.replaceAll(_multipleWhitespace, ' ');
    text = text.replaceAll(_spaceBeforePunctRegex, r'$1').trim();

    return text;
  }

  /// Prepares text for AI Chat Mode voice delivery.
  ///
  /// Pacing is clear, structured, and informative. Code blocks are summarized as
  /// "[Code block omitted]" rather than read aloud character-by-character.
  /// Lists and steps are given natural spoken pauses.
  static String preprocessForAiChat(String rawText) {
    if (rawText.trim().isEmpty) return '';

    String text = rawText;

    // 1. Summarize code blocks
    text = text.replaceAll(_codeBlock, ' Here is the code snippet. ');

    // 2. Remove images and replace links with anchor text
    text = text.replaceAll(_markdownImage, '');
    text = text.replaceAllMapped(_markdownLinks, (m) => m.group(1) ?? '');

    // 3. Replace URLs and strip citation/internal labels
    text = text.replaceAll(_urlRegex, 'the link');
    text = text.replaceAll(_internalBracketLabelRegex, '');
    text = text.replaceAll(_citationRegex, '');

    // 4. Strip markdown headers and styling
    text = text.replaceAllMapped(_boldItalics, (m) => m.group(2) ?? '');
    text = text.replaceAllMapped(_inlineCode, (m) => m.group(1) ?? '');
    text = text.replaceAll(_headers, '');
    text = text.replaceAll(_blockquotes, '');
    text = text.replaceAll(_horizontalRules, '');
    text = text.replaceAll(_strikethrough, '');

    // 5. Transform numbered lists and bullet points into natural spoken steps
    text = text.replaceAllMapped(_numberedList, (m) => 'Step ${m.group(1)}: ');
    text = text.replaceAll(_bulletPoints, 'Also, ');

    // 6. Expand abbreviations
    _abbreviations.forEach((pattern, replacement) {
      text = text.replaceAll(
        RegExp(pattern, caseSensitive: false),
        replacement,
      );
    });

    // 7. Clean emojis
    text = text.replaceAll(_emojiRegex, '');

    // 8. Normalize whitespace and punctuation spacing
    text = text.replaceAll(_multipleWhitespace, ' ');
    text = text.replaceAll(_spaceBeforePunctRegex, r'$1').trim();

    return text;
  }

  /// Splits preprocessed speech into sentence-sized chunks for low-latency streaming TTS.
  ///
  /// Breaks on sentence terminators (. ! ? \n) while keeping sentence integrity
  /// and avoiding awkward mid-clause cutoffs.
  static List<String> splitIntoSentences(String text) {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return [];

    final sentences = <String>[];
    // Split by period, exclamation, question mark, or newline followed by whitespace/end
    final sentenceEnd = RegExp(r'(?<=[.!?\n])\s+');
    final rawChunks = cleaned.split(sentenceEnd);

    for (final raw in rawChunks) {
      final chunk = raw.trim();
      if (chunk.isNotEmpty) {
        // If chunk is excessively long (> 200 chars without sentence end), split on comma or semicolon
        if (chunk.length > 200) {
          final subChunks = chunk.split(RegExp(r'(?<=[,;])\s+'));
          for (final sub in subChunks) {
            final trimmedSub = sub.trim();
            if (trimmedSub.isNotEmpty) {
              sentences.add(trimmedSub);
            }
          }
        } else {
          sentences.add(chunk);
        }
      }
    }

    return sentences;
  }

  /// Word- and phrase-level Tanglish-to-Tamil spoken normalization for
  /// Tamil TTS pronunciation without modifying the displayed chat text.
  static String normalizeTanglishForSpeech(String text) {
    return const SpokenTextPreparer().normalizeTanglishForSpeech(text);
  }
}
