/// Unified Riverpod controller for offline STT/TTS pack downloads,
/// integrity verification, active-inference deletion protection, and
/// single-flight voice previews.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'stt_model_manager.dart';
import 'stt_service.dart';
import 'tts_model_manager.dart';
import 'tts_service.dart';
import 'voice_state_manager.dart';

enum SpeechPackKind { stt, tts }

@immutable
class SpeechPackItemState {
  final String id;
  final String name;
  final String languageDisplayName;
  final SpeechPackKind kind;
  final int downloadSizeBytes;
  final int installedSizeBytes;
  final String license;
  final bool isApprovedForPublicRelease;
  final String? releaseGateNote;
  final bool isBuiltInOffline;
  final bool isInstalled;
  final bool isDownloading;
  final bool isVerifying;
  final double progress;
  final String? statusMessage;
  final String? errorMessage;
  final bool? integrityVerified;

  const SpeechPackItemState({
    required this.id,
    required this.name,
    required this.languageDisplayName,
    required this.kind,
    required this.downloadSizeBytes,
    this.installedSizeBytes = 0,
    required this.license,
    required this.isApprovedForPublicRelease,
    this.releaseGateNote,
    this.isBuiltInOffline = false,
    this.isInstalled = false,
    this.isDownloading = false,
    this.isVerifying = false,
    this.progress = 0.0,
    this.statusMessage,
    this.errorMessage,
    this.integrityVerified,
  });

  SpeechPackItemState copyWith({
    int? installedSizeBytes,
    bool? isInstalled,
    bool? isDownloading,
    bool? isVerifying,
    double? progress,
    String? statusMessage,
    bool clearStatus = false,
    String? errorMessage,
    bool clearError = false,
    bool? integrityVerified,
  }) {
    return SpeechPackItemState(
      id: id,
      name: name,
      languageDisplayName: languageDisplayName,
      kind: kind,
      downloadSizeBytes: downloadSizeBytes,
      installedSizeBytes: installedSizeBytes ?? this.installedSizeBytes,
      license: license,
      isApprovedForPublicRelease: isApprovedForPublicRelease,
      releaseGateNote: releaseGateNote,
      isBuiltInOffline: isBuiltInOffline,
      isInstalled: isInstalled ?? this.isInstalled,
      isDownloading: isDownloading ?? this.isDownloading,
      isVerifying: isVerifying ?? this.isVerifying,
      progress: progress ?? this.progress,
      statusMessage: clearStatus ? null : (statusMessage ?? this.statusMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      integrityVerified: integrityVerified ?? this.integrityVerified,
    );
  }
}

@immutable
class VoicePackManagerState {
  final Map<String, SpeechPackItemState> packs;
  final bool isLoading;
  final String? previewingKey;
  final bool isPreviewLoading;
  final bool isPreviewPlaying;
  final String? previewError;

  const VoicePackManagerState({
    this.packs = const {},
    this.isLoading = false,
    this.previewingKey,
    this.isPreviewLoading = false,
    this.isPreviewPlaying = false,
    this.previewError,
  });

  List<SpeechPackItemState> get sttPacks =>
      packs.values.where((p) => p.kind == SpeechPackKind.stt).toList();

  List<SpeechPackItemState> get ttsPacks =>
      packs.values.where((p) => p.kind == SpeechPackKind.tts).toList();

  VoicePackManagerState copyWith({
    Map<String, SpeechPackItemState>? packs,
    bool? isLoading,
    String? previewingKey,
    bool clearPreviewKey = false,
    bool? isPreviewLoading,
    bool? isPreviewPlaying,
    String? previewError,
    bool clearPreviewError = false,
  }) {
    return VoicePackManagerState(
      packs: packs ?? this.packs,
      isLoading: isLoading ?? this.isLoading,
      previewingKey: clearPreviewKey
          ? null
          : (previewingKey ?? this.previewingKey),
      isPreviewLoading: isPreviewLoading ?? this.isPreviewLoading,
      isPreviewPlaying: isPreviewPlaying ?? this.isPreviewPlaying,
      previewError: clearPreviewError
          ? null
          : (previewError ?? this.previewError),
    );
  }
}

class VoicePackManagerController extends Notifier<VoicePackManagerState> {
  final Map<String, bool> _cancelledDownloads = {};
  int _previewEpoch = 0;

  SttModelManager get _sttMgr => ref.read(sttModelManagerProvider);
  TtsModelManager get _ttsMgr => ref.read(ttsModelManagerProvider);
  SttService get _sttService => ref.read(sttServiceProvider);
  TtsService get _ttsService => ref.read(ttsServiceProvider);

  @override
  VoicePackManagerState build() {
    Future.microtask(refreshAll);
    return const VoicePackManagerState(isLoading: true);
  }

