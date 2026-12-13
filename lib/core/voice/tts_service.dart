/// High-Level Text-to-Speech Coordinator for Phase 7 Voice Interaction.
///
/// Orchestrates offline TTS providers (Sherpa-ONNX VITS and Android Native TTS),
/// conversational text preprocessing, sentence-chunked streaming playback,
/// and sequential memory management.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../ai/expressive_speech_metadata.dart';
import '../logging/app_logger.dart';
import 'android_native_tts_provider.dart';
import 'audio_playback_service.dart';
import 'indic_tiny_tts_provider.dart';
import 'sherpa_tts_provider.dart';
import 'speech_expression_controller.dart';
import 'spoken_text_preparer.dart';
import 'tts_interface.dart';
import 'tts_model_manager.dart';
import 'tts_text_preprocessor.dart';
import 'voice_settings_repository.dart';

class TtsService {
  static const String _tag = 'TtsService';
  static final RegExp _tamilScriptRegex = RegExp(r'[\u0B80-\u0BFF]');
  static final RegExp _devanagariRegex = RegExp(r'[\u0900-\u097F]');

  final ExpressiveTtsProvider _primaryProvider;
  final IndicTinyTtsProvider _indicTinyTamilProvider;
  final AndroidNativeTtsProvider _nativeFallbackProvider;
  final AudioPlaybackService _playbackService;
  final TtsModelManager _modelManager;
  final SpeechExpressionController _expressionController;
  final bool _allowPrivateEnglishIndicTiny;

  bool _isSpeaking = false;
  bool _isPaused = false;
  bool _isCancelled = false;
  int _activeSessionId = 0;
  String? _currentSpokenText;
  int _currentSentenceIndex = 0;
  int _totalSentences = 0;
  SpeechExpressionProfile? _lastExpressionProfile;
  String? _lastEffectiveLanguage;
  String? _lastEffectiveProviderName;
  String? _lastStatusDetail;
  int? _lastTtsReadyOffsetMs;
  int? _lastFirstPcmOffsetMs;
  int? _lastAudioFirstFrameOffsetMs;
  Future<bool> Function(Uint8List pcmBytes, int sampleRate)? _externalPcmSink;
  Future<void> Function()? _onExternalStop;

  /// Routes TTS PCM output to an external sink (e.g. VoiceLink robot speaker)
  /// without changing the [speakText] signature.
  void setExternalOutputSink(
    Future<bool> Function(Uint8List pcmBytes, int sampleRate)? pcmSink, [
    Future<void> Function()? onStop,
  ]) {
    _externalPcmSink = pcmSink;
    _onExternalStop = onStop;
  }

  final StreamController<bool> _speakingStateController =
      StreamController<bool>.broadcast();

  TtsService({
    ExpressiveTtsProvider? primaryProvider,
    IndicTinyTtsProvider? indicTinyTamilProvider,
    AndroidNativeTtsProvider? nativeFallbackProvider,
    AudioPlaybackService? playbackService,
    TtsModelManager? modelManager,
    SpeechExpressionController? expressionController,
    bool allowPrivateEnglishIndicTiny = false,
  }) : _primaryProvider =
           primaryProvider ??
           SherpaTtsProvider(modelManager: modelManager ?? TtsModelManager()),
       _indicTinyTamilProvider =
           indicTinyTamilProvider ??
           IndicTinyTtsProvider(
             modelManager: modelManager ?? TtsModelManager(),
           ),
       _nativeFallbackProvider =
           nativeFallbackProvider ?? AndroidNativeTtsProvider(),
       _playbackService = playbackService ?? AudioPlaybackService(),
       _modelManager = modelManager ?? TtsModelManager(),
       _expressionController =
           expressionController ?? const SpeechExpressionController(),
       _allowPrivateEnglishIndicTiny = allowPrivateEnglishIndicTiny;

  Stream<bool> get speakingStream => _speakingStateController.stream;
  bool get isSpeaking => _isSpeaking;
  bool get isPaused => _isPaused;
  String? get currentSpokenText => _currentSpokenText;
  int get currentSentenceIndex => _currentSentenceIndex;
  int get totalSentences => _totalSentences;
  SpeechExpressionProfile? get lastExpressionProfile => _lastExpressionProfile;
  String? get lastEffectiveLanguage => _lastEffectiveLanguage;
  String? get lastEffectiveProviderName => _lastEffectiveProviderName;
  String? get lastStatusDetail => _lastStatusDetail;
  int? get lastTtsReadyOffsetMs => _lastTtsReadyOffsetMs;
  int? get lastFirstPcmOffsetMs => _lastFirstPcmOffsetMs;
  int? get lastAudioFirstFrameOffsetMs => _lastAudioFirstFrameOffsetMs;

