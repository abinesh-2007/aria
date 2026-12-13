/// Unified single-flight offline voice conversation controller for ARIA.
///
/// Orchestrates one complete turn across:
///   Mic (NativeAudioRecorder) -> Whisper (WhisperCppSttProvider) ->
///   Existing Chat Pipeline (BaseModeChatNotifier / Gemma 4 E2B) ->
///   Offline TTS (IndicTinyTtsProvider for Tamil / Android system fallback).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import '../../features/ai_models/presentation/controllers/model_manager_controller.dart';
import '../../features/companion/presentation/controllers/companion_chat_controller.dart';
import '../../shared/models/chat_message.dart';
import '../ai/ai_mode.dart';
import '../ai/mode_chat_state.dart';
import '../logging/app_logger.dart';
import 'incremental_speech_segmenter.dart';
import 'stt_model_manager.dart';
import 'stt_service.dart';
import 'stt_transcript_normalizer.dart';
import 'tts_service.dart';
import 'voice_state_manager.dart';
import 'voice_state_models.dart';
import 'voice_turn_latency_metrics.dart';

enum VoiceTurnPhase {
  idle,
  preparing,
  listening,
  transcribing,
  thinking,
  speaking,
  cancelled,
  error,
  missingModel,
}

@immutable
class VoiceConversationState {
  final VoiceTurnPhase phase;
  final String? turnId;
  final String? conversationId;
  final String? recognizedTranscript;
  final String? rawRecognizedTranscript;
  final String? detectedLanguage;
  final String? lastAssistantMessageId;
  final String? errorMessage;
  final String? statusDetail;
  final String? missingModelId;
  final bool autoSubmitTranscript;
  final VoiceTurnLatencyMetrics? lastLatencyMetrics;

  const VoiceConversationState({
    this.phase = VoiceTurnPhase.idle,
    this.turnId,
    this.conversationId,
    this.recognizedTranscript,
    this.rawRecognizedTranscript,
    this.detectedLanguage,
    this.lastAssistantMessageId,
    this.errorMessage,
    this.statusDetail,
    this.missingModelId,
    this.autoSubmitTranscript = true,
    this.lastLatencyMetrics,
  });

  bool get isActiveTurn =>
      phase == VoiceTurnPhase.preparing ||
      phase == VoiceTurnPhase.listening ||
      phase == VoiceTurnPhase.transcribing ||
      phase == VoiceTurnPhase.thinking ||
      phase == VoiceTurnPhase.speaking;

  VoiceConversationState copyWith({
    VoiceTurnPhase? phase,
    String? turnId,
    bool clearTurnId = false,
    String? conversationId,
    bool clearConversationId = false,
    String? recognizedTranscript,
    String? rawRecognizedTranscript,
    bool clearTranscript = false,
    String? detectedLanguage,
    bool clearLanguage = false,
    String? lastAssistantMessageId,
    bool clearLastAssistantMessageId = false,
    String? errorMessage,
    bool clearError = false,
    String? statusDetail,
    bool clearStatusDetail = false,
    String? missingModelId,
    bool clearMissingModel = false,
    bool? autoSubmitTranscript,
    VoiceTurnLatencyMetrics? lastLatencyMetrics,
  }) {
    return VoiceConversationState(
      phase: phase ?? this.phase,
      turnId: clearTurnId ? null : (turnId ?? this.turnId),
      conversationId: clearConversationId
          ? null
          : (conversationId ?? this.conversationId),
      recognizedTranscript: clearTranscript
          ? null
          : (recognizedTranscript ?? this.recognizedTranscript),
      rawRecognizedTranscript: clearTranscript
          ? null
          : (rawRecognizedTranscript ?? this.rawRecognizedTranscript),
      detectedLanguage: clearLanguage
          ? null
          : (detectedLanguage ?? this.detectedLanguage),
      lastAssistantMessageId: clearLastAssistantMessageId
          ? null
          : (lastAssistantMessageId ?? this.lastAssistantMessageId),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      statusDetail: clearStatusDetail
          ? null
          : (statusDetail ?? this.statusDetail),
      missingModelId: clearMissingModel
          ? null
          : (missingModelId ?? this.missingModelId),
      autoSubmitTranscript: autoSubmitTranscript ?? this.autoSubmitTranscript,
      lastLatencyMetrics: lastLatencyMetrics ?? this.lastLatencyMetrics,
    );
  }
}

