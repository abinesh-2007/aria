import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import '../../features/ai_models/domain/ai_response.dart';
import '../logging/app_logger.dart';
import 'ai_runtime_service.dart';

/// Real implementation of AIRuntimeService talking to Android LiteRT-LM via Platform Channels.
class GemmaEngine implements AIRuntimeService {
  static const MethodChannel _methodChannel = MethodChannel(
    'com.aicompanion.app/ai_engine',
  );
  static const EventChannel _eventChannel = EventChannel(
    'com.aicompanion.app/ai_stream',
  );

  bool _isModelLoaded = false;
  bool _isVisionReady = false;
  String _visionState = 'uninitialized';
  String? _visionFailureReason;
  String? _loadedModelPath;
  String? _activeSessionKey;

  @override
  bool get isModelLoaded => _isModelLoaded;

  @override
  bool get isVisionReady => _isVisionReady;

  @override
  String get visionState => _visionState;

  @override
  String? get visionFailureReason => _visionFailureReason;

  @override
  String? get activeSessionKey => _activeSessionKey;

  String? get loadedModelPath => _loadedModelPath;

  @override
  Future<String> getModelDirectory() async {
    if (!Platform.isAndroid) {
      return '/data/user/0/com.aicompanion.app/files/models';
    }
    try {
      final res = await _methodChannel.invokeMethod<String>(
        'getModelDirectory',
      );
      return res ?? '';
    } catch (e) {
      AppLogger.e('Error getting model directory: $e', tag: 'GemmaEngine');
      return '';
    }
  }

  @override
  Future<Map<String, dynamic>> getStorageInfo() async {
    if (!Platform.isAndroid) {
      return {
        'availableBytes': 52400000000,
        'totalBytes': 64000000000,
        'modelsDirBytes': 0,
        'modelsDirPath': '/mock/models',
      };
    }
    try {
      final res = await _methodChannel.invokeMapMethod<String, dynamic>(
        'checkStorageInfo',
      );
      return res ?? {};
    } catch (e) {
      AppLogger.e('Error getting storage info: $e', tag: 'GemmaEngine');
      return {};
    }
  }

  @override
  Future<Map<String, dynamic>> validateModel(String modelPath) async {
    if (!Platform.isAndroid) {
      final file = File(modelPath);
      final exists = file.existsSync();
      return {
        'isValid': exists,
        'fileSize': exists ? file.lengthSync() : 0,
        'error': exists ? null : 'File not found',
      };
    }
    try {
      final res = await _methodChannel.invokeMapMethod<String, dynamic>(
        'validateModelFile',
        {'modelPath': modelPath},
      );
      return res ?? {'isValid': false, 'error': 'Null response'};
    } catch (e) {
      AppLogger.e('Error validating model file: $e', tag: 'GemmaEngine');
      return {'isValid': false, 'error': e.toString()};
    }
  }

  /// Inspect the model modalities and vision token budget using native ModelInfo.
  Future<Map<String, dynamic>> checkModelModalities(String modelPath) async {
    if (!Platform.isAndroid) {
      return {
        'text': true,
        'vision': true,
        'audio': false,
        'video': false,
        'maxVisionTokenBudget': 576,
        'maxContextTokens': 128000,
      };
    }
    try {
      final res = await _methodChannel.invokeMapMethod<String, dynamic>(
        'checkModelModalities',
        {'modelPath': modelPath},
      );
      return res ?? {};
    } catch (e) {
      AppLogger.e('Error checking model modalities: $e', tag: 'GemmaEngine');
      return {'error': e.toString()};
    }
  }