  /// Resolves the best offline speech language code ('ta', 'hi', 'en') from
  /// text script inspection, optional [detectedLanguage], and [fallbackLanguage].
  static String resolveEffectiveLanguage(
    String text, {
    String? detectedLanguage,
    String fallbackLanguage = 'en',
  }) {
    if (_tamilScriptRegex.hasMatch(text)) return 'ta';
    if (_devanagariRegex.hasMatch(text)) return 'hi';

    final hint = detectedLanguage?.trim().toLowerCase() ?? '';
    if (hint.contains('tamil') || hint == 'ta' || hint == 'tanglish') {
      return 'ta';
    }
    if (hint.contains('hindi') || hint == 'hi' || hint == 'hinglish') {
      return 'hi';
    }

    final fallback = fallbackLanguage.trim().toLowerCase();
    if (fallback.startsWith('ta')) return 'ta';
    if (fallback.startsWith('hi')) return 'hi';
    return 'en';
  }

  /// Speaks text using the appropriate offline voice engine for the mode.
  ///
  /// Preprocesses text cleanly without altering the chat display,
  /// resolves emotional expression and offline language routing,
  /// decomposes into sentence chunks, and streams audio sequentially.
  Future<void> speakText(
    String rawText, {
    required String modeName,
    TtsVoiceConfig? config,
    ExpressiveSpeechMetadata? speechMetadata,
    String? detectedLanguage,
    bool hasFactualSearchSources = false,
    void Function()? onDone,
  }) async {
    if (_isSpeaking) {
      await stop(); // Stop any currently active speech
    }
    final externalPcmSink = _externalPcmSink;

    final isCompanion = modeName.toLowerCase().contains('companion');
    final preprocessed = isCompanion
        ? TtsTextPreprocessor.preprocessForCompanion(rawText)
        : TtsTextPreprocessor.preprocessForAiChat(rawText);

    if (preprocessed.trim().isEmpty) {
      onDone?.call();
      return;
    }

    final sentences = TtsTextPreprocessor.splitIntoSentences(preprocessed);
    if (sentences.isEmpty) {
      onDone?.call();
      return;
    }

    final sessionId = ++_activeSessionId;
    _isSpeaking = true;
    _isPaused = false;
    _isCancelled = false;
    _currentSpokenText = rawText;
    _totalSentences = sentences.length;
    _speakingStateController.add(true);

    final voiceConfig =
        config ??
        (isCompanion
            ? const TtsVoiceConfig(
                voiceId: 'aria_warm',
                voiceName: 'Aria',
                language: 'en',
                defaultEmotion: VoiceEmotion.playful,
              )
            : const TtsVoiceConfig(
                voiceId: 'assistant_clear',
                voiceName: 'Assistant',
                language: 'en',
                defaultEmotion: VoiceEmotion.neutral,
              ));

    // Resolve effective offline language from script, metadata hint, and config
    final effectiveLang = resolveEffectiveLanguage(
      preprocessed,
      detectedLanguage: detectedLanguage,
      fallbackLanguage: voiceConfig.language,
    );
    _lastEffectiveLanguage = effectiveLang;
    _lastStatusDetail = null;

    final prepared = const SpokenTextPreparer().prepare(
      rawText: rawText,
      isCompanionMode: isCompanion,
      effectiveLanguage: effectiveLang,
    );
    final spokenPrepared = prepared.spokenText;
    final spokenSentences = prepared.sentences;
    _totalSentences = spokenSentences.length;

    // Resolve conservative emotional expression profile
    final profile = _expressionController.resolve(
      spokenText: spokenPrepared,
      isCompanionMode: isCompanion,
      metadata: speechMetadata,
      voiceConfig: voiceConfig,
      hasFactualSearchSources: hasFactualSearchSources,
    );
    _lastExpressionProfile = profile;

    // Determine target provider and voice ID:
    // - Tamil / Tanglish -> Indic Tiny Tamil ONNX when installed, else Android Native TTS (ta-IN)
    // - Hindi / Hinglish -> Indic Tiny Hindi ONNX when installed, else Sherpa Priyamvada / Android Native TTS
    // - English -> Sherpa Piper (aria_warm / assistant_clear), or private Indic Tiny English ONLY when explicitly enabled
    // Never send Hindi text to Tamil ONNX or vice versa.
    final isTamilRequest =
        effectiveLang == 'ta' ||
        (effectiveLang != 'hi' &&
            (voiceConfig.voiceId == TtsVoiceCatalog.indicTinyTamil.id ||
                voiceConfig.voiceId == 'tamil_native'));
    final isHindiRequest =
        effectiveLang == 'hi' ||
        voiceConfig.voiceId == TtsVoiceCatalog.indicTinyHindi.id;
    final isSystemDefault = voiceConfig.voiceId == 'system_default';

    final targetNeuralVoiceId = effectiveLang == 'hi'
        ? TtsVoiceCatalog.priyamvadaHindi.id
        : voiceConfig.voiceId;

    ExpressiveTtsProvider activeProvider;
    if (isSystemDefault) {
      activeProvider = _nativeFallbackProvider;
    } else if (isTamilRequest) {
      final hasIndicTinyTa = await _modelManager.isVoiceDownloaded(
        TtsVoiceCatalog.indicTinyTamil.id,
      );
      if (hasIndicTinyTa) {
        _indicTinyTamilProvider.setLanguage('ta');
        activeProvider = _indicTinyTamilProvider;
      } else {
        activeProvider = _nativeFallbackProvider;
      }
    } else if (isHindiRequest) {
      final hasIndicTinyHi = await _modelManager.isVoiceDownloaded(
        TtsVoiceCatalog.indicTinyHindi.id,
      );
      if (hasIndicTinyHi) {
        _indicTinyTamilProvider.setLanguage('hi');
        activeProvider = _indicTinyTamilProvider;
      } else {
        activeProvider = _primaryProvider;
      }
    } else if (_allowPrivateEnglishIndicTiny &&
        await _modelManager.isVoiceDownloaded(
          TtsVoiceCatalog.indicTinyEnglishPrivate.id,
        )) {
      _indicTinyTamilProvider.setLanguage('en');
      activeProvider = _indicTinyTamilProvider;
    } else {
      activeProvider = _primaryProvider;
    }

    // Check if neural voice is downloaded, otherwise fall back to offline Android Native TTS
    if (activeProvider == _primaryProvider &&
        _primaryProvider is SherpaTtsProvider) {
      final downloaded = await _modelManager.isVoiceDownloaded(
        targetNeuralVoiceId,
      );
      if (downloaded) {
        final loaded = await _primaryProvider.loadVoice(targetNeuralVoiceId);
        if (!loaded) {
          activeProvider = _nativeFallbackProvider;
        }
      } else {
        AppLogger.i(
          'Neural voice $targetNeuralVoiceId not downloaded, using Android Native TTS fallback (lang=$effectiveLang)',
          tag: _tag,
        );
        activeProvider = _nativeFallbackProvider;
      }
    }

    if (activeProvider is IndicTinyTtsProvider) {
      final isExplicitMale =
          voiceConfig.voiceId == 'male' ||
          voiceConfig.voiceId == 'ta_M' ||
          voiceConfig.voiceId == 'hi_M' ||
          voiceConfig.voiceId == 'en_lim_M';
      final speakerForLang = effectiveLang == 'hi'
          ? (isExplicitMale ? 'male' : voiceConfig.hindiSpeaker)
          : (isExplicitMale ? 'male' : voiceConfig.tamilSpeaker);
      activeProvider.setVoice(speakerForLang);
      _lastEffectiveProviderName = activeProvider.providerName;
      _lastStatusDetail = prepared.unsupportedWarning;
    } else if (activeProvider is AndroidNativeTtsProvider) {
      _lastEffectiveProviderName = 'Android System TTS';
      if (effectiveLang == 'hi') {
        _lastStatusDetail =
            'Indic Tiny Hindi pack not installed; using Android system TTS fallback.';
      } else if (effectiveLang == 'ta') {
        _lastStatusDetail =
            'Indic Tiny Tamil pack not installed; using Android system TTS fallback.';
      } else {
        _lastStatusDetail =
            'Using Android system TTS for English (Sherpa voice pack not downloaded).';
      }
    } else {
      _lastEffectiveProviderName = activeProvider.providerName;
      _lastStatusDetail = prepared.unsupportedWarning;
    }

    _totalSentences = spokenSentences.length;

    try {
      final ttsSw = Stopwatch()..start();
      _lastTtsReadyOffsetMs = null;
      _lastFirstPcmOffsetMs = null;
      _lastAudioFirstFrameOffsetMs = null;

      if (_isCancelled || sessionId != _activeSessionId) return;

      if (!activeProvider.isReady) {
        await activeProvider.initialize();
      }
      _lastTtsReadyOffsetMs = ttsSw.elapsedMilliseconds;

      // Special path for Android Native TTS: direct utterance playback (unless external PCM sink is active)
      if (activeProvider is AndroidNativeTtsProvider && externalPcmSink == null) {
        for (var i = 0; i < spokenSentences.length; i++) {
          if (_isCancelled || sessionId != _activeSessionId) break;
          _currentSentenceIndex = i + 1;

          final request = TtsSynthesisRequest(
            text: spokenSentences[i],
            language: effectiveLang,
            emotion: profile.expression,
            style: profile.style,
            speed: profile.speed,
            pitch: profile.pitch,
            pauseInstructions: speechMetadata?.pauses ?? const [],
          );

          await activeProvider.speak(request);

          // Small natural inter-sentence breathing pause
          if (i < spokenSentences.length - 1 &&
              !_isCancelled &&
              sessionId == _activeSessionId &&
              !Platform.environment.containsKey('FLUTTER_TEST')) {
            await Future.delayed(
              Duration(milliseconds: profile.interSentencePauseMs),
            );
          }
        }
      } else {
        // Progressive audio chunk streaming path for Sherpa-ONNX / Mock providers.
        // Stream sample rate is prepared lazily from each chunk's actual sampleRate
        // (e.g. 22,050 Hz for Piper VITS vs 16,000 Hz for mock/legacy voices).
        int? preparedSampleRate;

        for (var i = 0; i < spokenSentences.length; i++) {
          if (_isCancelled || sessionId != _activeSessionId) break;
          _currentSentenceIndex = i + 1;

          final request = TtsSynthesisRequest(
            text: spokenSentences[i],
            language: effectiveLang,
            emotion: profile.expression,
            style: profile.style,
            speed: profile.speed,
            pitch: profile.pitch,
            pauseInstructions: speechMetadata?.pauses ?? const [],
          );

          try {
            // P8.5.0: If a Tamil/Hindi Indic Tiny sentence has zero native script
            // characters (e.g. preserved pure-English sentence), fall back cleanly
            // to English native TTS instead of dropping all Latin letters.
            final isLatinOnlyForIndic =
                activeProvider is IndicTinyTtsProvider &&
                (effectiveLang == 'ta' || effectiveLang == 'hi') &&
                !_tamilScriptRegex.hasMatch(spokenSentences[i]) &&
                !_devanagariRegex.hasMatch(spokenSentences[i]) &&
                RegExp(r'[a-zA-Z]').hasMatch(spokenSentences[i]);
            if (isLatinOnlyForIndic) {
              if (!_nativeFallbackProvider.isReady) {
                await _nativeFallbackProvider.initialize();
              }
              if (!_isCancelled && sessionId == _activeSessionId) {
                final latinReq = TtsSynthesisRequest(
                  text: spokenSentences[i],
                  language: 'en',
                  emotion: profile.expression,
                  style: profile.style,
                  speed: profile.speed,
                  pitch: profile.pitch,
                );
                if (externalPcmSink != null) {
                  await for (final chunk
                      in _nativeFallbackProvider.synthesizeStream(latinReq)) {
                    if (_isCancelled || sessionId != _activeSessionId) break;
                    if (chunk.pcmBytes.isNotEmpty) {
                      final r = chunk.sampleRate > 0 ? chunk.sampleRate : 16000;
                      await externalPcmSink(chunk.pcmBytes, r);
                    }
                  }
                } else {
                  await _nativeFallbackProvider.speak(latinReq);
                }
              }
              continue;
            }
            await for (final chunk in activeProvider.synthesizeStream(
              request,
            )) {
              if (_isCancelled || sessionId != _activeSessionId) break;
              if (chunk.pcmBytes.isNotEmpty) {
                _lastFirstPcmOffsetMs ??= ttsSw.elapsedMilliseconds;
                final chunkRate = chunk.sampleRate > 0
                    ? chunk.sampleRate
                    : 16000;
                if (externalPcmSink != null) {
                  await externalPcmSink(chunk.pcmBytes, chunkRate);
                } else {
                  if (preparedSampleRate != chunkRate) {
                    await _playbackService.prepareStream(sampleRate: chunkRate);
                    preparedSampleRate = chunkRate;
                  }
                  await _playbackService.writeChunk(chunk.pcmBytes);
                }
                _lastAudioFirstFrameOffsetMs ??= ttsSw.elapsedMilliseconds;
              }
            }
          } catch (synthErr) {
            if (_isCancelled || sessionId != _activeSessionId) break;
            AppLogger.w(
              'Neural TTS synthesis failed for sentence ${i + 1}, falling back to offline Android Native TTS: $synthErr',
              tag: _tag,
            );
            if (!_nativeFallbackProvider.isReady) {
              await _nativeFallbackProvider.initialize();
            }
            if (!_isCancelled && sessionId == _activeSessionId) {
              if (externalPcmSink != null) {
                await for (final chunk
                    in _nativeFallbackProvider.synthesizeStream(request)) {
                  if (_isCancelled || sessionId != _activeSessionId) break;
                  if (chunk.pcmBytes.isNotEmpty) {
                    final r = chunk.sampleRate > 0 ? chunk.sampleRate : 16000;
                    await externalPcmSink(chunk.pcmBytes, r);
                  }
                }
              } else {
                await _nativeFallbackProvider.speak(request);
              }
            }
          }

          // Small natural inter-sentence breathing pause
          if (i < spokenSentences.length - 1 &&
              !_isCancelled &&
              sessionId == _activeSessionId &&
              !Platform.environment.containsKey('FLUTTER_TEST')) {
            await Future.delayed(
              Duration(milliseconds: profile.interSentencePauseMs),
            );
          }
        }

        // Release streaming AudioTrack and abandon AudioFocus once synthesis completes cleanly
        if (preparedSampleRate != null &&
            !_isCancelled &&
            sessionId == _activeSessionId) {
          await _playbackService.finishStream();
        }
      }
    } catch (e) {
      AppLogger.e('TTS playback error: $e', tag: _tag);
    } finally {
      if (sessionId == _activeSessionId) {
        _isSpeaking = false;
        _currentSpokenText = null;
        if (!_speakingStateController.isClosed) {
          _speakingStateController.add(false);
        }
        onDone?.call();
      }
    }
  }

