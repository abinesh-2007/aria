/// Provider-Independent Speech-to-Text (STT) Interface.
///
/// Designed to support offline, local on-device transcription across Tamil,
/// Hindi, English, and mixed speech (Tanglish). Completely decoupled from
/// any specific inference engine so that Sherpa-ONNX, native Whisper, or
/// alternative offline ASR runtimes can be used interchangeably.
library;

/// Supported language options for offline speech recognition.
enum SttLanguage {
  auto(''),
  english('en'),
  tamil('ta'),
  hindi('hi');

  final String code;
  const SttLanguage(this.code);

  static SttLanguage fromCode(String? code) {
    switch (code?.toLowerCase()) {
      case 'en':
      case 'english':
        return SttLanguage.english;
      case 'ta':
      case 'tamil':
        return SttLanguage.tamil;
      case 'hi':
      case 'hindi':
        return SttLanguage.hindi;
      case 'tanglish':
      case 'auto':
      case '':
      default:
        return SttLanguage.auto;
    }
  }

  String get displayName {
    switch (this) {
      case SttLanguage.auto:
        return 'Auto Detect / Tanglish';
      case SttLanguage.english:
        return 'English';
      case SttLanguage.tamil:
        return 'Tamil (தமிழ்)';
      case SttLanguage.hindi:
        return 'Hindi (हिन्दी)';
    }
  }
}

/// Lifecycle status of an STT provider.
enum SttEngineStatus {
  uninitialized,
  initializing,
  ready,
  transcribing,
  error,
  disposed,
}

/// Metadata and file paths required to configure an offline STT model.
class SttModelConfig {
  final String modelId;
  final String modelName;
  final String encoderPath;
  final String decoderPath;
  final String tokensPath;
  final String modelType;
  final int numThreads;

  const SttModelConfig({
    required this.modelId,
    required this.modelName,
    required this.encoderPath,
    required this.decoderPath,
    required this.tokensPath,
    this.modelType = 'whisper',
    this.numThreads = 2,
  });

  Map<String, dynamic> toMap() => {
    'modelId': modelId,
    'modelName': modelName,
    'encoderPath': encoderPath,
    'decoderPath': decoderPath,
    'tokensPath': tokensPath,
    'modelType': modelType,
    'numThreads': numThreads,
  };
}

/// Result of an offline audio-file speech recognition operation.
class SttTranscriptionResult {
  final String text;
  final String detectedLanguage;
  final double confidence;
  final int audioDurationMs;
  final int transcriptionDurationMs;
  final bool isSuccess;
  final String? errorMessage;

  const SttTranscriptionResult({
    required this.text,
    this.detectedLanguage = '',
    this.confidence = 1.0,
    this.audioDurationMs = 0,
    this.transcriptionDurationMs = 0,
    this.isSuccess = true,
    this.errorMessage,
  });

  factory SttTranscriptionResult.failure(
    String error, {
    int audioDurationMs = 0,
    int transcriptionDurationMs = 0,
  }) => SttTranscriptionResult(
    text: '',
    isSuccess: false,
    errorMessage: error,
    audioDurationMs: audioDurationMs,
    transcriptionDurationMs: transcriptionDurationMs,
  );

  @override
  String toString() =>
      'SttTranscriptionResult(success: $isSuccess, text: "$text", lang: "$detectedLanguage", error: $errorMessage)';
}

/// Provider-independent contract for local, on-device STT engines.
abstract class SttProvider {
  /// Unique identifier of this STT provider (e.g. 'sherpa_onnx_whisper', 'mock_stt').
  String get providerId;

  /// User-facing display name.
  String get providerName;

  /// Current engine lifecycle state.
  SttEngineStatus get status;

  /// Whether the model weights and runtime are loaded and ready for inference.
  bool get isReady;

  /// Initializes the speech recognizer with the given model configuration.
  Future<bool> initialize(SttModelConfig config);

  /// Transcribes a local 16 kHz mono PCM WAV audio file.
  Future<SttTranscriptionResult> transcribeFile(
    String audioFilePath, {
    SttLanguage language = SttLanguage.auto,
  });

  /// Aborts any in-progress transcription.
  Future<void> cancel();

  /// Releases native memory, model weights, and worker resources.
  Future<void> dispose();
}