class VoiceConversationController extends Notifier<VoiceConversationState> {
  static const String _tag = 'VoiceConversation';

  final AiMode mode;
  final Future<bool> Function()? _lowMemoryPredicate;

  VoiceConversationController(
    this.mode, {
    Future<bool> Function()? lowMemoryPredicate,
  }) : _lowMemoryPredicate = lowMemoryPredicate;

  int _turnEpoch = 0;
  bool _hasSubmittedCurrentTurn = false;
  String? _spokenMessageIdForTurn;
  final IncrementalSpeechSegmenter _speechSegmenter = IncrementalSpeechSegmenter();
  final List<String> _streamingPhraseQueue = <String>[];
  bool _isDrainingPhraseQueue = false;
  final Stopwatch _turnLatencySw = Stopwatch();
  VoiceTurnLatencyMetrics _currentMetrics = const VoiceTurnLatencyMetrics();

  VoiceStateManager get _voiceNotifier => ref.read(
    (mode == AiMode.companion ? companionVoiceProvider : aiChatVoiceProvider)
        .notifier,
  );

  VoiceState get _voiceState => ref.read(
    mode == AiMode.companion ? companionVoiceProvider : aiChatVoiceProvider,
  );

  BaseModeChatNotifier get _chatNotifier => ref.read(
    (mode == AiMode.companion ? companionChatProvider : aiChatProvider)
        .notifier,
  );

  ModeChatState get _chatState => ref.read(
    mode == AiMode.companion ? companionChatProvider : aiChatProvider,
  );

  SttService get _sttService => ref.read(sttServiceProvider);
  SttModelManager get _sttModelManager => ref.read(sttModelManagerProvider);
  TtsService get _ttsService => ref.read(ttsServiceProvider);

  @override
  VoiceConversationState build() {
    ref.onDispose(() {
      _turnEpoch++;
    });

    final chatProvider = mode == AiMode.companion
        ? companionChatProvider
        : aiChatProvider;
    ref.listen<ModeChatState>(chatProvider, onChatStateChanged);

    final voiceProvider = mode == AiMode.companion
        ? companionVoiceProvider
        : aiChatVoiceProvider;
    ref.listen<VoiceState>(voiceProvider, _onVoiceStateChanged);

    return const VoiceConversationState();
  }

  void setAutoSubmitTranscript(bool enabled) {
    state = state.copyWith(autoSubmitTranscript: enabled);
  }

  /// Toggles a voice turn from the primary microphone button.
  Future<void> toggleMicTurn() async {
    if (state.phase == VoiceTurnPhase.listening) {
      await stopAndTranscribeTurn();
    } else if (state.phase == VoiceTurnPhase.transcribing ||
        state.phase == VoiceTurnPhase.thinking ||
        state.phase == VoiceTurnPhase.preparing) {
      await cancelTurn();
    } else {
      await startVoiceTurn();
    }
  }