  /// Previews a voice with a standard test utterance using real offline TTS.
  Future<void> previewVoice(
    TtsVoiceInfo voice, {
    String? speakerOverride,
    double speed = 1.0,
  }) async {
    await stop();
    final sampleText = voice.language == 'ta'
        ? 'வணக்கம்! நான் ஆரியா, உங்கள் AI துணைவன்.'
        : voice.language == 'hi'
        ? 'नमस्ते! मैं आरिया हूँ, आपकी ऑफलाइन साथी।'
        : 'Hello! I am Aria, your offline companion.';

    final speaker = speakerOverride ?? voice.gender;
    final config = TtsVoiceConfig(
      voiceId: voice.id,
      voiceName: voice.name,
      language: voice.language,
      speed: speed,
      defaultEmotion: VoiceEmotion.happy,
      tamilSpeaker: voice.language == 'ta' ? speaker : 'female',
      hindiSpeaker: voice.language == 'hi' ? speaker : 'female',
    );

    await speakText(sampleText, modeName: 'Companion', config: config);
  }

  /// Pauses active speech playback.
  Future<void> pause() async {
    _isPaused = true;
    await _playbackService.pause();
  }

  /// Resumes paused speech playback.
  Future<void> resume() async {
    _isPaused = false;
    await _playbackService.resume();
  }

