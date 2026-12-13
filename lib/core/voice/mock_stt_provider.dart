import 'dart:io';
import 'stt_interface.dart';

/// Test mock provider implementing [SttProvider] for automated testing
/// without native C++ / Sherpa-ONNX dynamic library dependencies.
class MockSttProvider implements SttProvider {
  SttEngineStatus _status = SttEngineStatus.uninitialized;
  bool _isCancelled = false;
  bool shouldFail = false;
  String failureMessage = 'Simulated STT hardware failure';
  int simulatedDelayMs = 0;

  /// Predetermined responses by language code or custom mapping.
  Map<String, String> languageResponses = {
    'en': 'Hello Aria, what is the weather today?',
    'ta': 'வணக்கம் Aria, எப்படி இருக்கீங்க?',
    'hi': 'नमस्ते Aria, आज का दिन कैसा है?',
    'tanglish':
        'Aria inniku romba busy ah irundhuchu, can you summarize my tasks?',
    '': 'Hello, testing on-device voice recognition.',
  };

  String? customResponse;

  @override
  String get providerId => 'mock_stt_provider';

  @override
  String get providerName => 'Mock STT Provider';

  @override
  SttEngineStatus get status => _status;

  @override
  bool get isReady => _status == SttEngineStatus.ready;

  @override
  Future<bool> initialize(SttModelConfig config) async {
    _status = SttEngineStatus.initializing;
    if (shouldFail) {
      _status = SttEngineStatus.error;
      return false;
    }
    _status = SttEngineStatus.ready;
    return true;
  }

  @override
  Future<SttTranscriptionResult> transcribeFile(
    String audioFilePath, {
    SttLanguage language = SttLanguage.auto,
  }) async {
    if (!isReady) {
      return SttTranscriptionResult.failure('Engine not initialized');
    }

    if (shouldFail) {
      return SttTranscriptionResult.failure(failureMessage);
    }

    final file = File(audioFilePath);
    if (!file.existsSync() || file.lengthSync() <= 44) {
      return SttTranscriptionResult(
        text: '',
        audioDurationMs: 0,
        transcriptionDurationMs: 10,
        isSuccess: true,
        errorMessage: 'Audio recording was too short to transcribe.',
      );
    }

    _status = SttEngineStatus.transcribing;
    _isCancelled = false;

    // Optional delay for cancellation tests
    if (simulatedDelayMs > 0) {
      await Future.delayed(Duration(milliseconds: simulatedDelayMs));
    }

    if (_isCancelled) {
      _status = SttEngineStatus.ready;
      return SttTranscriptionResult.failure('Transcription cancelled by user.');
    }

    final langKey = language == SttLanguage.auto ? '' : language.code;
    final text =
        customResponse ??
        languageResponses[langKey] ??
        languageResponses[''] ??
        '';

    final detectedLang = language == SttLanguage.auto ? 'en' : language.code;

    _status = SttEngineStatus.ready;
    return SttTranscriptionResult(
      text: text,
      detectedLanguage: detectedLang,
      confidence: 0.98,
      audioDurationMs: 2500,
      transcriptionDurationMs: 20,
      isSuccess: true,
    );
  }

  @override
  Future<void> cancel() async {
    _isCancelled = true;
    _status = SttEngineStatus.ready;
  }

  @override
  Future<void> dispose() async {
    _status = SttEngineStatus.disposed;
  }
}
