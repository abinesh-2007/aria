/// Safe incremental phrase segmenter for streaming Gemma LLM responses.
///
/// Extracts complete, speakable phrases while generation is still in progress
/// so TTS synthesis can begin on the first phrase without waiting for the
/// entire response, while filtering out unfinished code fences, hidden control
/// tags, and search/tool markers.
class IncrementalSpeechSegmenter {
  static const int minPhraseChars = 18;
  static const int commaSplitChars = 48;

  static final RegExp _hiddenTagRegex = RegExp(
    r'<\|.*?\|>|\[(?:SEARCH|TOOL|META|THOUGHT):[^\]]*\]',
    caseSensitive: false,
  );

  int _consumedLength = 0;
  bool _insideCodeFence = false;

  void reset() {
    _consumedLength = 0;
    _insideCodeFence = false;
  }

  /// Feeds the latest accumulated [fullText] from streaming Gemma output and
  /// returns any newly completed speakable phrases.
  List<String> pushStreamingText(String fullText, {bool isFinal = false}) {
    if (fullText.length <= _consumedLength && !isFinal) {
      return const [];
    }
    if (fullText.length < _consumedLength) {
      reset();
    }

    final phrases = <String>[];
    var cursor = _consumedLength;

    while (cursor < fullText.length) {
      final slice = fullText.substring(cursor);

      // Handle code fences safely so code blocks are not spoken raw
      final fenceIdx = slice.indexOf('```');
      if (_insideCodeFence) {
        if (fenceIdx >= 0) {
          cursor += fenceIdx + 3;
          _insideCodeFence = false;
          continue;
        }
        if (isFinal) {
          cursor = fullText.length;
        }
        break;
      }
      if (fenceIdx == 0) {
        cursor += 3;
        _insideCodeFence = true;
        continue;
      }

      // If an unclosed hidden marker '<|' or '[SEARCH:' starts at end, wait unless final
      final openSpecial = slice.lastIndexOf('<|');
      final closeSpecial = slice.lastIndexOf('|>');
      if (!isFinal && openSpecial > closeSpecial) {
        break;
      }

      final splitAt = _findPhraseBoundary(slice, isFinal: isFinal);
      if (splitAt <= 0) break;

      final rawChunk = slice.substring(0, splitAt);
      cursor += splitAt;

      final cleaned = _sanitizeSpeakable(rawChunk);
      if (cleaned.isNotEmpty) {
        phrases.add(cleaned);
      }
    }

    _consumedLength = cursor;
    return phrases;
  }

  int _findPhraseBoundary(String slice, {required bool isFinal}) {
    // Do not cross into a code fence inside this slice
    final fenceIdx = slice.indexOf('```');
    final searchLimit = fenceIdx >= 0 ? fenceIdx : slice.length;

    for (var i = 0; i < searchLimit; i++) {
      final ch = slice[i];
      final isEndPunct = ch == '.' || ch == '!' || ch == '?' || ch == '\u0964' || ch == '\n';
      if (isEndPunct) {
        final nextIsSpaceOrEnd = (i + 1 >= searchLimit) ||
            slice[i + 1] == ' ' ||
            slice[i + 1] == '\n' ||
            slice[i + 1] == '\t';
        if (nextIsSpaceOrEnd && (i + 1) >= minPhraseChars) {
          return i + 1;
        }
      }
      if ((ch == ',' || ch == ';' || ch == ':') && (i + 1) >= commaSplitChars) {
        final nextIsSpace = (i + 1 < searchLimit) && slice[i + 1] == ' ';
        if (nextIsSpace) return i + 1;
      }
    }

    if (isFinal && searchLimit > 0) {
      return searchLimit;
    }
    return 0;
  }

  String _sanitizeSpeakable(String raw) {
    var s = raw.replaceAll(_hiddenTagRegex, ' ');
    s = s.replaceAll(RegExp(r'[*_`#>]'), ' ');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s;
  }
}
