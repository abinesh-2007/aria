import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/logging/app_logger.dart';
import '../../../../core/services/ai_runtime_service.dart';
import '../../../../core/services/background_download_service.dart';
import '../../../../core/services/gemma_engine.dart';
import '../../data/model_settings_repository.dart';
import '../../data/model_storage_manager.dart';
import '../../domain/download_state.dart';
import '../../domain/model_metadata.dart';

final aiRuntimeServiceProvider = Provider<AIRuntimeService>((ref) {
  return GemmaEngine();
});

final backgroundDownloadServiceProvider = Provider<BackgroundDownloadService>((
  ref,
) {
  return AndroidBackgroundDownloadService();
});

final modelStorageManagerProvider = Provider<ModelStorageManager>((ref) {
  final runtime = ref.watch(aiRuntimeServiceProvider);
  return ModelStorageManager(runtime);
});

enum ModelReadinessStatus {
  ready,
  loading,
  unloadedByPolicy,
  unavailable,
  loadFailed,
}

class ModelManagerState {
  final List<ModelMetadata> models;
  final String selectedModelId;
  final ModelDownloadState downloadState;
  final bool isLoading;
  final String statusMessage;
  final int availableStorageBytes;
  final int totalStorageBytes;
  final int modelsStorageBytes;
  final String modelsDirPath;
  final String? lastPolicyUnloadReason;
  final bool lastLoadFailed;
  final bool autoLoadOnStartup;

  const ModelManagerState({
    required this.models,
    required this.selectedModelId,
    this.downloadState = const ModelDownloadState(),
    this.isLoading = false,
    this.statusMessage = 'Model system initialized.',
    this.availableStorageBytes = 0,
    this.totalStorageBytes = 0,
    this.modelsStorageBytes = 0,
    this.modelsDirPath = '',
    this.lastPolicyUnloadReason,
    this.lastLoadFailed = false,
    this.autoLoadOnStartup = true,
  });

  ModelReadinessStatus get readinessStatus {
    if (isAnyModelLoaded) return ModelReadinessStatus.ready;
    if (isLoading) return ModelReadinessStatus.loading;
    if (lastLoadFailed) return ModelReadinessStatus.loadFailed;
    if (lastPolicyUnloadReason != null && lastPolicyUnloadReason!.isNotEmpty) {
      return ModelReadinessStatus.unloadedByPolicy;
    }
    return ModelReadinessStatus.unavailable;
  }

  ModelMetadata get selectedModel => models.firstWhere(
    (m) => m.id == selectedModelId,
    orElse: () => models.first,
  );

  bool get isAnyModelLoaded => models.any((m) => m.isLoaded);
  bool get isDownloading => downloadState.isActive;
  double get downloadProgress => downloadState.progress;
  int get downloadReceivedBytes => downloadState.downloadedBytes;
  int get downloadTotalBytes => downloadState.totalBytes;
  bool get wifiOnly => downloadState.wifiOnly;

  ModelManagerState copyWith({
    List<ModelMetadata>? models,
    String? selectedModelId,
    ModelDownloadState? downloadState,
    bool? isLoading,
    String? statusMessage,
    int? availableStorageBytes,
    int? totalStorageBytes,
    int? modelsStorageBytes,
    String? modelsDirPath,
    String? lastPolicyUnloadReason,
    bool clearPolicyUnloadReason = false,
    bool? lastLoadFailed,
    bool? autoLoadOnStartup,
  }) {
    return ModelManagerState(
      models: models ?? this.models,
      selectedModelId: selectedModelId ?? this.selectedModelId,
      downloadState: downloadState ?? this.downloadState,
      isLoading: isLoading ?? this.isLoading,
      statusMessage: statusMessage ?? this.statusMessage,
      availableStorageBytes:
          availableStorageBytes ?? this.availableStorageBytes,
      totalStorageBytes: totalStorageBytes ?? this.totalStorageBytes,
      modelsStorageBytes: modelsStorageBytes ?? this.modelsStorageBytes,
      modelsDirPath: modelsDirPath ?? this.modelsDirPath,
      lastPolicyUnloadReason: clearPolicyUnloadReason
          ? null
          : (lastPolicyUnloadReason ?? this.lastPolicyUnloadReason),
      lastLoadFailed: lastLoadFailed ?? this.lastLoadFailed,
      autoLoadOnStartup: autoLoadOnStartup ?? this.autoLoadOnStartup,
    );
  }
}

