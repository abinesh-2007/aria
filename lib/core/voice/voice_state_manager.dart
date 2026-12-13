import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/robot/application/voice_link_audio_router.dart';
import '../ai/expressive_speech_metadata.dart';
import 'audio_permission_service.dart';
import 'audio_playback_service.dart';
import 'audio_recording_service.dart';
import 'stt_interface.dart';
import 'stt_service.dart';
import 'tts_interface.dart';
import 'tts_service.dart';
import 'voice_state_models.dart';

/// State notifier managing the voice capture, audio playback, STT transcription,
/// and permission lifecycle.
///
/// Kept strictly isolated per mode (Companion vs AI Chat) to prevent cross-talk.
class VoiceStateManager extends Notifier<VoiceState> {
  late AudioPermissionService _permissionService;
  late AudioRecordingService _recordingService;
  late AudioPlaybackService _playbackService;
  late SttService _sttService;
  late TtsService _ttsService;
  VoiceLinkAudioRouter? _voiceLinkRouter;
  ActiveAudioRoute _activeInputRoute = ActiveAudioRoute.phone;
  Timer? _robotMicMaxTimer;
  final String modeName;

  StreamSubscription<AudioProgressEvent>? _progressSub;
  StreamSubscription<AudioRecordingResult>? _autoCompletedSub;
  StreamSubscription<String>? _recErrorSub;
  StreamSubscription<AudioPlaybackStatus>? _playbackSub;
  StreamSubscription<String>? _playErrorSub;
  StreamSubscription<bool>? _ttsSpeakingSub;
  int _speechEpoch = 0;

  VoiceStateManager(this.modeName);

  @override
  VoiceState build() {
    _permissionService = ref.watch(audioPermissionServiceProvider);
    _recordingService = ref.watch(audioRecordingServiceProvider);
    _playbackService = ref.watch(audioPlaybackServiceProvider);
    _sttService = ref.watch(sttServiceProvider);
    _ttsService = ref.watch(ttsServiceProvider);

    _initSubscriptions();
    ref.onDispose(() {
      _robotMicMaxTimer?.cancel();
      _cleanupSubscriptions();
    });

    final isCompanion = modeName.toLowerCase().contains('companion');
    final configProvider = isCompanion
        ? companionVoiceConfigProvider
        : aiChatVoiceConfigProvider;
    final initialVoiceConfig = ref.read(configProvider);

    // Keep VoiceState synchronized when persisted voice config loads or changes
    ref.listen<TtsVoiceConfig>(configProvider, (_, next) {
      state = state.copyWith(ttsVoiceConfig: next);
    });

    return VoiceState(ttsVoiceConfig: initialVoiceConfig);
  }

  void _initSubscriptions() {
    _cleanupSubscriptions();

    _progressSub = _recordingService.progressStream.listen((event) {
      if (state.isRecording) {
        state = state.copyWith(
          recordingDurationMs: event.durationMs,
          recordingAmplitude: event.amplitude,
        );
      }
    });

    _autoCompletedSub = _recordingService.autoCompletedStream.listen((result) {
      // Auto-stopped on max duration (e.g. 60s) -> automatically transcribe
      _processRecordedFile(result);
    });

    _recErrorSub = _recordingService.errorStream.listen((error) {
      state = state.copyWith(
        recordingStatus: VoiceRecordingStatus.error,
        errorMessage: error,
      );
    });

    _playbackSub = _playbackService.statusStream.listen((status) {
      state = state.copyWith(
        playbackStatus: status,
        isSpeaking: status == AudioPlaybackStatus.playing,
      );
    });

    _playErrorSub = _playbackService.errorStream.listen((error) {
      state = state.copyWith(
        playbackStatus: AudioPlaybackStatus.error,
        errorMessage: error,
        isSpeaking: false,
      );
    });

    _ttsSpeakingSub = _ttsService.speakingStream.listen((speaking) {
      state = state.copyWith(
        isTtsSpeaking: speaking,
        clearCurrentSpokenText: !speaking,
        clearCurrentSpokenMessageId: !speaking,
      );
    });
  }

  void _cleanupSubscriptions() {
    _progressSub?.cancel();
    _autoCompletedSub?.cancel();
    _recErrorSub?.cancel();
    _playbackSub?.cancel();
    _playErrorSub?.cancel();
    _ttsSpeakingSub?.cancel();
  }

  /// Sets the desired target language for speech transcription.
  void setTargetLanguage(SttLanguage language) {
    state = state.copyWith(selectedLanguage: language);
    _sttService.setLanguage(language);
  }

