import 'dart:io';

import 'package:ai_companion/core/voice/android_native_tts_provider.dart';
import 'package:ai_companion/core/voice/audio_playback_service.dart';
import 'package:ai_companion/core/voice/hindi_number_normalizer.dart';
import 'package:ai_companion/core/voice/hindi_pronunciation_dictionary.dart';
import 'package:ai_companion/core/voice/indic_tiny_tts_provider.dart';
import 'package:ai_companion/core/voice/mock_tts_provider.dart';
import 'package:ai_companion/core/voice/sha256_checksum.dart';
import 'package:ai_companion/core/voice/spoken_text_preparer.dart';
import 'package:ai_companion/core/voice/tts_interface.dart';
import 'package:ai_companion/core/voice/tts_model_manager.dart';
import 'package:ai_companion/core/voice/tts_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeIndicMethodChannel extends MethodChannel {
  final List<MethodCall> calls = [];
  String lastInitLang = 'ta';

  _FakeIndicMethodChannel() : super('com.aicompanion.app/audio_foundation');

  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    calls.add(MethodCall(method, arguments));
    if (method == 'initIndicTinyTts') {
      final args = arguments as Map?;
      lastInitLang = (args?['language'] as String?) ?? 'ta';
      return {
        'initialized': true,
        'sampleRate': 24000,
        'language': lastInitLang,
      } as T;
    }
    if (method == 'synthesizeIndicTinyTts') {
      return {
        'success': true,
        'wavPath': '',
        'sampleRate': 24000,
        'sampleCount': 2400,
        'durationMs': 100,
        'latencyMs': 25,
        'peakAmplitude': 0.5,
        'rmsAmplitude': 0.1,
        'hasNaN': false,
        'clippedSamples': 0,
        'silenceRatio': 0.05,
        'language': lastInitLang,
      } as T;
    }
    return null;
  }

  @override
  Future<Map<K, V>?> invokeMapMethod<K, V>(
    String method, [
    dynamic arguments,
  ]) async {
    final res = await invokeMethod<dynamic>(method, arguments);
    return res is Map ? Map<K, V>.from(res) : null;
  }
}

class _FakeNativeTts extends AndroidNativeTtsProvider {
  final List<String> spokenTexts = [];
  @override
  bool get isReady => true;
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> speak(
    TtsSynthesisRequest request, {
    bool queue = false,
    bool waitForCompletion = true,
  }) async {
    spokenTexts.add(request.text);
    return true;
  }
}

class _FakePlaybackService extends AudioPlaybackService {
  @override
  Future<bool> prepareStream({int sampleRate = 16000}) async => true;
  @override
  Future<int> writeChunk(Uint8List bytes) async => bytes.length;
  @override
  Future<void> finishStream() async {}
  @override
  Future<void> stop() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const preparer = SpokenTextPreparer();

  group('P8.5.0 — Silent Latin drop detection & phonetic fixes', () {
    test('spells out unknown uppercase acronyms and maps Karthik/API/OTP', () {
      final res = preparer.prepare(
        rawText: 'Karthik API OTP XYZ sollu.',
        isCompanionMode: true,
        effectiveLanguage: 'ta',
      );
      expect(res.spokenText, contains('கார்த்திக்'));
      expect(res.spokenText, contains('ஏ பி ஐ'));
      expect(res.spokenText, contains('ஓ टी பி'.replaceAll('टी', 'டி')));
      expect(res.spokenText, contains('எக்ஸ் ஒய் இசட்'));
      expect(res.hasUnsupportedTokens, isFalse);
    });

    test('detects unmapped Latin tokens and sets visible warning', () {
      final res = preparer.prepare(
        rawText: 'Seri, QuantumWidget check pannu.',
        isCompanionMode: true,
        effectiveLanguage: 'ta',
      );
      expect(res.displayText, 'Seri, QuantumWidget check pannu.');
      expect(res.hasUnsupportedTokens, isTrue);
      expect(res.unsupportedTokens, contains('QuantumWidget'));
      expect(res.unsupportedWarning, isNotNull);
    });
  });