  @override
  Future<bool> initializeModel({
    required String modelPath,
    String backend = 'CPU',
  }) async {
    AppLogger.i(
      'Initializing Gemma model: $modelPath on $backend...',
      tag: 'GemmaEngine',
    );

    if (!Platform.isAndroid) {
      _isModelLoaded = true;
      _isVisionReady = true;
      _visionState = 'ready';
      _visionFailureReason = null;
      _loadedModelPath = modelPath;
      return true;
    }

    try {
      _visionState = 'initializing';
      final res = await _methodChannel.invokeMapMethod<String, dynamic>(
        'loadModel',
        {'modelPath': modelPath, 'backend': backend},
      );

      final success = res?['success'] as bool? ?? false;
      _isModelLoaded = success;
      if (success) {
        _loadedModelPath = modelPath;
        _isVisionReady = res?['isVisionReady'] as bool? ?? false;
        _visionState =
            (res?['visionState'] as String?)?.toLowerCase() ??
            (_isVisionReady ? 'ready' : 'failed');
        _visionFailureReason = res?['visionFailureReason'] as String?;
        AppLogger.i(
          'Model loaded successfully in ${res?['loadDurationMs']}ms. Text: Ready, Vision: $_visionState. Heap: ${res?['memoryUsedMb']}MB',
          tag: 'GemmaEngine',
        );
      } else {
        _isVisionReady = false;
        _visionState = 'failed';
        _visionFailureReason = res?['error'] as String?;
        AppLogger.e('Model load failed: ${res?['error']}', tag: 'GemmaEngine');
      }
      return success;
    } catch (e) {
      _isModelLoaded = false;
      _isVisionReady = false;
      _visionState = 'failed';
      _visionFailureReason = e.toString();
      AppLogger.e('Exception loading model: $e', tag: 'GemmaEngine');
      return false;
    }
  }

  Future<bool> closeSession([String? sessionKey]) async {
    if (_activeSessionKey == sessionKey || sessionKey == null) {
      _activeSessionKey = null;
    }
    if (!Platform.isAndroid) {
      return true;
    }
    try {
      return await _methodChannel.invokeMethod<bool>('closeSession', {
            'sessionKey': ?sessionKey,
          }) ??
          false;
    } catch (e) {
      AppLogger.w(
        'Non-fatal error closing native session: $e',
        tag: 'GemmaEngine',
      );
      return false;
    }
  }

  @override
  Future<bool> unloadModel() async {
    AppLogger.i('Unloading model...', tag: 'GemmaEngine');
    _isModelLoaded = false;
    _isVisionReady = false;
    _visionState = 'uninitialized';
    _visionFailureReason = null;
    _loadedModelPath = null;
    _activeSessionKey = null;

    if (!Platform.isAndroid) {
      return true;
    }

    try {
      final res =
          await _methodChannel.invokeMethod<bool>('unloadModel') ?? false;
      return res;
    } catch (e) {
      AppLogger.e('Error unloading model: $e', tag: 'GemmaEngine');
      return false;
    }
  }

  @override
  Future<Map<String, dynamic>> getStatus() async {
    if (!Platform.isAndroid) {
      return {
        'isLoaded': _isModelLoaded,
        'isTextReady': _isModelLoaded,
        'isVisionReady': _isVisionReady,
        'visionState': _visionState,
        'activeModelPath': _loadedModelPath ?? '',
        'backend': 'CPU',
        'nativeHeapAllocatedMb': 120,
        'deviceTotalMemoryMb': 6000,
        'deviceFreeMemoryMb': 3200,
      };
    }

    try {
      final res = await _methodChannel.invokeMapMethod<String, dynamic>(
        'getStatus',
      );
      if (res != null) {
        _isModelLoaded = res['isLoaded'] as bool? ?? _isModelLoaded;
        _isVisionReady = res['isVisionReady'] as bool? ?? _isVisionReady;
        _visionState =
            (res['visionState'] as String?)?.toLowerCase() ?? _visionState;
        _visionFailureReason =
            res['visionFailureReason'] as String? ?? _visionFailureReason;
        if (!_isModelLoaded) {
          _activeSessionKey = null;
          _loadedModelPath = null;
        }
      }
      return res ?? {};
    } catch (e) {
      AppLogger.e('Error getting status: $e', tag: 'GemmaEngine');
      return {};
    }
  }

  /// Returns a sanitized snapshot of device resource signals and lifecycle state.
  Future<Map<String, dynamic>> getResourceProfile() async {
    if (!Platform.isAndroid) {
      return {
        'isModelLoaded': _isModelLoaded,
        'isGenerating': false,
        'thermalStatus': 'UNKNOWN',
        'thermalApiSupported': false,
      };
    }

    try {
      final res = await _methodChannel.invokeMapMethod<String, dynamic>(
        'getResourceProfile',
      );
      return res ?? {};
    } catch (e) {
      AppLogger.e('Error getting resource profile: $e', tag: 'GemmaEngine');
      return {
        'isModelLoaded': _isModelLoaded,
        'isGenerating': false,
        'thermalStatus': 'UNKNOWN',
        'thermalApiSupported': false,
      };
    }
  }