  /// Initiates microphone capture after validating permissions or VoiceLink robot mic.
  Future<bool> startVoiceRecording({int maxDurationSeconds = 60}) async {
    _voiceLinkRouter ??= ref.read(voiceLinkAudioRouterProvider);
    final route = _voiceLinkRouter?.resolveInputRoute() ??
        const AudioRouteResolution(route: ActiveAudioRoute.phone);
    if (!route.isValid) {
      state = state.copyWith(
        recordingStatus: VoiceRecordingStatus.error,
        errorMessage: route.failureReason,
      );
      return false;
    }

    if (route.route == ActiveAudioRoute.robot && _voiceLinkRouter != null) {
      if (_ttsService.isSpeaking) {
        await _ttsService.stop();
        state = state.copyWith(
          isTtsSpeaking: false,
          clearCurrentSpokenText: true,
        );
      }
      _activeInputRoute = ActiveAudioRoute.robot;
      _voiceLinkRouter!.onRobotMicProgress = (durationMs, rms, _) {
        if (state.isRecording && _activeInputRoute == ActiveAudioRoute.robot) {
          state = state.copyWith(
            recordingDurationMs: durationMs,
            recordingAmplitude: (rms * 3.5).clamp(0.0, 1.0),
          );
        }
      };
      state = state.copyWith(
        recordingStatus: VoiceRecordingStatus.recording,
        recordingDurationMs: 0,
        recordingAmplitude: 0.0,
        isTtsSpeaking: false,
        clearCurrentSpokenText: true,
        clearError: true,
        clearPendingTranscript: true,
        clearDetectedLanguage: true,
      );
      final started = await _voiceLinkRouter!.startRobotMic();
      if (!started) {
        _activeInputRoute = ActiveAudioRoute.phone;
        state = state.copyWith(
          recordingStatus: VoiceRecordingStatus.error,
          errorMessage: 'Failed to start robot microphone stream.',
        );
        return false;
      }
      _robotMicMaxTimer?.cancel();
      _robotMicMaxTimer = Timer(Duration(seconds: maxDurationSeconds), () {
        if (state.isRecording && _activeInputRoute == ActiveAudioRoute.robot) {
          unawaited(stopVoiceRecording());
        }
      });
      return true;
    }

    _activeInputRoute = ActiveAudioRoute.phone;
    // 1. Check or request microphone permission
    state = state.copyWith(
      recordingStatus: VoiceRecordingStatus.requestingPermission,
      clearError: true,
      clearPendingTranscript: true,
      clearDetectedLanguage: true,
    );

    AudioPermissionStatus perm = await _permissionService.checkPermission();
    if (perm != AudioPermissionStatus.granted) {
      perm = await _permissionService.requestPermission();
    }

    if (perm == AudioPermissionStatus.permanentlyDenied) {
      state = state.copyWith(
        recordingStatus: VoiceRecordingStatus.permissionPermanentlyDenied,
        errorMessage:
            'Microphone permission is permanently denied. Please enable it in Android app settings.',
      );
      return false;
    } else if (perm != AudioPermissionStatus.granted) {
      state = state.copyWith(
        recordingStatus: VoiceRecordingStatus.permissionDenied,
        errorMessage: 'Microphone permission denied.',
      );
      return false;
    }

    // 2. Stop any active audio playback or TTS to prevent acoustic feedback
    if (_ttsService.isSpeaking) {
      await _ttsService.stop();
      state = state.copyWith(
        isTtsSpeaking: false,
        clearCurrentSpokenText: true,
      );
    }
    if (state.isPlaying) {
      await _playbackService.stop();
    }

    // 3. Start native AudioRecord capture
    try {
      state = state.copyWith(
        recordingStatus: VoiceRecordingStatus.recording,
        recordingDurationMs: 0,
        recordingAmplitude: 0.0,
        isTtsSpeaking: false,
        clearCurrentSpokenText: true,
      );
      await _recordingService.startRecording(
        maxDurationSeconds: maxDurationSeconds,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        recordingStatus: VoiceRecordingStatus.error,
        errorMessage: 'Failed to start recording: $e',
      );
      return false;
    }
  }

  /// Stops voice recording, and automatically runs offline STT transcription.
  Future<AudioRecordingResult?> stopVoiceRecording() async {
    if (!state.isRecording) return state.lastRecordingResult;

    _robotMicMaxTimer?.cancel();
    _robotMicMaxTimer = null;
    state = state.copyWith(recordingStatus: VoiceRecordingStatus.stopping);
    try {
      final result = _activeInputRoute == ActiveAudioRoute.robot
          ? await _voiceLinkRouter?.stopRobotMic()
          : await _recordingService.stopRecording();
      _activeInputRoute = ActiveAudioRoute.phone;
      if (result != null) {
        await _processRecordedFile(result);
      } else {
        state = state.copyWith(recordingStatus: VoiceRecordingStatus.idle);
      }
      return result;
    } catch (e) {
      state = state.copyWith(
        recordingStatus: VoiceRecordingStatus.error,
        errorMessage: 'Failed to stop recording: $e',
      );
      return null;
    }
  }