final modelManagerProvider =
    NotifierProvider<ModelManagerNotifier, ModelManagerState>(() {
      return ModelManagerNotifier();
    });

class ModelManagerNotifier extends Notifier<ModelManagerState> {
  StreamSubscription<ModelDownloadState>? _downloadSub;
  Future<bool>? _inFlightLoad;
  String? _inFlightLoadModelId;

  @override
  ModelManagerState build() {
    ref.onDispose(() {
      _downloadSub?.cancel();
    });

    final initialState = const ModelManagerState(
      selectedModelId: 'gemma-4-e2b',
      models: [
        ModelMetadata(
          id: 'gemma-4-e2b',
          name: 'Gemma 4 E2B Mobile',
          version: '4.0.1',
          fileName: 'gemma-4-E2B-it.litertlm',
          downloadUrl:
              'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm',
          sizeBytes: 2576980377, // ~2.4 GB Int4 quantized
          quantization: 'Int4 Q4_K_M',
          description:
              'Official Google on-device model with Per-Layer Embeddings (PLE) for robotics & multimodal dialogue.',
          requiredRamMb: 3600,
        ),
        ModelMetadata(
          id: 'lfm3-omni-2b',
          name: 'LFM3-Omni-2B',
          version: '3.0.0',
          fileName: 'LFM3-Omni-2B_int8.litertlm',
          downloadUrl:
              'https://huggingface.co/litert-community/LFM3-Omni-2B-LiteRT/resolve/main/LFM3-Omni-2B_int8.litertlm',
          sizeBytes: 3226750192, // ~3.0 GB Int8 quantized
          quantization: 'Int8',
          description:
              'Liquid AI LFM3 Omni 2B hybrid multimodal model (text, vision, audio) for fast on-device LiteRT-LM inference.',
          requiredRamMb: 3800,
        ),
        ModelMetadata(
          id: 'gemma-2b-mini',
          name: 'Gemma 2B Mini',
          version: '2.2.0',
          fileName: 'gemma-2b-it-cpu.litertlm',
          downloadUrl:
              'https://huggingface.co/google/gemma-2b-it-litert/resolve/main/gemma-2b-it.litertlm',
          sizeBytes: 1395864371, // ~1.3 GB
          quantization: 'Int4 Q4_0',
          description:
              'Lightweight edge model designed for low-power and battery-saving modes.',
          requiredRamMb: 2000,
        ),
      ],
    );

    Future.microtask(_initializeOnStartup);

    return initialState;
  }

  AIRuntimeService get _runtime => ref.read(aiRuntimeServiceProvider);
  ModelStorageManager get _storage => ref.read(modelStorageManagerProvider);
  BackgroundDownloadService get _downloadService =>
      ref.read(backgroundDownloadServiceProvider);
  ModelSettingsRepository get _settingsRepo =>
      ref.read(modelSettingsRepositoryProvider);

  Future<void> _initializeOnStartup() async {
    if (!ref.mounted) return;
    final settings = await _settingsRepo.loadSettings();
    if (!ref.mounted) return;
    state = state.copyWith(autoLoadOnStartup: settings.autoLoadOnStartup);

    await checkLocalModelFiles();
    if (!ref.mounted) return;
    await _initDownloadListener();
    if (!ref.mounted) return;

    if (state.autoLoadOnStartup &&
        !state.isAnyModelLoaded &&
        !state.isLoading &&
        state.selectedModel.isDownloaded) {
      await ensureModelLoadedForConversation();
    }
  }

  Future<void> setAutoLoadOnStartup(bool enabled) async {
    state = state.copyWith(autoLoadOnStartup: enabled);
    await _settingsRepo.saveSettings(
      ModelSettings(autoLoadOnStartup: enabled),
    );
  }