  /// Stops speech playback immediately and clears pending sentences.
  Future<void> stop() async {
    _activeSessionId++;
    _isCancelled = true;
    _isSpeaking = false;
    _isPaused = false;
    _currentSpokenText = null;
    await _primaryProvider.stop();
    await _indicTinyTamilProvider.stop();
    await _nativeFallbackProvider.stop();
    await _playbackService.stop();
    final extStop = _onExternalStop;
    _onExternalStop = null;
    if (extStop != null) {
      await extStop();
    }
    if (!_speakingStateController.isClosed) {
      _speakingStateController.add(false);
    }
  }

  /// Frees native model weights to save RAM when voice features are idle.
  Future<void> unloadModel() async {
    await stop();
    await _primaryProvider.dispose();
    await _indicTinyTamilProvider.dispose();
    await _nativeFallbackProvider.dispose();
    AppLogger.i('TTS models unloaded from memory', tag: _tag);
  }

  void dispose() {
    stop();
    if (!_speakingStateController.isClosed) {
      _speakingStateController.close();
    }
  }
}

/// Global TTS Model Manager Provider.
final ttsModelManagerProvider = Provider<TtsModelManager>((ref) {
  return TtsModelManager();
});

/// Default voice configuration for Companion Mode (Warm, friendly Aria).
final companionVoiceConfigProvider =
    NotifierProvider<CompanionVoiceConfigNotifier, TtsVoiceConfig>(() {
      return CompanionVoiceConfigNotifier();
    });