  /// Internal handler: transcribes the audio file and updates state for user review.
  Future<void> _processRecordedFile(AudioRecordingResult result) async {
    state = state.copyWith(
      recordingStatus: VoiceRecordingStatus.transcribing,
      lastRecordingResult: result,
      clearError: true,
    );

    try {
      final transcription = await _sttService.transcribeAudioFile(
        result.filePath,
        language: state.selectedLanguage,
      );

      if (transcription.isSuccess && transcription.text.trim().isNotEmpty) {
        state = state.copyWith(
          recordingStatus: VoiceRecordingStatus.previewingTranscript,
          pendingTranscript: transcription.text.trim(),
          detectedLanguage: transcription.detectedLanguage,
        );
      } else if (transcription.isSuccess) {
        state = state.copyWith(
          recordingStatus: VoiceRecordingStatus.idle,
          errorMessage:
              transcription.errorMessage ?? 'No speech detected in audio.',
        );
      } else {
        state = state.copyWith(
          recordingStatus: VoiceRecordingStatus.error,
          errorMessage:
              transcription.errorMessage ??
              'Offline speech transcription failed.',
        );
      }
    } catch (e) {
      state = state.copyWith(
        recordingStatus: VoiceRecordingStatus.error,
        errorMessage: 'Transcription error: $e',
      );
    }
  }

  /// Updates the pending transcript text while the user edits it.
  void updatePendingTranscript(String newText) {
    state = state.copyWith(pendingTranscript: newText);
  }

  /// Sends the approved transcribed text into the conversation and cleans up the temporary audio file.
  Future<void> sendApprovedTranscript({
    required Future<void> Function(String text) onSendMessage,
  }) async {
    final text = state.pendingTranscript?.trim() ?? '';
    _deleteCurrentRecordingFile();

    state = state.copyWith(
      recordingStatus: VoiceRecordingStatus.idle,
      clearPendingTranscript: true,
      clearDetectedLanguage: true,
      clearRecordingResult: true,
      clearError: true,
    );

    if (text.isNotEmpty) {
      await onSendMessage(text);
    }
  }

  /// Discards the pending transcript and deletes the temporary audio file.
  void discardPendingTranscript() {
    _deleteCurrentRecordingFile();
    state = state.copyWith(
      recordingStatus: VoiceRecordingStatus.idle,
      clearPendingTranscript: true,
      clearDetectedLanguage: true,
      clearRecordingResult: true,
      clearError: true,
    );
  }

  /// Discards current transcript and immediately restarts voice recording.
  Future<void> retryVoiceRecording() async {
    discardPendingTranscript();
    await startVoiceRecording();
  }

  /// Cancels recording or in-progress transcription and deletes the temporary file.
  Future<void> cancelVoiceRecording() async {
    _robotMicMaxTimer?.cancel();
    _robotMicMaxTimer = null;
    state = state.copyWith(recordingStatus: VoiceRecordingStatus.cancelled);
    if (_activeInputRoute == ActiveAudioRoute.robot) {
      await _voiceLinkRouter?.cancelRobotAudio();
      _activeInputRoute = ActiveAudioRoute.phone;
    } else {
      await _recordingService.cancelRecording();
    }
    await _sttService.cancelTranscription();
    _deleteCurrentRecordingFile();

    state = state.copyWith(
      recordingStatus: VoiceRecordingStatus.idle,
      recordingDurationMs: 0,
      recordingAmplitude: 0.0,
      clearPendingTranscript: true,
      clearDetectedLanguage: true,
      clearRecordingResult: true,
    );
  }

  /// Plays back the recorded audio through native AudioTrack so the user can verify their speech.
  Future<void> playRecordedAudio() async {
    final result = state.lastRecordingResult;
    if (result == null || result.filePath.isEmpty) {
      state = state.copyWith(
        errorMessage: 'No recorded audio available to play.',
      );
      return;
    }

    try {
      state = state.copyWith(clearError: true);
      await _playbackService.playFile(result.filePath);
      state = state.copyWith(
        playbackStatus: _playbackService.currentStatus,
        isSpeaking: _playbackService.isPlaying,
      );
    } catch (e) {
      state = state.copyWith(
        playbackStatus: AudioPlaybackStatus.error,
        errorMessage: 'Failed to play recorded audio: $e',
        isSpeaking: false,
      );
    }
  }

  /// Plays a 440 Hz test tone through AudioTrack to verify speaker hardware offline.
  Future<void> playSpeakerTestTone() async {
    try {
      state = state.copyWith(clearError: true);
      await _playbackService.playTestTone();
      state = state.copyWith(
        playbackStatus: _playbackService.currentStatus,
        isSpeaking: _playbackService.isPlaying,
      );
    } catch (e) {
      state = state.copyWith(
        playbackStatus: AudioPlaybackStatus.error,
        errorMessage: 'Failed to play test tone: $e',
        isSpeaking: false,
      );
    }
  }

