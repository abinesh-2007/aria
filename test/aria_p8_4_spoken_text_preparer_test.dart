import 'package:ai_companion/core/voice/spoken_text_preparer.dart';
import 'package:ai_companion/core/voice/stt_transcript_normalizer.dart';
import 'package:ai_companion/core/voice/tamil_number_normalizer.dart';
import 'package:ai_companion/core/voice/tamil_pronunciation_dictionary.dart';
import 'package:ai_companion/core/voice/tts_interface.dart';
import 'package:ai_companion/core/voice/tts_text_preprocessor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const preparer = SpokenTextPreparer();
  const sttNormalizer = SttTranscriptNormalizer();

  group('TamilPronunciationDictionary', () {
    test('contains required ARIA tech terms and Romanized Tamil words', () {
      const dict = TamilPronunciationDictionary();
      for (final term in [
        'aria',
        'bluetooth',
        'wi-fi',
        'whatsapp',
        'google',
        'youtube',
        'alarm',
        'timer',
        'message',
        'call',
        'battery',
        'charging',
        'meeting',
        'reminder',
        'location',
        'internet',
        'naan',
        'nee',
        'enna',
        'epdi',
        'irukka',
        'irukken',
        'seri',
        'sari',
        'naalaikku',
        'innaiku',
        'romba',
        'konjam',
        'sollu',
        'pannuren',
        'venum',
      ]) {
        expect(dict.containsWord(term), isTrue, reason: 'Missing term: $term');
      }
      expect(dict.lookupPhrase('good morning'), 'குட் மார்னிங்');
      expect(dict.lookupPhrase('good night'), 'குட் நைட்');
    });

    test('supports extensibility via extend()', () {
      const base = TamilPronunciationDictionary();
      final extended = base.extend(
        words: {'podcaster': 'பாட்காஸ்டர்'},
        phrases: {'see you soon': 'சீக்கிரம் பார்க்கலாம்'},
      );
      expect(extended.lookupWord('podcaster'), 'பாட்காஸ்டர்');
      expect(extended.lookupPhrase('see you soon'), 'சீக்கிரம் பார்க்கலாம்');
      expect(base.lookupWord('podcaster'), isNull);
    });
  });

  group('SpokenTextPreparer — Tanglish, Mixed Tamil-English & Guards', () {
    test('converts greeting example without altering displayText', () {
      const display = 'Seri, naan nalla irukken. Nee epdi irukka?';
      final result = preparer.prepare(
        rawText: display,
        isCompanionMode: true,
        effectiveLanguage: 'ta',
      );
      expect(result.displayText, display);
      expect(
        result.spokenText,
        'சரி, நான் நல்லா இருக்கேன். நீ எப்படி இருக்க?',
      );
    });

    test('converts mixed time and meeting example cleanly', () {
      const display = 'Naalaikku morning 6:30-ku meeting irukku.';
      final result = preparer.prepare(
        rawText: display,
        isCompanionMode: true,
        effectiveLanguage: 'ta',
      );
      expect(result.displayText, display);
      expect(
        result.spokenText,
        'நாளைக்கு மார்னிங் ஆறு முப்பதுக்கு மீட்டிங் இருக்கு.',
      );
    });

    test('handles inflected English loanwords with Tamil suffixes', () {
      final spoken = preparer.normalizeTanglishForSpeech(
        'Office-ku bus-la poren, WhatsApp-la message pannuren.',
      );
      expect(spoken, contains('ஆபீஸ்க்கு'));
      expect(spoken, contains('பஸ்ல'));
      expect(spoken, contains('வாட்ஸ்அப்ல'));
      expect(spoken, contains('மெசேஜ்'));
      expect(spoken, contains('பண்ணுறேன்'));
    });

    test('avoids over-transliterating pure English sentences', () {
      const englishSentence =
          'This is a standard English sentence for your reminder.';
      final result = preparer.prepare(
        rawText: englishSentence,
        isCompanionMode: true,
        effectiveLanguage: 'ta',
      );
      expect(result.spokenText, englishSentence);
    });

    test('preserves unknown proper names and maps known names/acronyms', () {
      final spoken = preparer.normalizeTanglishForSpeech(
        'Vikram API OTP sollu, seri paaru.',
      );
      expect(spoken, contains('Vikram'));
      expect(spoken, contains('ஏ பி ஐ'));
      expect(spoken, contains('ஓ டி பி'));
      expect(spoken, contains('சரி'));
      expect(spoken, contains('பாரு'));
    });

    test('strips URLs, citations, and internal labels without changing display', () {
      const raw =
          'Seri, Chennai weather nalla irukku [1, 2] https://example.com/weather [SEARCH EVIDENCE]';
      final result = preparer.prepare(
        rawText: raw,
        isCompanionMode: true,
        effectiveLanguage: 'ta',
      );
      expect(result.displayText, raw);
      expect(result.spokenText, isNot(contains('https://')));
      expect(result.spokenText, isNot(contains('[1, 2]')));
      expect(result.spokenText, isNot(contains('SEARCH EVIDENCE')));
      expect(result.spokenText, contains('சென்னை'));
    });

    test('preserves honest refusal and never turns failure into success', () {
      const raw = 'Sorry, alarm set panna mudiyadhu.';
      final spoken = preparer.normalizeTanglishForSpeech(raw);
      expect(spoken, contains('சாரி'));
      expect(spoken, contains('அலாரம்'));
      expect(spoken, contains('முடியாது'));
    });

    test('handles empty, whitespace, and Unicode NFC/punctuation safely', () {
      final empty = preparer.prepare(
        rawText: '   ',
        isCompanionMode: true,
        effectiveLanguage: 'ta',
      );
      expect(empty.spokenText, isEmpty);
      expect(empty.sentences, isEmpty);

      final punct = preparer.normalizeTanglishForSpeech(
        'வணக்கம்!!! நீ எப்படி இருக்க???—சொல்லு...',
      );
      expect(punct, 'வணக்கம்! நீ எப்படி இருக்க?, சொல்லு.');
    });

    test('splits long Tamil/Tanglish text into clean sentences', () {
      final result = preparer.prepare(
        rawText: 'Vanakkam! Naan ARIA. Naalaikku morning 7 PM-ku call pannuren.',
        isCompanionMode: true,
        effectiveLanguage: 'ta',
      );
      expect(result.sentences.length, 3);
      expect(result.sentences.first, 'வணக்கம்!');
    });
  });

  group('TamilNumberNormalizer — Times, Dates, Numbers & Ambiguity', () {
    test('normalizes 6:30 AM, 7 PM, and Battery 20%', () {
      expect(TamilNumberNormalizer.normalize('6:30 AM'), 'காலை ஆறு முப்பது');
      expect(TamilNumberNormalizer.normalize('7 PM'), 'இரவு ஏழு மணி');
      expect(
        preparer.normalizeTanglishForSpeech('Battery 20% irukku.'),
        'பேட்டரி இருபது சதவீதம் இருக்கு.',
      );
    });

    test('normalizes dates, rupee amounts, phone numbers, and measurements', () {
      expect(
        TamilNumberNormalizer.normalize('15/08/2026'),
        'ஆகஸ்ட் பதினைந்து இரண்டு ஆயிரத்து இருபத்து ஆறு',
      );
      expect(
        TamilNumberNormalizer.normalize('₹500'),
        'ஐந்நூறு ரூபாய்',
      );
      expect(
        TamilNumberNormalizer.normalize('5 km'),
        'ஐந்து கிலோமீட்டர்',
      );
      final phone = TamilNumberNormalizer.normalize('9876543210');
      expect(phone.split(' ').length, 10);
      expect(phone, startsWith('ஒன்பது எட்டு ஏழு'));
    });

    test('handles ambiguous version/hex expressions conservatively', () {
      expect(
        TamilNumberNormalizer.normalize('LiteRT 0.19 and 0x1F'),
        'LiteRT 0.19 and 0x1F',
      );
    });
  });

  group('SttTranscriptNormalizer — Safe STT-to-TTS Consistency', () {
    test('fixes unambiguous greeting and Chennai STT slips while keeping raw', () {
      final res = sttNormalizer.normalize('சண்ணையில் இப்போது வானலை எப்படி?');
      expect(res.rawTranscript, 'சண்ணையில் இப்போது வானலை எப்படி?');
      expect(res.normalizedTranscript, 'சென்னையில் இப்போது வானிலை எப்படி?');
      expect(res.wasModified, isTrue);
      expect(res.needsClarification, isFalse);

      final greet = sttNormalizer.normalize('வழக்கம் ஆரியா நீ எப்படி இருக்கா?');
      expect(greet.normalizedTranscript, 'வணக்கம் ஆரியா நீ எப்படி இருக்கா?');
    });

    test('requests clarification when alarm intent lacks clear time', () {
      final res = sttNormalizer.normalize('அலாரம்பை');
      expect(res.needsClarification, isTrue);
      expect(res.clarificationPrompt, isNotNull);
    });

    test('passes alarm request with clear time without fabricating anything', () {
      final res = sttNormalizer.normalize('நாளைக்கு காலை 6 மணிக்கு அலாரம்பை');
      expect(res.needsClarification, isFalse);
      expect(res.normalizedTranscript, 'நாளைக்கு காலை 6 மணிக்கு அலாரம் வை');
    });
  });

  group('TtsTextPreprocessor compatibility & VoiceConfig', () {
    test('TtsTextPreprocessor.normalizeTanglishForSpeech delegates cleanly', () {
      expect(
        TtsTextPreprocessor.normalizeTanglishForSpeech('Naan nalla irukken.'),
        'நான் நல்லா இருக்கேன்.',
      );
    });

    test('TtsVoiceConfig preserves female/male selection and speed', () {
      const maleCfg = TtsVoiceConfig(
        voiceId: 'male',
        voiceName: 'Tamil Male',
        language: 'ta',
        speed: 1.1,
      );
      expect(maleCfg.voiceId, 'male');
      expect(maleCfg.speed, 1.1);
    });
  });
}
