import 'package:flutter/foundation.dart';

enum ExperienceConnectionStage {
  disconnected,
  scanning,
  connecting,
  negotiatingCapabilities,
  bleReady,
  audioConnecting,
  authenticating,
  audioReady,
  degraded,
  reconnecting,
  failed,
}

enum ExperienceAiReadiness {
  uninitialized,
  loading,
  ready,
  busy,
  unavailable,
  failed,
}

enum ExperienceConversationStage {
  idle,
  activatingMicrophone,
  listening,
  speechDetected,
  recognizing,
  thinking,
  searching,
  synthesizing,
  buffering,
  speaking,
  completed,
  cancelled,
  failed,
}

enum ExperienceDisplayStage {
  startup,
  face,
  music,
  navigation,
  charging,
  clock,
  sleep,
  error,
}

enum ExperienceAudioStage {
  inactive,
  recording,
  transferring,
  prebuffering,
  playing,
  draining,
  muted,
  stopped,
  failed,
}

@immutable
class ExperienceEmotionState {
  final String currentEmotion;
  final int intensity;
  final String? temporaryReaction;
  final String previousEmotion;
  final bool inTransition;

  const ExperienceEmotionState({
    this.currentEmotion = 'neutral',
    this.intensity = 78,
    this.temporaryReaction,
    this.previousEmotion = 'neutral',
    this.inTransition = false,
  });

  ExperienceEmotionState copyWith({
    String? currentEmotion,
    int? intensity,
    String? temporaryReaction,
    bool clearReaction = false,
    String? previousEmotion,
    bool? inTransition,
  }) {
    return ExperienceEmotionState(
      currentEmotion: currentEmotion ?? this.currentEmotion,
      intensity: intensity ?? this.intensity,
      temporaryReaction: clearReaction
          ? null
          : (temporaryReaction ?? this.temporaryReaction),
      previousEmotion: previousEmotion ?? this.previousEmotion,
      inTransition: inTransition ?? this.inTransition,
    );
  }
}

/// Monotonic relative latency trace for a single voice interaction.
/// Never stores private conversation text.
@immutable
class ExperienceLatencyTrace {
  final String interactionId;
  final int? micActivatedMs;
  final int? firstAudioMs;
  final int? speechDetectedMs;
  final int? recordingDoneMs;
  final int? sttStartMs;
  final int? sttDoneMs;
  final int? gemmaSubmitMs;
  final int? firstTokenMs;
  final int? firstPhraseMs;
  final int? ttsStartMs;
  final int? firstPcmMs;
  final int? playbackStartMs;
  final int? playbackDoneMs;
  final int? cancelledMs;

  const ExperienceLatencyTrace({
    required this.interactionId,
    this.micActivatedMs,
    this.firstAudioMs,
    this.speechDetectedMs,
    this.recordingDoneMs,
    this.sttStartMs,
    this.sttDoneMs,
    this.gemmaSubmitMs,
    this.firstTokenMs,
    this.firstPhraseMs,
    this.ttsStartMs,
    this.firstPcmMs,
    this.playbackStartMs,
    this.playbackDoneMs,
    this.cancelledMs,
  });

  int? get sttDurationMs =>
      (sttStartMs != null && sttDoneMs != null) ? sttDoneMs! - sttStartMs! : null;

  int? get gemmaTtftMs =>
      (gemmaSubmitMs != null && firstTokenMs != null)
          ? firstTokenMs! - gemmaSubmitMs!
          : null;

  int? get firstAudibleResponseMs =>
      (recordingDoneMs != null && playbackStartMs != null)
          ? playbackStartMs! - recordingDoneMs!
          : null;