  /// Starts a single-flight voice turn: stops playback, checks STT model & P3
  /// headroom, requests mic permission, and starts NativeAudioRecorder.
  Future<bool> startVoiceTurn({int maxDurationSeconds = 60}) async {
    if (state.phase == VoiceTurnPhase.listening ||
        state.phase == VoiceTurnPhase.transcribing ||
        state.phase == VoiceTurnPhase.thinking ||
        state.phase == VoiceTurnPhase.preparing) {
      AppLogger.w('Voice turn already active (${state.phase}); ignoring duplicate start.', tag: _tag);
      return false;
    }

    if (_voiceState.ttsVoiceConfig?.voiceConversationEnabled == false) {
      state = state.copyWith(
        phase: VoiceTurnPhase.error,
        errorMessage: 'Voice conversation is disabled in Voice Settings.',
      );
      return false;
    }

    // If ARIA is currently speaking, stop playback before acquiring the microphone.
    if (state.phase == VoiceTurnPhase.speaking || _voiceState.isTtsSpeaking) {
      await _voiceNotifier.stopSpeaking();
    }

    final epoch = ++_turnEpoch;
    _hasSubmittedCurrentTurn = false;
    _spokenMessageIdForTurn = null;
    final convId = _chatState.activeConversationId;
    final turnId = 'vturn_${mode.id}_${DateTime.now().microsecondsSinceEpoch}_$epoch';

    state = VoiceConversationState(
      phase: VoiceTurnPhase.preparing,
      turnId: turnId,
      conversationId: convId,
      autoSubmitTranscript: state.autoSubmitTranscript,
    );

    // 1. Verify at least one offline Whisper GGML (or Sherpa fallback) model exists.
    final activeId = _sttService.activeModelId;
    var hasModel = await _sttModelManager.isModelDownloaded(activeId);
    if (!hasModel && activeId == SttModelCatalog.whisperSmallQ5.id) {
      hasModel = await _sttModelManager.isModelDownloaded(
        SttModelCatalog.whisperBaseQ5.id,
      );
      if (hasModel) {
        _sttService.setModelId(SttModelCatalog.whisperBaseQ5.id);
      }
    }
    if (!hasModel) {
      hasModel = await _sttModelManager.isModelDownloaded(
        SttModelCatalog.whisperTiny.id,
      );
      if (hasModel) {
        _sttService.setModelId(SttModelCatalog.whisperTiny.id);
      }
    }

    if (epoch != _turnEpoch) return false;
    if (!hasModel) {
      state = state.copyWith(
        phase: VoiceTurnPhase.missingModel,
        missingModelId: SttModelCatalog.whisperSmallQ5.id,
        errorMessage:
            'Offline Whisper speech model is not installed. Download it in Model Manager.',
      );
      return false;
    }

    // 2. Check P3 resource policy before starting capture.
    if (_lowMemoryPredicate != null && await _lowMemoryPredicate()) {
      if (epoch != _turnEpoch) return false;
      state = state.copyWith(
        phase: VoiceTurnPhase.error,
        errorMessage: 'Device memory is too low to start offline voice recognition.',
      );
      return false;
    }

    // 3. Request mic permission & start NativeAudioRecorder via VoiceStateManager.
    final started = await _voiceNotifier.startVoiceRecording(
      maxDurationSeconds: maxDurationSeconds,
    );
    if (epoch != _turnEpoch) {
      if (started) {
        await _voiceNotifier.cancelVoiceRecording();
      }
      return false;
    }
    if (!started) {
      final err = _voiceState.errorMessage ?? 'Unable to start microphone recording.';
      state = state.copyWith(
        phase: VoiceTurnPhase.error,
        errorMessage: err,
      );
      return false;
    }

    state = state.copyWith(
      phase: VoiceTurnPhase.listening,
      clearError: true,
      clearMissingModel: true,
    );
    return true;
  }