  group('P8.5.3 — Hinglish pronunciation & Hindi numbers', () {
    test('converts Kal morning 7 baje meeting hai cleanly', () {
      const display = 'Kal morning 7 baje meeting hai.';
      final res = preparer.prepare(
        rawText: display,
        isCompanionMode: true,
        effectiveLanguage: 'hi',
      );
      expect(res.displayText, display);
      expect(res.spokenText, 'कल मॉर्निंग सात बजे मीटिंग है.');
      expect(res.hasUnsupportedTokens, isFalse);
    });

    test('converts ARIA tech terms & numbers in Hinglish', () {
      final res = preparer.prepare(
        rawText: 'ARIA Bluetooth aur Wi-Fi battery 20% check karo.',
        isCompanionMode: true,
        effectiveLanguage: 'hi',
      );
      expect(res.spokenText, contains('आरिया'));
      expect(res.spokenText, contains('ब्लूटूथ'));
      expect(res.spokenText, contains('वाईफाई'));
      expect(res.spokenText, contains('बीस प्रतिशत'));
      expect(res.hasUnsupportedTokens, isFalse);
    });

    test('avoids over-transliterating genuine English sentences in hi mode', () {
      const eng = 'This is a standard English sentence for your reminder.';
      final res = preparer.prepare(
        rawText: eng,
        isCompanionMode: true,
        effectiveLanguage: 'hi',
      );
      expect(res.spokenText, eng);
    });

    test('HindiNumberNormalizer converts time, rupees, dates, and km', () {
      expect(HindiNumberNormalizer.normalize('6:30 AM'), 'सुबह छह तीस');
      expect(HindiNumberNormalizer.normalize('₹500'), 'पाँच सौ रुपये');
      expect(HindiNumberNormalizer.normalize('5 km'), 'पाँच किलोमीटर');
      expect(
        HindiNumberNormalizer.normalize('15/08/2026'),
        'अगस्त पंद्रह दो हजार छब्बीस',
      );
    });

    test('HindiPronunciationDictionary contains all required P8.5.3 terms', () {
      const dict = HindiPronunciationDictionary();
      for (final term in [
        'morning', 'evening', 'meeting', 'alarm', 'timer', 'reminder',
        'bluetooth', 'wi-fi', 'message', 'battery', 'charging', 'whatsapp',
        'location', 'google', 'youtube', 'aria',
      ]) {
        expect(dict.containsWord(term), isTrue, reason: 'Missing $term');
      }
    });
  });