  Future<void> _initDownloadListener() async {
    // 1. Fetch current persisted state on startup
    final currentStatus = await _downloadService.getDownloadStatus();
    if (!ref.mounted) return;
    state = state.copyWith(downloadState: currentStatus);

    // 2. Subscribe to live stream from native Android service
    _downloadSub?.cancel();
    _downloadSub = _downloadService.downloadStateStream.listen((dlState) {
      if (!ref.mounted) return;
      final wasDownloading = state.downloadState.isActive;
      state = state.copyWith(
        downloadState: dlState,
        statusMessage: dlState.status == DownloadStatus.downloading
            ? 'Background downloading ${dlState.modelId}: ${dlState.formattedProgressPercentage}'
            : dlState.status == DownloadStatus.paused
            ? 'Download paused.'
            : dlState.status == DownloadStatus.waitingForNetwork
            ? 'Waiting for Wi-Fi connection...'
            : dlState.status == DownloadStatus.completed
            ? 'Model download completed and validated.'
            : dlState.status == DownloadStatus.failed
            ? 'Download failed: ${dlState.lastError ?? "Network error"}'
            : state.statusMessage,
      );

      // If download just finished, refresh file existence
      if (dlState.status == DownloadStatus.completed ||
          (wasDownloading && !dlState.isActive)) {
        checkLocalModelFiles();
      }
    });
  }

  Future<void> checkLocalModelFiles() async {
    try {
      final storageInfo = await _storage.getStorageBreakdown();
      final dirPath = await _storage.getModelsDirectory();

      final updated = await Future.wait(
        state.models.map((model) async {
          final exists = await _storage.modelFileExists(model.fileName);
          final localPath = exists ? '$dirPath/${model.fileName}' : null;
          return model.copyWith(
            isDownloaded: exists,
            localPath: localPath,
            isLoaded: exists && _runtime.isModelLoaded,
          );
        }),
      );

      state = state.copyWith(
        models: updated,
        availableStorageBytes:
            (storageInfo['availableBytes'] as num?)?.toInt() ?? 0,
        totalStorageBytes: (storageInfo['totalBytes'] as num?)?.toInt() ?? 0,
        modelsStorageBytes:
            (storageInfo['modelsDirBytes'] as num?)?.toInt() ?? 0,
        modelsDirPath: dirPath,
        statusMessage: _runtime.isModelLoaded
            ? 'Model loaded in memory and ready for inference.'
            : state.statusMessage,
      );
    } catch (e) {
      AppLogger.e(
        'Error checking local model files: $e',
        tag: 'ModelManagerNotifier',
      );
    }
  }

  void selectModel(String id) {
    state = state.copyWith(selectedModelId: id);
  }

  Future<bool> loadModel(String modelId, {String backend = 'CPU'}) async {
    if (_inFlightLoad != null) {
      if (_inFlightLoadModelId == modelId) {
        return _inFlightLoad!;
      }
      await _inFlightLoad;
      if (!ref.mounted) return false;
    }

    final alreadyLoaded =
        state.models.any((m) => m.id == modelId && m.isLoaded) &&
        _runtime.isModelLoaded;
    if (alreadyLoaded) {
      return true;
    }

    final loadFuture = _performLoadModel(modelId, backend: backend);
    _inFlightLoad = loadFuture;
    _inFlightLoadModelId = modelId;
    try {
      return await loadFuture;
    } finally {
      if (identical(_inFlightLoad, loadFuture)) {
        _inFlightLoad = null;
        _inFlightLoadModelId = null;
      }
    }
  }