  /// Stops recording, runs Whisper STT, validates nonempty transcript, and
  /// dispatches to the active conversation (when autoSubmitTranscript is true).
  Future<void> stopAndTranscribeTurn() async {
    if (state.phase != VoiceTurnPhase.listening) return;
    final epoch = _turnEpoch;
    final turnId = state.turnId;
    final convId = state.conversationId;

    state = state.copyWith(phase: VoiceTurnPhase.transcribing, clearError: true);

    _turnLatencySw
      ..reset()
      ..start();
    final wasWhisperCold = !_sttService.isReady;
    _currentMetrics = VoiceTurnLatencyMetrics(
      isColdTurn: wasWhisperCold,
      sttStartMs: _turnLatencySw.elapsedMilliseconds,
    );

    await _voiceNotifier.stopVoiceRecording();
    if (epoch != _turnEpoch || state.turnId != turnId) return;
    _currentMetrics = _currentMetrics.copyWith(
      whisperReadyMs: _turnLatencySw.elapsedMilliseconds,
      sttCompleteMs: _turnLatencySw.elapsedMilliseconds,
    );

    final vs = _voiceState;
    if (vs.recordingStatus == VoiceRecordingStatus.error) {
      state = state.copyWith(
        phase: VoiceTurnPhase.error,
        errorMessage: vs.errorMessage ?? 'Offline speech transcription failed.',
      );
      return;
    }

    final rawTranscript = vs.pendingTranscript?.trim() ?? '';
    if (rawTranscript.isEmpty) {
      // Reject empty or silence hallucinations; never send to Gemma.
      state = state.copyWith(
        phase: VoiceTurnPhase.idle,
        clearTurnId: true,
        clearTranscript: true,
        errorMessage: vs.errorMessage ?? 'No speech detected in audio.',
      );
      return;
    }

    final sttNorm = const SttTranscriptNormalizer().normalize(rawTranscript);
    final transcript = sttNorm.normalizedTranscript;
    if (sttNorm.wasModified) {
      AppLogger.i(
        'Normalized STT transcript: raw="$rawTranscript" -> "$transcript"',
        tag: _tag,
      );
      _voiceNotifier.updatePendingTranscript(transcript);
    }

    if (sttNorm.needsClarification && sttNorm.clarificationPrompt != null) {
      state = state.copyWith(
        phase: VoiceTurnPhase.speaking,
        recognizedTranscript: transcript,
        rawRecognizedTranscript: rawTranscript,
        detectedLanguage: vs.detectedLanguage,
        statusDetail: sttNorm.clarificationPrompt,
      );
      await _voiceNotifier.speakMessage(
        sttNorm.clarificationPrompt!,
        detectedLanguage: sttNorm.clarificationLanguage,
      );
      if (epoch == _turnEpoch && state.turnId == turnId) {
        state = state.copyWith(
          phase: VoiceTurnPhase.idle,
          clearTurnId: true,
        );
      }
      return;
    }

    // P3 memory coordination: unload Whisper before Gemma runs if:
    // 1. Test/explicit low-memory predicate triggers, OR
    // 2. Gemma is not yet loaded (avoiding simultaneous mmap contention during cold load), OR
    // 3. P3 AdaptiveModelLifecycleManager reports RESOURCE_CONSTRAINED / < 2048 MB available RAM.
    var shouldUnloadWhisper = false;
    if (_lowMemoryPredicate != null && await _lowMemoryPredicate()) {
      shouldUnloadWhisper = true;
    } else {
      try {
        final runtime = ref.read(aiRuntimeServiceProvider);
        if (!runtime.isModelLoaded) {
          shouldUnloadWhisper = true;
        } else {
          final status = await runtime.getStatus();
          final pol = status['policyState'] as String?;
          final availMb = status['availableRamMb'] as num?;
          if (pol == 'RESOURCE_CONSTRAINED' ||
              (availMb != null && availMb < 2048)) {
            shouldUnloadWhisper = true;
          }
        }
      } catch (_) {}
    }
    if (shouldUnloadWhisper) {
      await _sttService.unloadModel();
      _currentMetrics = _currentMetrics.copyWith(
        sttUnloadMs: _turnLatencySw.elapsedMilliseconds,
      );
    }
    if (epoch != _turnEpoch || state.turnId != turnId) return;

    state = state.copyWith(
      recognizedTranscript: transcript,
      rawRecognizedTranscript: rawTranscript,
      detectedLanguage: vs.detectedLanguage,
    );

    if (state.autoSubmitTranscript) {
      await submitPendingTranscript(expectedEpoch: epoch, expectedConvId: convId);
    }
  }