class CompanionVoiceConfigNotifier extends Notifier<TtsVoiceConfig> {
  static const String _modeKey = 'companion';
  bool _disposed = false;
  bool _hasLocalUpdate = false;

  @override
  TtsVoiceConfig build() {
    _disposed = false;
    _hasLocalUpdate = false;
    ref.onDispose(() => _disposed = true);
    _loadPersisted();
    return const TtsVoiceConfig(
      voiceId: 'aria_warm',
      voiceName: 'Aria (Warm)',
      language: 'en',
      speed: 1.0,
      pitch: 1.0,
      defaultEmotion: VoiceEmotion.playful,
      defaultStyle: SpeakingStyle.conversational,
      autoSpeakResponses: false,
    );
  }

  Future<void> _loadPersisted() async {
    final repo = ref.read(voiceSettingsRepositoryProvider);
    final saved = await repo.loadConfig(_modeKey);
    if (saved != null && !_disposed && !_hasLocalUpdate) {
      state = saved;
    }
  }

  void updateConfig(TtsVoiceConfig newConfig) {
    _hasLocalUpdate = true;
    state = newConfig;
    unawaited(
      ref.read(voiceSettingsRepositoryProvider).saveConfig(_modeKey, newConfig),
    );
  }
}

/// Default voice configuration for AI Chat Mode (Clear, articulate Assistant).
final aiChatVoiceConfigProvider =
    NotifierProvider<AiChatVoiceConfigNotifier, TtsVoiceConfig>(() {
      return AiChatVoiceConfigNotifier();
    });

