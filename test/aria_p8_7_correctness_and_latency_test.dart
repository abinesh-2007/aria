import 'package:ai_companion/core/search/domain/search_intent.dart';
import 'package:ai_companion/core/search/domain/search_intent_router.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/voice/stt_transcript_normalizer.dart';
import 'package:ai_companion/core/voice/voice_turn_latency_metrics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const router = SearchIntentRouter();
  const sttNorm = SttTranscriptNormalizer();

  group('P8.7 — Greeting-Prefixed Live Info Routing', () {
    test('routes greeting-prefixed weather queries to weather search across EN/TA/HI', () {
      const settings = SearchSettings(isEnabled: true);

      final en = router.classify(
        query: 'Hello Aarya, what is the weather in Chennai today?',
        settings: settings,
      );
      expect(en.shouldSearch, isTrue);
      expect(en.intentType, SearchIntentType.weather);

      final hi = router.classify(
        query: 'नमस्ते आर्या, आज दिल्ली का मौसम कैसा है?',
        settings: settings,
      );
      expect(hi.shouldSearch, isTrue);
      expect(hi.intentType, SearchIntentType.weather);

      final ta = router.classify(
        query: 'வணக்கம் ஆரியா, சென்னையில் வானிலை எப்படி இருக்கிறது?',
        settings: settings,
      );
      expect(ta.shouldSearch, isTrue);
      expect(ta.intentType, SearchIntentType.weather);
    });

    test('keeps pure greetings and ordinary knowledge questions as noSearch', () {
      const settings = SearchSettings(isEnabled: true);
      final greet = router.classify(
        query: 'Hello Aarya, how are you?',
        settings: settings,
      );
      expect(greet.shouldSearch, isFalse);

      final knowledge = router.classify(
        query: 'What is photosynthesis?',
        settings: settings,
      );
      expect(knowledge.shouldSearch, isFalse);
    });
  });

  group('P8.7 — Unclear STT Intent Clarification', () {
    test('flags garbled Whisper repetition with clock time in Hinglish', () {
      final res = sttNorm.normalize(
        'आज कल अफिस में काम जादा है, प्लीस रहाँ रहाँ at 6 p.m.',
      );
      expect(res.needsClarification, isTrue);
      expect(res.clarificationLanguage, 'hi');
      expect(res.clarificationPrompt, isNotNull);
    });

    test('flags missing-time Hindi and English reminder requests', () {
      final hi = sttNorm.normalize('कृपया रिमाइंडर सेट करो');
      expect(hi.needsClarification, isTrue);
      expect(hi.clarificationLanguage, 'hi');

      final en = sttNorm.normalize('Set an alarm');
      expect(en.needsClarification, isTrue);
      expect(en.clarificationLanguage, 'en');
    });
  });

  group('P8.7 — Monotonic VoiceTurnLatencyMetrics', () {
    test('computes STT, Gemma TTFT, generation, first-audio, and logs all checkpoints', () {
      const m = VoiceTurnLatencyMetrics(
        isColdTurn: false,
        micStopMs: 0,
        whisperReadyMs: 14000,
        sttStartMs: 0,
        sttCompleteMs: 14000,
        gemmaReadyMs: 14050,
        gemmaSubmitMs: 14050,
        gemmaFirstTokenMs: 14055,
        gemmaCompleteMs: 28050,
        ttsReadyMs: 29000,
        ttsSynthStartMs: 28050,
        ttsFirstPcmMs: 29400,
        audioFirstFrameMs: 29800,
        playbackCompleteMs: 36000,
        controllerIdleMs: 36000,
      );
      expect(m.sttDurationMs, 14000);
      expect(m.gemmaTtftMs, 5);
      expect(m.gemmaGenerationMs, 14000);
      expect(m.timeToFirstAudioMs, 29800);
      final line = m.toLogLine();
      expect(line, contains('VOICE_LATENCY_BREAKDOWN'));
      expect(line, contains('audioFirstFrame=29800'));
    });
  });
}