  /// Submits the recognized (and optionally edited) transcript through the
  /// existing chat notifier, guarded against duplicate or stale submission.
  Future<void> submitPendingTranscript({
    int? expectedEpoch,
    String? expectedConvId,
  }) async {
    final epoch = expectedEpoch ?? _turnEpoch;
    if (epoch != _turnEpoch || _hasSubmittedCurrentTurn) return;

    final convId = expectedConvId ?? state.conversationId;
    if (convId != null && _chatState.activeConversationId != convId) {
      await cancelTurn();
      return;
    }

    final transcript =
        (_voiceState.pendingTranscript ?? state.recognizedTranscript ?? '').trim();
    if (transcript.isEmpty) {
      state = state.copyWith(
        phase: VoiceTurnPhase.idle,
        clearTurnId: true,
        errorMessage: 'Transcript is empty.',
      );
      return;
    }

    _hasSubmittedCurrentTurn = true;
    try {
      final rt = ref.read(aiRuntimeServiceProvider);
      if (!rt.isModelLoaded) {
        _currentMetrics = _currentMetrics.copyWith(isColdTurn: true);
      } else {
        _currentMetrics = _currentMetrics.copyWith(
          gemmaReadyMs: _turnLatencySw.elapsedMilliseconds,
        );
      }
    } catch (_) {}
    _currentMetrics = _currentMetrics.copyWith(
      gemmaSubmitMs: _turnLatencySw.elapsedMilliseconds,
    );
    state = state.copyWith(
      phase: VoiceTurnPhase.thinking,
      recognizedTranscript: transcript,
      clearError: true,
    );

    await _voiceNotifier.sendApprovedTranscript(
      onSendMessage: (text) async {
        if (epoch != _turnEpoch) return;
        await _chatNotifier.sendMessage(text);
      },
    );
  }

  /// Observes existing chat state transitions to detect when Gemma completes
  /// the assistant response for the active voice turn.
  @visibleForTesting
  void onChatStateChanged(ModeChatState? prev, ModeChatState next) {
    // Cancel active turn if the user switches conversations mid-turn.
    if (prev != null && prev.activeConversationId != next.activeConversationId) {
      if (state.isActiveTurn || _voiceState.isTtsSpeaking) {
        unawaited(cancelTurn());
      }
      return;
    }

    if (state.phase != VoiceTurnPhase.thinking) return;
    if (state.conversationId != null &&
        next.activeConversationId != state.conversationId) {
      unawaited(cancelTurn());
      return;
    }

    final botSender = mode == AiMode.companion
        ? ChatSender.companion
        : ChatSender.assistant;

    if (next.isGenerating &&
        next.messages.isNotEmpty &&
        next.messages.last.sender == botSender &&
        !next.messages.last.id.contains('_err_')) {
      final partial = next.messages.last.text;
      if (_currentMetrics.gemmaFirstTokenMs == null && partial.trim().isNotEmpty) {
        _currentMetrics = _currentMetrics.copyWith(
          gemmaFirstTokenMs: _turnLatencySw.elapsedMilliseconds,
          gemmaReadyMs:
              _currentMetrics.gemmaReadyMs ?? _turnLatencySw.elapsedMilliseconds,
        );
      }
      final readyPhrases = _speechSegmenter.pushStreamingText(partial, isFinal: false);
      if (readyPhrases.isNotEmpty && !Platform.environment.containsKey('FLUTTER_TEST')) {
        _enqueueStreamingPhrases(readyPhrases, _turnEpoch);
      }
    }

    if (prev?.isGenerating == true && !next.isGenerating) {
      _currentMetrics = _currentMetrics.copyWith(
        gemmaCompleteMs: _turnLatencySw.elapsedMilliseconds,
      );
      if (next.messages.isEmpty) {
        _speechSegmenter.reset();
        state = state.copyWith(
          phase: VoiceTurnPhase.error,
          errorMessage: 'No response generated.',
        );
        return;
      }

      final lastMsg = next.messages.last;
      if (lastMsg.sender != botSender ||
          lastMsg.id.contains('_err_') ||
          lastMsg.id == _spokenMessageIdForTurn) {
        _speechSegmenter.reset();
        state = state.copyWith(
          phase: VoiceTurnPhase.idle,
          clearTurnId: true,
        );
        return;
      }

      final toSpeak = (lastMsg.speechText?.trim().isNotEmpty == true)
          ? lastMsg.speechText!.trim()
          : lastMsg.text.trim();
      if (toSpeak.isEmpty) {
        _speechSegmenter.reset();
        state = state.copyWith(phase: VoiceTurnPhase.idle, clearTurnId: true);
        return;
      }

      _spokenMessageIdForTurn = lastMsg.id;
      if (!Platform.environment.containsKey('FLUTTER_TEST') &&
          (_streamingPhraseQueue.isNotEmpty || _isDrainingPhraseQueue)) {
        final tailPhrases = _speechSegmenter.pushStreamingText(toSpeak, isFinal: true);
        _speechSegmenter.reset();
        _enqueueStreamingPhrases(tailPhrases, _turnEpoch, finalizeMessage: lastMsg);
      } else {
        _speechSegmenter.reset();
        unawaited(_speakCompletedReply(lastMsg, toSpeak, _turnEpoch));
      }
    }
  }

