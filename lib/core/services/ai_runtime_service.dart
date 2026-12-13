import '../../features/ai_models/domain/ai_response.dart';

/// Abstract contract for local on-device AI inference runtime (e.g. Gemma 4 E2B).
abstract class AIRuntimeService {
  /// Stream inference response tokens given a prompt and optional multimodal inputs.
  Stream<String> generateStream({
    void Function(int generation, int conversation)? onNativeTrace,
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<List<int>>? imageBytes,
    List<List<int>>? audioBytes,
    List<String>? imagePaths,
  });

  /// Generate a complete response synchronously/awaitable.
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  });

  /// Active conversation session key bound to the native engine context.
  String? get activeSessionKey;

  /// Check whether the local model is loaded and ready in memory.
  bool get isModelLoaded;

  /// Check whether the multimodal vision executor is initialized and ready.
  bool get isVisionReady;

  /// Current vision readiness state: 'uninitialized', 'initializing', 'ready', 'failed', 'unsupported'.
  String get visionState;

  /// Reason why vision initialization failed or is unavailable, if any.
  String? get visionFailureReason;

  /// Load model weights into memory (e.g. CPU/GPU).
  Future<bool> initializeModel({
    required String modelPath,
    String backend = 'CPU',
  });

  /// Unload model to free system resources.
  Future<bool> unloadModel();

  /// Retrieve active runtime diagnostics (heap, memory, status).
  Future<Map<String, dynamic>> getStatus();

  /// Validate local model file integrity and file size.
  Future<Map<String, dynamic>> validateModel(String modelPath);

  /// Get internal device storage breakdown (free, total, model cache).
  Future<Map<String, dynamic>> getStorageInfo();

  /// Get the app's dedicated local model directory path.
  Future<String> getModelDirectory();
}