  Future<bool> _performLoadModel(
    String modelId, {
    String backend = 'CPU',
  }) async {
    final model = state.models.firstWhere((m) => m.id == modelId);
    final filePath =
        model.localPath ?? '${state.modelsDirPath}/${model.fileName}';

    final validation = await _runtime.validateModel(filePath);
    if (!ref.mounted) return false;
    if (validation['isValid'] != true) {
      state = state.copyWith(
        lastLoadFailed: true,
        statusMessage:
            'Model file not found or invalid: ${validation['error']}',
      );
      return false;
    }

    state = state.copyWith(
      isLoading: true,
      clearPolicyUnloadReason: true,
      lastLoadFailed: false,
      statusMessage:
          'Loading ${model.name} into device RAM ($backend backend)...',
    );

    final success = await _runtime.initializeModel(
      modelPath: filePath,
      backend: backend,
    );
    if (!ref.mounted) return success;

    final updated = state.models.map((m) {
      return m.copyWith(isLoaded: m.id == modelId && success);
    }).toList();

    final statusMsg = success
        ? (_runtime.isVisionReady
              ? '${model.name} loaded with multimodal Vision ready.'
              : '${model.name} loaded (Text ready; Vision: ${_runtime.visionState}).')
        : 'Unable to load ${model.name}. Check available RAM and tap to retry.';

    state = state.copyWith(
      models: updated,
      isLoading: false,
      lastLoadFailed: !success,
      clearPolicyUnloadReason: success,
      statusMessage: statusMsg,
    );

    return success;
  }

  Future<bool> unloadModel() async {
    state = state.copyWith(
      isLoading: true,
      statusMessage: 'Unloading model from RAM...',
    );
    final success = await _runtime.unloadModel();
    if (!success) {
      state = state.copyWith(
        isLoading: false,
        statusMessage: 'Model unload failed. Refresh storage to check its status.',
      );
      return false;
    }

    final updated = state.models
        .map((m) => m.copyWith(isLoaded: false))
        .toList();
    state = state.copyWith(
      models: updated,
      isLoading: false,
      statusMessage: 'Model unloaded. Native RAM freed.',
    );
    return success;
  }

  /// Reconciles Model Manager UI state with real native engine status on resume.
  Future<void> syncLoadedStateFromRuntime() async {
    final status = await _runtime.getStatus();
    final isLoaded = (status['isLoaded'] as bool?) ?? _runtime.isModelLoaded;
    final policyReason = status['lastPolicyUnloadReason'] as String?;
    if (!isLoaded &&
        (state.models.any((m) => m.isLoaded) ||
            (policyReason != null && policyReason.isNotEmpty))) {
      final updated = state.models
          .map((m) => m.copyWith(isLoaded: false))
          .toList();
      state = state.copyWith(
        models: updated,
        lastPolicyUnloadReason: policyReason,
        statusMessage: (policyReason != null && policyReason.isNotEmpty)
            ? 'Gemma was temporarily unloaded to save resources.'
            : 'Model unloaded. Native RAM freed.',
      );
    } else if (isLoaded) {
      final updated = state.models
          .map((m) => m.copyWith(isLoaded: m.id == state.selectedModelId))
          .toList();
      state = state.copyWith(
        models: updated,
        clearPolicyUnloadReason: true,
        lastLoadFailed: false,
      );
    }
  }

  /// Reconciles runtime state on app resume and automatically reloads Gemma
  /// when auto-load is enabled, the model is installed, and P3 policy permits.
  Future<void> handleAppResumed() async {
    await syncLoadedStateFromRuntime();
    if (!ref.mounted) return;
    if (state.autoLoadOnStartup &&
        !state.isAnyModelLoaded &&
        !state.isLoading &&
        !state.lastLoadFailed &&
        state.selectedModel.isDownloaded) {
      await ensureModelLoadedForConversation();
    }
  }