  void _onVoiceStateChanged(VoiceState? prev, VoiceState next) {
    // Handle auto-completed max-duration recording transitioning to previewingTranscript.
    if (state.phase == VoiceTurnPhase.listening &&
        prev?.recordingStatus == VoiceRecordingStatus.recording &&
        next.recordingStatus == VoiceRecordingStatus.previewingTranscript) {
      final epoch = _turnEpoch;
      final transcript = next.pendingTranscript?.trim() ?? '';
      if (transcript.isNotEmpty && state.autoSubmitTranscript) {
        state = state.copyWith(
          recognizedTranscript: transcript,
          detectedLanguage: next.detectedLanguage,
        );
        unawaited(
          submitPendingTranscript(
            expectedEpoch: epoch,
            expectedConvId: state.conversationId,
          ),
        );
      }
    }
  }

  Future<void> _speakCompletedReply(
    ChatMessage message,
    String textToSpeak,
    int epoch,
  ) async {
    if (epoch != _turnEpoch) return;
    final turnId = state.turnId;

    state = state.copyWith(
      phase: VoiceTurnPhase.speaking,
      lastAssistantMessageId: message.id,
      clearError: true,
    );

    _currentMetrics = _currentMetrics.copyWith(
      ttsSynthStartMs: _turnLatencySw.elapsedMilliseconds,
    );

    await _voiceNotifier.speakMessage(
      textToSpeak,
      speechMetadata: message.speechMetadata,
      messageId: message.id,
      detectedLanguage: message.detectedLanguage ?? state.detectedLanguage,
      hasFactualSearchSources:
          message.searchSources != null && message.searchSources!.isNotEmpty,
    );

    if (epoch != _turnEpoch || state.turnId != turnId) return;

    final doneMs = _turnLatencySw.elapsedMilliseconds;
    _turnLatencySw.stop();
    final synthStart = _currentMetrics.ttsSynthStartMs ?? doneMs;
    final finalMetrics = _currentMetrics.copyWith(
      ttsReadyMs: _ttsService.lastTtsReadyOffsetMs != null
          ? synthStart + _ttsService.lastTtsReadyOffsetMs!
          : synthStart,
      ttsFirstPcmMs: _ttsService.lastFirstPcmOffsetMs != null
          ? synthStart + _ttsService.lastFirstPcmOffsetMs!
          : null,
      audioFirstFrameMs: _ttsService.lastAudioFirstFrameOffsetMs != null
          ? synthStart + _ttsService.lastAudioFirstFrameOffsetMs!
          : null,
      playbackCompleteMs: doneMs,
      controllerIdleMs: doneMs,
    );
    AppLogger.i(finalMetrics.toLogLine(), tag: _tag);

    final detail = _ttsService.lastStatusDetail;
    state = state.copyWith(
      phase: VoiceTurnPhase.idle,
      statusDetail: detail,
      lastLatencyMetrics: finalMetrics,
      clearTurnId: true,
    );
  }

