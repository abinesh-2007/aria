/// Safe offline STT-to-TTS transcript normalizer.
///
/// Preserves the raw Whisper transcript for debugging, fixes only unambiguous
/// Tamil STT homophone slips (e.g. greeting "வழக்கம்" -> "வணக்கம்",
/// "சண்ணையில்" -> "சென்னையில்"), and flags ambiguous actionable requests
/// (alarms/reminders with missing time, or time expressions paired with garbled
/// Whisper repetition) so ARIA asks for clarification rather than guessing.
library;

class SttNormalizationResult {
  final String rawTranscript;
  final String normalizedTranscript;
  final bool wasModified;
  final bool needsClarification;
  final String? clarificationPrompt;
  final String clarificationLanguage;

  const SttNormalizationResult({
    required this.rawTranscript,
    required this.normalizedTranscript,
    required this.wasModified,
    this.needsClarification = false,
    this.clarificationPrompt,
    this.clarificationLanguage = 'ta',
  });
}

class SttTranscriptNormalizer {
  const SttTranscriptNormalizer();

  static final RegExp _leadingVazhakkam = RegExp(
    r'^வழக்கம்(?=\s|,|[.!?]|$)',
  );
  static final RegExp _chennaiLocativeSlip = RegExp(r'(?:சண்ணையில்|செண்ணையில்)');
  static final RegExp _chennaiSlip = RegExp(r'(?:சண்ணை|செண்ணை)(?=\s|,|[.!?]|$)');
  static final RegExp _weatherSlip = RegExp(r'வானலை');
  static final RegExp _weatherContext = RegExp(r'(?:சென்னை|இப்போது|எப்படி|weather)');
  static final RegExp _devanagariRegex = RegExp(r'[\u0900-\u097F]');
  static final RegExp _tamilRegex = RegExp(r'[\u0B80-\u0BFF]');

  static final RegExp _actionIntentRegex = RegExp(
    r'(?:\balarm\b|\breminder\b|\bremind\b|அலாரம்|அலாரம்பை|ரிமைண்டர்|अलार्म|रिमाइंडर|याद\s*दिला)',
    caseSensitive: false,
  );
  static final RegExp _timeIndicatorRegex = RegExp(
    r'(?:\d{1,2}(?::\d{2})?\s*(?:a\.?m\.?|p\.?m\.?)?|மணி|காலை|மாலை|இரவு|மதியம்|நாளை|இன்று|morning|evening|night|tomorrow|बजे|सुबह|शाम|रात|कल|आज)',
    caseSensitive: false,
  );
  static final RegExp _strictClockTimeRegex = RegExp(
    r'(?:\b\d{1,2}(?::\d{2})?\s*(?:a\.?m\.?|p\.?m\.?)\b|\b\d{1,2}:\d{2}\b|\b\d{1,2}\s*(?:बजे|மணி)\b)',
    caseSensitive: false,
  );
  // Detects garbled Whisper syllable/word repetition (e.g. "रहाँ रहाँ").
  static final RegExp _repeatedTokenRegex = RegExp(
    r'([\u0900-\u097F\u0B80-\u0BFFa-zA-Z]{2,})\s+\1(?=\s|,|[.!?]|$)',
    caseSensitive: false,
  );

  SttNormalizationResult normalize(String rawTranscript) {
    final trimmed = rawTranscript.trim();
    if (trimmed.isEmpty) {
      return SttNormalizationResult(
        rawTranscript: rawTranscript,
        normalizedTranscript: '',
        wasModified: false,
      );
    }

    var text = trimmed;

    // 1. Unambiguous Tamil greeting & city slips
    text = text.replaceFirst(_leadingVazhakkam, 'வணக்கம்');
    text = text.replaceAll(_chennaiLocativeSlip, 'சென்னையில்');
    text = text.replaceAll(_chennaiSlip, 'சென்னை');

    // 2. Weather homophone slip when weather/city context is present.
    if (_weatherSlip.hasMatch(text) && _weatherContext.hasMatch(text)) {
      text = text.replaceAll(_weatherSlip, 'வானிலை');
    }

    // 3. Clean unambiguous merged alarm word ("அலாரம்பை" -> "அலாரம் வை")
    text = text.replaceAll('அலாரம்பை', 'அலாரம் வை');

    final lang = _detectClarificationLang(text);

    // 4. Actionable alarm/reminder intent without clear time -> clarify.
    final hasActionIntent = _actionIntentRegex.hasMatch(text);
    final hasClearTime = _timeIndicatorRegex.hasMatch(text);
    if (hasActionIntent && !hasClearTime) {
      return SttNormalizationResult(
        rawTranscript: trimmed,
        normalizedTranscript: text,
        wasModified: text != trimmed,
        needsClarification: true,
        clarificationLanguage: lang,
        clarificationPrompt: _clarifyMissingTime(lang),
      );
    }

    // 5. Clock time paired with garbled Whisper repetition (e.g. "रहाँ रहाँ at 6 p.m.")
    //    and no clear non-action conversational question -> clarify rather than guessing.
    final hasClockTime = _strictClockTimeRegex.hasMatch(text);
    final hasGarbledRepeat = _repeatedTokenRegex.hasMatch(text);
    if (hasClockTime && hasGarbledRepeat) {
      return SttNormalizationResult(
        rawTranscript: trimmed,
        normalizedTranscript: text,
        wasModified: text != trimmed,
        needsClarification: true,
        clarificationLanguage: lang,
        clarificationPrompt: _clarifyUnclearIntent(lang),
      );
    }

    return SttNormalizationResult(
      rawTranscript: trimmed,
      normalizedTranscript: text,
      wasModified: text != trimmed,
      clarificationLanguage: lang,
    );
  }

  static String _detectClarificationLang(String text) {
    if (_devanagariRegex.hasMatch(text)) return 'hi';
    if (_tamilRegex.hasMatch(text)) return 'ta';
    return 'en';
  }

  static String _clarifyMissingTime(String lang) {
    switch (lang) {
      case 'hi':
        return 'कृपया स्पष्ट बताएं कि आपको किस समय का अलार्म या रिमाइंडर चाहिए।';
      case 'ta':
        return 'எந்த நேரத்திற்கு அலாரம் அல்லது ரிமைண்டர் வேண்டும் என்று தெளிவாகச் சொல்லுங்கள்.';
      default:
        return 'Please clarify what time you want the alarm or reminder for.';
    }
  }

  static String _clarifyUnclearIntent(String lang) {
    switch (lang) {
      case 'hi':
        return 'माफ कीजिए, आपकी बात साफ़ समझ नहीं आई। कृपया समय और काम दोबारा स्पष्ट बोलें।';
      case 'ta':
        return 'மன்னிக்கவும், நீங்கள் சொன்னது தெளிவாகப் புரியவில்லை. நேரம் மற்றும் விவரத்தை மீண்டும் சொல்லுங்கள்.';
      default:
        return 'Sorry, I did not catch that clearly. Please repeat the time and what you would like me to do.';
    }
  }
}