  /// Safely loads an already-installed model on startup, resume, or conversation
  /// entry only when not already loading/loaded and device resources are safe.
  Future<bool> ensureModelLoadedForConversation({
    bool allowRetryAfterFailure = false,
  }) async {
    if (_inFlightLoad != null) {
      return _inFlightLoad!;
    }
    if (state.isLoading || state.isAnyModelLoaded) {
      return state.isAnyModelLoaded;
    }
    if (state.lastLoadFailed && !allowRetryAfterFailure) {
      return false;
    }
    final selected = state.selectedModel;
    if (!selected.isDownloaded) {
      return false;
    }
    final status = await _runtime.getStatus();
    if (!ref.mounted) return false;
    if ((status['isLoaded'] as bool?) == true || _runtime.isModelLoaded) {
      final updated = state.models
          .map((m) => m.copyWith(isLoaded: m.id == selected.id))
          .toList();
      state = state.copyWith(
        models: updated,
        clearPolicyUnloadReason: true,
        lastLoadFailed: false,
      );
      return true;
    }
    final policyState = status['policyState'] as String?;
    if (policyState == 'RESOURCE_CONSTRAINED') {
      final reason =
          (status['lastPolicyUnloadReason'] as String?) ??
          'resource_constrained';
      state = state.copyWith(
        lastPolicyUnloadReason: reason,
        statusMessage:
            'Auto-load paused due to memory or thermal limits. Tap to retry.',
      );
      return false;
    }
    if (_runtime is GemmaEngine) {
      final profile = await (_runtime as GemmaEngine).getResourceProfile();
      if (!ref.mounted) return false;
      final thermalCode = (profile['thermalStatusCode'] as num?)?.toInt() ?? 0;
      if (profile['policyState'] == 'RESOURCE_CONSTRAINED' ||
          profile['isBatterySaverEnabled'] == true ||
          thermalCode >= 3) {
        state = state.copyWith(
          lastPolicyUnloadReason:
              (profile['policyReason'] as String?) ?? 'resource_constrained',
          statusMessage:
              'Auto-load paused due to memory, battery, or thermal limits. Tap to retry.',
        );
        return false;
      }
    }
    return loadModel(selected.id);
  }

  Future<void> deleteModel(String modelId) async {
    final model = state.models.firstWhere((m) => m.id == modelId);
    if (model.isLoaded && !await unloadModel()) return;

    await _storage.deleteModelFile(model.fileName);
    await checkLocalModelFiles();
  }

  Future<void> importModelFile(String sourceFilePath) async {
    state = state.copyWith(
      isLoading: true,
      statusMessage: 'Validating and importing model file...',
    );
    try {
      final source = File(sourceFilePath);
      if (!source.existsSync()) {
        state = state.copyWith(
          isLoading: false,
          statusMessage: 'Source file does not exist.',
        );
        return;
      }

      final fileName = source.uri.pathSegments.last;
      final targetPath = '${state.modelsDirPath}/$fileName';
      await source.copy(targetPath);

      await checkLocalModelFiles();
      state = state.copyWith(
        isLoading: false,
        statusMessage: 'Model imported successfully: $fileName',
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        statusMessage: 'Import failed: $e',
      );
    }
  }

  Future<void> startDownload(String modelId) async {
    if (state.downloadState.isActive) {
      AppLogger.w(
        'Download already active; skipping duplicate request.',
        tag: 'ModelManagerNotifier',
      );
      return;
    }

    final model = state.models.firstWhere((m) => m.id == modelId);
    final targetPath = '${state.modelsDirPath}/${model.fileName}';

    state = state.copyWith(
      statusMessage: 'Starting background download for ${model.name}...',
    );

    final ok = await _downloadService.startDownload(
      modelId: model.id,
      downloadUrl: model.downloadUrl,
      destinationFile: targetPath,
      wifiOnly: state.downloadState.wifiOnly,
    );
    if (ok && ref.mounted) {
      final updated = await _downloadService.getDownloadStatus();
      if (ref.mounted) state = state.copyWith(downloadState: updated);
    }
  }

  Future<void> pauseDownload() async {
    await _downloadService.pauseDownload();
    if (ref.mounted) {
      final updated = await _downloadService.getDownloadStatus();
      if (ref.mounted) state = state.copyWith(downloadState: updated);
    }
  }

  Future<void> resumeDownload() async {
    await _downloadService.resumeDownload();
    if (ref.mounted) {
      final updated = await _downloadService.getDownloadStatus();
      if (ref.mounted) state = state.copyWith(downloadState: updated);
    }
  }

  Future<void> cancelDownload() async {
    await _downloadService.cancelDownload();
    if (ref.mounted) {
      final updated = await _downloadService.getDownloadStatus();
      if (ref.mounted) state = state.copyWith(downloadState: updated);
    }
  }

  Future<void> setWifiOnly(bool wifiOnly) async {
    await _downloadService.setWifiOnly(wifiOnly);
    state = state.copyWith(
      downloadState: state.downloadState.copyWith(wifiOnly: wifiOnly),
    );
  }
}