class AiChatVoiceConfigNotifier extends Notifier<TtsVoiceConfig> {
  static const String _modeKey = 'ai_chat';
  bool _disposed = false;
  bool _hasLocalUpdate = false;

  @override
  TtsVoiceConfig build() {
    _disposed = false;
    _hasLocalUpdate = false;
    ref.onDispose(() => _disposed = true);
    _loadPersisted();
    return const TtsVoiceConfig(
      voiceId: 'assistant_clear',
      voiceName: 'Assistant (Clear)',
      language: 'en',
      speed: 1.05,
      pitch: 1.0,
      defaultEmotion: VoiceEmotion.neutral,
      defaultStyle: SpeakingStyle.informative,
      autoSpeakResponses: false,
    );
  }

  Future<void> _loadPersisted() async {
    final repo = ref.read(voiceSettingsRepositoryProvider);
    final saved = await repo.loadConfig(_modeKey);
    if (saved != null && !_disposed && !_hasLocalUpdate) {
      state = saved;
    }
  }

  void updateConfig(TtsVoiceConfig newConfig) {
    _hasLocalUpdate = true;
    state = newConfig;
    unawaited(
      ref.read(voiceSettingsRepositoryProvider).saveConfig(_modeKey, newConfig),
    );
  }
}

/// Global TTS Service Provider.
final ttsServiceProvider = Provider<TtsService>((ref) {
  final playbackService = ref.watch(audioPlaybackServiceProvider);
  final modelManager = ref.watch(ttsModelManagerProvider);
  final service = TtsService(
    playbackService: playbackService,
    modelManager: modelManager,
  );
  ref.onDispose(() => service.dispose());
  return service;
});