  group('P8.5.4–P8.5.6 — Catalog, Licensing Gate & Download Integrity', () {
    test('excludes private Indian English prototype from public catalog', () {
      final publicIds = TtsVoiceCatalog.allVoices.map((v) => v.id).toSet();
      expect(publicIds, contains('indic_tiny_ta'));
      expect(publicIds, contains('indic_tiny_hi'));
      expect(publicIds, isNot(contains('indic_tiny_en_private')));

      final priv = TtsVoiceCatalog.getById('indic_tiny_en_private');
      expect(priv, isNotNull);
      expect(priv!.isPrivatePrototypeOnly, isTrue);
      expect(priv.isApprovedForPublicRelease, isFalse);
      expect(priv.releaseGateNote, contains('speaker consent'));
    });

    test('Sha256Checksum computes exact standard SHA-256 hex', () {
      expect(
        Sha256Checksum.hexForBytes('abc'.codeUnits),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test('TtsModelManager refuses private download without explicit gate and guards active synthesis deletion', () async {
      final tempDir = Directory.systemTemp.createTempSync('p85_tts_mgr_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final mgr = TtsModelManager(customStoragePath: tempDir.path);

      // Refused without user consent
      expect(
        await mgr.downloadVoicePack('indic_tiny_hi', userConsented: false),
        isFalse,
      );
      // Refused for private prototype without allowPrivatePrototype=true
      expect(
        await mgr.downloadVoicePack(
          'indic_tiny_en_private',
          userConsented: true,
          allowPrivatePrototype: false,
        ),
        isFalse,
      );
      // Refused deletion while active synthesis is running
      expect(
        await mgr.deleteVoice('indic_tiny_hi', isActiveSynthesis: true),
        isFalse,
      );
    });
  });

  group('P8.5.5 & P8.5.7 — Multilingual Routing & Single-Model Switching', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('p85_tts_route_');
      for (final id in ['indic_tiny_ta', 'indic_tiny_hi', 'indic_tiny_en_private']) {
        final d = Directory('${tempDir.path}/$id/onnx')..createSync(recursive: true);
        File('${tempDir.path}/$id/config.json').writeAsStringSync(
          '{"format":"indic-tiny-tts-onnx/1","language":"$id","sample_rate":24000,"vocab":{"symbols":["<blank>","<unk>","c: ","c:a","c:अ","c:அ"]}}',
        );
        for (final f in ['text_encoder.onnx', 'flow_decoder.onnx', 'vocoder.onnx']) {
          File('${d.path}/$f').writeAsBytesSync(List.filled(1000001, 1));
        }
      }
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('routes Tamil/Tanglish to indic_tiny_ta and Hindi/Hinglish to indic_tiny_hi', () async {
      final channel = _FakeIndicMethodChannel();
      final mgr = TtsModelManager(customStoragePath: tempDir.path);
      final indic = IndicTinyTtsProvider(channel: channel, modelManager: mgr);
      final tts = TtsService(
        primaryProvider: MockTtsProvider(),
        indicTinyTamilProvider: indic,
        nativeFallbackProvider: _FakeNativeTts(),
        playbackService: _FakePlaybackService(),
        modelManager: mgr,
      );

      await tts.speakText(
        'Kal morning 7 baje meeting hai.',
        modeName: 'Companion',
        detectedLanguage: 'hinglish',
      );
      expect(tts.lastEffectiveLanguage, 'hi');
      expect(indic.selectedLanguage, 'hi');
      expect(tts.lastEffectiveProviderName, contains('Hindi'));

      await tts.speakText(
        'Seri, naan nalla irukken.',
        modeName: 'Companion',
        detectedLanguage: 'tanglish',
      );
      expect(tts.lastEffectiveLanguage, 'ta');
      expect(indic.selectedLanguage, 'ta');
      expect(tts.lastEffectiveProviderName, contains('Tamil'));
    });

    test('blocks private English Indic Tiny unless explicitly opted in', () async {
      final channel = _FakeIndicMethodChannel();
      final mgr = TtsModelManager(customStoragePath: tempDir.path);
      final indic = IndicTinyTtsProvider(channel: channel, modelManager: mgr);

      final prodTts = TtsService(
        primaryProvider: MockTtsProvider(),
        indicTinyTamilProvider: indic,
        nativeFallbackProvider: _FakeNativeTts(),
        playbackService: _FakePlaybackService(),
        modelManager: mgr,
        allowPrivateEnglishIndicTiny: false,
      );
      await prodTts.speakText('Hello, how are you?', modeName: 'Companion');
      expect(prodTts.lastEffectiveLanguage, 'en');
      expect(prodTts.lastEffectiveProviderName, isNot(contains('Private')));

      final privTts = TtsService(
        primaryProvider: MockTtsProvider(),
        indicTinyTamilProvider: indic,
        nativeFallbackProvider: _FakeNativeTts(),
        playbackService: _FakePlaybackService(),
        modelManager: mgr,
        allowPrivateEnglishIndicTiny: true,
      );
      await privTts.speakText('Hello, how are you?', modeName: 'Companion');
      expect(privTts.lastEffectiveLanguage, 'en');
      expect(indic.selectedLanguage, 'en');
      expect(privTts.lastEffectiveProviderName, contains('Private'));
    });
  });
}
