import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../logging/app_logger.dart';
import 'audio_permission_service.dart';
import 'audio_recording_service.dart';
import 'sherpa_stt_provider.dart';
import 'stt_interface.dart';
import 'stt_model_manager.dart';
import 'voice_state_models.dart';
import 'whisper_cpp_stt_provider.dart';

/// High-level Speech-to-Text service orchestrating model lifecycle,
/// language selection, and audio transcription.
class SttService {
  static const String _tag = 'SttService';

  final SttProvider? _customProvider;
  final WhisperCppSttProvider _whisperCppProvider;
  final SherpaSttProvider _sherpaProvider;
  final SttModelManager _modelManager;
  AudioRecordingService? _recordingService;
  AudioPermissionService? _permissionService;

  String _activeModelId;
  SttLanguage _activeLanguage = SttLanguage.auto;
  bool _isPushToTalkStarting = false;

  SttService({
    SttProvider? provider,
    WhisperCppSttProvider? whisperCppProvider,
    SherpaSttProvider? sherpaProvider,
    SttModelManager? modelManager,
    AudioRecordingService? recordingService,
    AudioPermissionService? permissionService,
    String? initialModelId,
  }) : _customProvider = provider,
       _whisperCppProvider = whisperCppProvider ?? WhisperCppSttProvider(),
       _sherpaProvider = sherpaProvider ?? SherpaSttProvider(),
       _modelManager = modelManager ?? SttModelManager(),
       _recordingService = recordingService,
       _permissionService = permissionService,
       _activeModelId = initialModelId ?? SttModelCatalog.defaultModelId;

  SttProvider get _provider {
    if (_customProvider != null) return _customProvider;
    final info = SttModelCatalog.getById(_activeModelId);
    if (info != null && info.isGgml) {
      return _whisperCppProvider;
    }
    return _sherpaProvider;
  }

  SttProvider get provider => _provider;
  SttModelManager get modelManager => _modelManager;
  SttEngineStatus get status => _provider.status;
  bool get isReady => _provider.isReady;
  SttLanguage get activeLanguage => _activeLanguage;
  String get activeModelId => _activeModelId;
  bool get isRecording => _recordingService?.isRecording ?? false;

  /// Sets the active transcription language target.
  void setLanguage(SttLanguage language) {
    _activeLanguage = language;
    AppLogger.i(
      'STT target language set to: ${language.displayName}',
      tag: _tag,
    );
  }

  /// Sets the preferred model ID (e.g. 'whisper_small_q5_1' or 'whisper_base_q5_1').
  void setModelId(String modelId) {
    _activeModelId = modelId;
  }

  /// Ensures that the model is loaded and ready before transcription.
  ///
  /// For production (`_customProvider == null`), if `whisper_small_q5_1` is not
  /// downloaded, automatically falls back to `whisper_base_q5_1` (or
  /// `whisper_tiny` if only Sherpa ONNX weights are present).
  Future<bool> ensureModelInitialized() async {
    if (_provider.isReady) return true;

    String candidateId = _activeModelId;
    var isDownloaded = await _modelManager.isModelDownloaded(candidateId);

    if (!isDownloaded && _customProvider == null) {
      final fallbacks = <String>[
        SttModelCatalog.whisperSmallQ5.id,
        SttModelCatalog.whisperBaseQ5.id,
        SttModelCatalog.whisperTiny.id,
      ];
      for (final fb in fallbacks) {
        if (fb == candidateId) continue;
        if (await _modelManager.isModelDownloaded(fb)) {
          AppLogger.i(
            'STT model $candidateId not installed; falling back to $fb.',
            tag: _tag,
          );
          candidateId = fb;
          _activeModelId = fb;
          isDownloaded = true;
          break;
        }
      }
    }

    if (!isDownloaded) {
      AppLogger.w(
        'STT model $_activeModelId is not downloaded on this device.',
        tag: _tag,
      );
      return false;
    }

    final config = await _modelManager.getModelConfig(candidateId);
    if (config == null) return false;

    return await _provider.initialize(config);
  }

