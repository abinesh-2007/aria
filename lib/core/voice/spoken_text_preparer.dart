/// Offline spoken-text preparation pipeline for ARIA voice output.
///
/// Transforms markdown/chat display text into natural spoken text without
/// modifying the displayed message, converting Tanglish, Hinglish, ARIA
/// loanwords, numbers, times, dates, percentages, currency, and measurements
/// into Indic Tiny-friendly Tamil or Devanagari script, while detecting any
/// unsupported tokens before native tokenization.
library;

import 'hindi_number_normalizer.dart';
import 'hindi_pronunciation_dictionary.dart';
import 'tamil_number_normalizer.dart';
import 'tamil_pronunciation_dictionary.dart';
import 'tts_text_preprocessor.dart';

class PreparedSpeechResult {
  final String displayText;
  final String spokenText;
  final String effectiveLanguage;
  final bool appliedTamilNormalization;
  final bool appliedHindiNormalization;
  final List<String> sentences;
  final List<String> unsupportedTokens;
  final String? unsupportedWarning;

  const PreparedSpeechResult({
    required this.displayText,
    required this.spokenText,
    required this.effectiveLanguage,
    required this.appliedTamilNormalization,
    this.appliedHindiNormalization = false,
    required this.sentences,
    this.unsupportedTokens = const [],
    this.unsupportedWarning,
  });

  bool get hasUnsupportedTokens => unsupportedTokens.isNotEmpty;
}

class SpokenTextPreparer {
  static final RegExp _tamilScriptRegex = RegExp(r'[\u0B80-\u0BFF]');
  static final RegExp _devanagariRegex = RegExp(r'[\u0900-\u097F]');
  static final RegExp _tanglishCaseSuffixRegex = RegExp(
    r'\b[a-zA-Z0-9:]+-(?:kku|ku|la|le|oda|udaiya|um)\b',
    caseSensitive: false,
  );
  static final RegExp _tokenRegex = RegExp(r'[a-zA-Z]+(?:-[a-zA-Z]+)?');
  static final RegExp _latinWordRegex = RegExp(r'[a-zA-Z]{2,}');

  static const Set<String> _englishFunctionWords = {
    'the', 'is', 'are', 'am', 'was', 'were', 'be', 'been', 'being',
    'will', 'would', 'can', 'could', 'shall', 'should', 'may', 'might',
    'have', 'has', 'had', 'do', 'does', 'did', 'you', 'your', 'yours',
    'this', 'that', 'these', 'those', 'with', 'from', 'for', 'and', 'but',
    'not', 'how', 'what', 'when', 'where', 'why', 'which', 'who', 'into',
    'about', 'there', 'their', 'they', 'them', 'here', 'some', 'any',
  };

  static const Map<String, String> _tamilLetterNames = {
    'A': 'ஏ', 'B': 'பி', 'C': 'சி', 'D': 'டி', 'E': 'இ', 'F': 'எஃப்',
    'G': 'ஜி', 'H': 'எச்', 'I': 'ஐ', 'J': 'ஜே', 'K': 'கே', 'L': 'எல்',
    'M': 'எம்', 'N': 'என்', 'O': 'ஓ', 'P': 'பி', 'Q': 'க்யூ', 'R': 'ஆர்',
    'S': 'எஸ்', 'T': 'டி', 'U': 'யு', 'V': 'வி', 'W': 'டபிள்யூ', 'X': 'எக்ஸ்',
    'Y': 'ஒய்', 'Z': 'இசட்',
  };

  static const Map<String, String> _hindiLetterNames = {
    'A': 'ए', 'B': 'बी', 'C': 'सी', 'D': 'डी', 'E': 'ई', 'F': 'एफ',
    'G': 'जी', 'H': 'एच', 'I': 'आई', 'J': 'जे', 'K': 'के', 'L': 'एल',
    'M': 'एम', 'N': 'एन', 'O': 'ओ', 'P': 'पी', 'Q': 'क्यू', 'R': 'आर',
    'S': 'एस', 'T': 'टी', 'U': 'यू', 'V': 'वी', 'W': 'डब्ल्यू', 'X': 'एक्स',
    'Y': 'वाई', 'Z': 'जेड',
  };

  final TamilPronunciationDictionary dictionary;
  final HindiPronunciationDictionary hindiDictionary;

  const SpokenTextPreparer({
    this.dictionary = const TamilPronunciationDictionary(),
    this.hindiDictionary = const HindiPronunciationDictionary(),
  });

  PreparedSpeechResult prepare({
    required String rawText,
    required bool isCompanionMode,
    required String effectiveLanguage,
  }) {
    final preprocessed = isCompanionMode
        ? TtsTextPreprocessor.preprocessForCompanion(rawText)
        : TtsTextPreprocessor.preprocessForAiChat(rawText);

    if (preprocessed.trim().isEmpty) {
      return PreparedSpeechResult(
        displayText: rawText,
        spokenText: '',
        effectiveLanguage: effectiveLanguage,
        appliedTamilNormalization: false,
        appliedHindiNormalization: false,
        sentences: const [],
      );
    }

    final isTamil = effectiveLanguage == 'ta';
    final isHindi = effectiveLanguage == 'hi';
    final spoken = isTamil
        ? normalizeTanglishForSpeech(preprocessed)
        : isHindi
        ? normalizeHinglishForSpeech(preprocessed)
        : preprocessed;

    final unsupported = (isTamil || isHindi)
        ? detectUnsupportedLatinTokens(spoken)
        : const <String>[];
    final warning = unsupported.isNotEmpty
        ? 'Unmapped Latin tokens (${unsupported.join(', ')}) cannot be spoken natively by Indic Tiny $effectiveLanguage.'
        : null;

    final sentences = TtsTextPreprocessor.splitIntoSentences(spoken);
    return PreparedSpeechResult(
      displayText: rawText,
      spokenText: spoken,
      effectiveLanguage: effectiveLanguage,
      appliedTamilNormalization: isTamil,
      appliedHindiNormalization: isHindi,
      sentences: sentences,
      unsupportedTokens: unsupported,
      unsupportedWarning: warning,
    );
  }