  Future<void> refreshAll() async {
    final next = <String, SpeechPackItemState>{};

    for (final stt in [
      SttModelCatalog.whisperSmallQ5,
      SttModelCatalog.whisperBaseQ5,
    ]) {
      final installed = await _sttMgr.isModelDownloaded(stt.id);
      final bytes = installed ? await _dirSize(await _sttMgr.getModelDirectory(stt.id)) : 0;
      final existing = state.packs[stt.id];
      next[stt.id] = SpeechPackItemState(
        id: stt.id,
        name: stt.name,
        languageDisplayName: 'Multilingual (EN/TA/HI)',
        kind: SpeechPackKind.stt,
        downloadSizeBytes: stt.totalSizeBytes,
        installedSizeBytes: bytes,
        license: stt.license,
        isApprovedForPublicRelease: true,
        isInstalled: installed,
        isDownloading: existing?.isDownloading ?? false,
        progress: existing?.progress ?? (installed ? 1.0 : 0.0),
        statusMessage: existing?.statusMessage,
        errorMessage: existing?.errorMessage,
        integrityVerified: installed ? (existing?.integrityVerified ?? true) : null,
      );
    }

    // Only list public catalog (never indicTinyEnglishPrivate).
    for (final tts in TtsVoiceCatalog.allVoices) {
      if (tts.id == TtsVoiceCatalog.tamilNative.id) continue;
      final isBuiltIn = tts.providerType == TtsProviderType.androidNative;
      final installed = await _ttsMgr.isVoiceDownloaded(tts.id);
      final bytes = (!isBuiltIn && installed)
          ? await _dirSize(await _ttsMgr.getVoiceDirectory(tts.id))
          : 0;
      final existing = state.packs[tts.id];
      next[tts.id] = SpeechPackItemState(
        id: tts.id,
        name: tts.name,
        languageDisplayName: tts.languageDisplayName,
        kind: SpeechPackKind.tts,
        downloadSizeBytes: tts.totalSizeBytes,
        installedSizeBytes: bytes,
        license: tts.license,
        isApprovedForPublicRelease: tts.isApprovedForPublicRelease,
        releaseGateNote: tts.releaseGateNote,
        isBuiltInOffline: isBuiltIn,
        isInstalled: installed,
        isDownloading: existing?.isDownloading ?? false,
        progress: existing?.progress ?? (installed ? 1.0 : 0.0),
        statusMessage: existing?.statusMessage,
        errorMessage: existing?.errorMessage,
        integrityVerified: installed ? (existing?.integrityVerified ?? true) : null,
      );
    }

    state = state.copyWith(packs: next, isLoading: false);
  }

  Future<bool> downloadPack(
    String packId, {
    required bool userConsented,
  }) async {
    if (!userConsented) return false;
    final current = state.packs[packId];
    if (current == null || current.isBuiltInOffline) return false;
    if (current.isDownloading) return false;

    _cancelledDownloads[packId] = false;
    _updatePack(
      packId,
      current.copyWith(
        isDownloading: true,
        progress: 0.0,
        statusMessage: 'Preparing download...',
        clearError: true,
      ),
    );

    bool ok = false;
    if (current.kind == SpeechPackKind.stt) {
      ok = await _sttMgr.downloadModel(
        packId,
        onProgress: (p, status) {
          final item = state.packs[packId];
          if (item != null && !(_cancelledDownloads[packId] ?? false)) {
            _updatePack(
              packId,
              item.copyWith(progress: p, statusMessage: status),
            );
          }
        },
        isCancelled: () => _cancelledDownloads[packId] ?? false,
      );
    } else {
      ok = await _ttsMgr.downloadVoicePack(
        packId,
        userConsented: true,
        onProgress: (p, status) {
          final item = state.packs[packId];
          if (item != null && !(_cancelledDownloads[packId] ?? false)) {
            _updatePack(
              packId,
              item.copyWith(progress: p, statusMessage: status),
            );
          }
        },
        isCancelled: () => _cancelledDownloads[packId] ?? false,
      );
    }

    final wasCancelled = _cancelledDownloads[packId] ?? false;
    final updated = state.packs[packId];
    if (updated != null) {
      _updatePack(
        packId,
        updated.copyWith(
          isDownloading: false,
          isInstalled: ok,
          progress: ok ? 1.0 : 0.0,
          integrityVerified: ok ? true : false,
          statusMessage: ok
              ? 'Installed & verified'
              : wasCancelled
              ? 'Download cancelled'
              : 'Download failed',
          errorMessage: ok || wasCancelled
              ? null
              : 'Download or checksum verification failed. Tap Retry.',
          clearError: ok || wasCancelled,
        ),
      );
    }
    await refreshAll();
    return ok;
  }