  /// Transcribes a local 16 kHz mono WAV file.
  Future<SttTranscriptionResult> transcribeAudioFile(
    String audioFilePath, {
    SttLanguage? language,
    String? initialPrompt,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    final targetLang = language ?? _activeLanguage;

    final ready = await ensureModelInitialized();
    if (!ready) {
      return SttTranscriptionResult.failure(
        'Offline speech recognition model ($_activeModelId) is not installed or failed to load. Please download it from AI Model Manager.',
      );
    }

    final active = _provider;
    if (active is WhisperCppSttProvider) {
      return await active.transcribeFile(
        audioFilePath,
        language: targetLang,
        initialPrompt: initialPrompt,
        timeout: timeout,
      );
    }
    return await active.transcribeFile(audioFilePath, language: targetLang);
  }

  /// Starts push-to-talk 16 kHz mono PCM WAV capture with duplicate-start guard.
  Future<bool> startPushToTalk({int maxDurationSeconds = 60}) async {
    if (_isPushToTalkStarting || isRecording) {
      AppLogger.w(
        'Push-to-talk already active; ignoring duplicate start.',
        tag: _tag,
      );
      return false;
    }
    _isPushToTalkStarting = true;
    try {
      final permService = _permissionService ??= AudioPermissionService();
      var perm = await permService.checkPermission();
      if (perm != AudioPermissionStatus.granted) {
        perm = await permService.requestPermission();
      }
      if (perm != AudioPermissionStatus.granted) {
        AppLogger.w('Microphone permission denied ($perm).', tag: _tag);
        return false;
      }

      final recService = _recordingService ??= AudioRecordingService();
      final path = await recService.startRecording(
        maxDurationSeconds: maxDurationSeconds,
      );
      return path.isNotEmpty;
    } catch (e) {
      AppLogger.e('Failed to start push-to-talk recording: $e', tag: _tag);
      return false;
    } finally {
      _isPushToTalkStarting = false;
    }
  }

  /// Stops push-to-talk capture, transcribes the recorded WAV, and cleans up
  /// the temporary audio file.
  Future<SttTranscriptionResult> stopPushToTalkAndTranscribe({
    SttLanguage? language,
    String? initialPrompt,
    bool deleteRecordingAfterTranscribe = true,
  }) async {
    final recService = _recordingService;
    if (recService == null || !recService.isRecording) {
      return SttTranscriptionResult.failure(
        'No active recording to transcribe.',
      );
    }

    final recording = await recService.stopRecording();
    if (recording == null || recording.filePath.isEmpty) {
      return SttTranscriptionResult.failure('Recorded audio file was empty.');
    }

    try {
      return await transcribeAudioFile(
        recording.filePath,
        language: language,
        initialPrompt: initialPrompt,
      );
    } finally {
      if (deleteRecordingAfterTranscribe) {
        try {
          final f = File(recording.filePath);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
    }
  }

  /// Cancels any active push-to-talk recording and transcription.
  Future<void> cancelPushToTalk() async {
    if (_recordingService?.isRecording == true) {
      await _recordingService?.cancelRecording();
    }
    await cancelTranscription();
  }

  /// Cancels any active transcription task.
  Future<void> cancelTranscription() async {
    await _provider.cancel();
  }

  /// Frees native model weights from memory to conserve RAM when idle.
  Future<void> unloadModel() async {
    if (_customProvider != null) {
      await _customProvider.dispose();
    } else {
      await _whisperCppProvider.dispose();
      await _sherpaProvider.dispose();
    }
    AppLogger.i('STT model unloaded from memory.', tag: _tag);
  }

  Future<void> dispose() async {
    await unloadModel();
    _recordingService?.dispose();
  }
}

final sttModelManagerProvider = Provider<SttModelManager>((ref) {
  return SttModelManager();
});

final sttServiceProvider = Provider<SttService>((ref) {
  final manager = ref.watch(sttModelManagerProvider);
  final service = SttService(
    modelManager: manager,
    initialModelId: SttModelCatalog.whisperSmallQ5.id,
  );
  ref.onDispose(() => service.dispose());
  return service;
});