  /// Returns Latin tokens remaining in a Tamil/Hindi spoken string that
  /// native Indic Tiny Tamil/Hindi tokenizers would otherwise drop.
  static List<String> detectUnsupportedLatinTokens(String text) {
    final seen = <String>{};
    final out = <String>[];
    for (final m in _latinWordRegex.allMatches(text)) {
      final token = m.group(0)!;
      if (seen.add(token)) out.add(token);
    }
    return out;
  }

  String normalizeTanglishForSpeech(String text) {
    if (text.trim().isEmpty) return text;
    final sentences = TtsTextPreprocessor.splitIntoSentences(text);
    if (sentences.isEmpty) return _normalizeIndicPunctuation(text);
    final out = sentences.map(_prepareTamilSentence).toList();
    return _normalizeIndicPunctuation(out.join(' '));
  }

  String normalizeHinglishForSpeech(String text) {
    if (text.trim().isEmpty) return text;
    final sentences = TtsTextPreprocessor.splitIntoSentences(text);
    if (sentences.isEmpty) return _normalizeIndicPunctuation(text);
    final out = sentences.map(_prepareHindiSentence).toList();
    return _normalizeIndicPunctuation(out.join(' '));
  }

  String _prepareTamilSentence(String sentence) {
    if (sentence.trim().isEmpty) return sentence;
    if (_looksLikePureEnglishSentence(sentence, isHindi: false)) {
      return sentence;
    }

    var current = dictionary.applyPhrases(sentence);
    current = TamilNumberNormalizer.normalize(current);
    current = current.replaceAllMapped(_tokenRegex, (match) {
      final token = match.group(0)!;
      final mapped = dictionary.lookupWordOrInflected(token);
      if (mapped != null) return mapped;

      // Spell out unknown uppercase acronyms (2..5 chars) so they are not dropped.
      if (token.length >= 2 &&
          token.length <= 5 &&
          token == token.toUpperCase() &&
          RegExp(r'^[A-Z]+$').hasMatch(token)) {
        return token
            .split('')
            .map((ch) => _tamilLetterNames[ch] ?? ch)
            .join(' ');
      }
      return token;
    });
    return current;
  }

  String _prepareHindiSentence(String sentence) {
    if (sentence.trim().isEmpty) return sentence;
    if (_looksLikePureEnglishSentence(sentence, isHindi: true)) {
      return sentence;
    }

    var current = hindiDictionary.applyPhrases(sentence);
    current = HindiNumberNormalizer.normalize(current);
    current = current.replaceAllMapped(_tokenRegex, (match) {
      final token = match.group(0)!;
      final mapped = hindiDictionary.lookupWord(token);
      if (mapped != null) return mapped;

      if (token.length >= 2 &&
          token.length <= 5 &&
          token == token.toUpperCase() &&
          RegExp(r'^[A-Z]+$').hasMatch(token)) {
        return token
            .split('')
            .map((ch) => _hindiLetterNames[ch] ?? ch)
            .join(' ');
      }
      return token;
    });
    return current;
  }

  bool _looksLikePureEnglishSentence(String sentence, {required bool isHindi}) {
    if (isHindi) {
      if (_devanagariRegex.hasMatch(sentence)) return false;
      if (HindiPronunciationDictionary.hasStrongHinglishLexicon(sentence)) {
        return false;
      }
    } else {
      if (_tamilScriptRegex.hasMatch(sentence)) return false;
      if (TamilPronunciationDictionary.hasStrongTanglishLexicon(sentence)) {
        return false;
      }
      if (_tanglishCaseSuffixRegex.hasMatch(sentence)) return false;
    }

    final words = RegExp(r'[a-zA-Z]+')
        .allMatches(sentence)
        .map((m) => m.group(0)!.toLowerCase())
        .toList();
    if (words.length < 4) return false;

    var englishStops = 0;
    for (final w in words) {
      if (_englishFunctionWords.contains(w)) englishStops++;
    }
    return englishStops >= 3;
  }

  static String _normalizeIndicPunctuation(String text) {
    var out = text;
    out = out.replaceAll(RegExp(r'\s*[—–]\s*'), ', ');
    out = out.replaceAll(RegExp(r'!{2,}'), '!');
    out = out.replaceAll(RegExp(r'\?{2,}'), '?');
    out = out.replaceAll(RegExp(r'\.{2,}'), '.');
    out = out.replaceAllMapped(
      RegExp(r'([.,!?।])([^\s\d.,!?।])'),
      (m) => '${m.group(1)} ${m.group(2)}',
    );
    out = out.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    return out;
  }
}