  @override
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  }) async {
    if (!_isModelLoaded) {
      return AiResponse.failure(
        'Gemma 4 E2B is not loaded. Please load the model first.',
      );
    }

    if (imagePaths != null && imagePaths.isNotEmpty && !_isVisionReady) {
      final reason = _visionFailureReason?.isNotEmpty == true
          ? ' ($_visionFailureReason)'
          : '';
      return AiResponse.failure(
        'Vision understanding is unavailable$reason. Text chat remains functional.',
      );
    }

    if (sessionKey != null) {
      _activeSessionKey = sessionKey;
    }

    if (!Platform.isAndroid) {
      final hasImg = imagePaths != null && imagePaths.isNotEmpty;
      return AiResponse(
        text: hasImg
            ? 'This is an offline on-device visual analysis of "${imagePaths.first}" for: "$prompt".'
            : 'This is an offline on-device response to "$prompt".',
        latencyMs: 150,
        tokensGenerated: 16,
      );
    }

    try {
      final res = await _methodChannel
          .invokeMapMethod<dynamic, dynamic>('generateResponse', {
            'prompt': prompt,
            'systemPrompt': ?systemPrompt,
            'sessionKey': ?sessionKey,
            if (imagePaths != null && imagePaths.isNotEmpty)
              'imagePaths': imagePaths,
          });
      if (res == null) {
        return AiResponse.failure('Null response received from native engine.');
      }
      return AiResponse.fromMap(res);
    } catch (e) {
      AppLogger.e('Inference error: $e', tag: 'GemmaEngine');
      return AiResponse.failure(e.toString());
    }
  }

  @override
  Stream<String> generateStream({
    void Function(int generation, int conversation)? onNativeTrace,
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<List<int>>? imageBytes,
    List<List<int>>? audioBytes,
    List<String>? imagePaths,
  }) async* {
    if (!_isModelLoaded) {
      throw StateError(
        'Gemma 4 E2B is not loaded. Please load the model in Model Manager.',
      );
    }

    if (imagePaths != null && imagePaths.isNotEmpty && !_isVisionReady) {
      final reason = _visionFailureReason?.isNotEmpty == true
          ? ' ($_visionFailureReason)'
          : '';
      throw StateError(
        'Vision understanding is unavailable$reason. Text chat remains functional.',
      );
    }

    if (sessionKey != null) {
      _activeSessionKey = sessionKey;
    }

    if (!Platform.isAndroid) {
      // Simulate token streaming for local testing environments
      final prefix = (imagePaths != null && imagePaths.isNotEmpty)
          ? '[Image Analysis] '
          : '';
      final words = '${prefix}Local on-device response to "$prompt".'.split(
        ' ',
      );
      for (final word in words) {
        await Future.delayed(const Duration(milliseconds: 60));
        yield '$word ';
      }
      return;
    }

    // Set up stream prompt and mode-specific session in Kotlin
    await _methodChannel.invokeMethod('prepareStreamPrompt', {
      'prompt': prompt,
      'systemPrompt': ?systemPrompt,
      'sessionKey': ?sessionKey,
      'imagePaths': imagePaths ?? const <String>[],
    });

    final events = _eventChannel.receiveBroadcastStream(
      onNativeTrace == null ? prompt : {'traceIds': true},
    );
    yield* decodeTokenEvents(events, onNativeTrace);
  }

  /// Trace metadata belongs to this subscription and must never enter chat text.
  static Stream<String> decodeTokenEvents(
    Stream<dynamic> events,
    void Function(int generation, int conversation)? onNativeTrace,
  ) => events.transform(
    StreamTransformer<dynamic, String>.fromHandlers(
      handleData: (event, sink) {
        if (event case {'gen': int generation, 'conv': int conversation}) {
          onNativeTrace?.call(generation, conversation);
        } else {
          sink.add(event as String);
        }
      },
    ),
  );
}