  void _enqueueStreamingPhrases(
    List<String> phrases,
    int epoch, {
    ChatMessage? finalizeMessage,
  }) {
    if (epoch != _turnEpoch) return;
    // Bounded queue (max 8 pending phrases) to prevent unbounded memory growth
    for (final p in phrases) {
      if (_streamingPhraseQueue.length < 8) {
        _streamingPhraseQueue.add(p);
      }
    }
    if (_isDrainingPhraseQueue) return;
    unawaited(_drainStreamingPhrases(epoch, finalizeMessage: finalizeMessage));
  }

  Future<void> _drainStreamingPhrases(
    int epoch, {
    ChatMessage? finalizeMessage,
  }) async {
    _isDrainingPhraseQueue = true;
    try {
      while (epoch == _turnEpoch && _streamingPhraseQueue.isNotEmpty) {
        final phrase = _streamingPhraseQueue.removeAt(0);
        if (_currentMetrics.ttsSynthStartMs == null) {
          _currentMetrics = _currentMetrics.copyWith(
            ttsSynthStartMs: _turnLatencySw.elapsedMilliseconds,
          );
        }
        await _voiceNotifier.speakMessage(
          phrase,
          detectedLanguage: state.detectedLanguage,
        );
      }
      if (epoch == _turnEpoch && finalizeMessage != null) {
        final doneMs = _turnLatencySw.elapsedMilliseconds;
        _turnLatencySw.stop();
        state = state.copyWith(
          phase: VoiceTurnPhase.idle,
          lastAssistantMessageId: finalizeMessage.id,
          lastLatencyMetrics: _currentMetrics.copyWith(
            playbackCompleteMs: doneMs,
            controllerIdleMs: doneMs,
          ),
          clearTurnId: true,
        );
      }
    } finally {
      _isDrainingPhraseQueue = false;
    }
  }

  /// Stops TTS playback without failing the conversation.
  Future<void> stopSpeaking() async {
    _turnEpoch++;
    _speechSegmenter.reset();
    _streamingPhraseQueue.clear();
    await _voiceNotifier.stopSpeaking();
    if (state.phase == VoiceTurnPhase.speaking) {
      state = state.copyWith(phase: VoiceTurnPhase.idle, clearTurnId: true);
    }
  }

  /// Cancels any active voice turn across recording, Whisper, Gemma, and TTS.
  Future<void> cancelTurn() async {
    _turnEpoch++;
    _speechSegmenter.reset();
    _streamingPhraseQueue.clear();
    final wasThinking = state.phase == VoiceTurnPhase.thinking;
    state = state.copyWith(phase: VoiceTurnPhase.cancelled);

    await _voiceNotifier.cancelVoiceRecording();
    if (wasThinking || _chatState.isGenerating) {
      _chatNotifier.cancelGeneration();
    }
    await _voiceNotifier.stopSpeaking();

    state = state.copyWith(
      phase: VoiceTurnPhase.idle,
      clearTurnId: true,
      clearTranscript: true,
      clearLanguage: true,
      clearError: true,
    );
  }

  /// Safely stops active mic capture and playback when backgrounded or losing audio focus.
  Future<void> handleAppBackgrounded() async {
    if (state.isActiveTurn || _voiceState.isRecording || _voiceState.isTtsSpeaking) {
      await cancelTurn();
    }
  }

  /// Handles Android audio focus loss (e.g. incoming phone call).
  Future<void> handleAudioFocusLost() async {
    if (_voiceState.isRecording ||
        _voiceState.isTtsSpeaking ||
        state.phase == VoiceTurnPhase.listening ||
        state.phase == VoiceTurnPhase.speaking) {
      await cancelTurn();
    }
  }

  void clearStatus() {
    state = state.copyWith(
      phase: VoiceTurnPhase.idle,
      clearError: true,
      clearStatusDetail: true,
      clearMissingModel: true,
    );
  }
}

final companionVoiceConversationProvider =
    NotifierProvider<VoiceConversationController, VoiceConversationState>(() {
      return VoiceConversationController(AiMode.companion);
    });

final aiChatVoiceConversationProvider =
    NotifierProvider<VoiceConversationController, VoiceConversationState>(() {
      return VoiceConversationController(AiMode.aiChat);
    });