  ExperienceLatencyTrace copyWith({
    int? micActivatedMs,
    int? firstAudioMs,
    int? speechDetectedMs,
    int? recordingDoneMs,
    int? sttStartMs,
    int? sttDoneMs,
    int? gemmaSubmitMs,
    int? firstTokenMs,
    int? firstPhraseMs,
    int? ttsStartMs,
    int? firstPcmMs,
    int? playbackStartMs,
    int? playbackDoneMs,
    int? cancelledMs,
  }) {
    return ExperienceLatencyTrace(
      interactionId: interactionId,
      micActivatedMs: micActivatedMs ?? this.micActivatedMs,
      firstAudioMs: firstAudioMs ?? this.firstAudioMs,
      speechDetectedMs: speechDetectedMs ?? this.speechDetectedMs,
      recordingDoneMs: recordingDoneMs ?? this.recordingDoneMs,
      sttStartMs: sttStartMs ?? this.sttStartMs,
      sttDoneMs: sttDoneMs ?? this.sttDoneMs,
      gemmaSubmitMs: gemmaSubmitMs ?? this.gemmaSubmitMs,
      firstTokenMs: firstTokenMs ?? this.firstTokenMs,
      firstPhraseMs: firstPhraseMs ?? this.firstPhraseMs,
      ttsStartMs: ttsStartMs ?? this.ttsStartMs,
      firstPcmMs: firstPcmMs ?? this.firstPcmMs,
      playbackStartMs: playbackStartMs ?? this.playbackStartMs,
      playbackDoneMs: playbackDoneMs ?? this.playbackDoneMs,
      cancelledMs: cancelledMs ?? this.cancelledMs,
    );
  }
}

@immutable
class ExperienceState {
  final int revision;
  final String? activeSessionId;
  final ExperienceConnectionStage connection;
  final ExperienceAiReadiness aiReadiness;
  final ExperienceConversationStage conversation;
  final ExperienceEmotionState emotion;
  final ExperienceDisplayStage display;
  final ExperienceAudioStage audio;
  final ExperienceLatencyTrace? lastTrace;

  const ExperienceState({
    this.revision = 0,
    this.activeSessionId,
    this.connection = ExperienceConnectionStage.disconnected,
    this.aiReadiness = ExperienceAiReadiness.uninitialized,
    this.conversation = ExperienceConversationStage.idle,
    this.emotion = const ExperienceEmotionState(),
    this.display = ExperienceDisplayStage.face,
    this.audio = ExperienceAudioStage.inactive,
    this.lastTrace,
  });

  bool get isVoiceReady => connection == ExperienceConnectionStage.audioReady;

  String get userFacingReadinessLabel {
    if (conversation == ExperienceConversationStage.listening ||
        conversation == ExperienceConversationStage.speechDetected ||
        audio == ExperienceAudioStage.recording) {
      return 'Recording';
    }
    if (conversation == ExperienceConversationStage.speaking ||
        audio == ExperienceAudioStage.playing) {
      return 'Speaking';
    }
    return switch (connection) {
      ExperienceConnectionStage.disconnected => 'Robot Disconnected',
      ExperienceConnectionStage.scanning => 'Scanning for ARIA-Orbit',
      ExperienceConnectionStage.connecting ||
      ExperienceConnectionStage.negotiatingCapabilities => 'Connecting Robot',
      ExperienceConnectionStage.bleReady => 'Robot Connected (BLE)',
      ExperienceConnectionStage.audioConnecting => 'Connecting Audio',
      ExperienceConnectionStage.authenticating => 'Authenticating Audio',
      ExperienceConnectionStage.audioReady => 'Voice Ready',
      ExperienceConnectionStage.degraded => 'Audio Unavailable',
      ExperienceConnectionStage.reconnecting => 'Reconnecting',
      ExperienceConnectionStage.failed => 'Connection Error',
    };
  }

  ExperienceState copyWith({
    int? revision,
    String? activeSessionId,
    bool clearSessionId = false,
    ExperienceConnectionStage? connection,
    ExperienceAiReadiness? aiReadiness,
    ExperienceConversationStage? conversation,
    ExperienceEmotionState? emotion,
    ExperienceDisplayStage? display,
    ExperienceAudioStage? audio,
    ExperienceLatencyTrace? lastTrace,
  }) {
    return ExperienceState(
      revision: revision ?? this.revision,
      activeSessionId:
          clearSessionId ? null : (activeSessionId ?? this.activeSessionId),
      connection: connection ?? this.connection,
      aiReadiness: aiReadiness ?? this.aiReadiness,
      conversation: conversation ?? this.conversation,
      emotion: emotion ?? this.emotion,
      display: display ?? this.display,
      audio: audio ?? this.audio,
      lastTrace: lastTrace ?? this.lastTrace,
    );
  }
}