  /// Stops any active audio playback.
  Future<void> stopPlayback() async {
    await _playbackService.stop();
    state = state.copyWith(
      playbackStatus: _playbackService.currentStatus,
      isSpeaking: _playbackService.isPlaying,
    );
  }

  /// Speaks text aloud using the configured offline TTS engine.
  ///
  /// Guards against empty text, duplicate speech for the same [messageId],
  /// and stale completion callbacks from interrupted utterances.
  Future<void> speakMessage(
    String text, {
    TtsVoiceConfig? config,
    ExpressiveSpeechMetadata? speechMetadata,
    String? messageId,
    String? detectedLanguage,
    bool hasFactualSearchSources = false,
  }) async {
    if (text.trim().isEmpty) return;
    if (messageId != null &&
        state.isTtsSpeaking &&
        state.currentSpokenMessageId == messageId) {
      return;
    }

    _voiceLinkRouter ??= ref.read(voiceLinkAudioRouterProvider);
    final outRoute = _voiceLinkRouter?.resolveOutputRoute() ??
        const AudioRouteResolution(route: ActiveAudioRoute.phone);
    if (!outRoute.isValid) {
      state = state.copyWith(
        isTtsSpeaking: false,
        errorMessage: outRoute.failureReason,
      );
      return;
    }

    final epoch = ++_speechEpoch;
    state = state.copyWith(
      isTtsSpeaking: true,
      currentSpokenText: text,
      currentSpokenMessageId: messageId,
      clearCurrentSpokenMessageId: messageId == null,
      clearError: true,
    );
    _ttsService.setExternalOutputSink(
      outRoute.route == ActiveAudioRoute.robot
          ? _voiceLinkRouter?.sendRobotSpeakerPcm
          : null,
      outRoute.route == ActiveAudioRoute.robot
          ? _voiceLinkRouter?.cancelRobotAudio
          : null,
    );
    await _ttsService.speakText(
      text,
      modeName: modeName,
      config: config ?? state.ttsVoiceConfig,
      speechMetadata: speechMetadata,
      detectedLanguage: detectedLanguage,
      hasFactualSearchSources: hasFactualSearchSources,
      onDone: () {
        if (epoch != _speechEpoch) return;
        state = state.copyWith(
          isTtsSpeaking: false,
          clearCurrentSpokenText: true,
          clearCurrentSpokenMessageId: true,
        );
      },
    );
  }

  /// Stops offline TTS speech output immediately.
  Future<void> stopSpeaking() async {
    _speechEpoch++;
    await _ttsService.stop();
    state = state.copyWith(
      isTtsSpeaking: false,
      clearCurrentSpokenText: true,
      clearCurrentSpokenMessageId: true,
    );
  }

  /// Pauses offline TTS speech output.
  Future<void> pauseSpeaking() async {
    await _ttsService.pause();
  }

  /// Resumes offline TTS speech output.
  Future<void> resumeSpeaking() async {
    await _ttsService.resume();
  }

  /// Updates the voice configuration for this mode and syncs STT language/model.
  void setVoiceConfig(TtsVoiceConfig config) {
    final sttLang = switch (config.sttLanguage.trim().toLowerCase()) {
      'ta' || 'tamil' => SttLanguage.tamil,
      'hi' || 'hindi' => SttLanguage.hindi,
      'en' || 'english' => SttLanguage.english,
      _ => SttLanguage.auto,
    };
    _sttService.setLanguage(sttLang);
    if (config.sttModelId.isNotEmpty) {
      _sttService.setModelId(config.sttModelId);
    }
    state = state.copyWith(ttsVoiceConfig: config, selectedLanguage: sttLang);
  }

  /// Clears error messages.
  void clearError() {
    state = state.copyWith(clearError: true);
  }

  void _deleteCurrentRecordingFile() {
    final filePath = state.lastRecordingResult?.filePath;
    if (filePath != null && filePath.isNotEmpty) {
      try {
        final f = File(filePath);
        if (f.existsSync()) {
          f.deleteSync();
        }
      } catch (_) {}
    }
  }
}

/// Dedicated Companion Mode voice controller provider.
final companionVoiceProvider = NotifierProvider<VoiceStateManager, VoiceState>(
  () {
    return VoiceStateManager('Companion');
  },
);

/// Dedicated AI Chat Mode voice controller provider (strictly isolated).
final aiChatVoiceProvider = NotifierProvider<VoiceStateManager, VoiceState>(() {
  return VoiceStateManager('AIChat');
});
