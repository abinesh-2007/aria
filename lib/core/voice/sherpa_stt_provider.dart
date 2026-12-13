import 'dart:io';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;
import '../logging/app_logger.dart';
import 'stt_interface.dart';

/// Concrete STT provider using Sherpa-ONNX offline Whisper runtime.
///
/// Executes on-device automatic speech recognition without internet access,
/// supporting 16 kHz mono PCM WAV files and multi-language decoding.
class SherpaSttProvider implements SttProvider {
  static const String _tag = 'SherpaSttProvider';

  sherpa.OfflineRecognizer? _recognizer;
  SttModelConfig? _activeConfig;
  SttEngineStatus _status = SttEngineStatus.uninitialized;
  bool _isCancelled = false;

  @override
  String get providerId => 'sherpa_onnx_whisper';

  @override
  String get providerName => 'Sherpa-ONNX Whisper';

  @override
  SttEngineStatus get status => _status;

  @override
  bool get isReady => _status == SttEngineStatus.ready && _recognizer != null;

  @override
  Future<bool> initialize(SttModelConfig config) async {
    _status = SttEngineStatus.initializing;
    _activeConfig = config;

    // 1. Verify model files exist on device
    final encoderFile = File(config.encoderPath);
    final decoderFile = File(config.decoderPath);
    final tokensFile = File(config.tokensPath);

    if (!encoderFile.existsSync() ||
        !decoderFile.existsSync() ||
        !tokensFile.existsSync()) {
      _status = SttEngineStatus.error;
      final msg =
          'STT model files missing. Checked: ${config.encoderPath}, ${config.decoderPath}, ${config.tokensPath}';
      AppLogger.e(msg, tag: _tag);
      return false;
    }

    try {
      // 2. Initialize native Sherpa-ONNX dynamic library bindings
      await sherpa.initBindingsAsync();

      // 3. Configure Whisper model options
      final whisperConfig = sherpa.OfflineWhisperModelConfig(
        encoder: config.encoderPath,
        decoder: config.decoderPath,
        language: '', // Defaults to auto-detection at engine level
        task: 'transcribe',
      );

      final modelConfig = sherpa.OfflineModelConfig(
        whisper: whisperConfig,
        tokens: config.tokensPath,
        numThreads: config.numThreads,
        debug: false,
        modelType: config.modelType,
      );

      final recognizerConfig = sherpa.OfflineRecognizerConfig(
        model: modelConfig,
      );

      // 4. Instantiate OfflineRecognizer
      // Release any previously held recognizer
      _recognizer?.free();
      _recognizer = sherpa.OfflineRecognizer(recognizerConfig);
      _status = SttEngineStatus.ready;

      AppLogger.i(
        'Sherpa-ONNX Whisper offline recognizer initialized successfully (${config.modelName}).',
        tag: _tag,
      );
      return true;
    } catch (e, stack) {
      _status = SttEngineStatus.error;
      AppLogger.e('Failed to initialize Sherpa-ONNX: $e\n$stack', tag: _tag);
      return false;
    }
  }

  @override
  Future<SttTranscriptionResult> transcribeFile(
    String audioFilePath, {
    SttLanguage language = SttLanguage.auto,
  }) async {
    if (!isReady || _recognizer == null) {
      return SttTranscriptionResult.failure(
        'Speech recognition engine is not initialized or ready.',
      );
    }

    final audioFile = File(audioFilePath);
    if (!audioFile.existsSync() || audioFile.lengthSync() <= 44) {
      return SttTranscriptionResult.failure(
        'Audio recording file is empty or does not exist ($audioFilePath).',
      );
    }

    _status = SttEngineStatus.transcribing;
    _isCancelled = false;
    final stopwatch = Stopwatch()..start();

    try {
      // 1. Read the 16 kHz mono WAV file
      final waveData = sherpa.readWave(audioFilePath);
      final sampleCount = waveData.samples.length;
      final sampleRate = waveData.sampleRate;
      final audioDurationMs =
          (sampleCount * 1000) ~/ (sampleRate > 0 ? sampleRate : 16000);

      // Check if audio has meaningful samples (> 0.2 seconds)
      if (sampleCount < (sampleRate * 0.2)) {
        _status = SttEngineStatus.ready;
        return SttTranscriptionResult(
          text: '',
          audioDurationMs: audioDurationMs,
          transcriptionDurationMs: stopwatch.elapsedMilliseconds,
          isSuccess: true,
          errorMessage: 'Audio recording was too short to transcribe.',
        );
      }

      if (_isCancelled) {
        _status = SttEngineStatus.ready;
        return SttTranscriptionResult.failure(
          'Transcription cancelled by user.',
          audioDurationMs: audioDurationMs,
          transcriptionDurationMs: stopwatch.elapsedMilliseconds,
        );
      }

      // 2. Set language hint on recognizer if specific language requested
      final langCode = language.code;
      if (langCode.isNotEmpty && _activeConfig != null) {
        final whisperConfig = sherpa.OfflineWhisperModelConfig(
          encoder: _activeConfig!.encoderPath,
          decoder: _activeConfig!.decoderPath,
          language: langCode,
          task: 'transcribe',
        );
        final modelConfig = sherpa.OfflineModelConfig(
          whisper: whisperConfig,
          tokens: _activeConfig!.tokensPath,
          numThreads: _activeConfig!.numThreads,
          debug: false,
          modelType: _activeConfig!.modelType,
        );
        _recognizer!.setConfig(
          sherpa.OfflineRecognizerConfig(model: modelConfig),
        );
      }

      // 3. Create stream and decode
      final stream = _recognizer!.createStream();
      try {
        stream.acceptWaveform(
          samples: waveData.samples,
          sampleRate: waveData.sampleRate,
        );

        _recognizer!.decode(stream);

        final result = _recognizer!.getResult(stream);
        stopwatch.stop();

        final recognizedText = result.text.trim();
        final detectedLang = result.lang.isNotEmpty
            ? result.lang
            : language.code;

        AppLogger.i(
          'Transcribed ($audioDurationMs ms audio in ${stopwatch.elapsedMilliseconds} ms) [lang: $detectedLang]: "$recognizedText"',
          tag: _tag,
        );

        _status = SttEngineStatus.ready;
        return SttTranscriptionResult(
          text: recognizedText,
          detectedLanguage: detectedLang,
          confidence: 1.0,
          audioDurationMs: audioDurationMs,
          transcriptionDurationMs: stopwatch.elapsedMilliseconds,
          isSuccess: true,
        );
      } finally {
        stream.free();
      }
    } catch (e, stack) {
      stopwatch.stop();
      _status = SttEngineStatus.ready;
      AppLogger.e('Transcription error: $e\n$stack', tag: _tag);
      return SttTranscriptionResult.failure(
        'Speech recognition failed: $e',
        transcriptionDurationMs: stopwatch.elapsedMilliseconds,
      );
    }
  }

  @override
  Future<void> cancel() async {
    _isCancelled = true;
    _status = SttEngineStatus.ready;
  }

  @override
  Future<void> dispose() async {
    _status = SttEngineStatus.disposed;
    try {
      _recognizer?.free();
    } catch (e) {
      AppLogger.w('Error freeing recognizer: $e', tag: _tag);
    } finally {
      _recognizer = null;
    }
  }
}