  void cancelDownload(String packId) {
    _cancelledDownloads[packId] = true;
    final item = state.packs[packId];
    if (item != null) {
      _updatePack(
        packId,
        item.copyWith(
          isDownloading: false,
          progress: 0.0,
          statusMessage: 'Cancelling...',
        ),
      );
    }
  }

  Future<bool> verifyPack(String packId) async {
    final item = state.packs[packId];
    if (item == null) return false;
    _updatePack(
      packId,
      item.copyWith(isVerifying: true, statusMessage: 'Verifying integrity...'),
    );

    final ok = item.kind == SpeechPackKind.stt
        ? await _sttMgr.isModelDownloaded(packId)
        : await _ttsMgr.verifyVoiceIntegrity(packId);

    final latest = state.packs[packId];
    if (latest != null) {
      _updatePack(
        packId,
        latest.copyWith(
          isVerifying: false,
          isInstalled: ok,
          integrityVerified: ok,
          statusMessage: ok ? 'Checksum & files verified' : 'Verification failed',
          errorMessage: ok ? null : 'Integrity check failed. Re-download pack.',
          clearError: ok,
        ),
      );
    }
    return ok;
  }

  Future<bool> deletePack(String packId) async {
    final item = state.packs[packId];
    if (item == null || item.isBuiltInOffline) return false;

    final isActive = _isPackInActiveInference(item);
    if (isActive) {
      _updatePack(
        packId,
        item.copyWith(
          errorMessage: 'Cannot remove while pack is actively in use.',
        ),
      );
      return false;
    }

    if (item.kind == SpeechPackKind.stt) {
      await _sttMgr.deleteModel(packId);
    } else {
      final deleted = await _ttsMgr.deleteVoice(
        packId,
        isActiveSynthesis: _ttsService.isSpeaking,
      );
      if (!deleted) {
        _updatePack(
          packId,
          item.copyWith(
            errorMessage: 'Cannot remove while voice synthesis is active.',
          ),
        );
        return false;
      }
    }

    await refreshAll();
    return true;
  }

  bool _isPackInActiveInference(SpeechPackItemState item) {
    final compVoice = ref.read(companionVoiceProvider);
    final aiVoice = ref.read(aiChatVoiceProvider);
    if (item.kind == SpeechPackKind.stt) {
      final sttBusy =
          compVoice.isRecording ||
          compVoice.isTranscribing ||
          aiVoice.isRecording ||
          aiVoice.isTranscribing;
      return sttBusy && _sttService.activeModelId == item.id;
    }
    return _ttsService.isSpeaking ||
        compVoice.isTtsSpeaking ||
        aiVoice.isTtsSpeaking;
  }

  /// Plays a real offline synthesized preview without creating any Gemma chat.
  Future<void> previewVoice({
    required String previewKey,
    required TtsVoiceInfo voice,
    String? speakerOverride,
    double speed = 1.0,
  }) async {
    final epoch = ++_previewEpoch;
    await _ttsService.stop();
    if (epoch != _previewEpoch) return;

    state = state.copyWith(
      previewingKey: previewKey,
      isPreviewLoading: true,
      isPreviewPlaying: false,
      clearPreviewError: true,
    );

    try {
      state = state.copyWith(isPreviewLoading: false, isPreviewPlaying: true);
      await _ttsService.previewVoice(
        voice,
        speakerOverride: speakerOverride,
        speed: speed,
      );
      if (epoch == _previewEpoch) {
        state = state.copyWith(
          clearPreviewKey: true,
          isPreviewLoading: false,
          isPreviewPlaying: false,
        );
      }
    } catch (e) {
      if (epoch == _previewEpoch) {
        state = state.copyWith(
          clearPreviewKey: true,
          isPreviewLoading: false,
          isPreviewPlaying: false,
          previewError: 'Preview failed: $e',
        );
      }
    }
  }

  Future<void> stopPreview() async {
    _previewEpoch++;
    await _ttsService.stop();
    state = state.copyWith(
      clearPreviewKey: true,
      isPreviewLoading: false,
      isPreviewPlaying: false,
    );
  }

  void _updatePack(String id, SpeechPackItemState nextItem) {
    final map = Map<String, SpeechPackItemState>.from(state.packs);
    map[id] = nextItem;
    state = state.copyWith(packs: map);
  }

  Future<int> _dirSize(Directory dir) async {
    if (!dir.existsSync()) return 0;
    var sum = 0;
    try {
      await for (final ent in dir.list(recursive: true, followLinks: false)) {
        if (ent is File) {
          sum += await ent.length();
        }
      }
    } catch (_) {}
    return sum;
  }
}

final voicePackManagerProvider =
    NotifierProvider<VoicePackManagerController, VoicePackManagerState>(() {
      return VoicePackManagerController();
    });
