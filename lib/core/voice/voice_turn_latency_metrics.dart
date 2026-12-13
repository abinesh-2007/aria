/// Monotonic 15-checkpoint latency instrumentation for one voice turn.
///
/// Tracks timestamps (in milliseconds relative to microphone stop) without
/// conflating first-audio latency with total playback completion or hiding
/// cold model-initialization overhead.
library;

class VoiceTurnLatencyMetrics {
  final bool isColdTurn;
  final int micStopMs;
  final int? whisperReadyMs;
  final int? sttStartMs;
  final int? sttCompleteMs;
  final int? sttUnloadMs;
  final int? gemmaReadyMs;
  final int? gemmaSubmitMs;
  final int? gemmaFirstTokenMs;
  final int? gemmaCompleteMs;
  final int? ttsReadyMs;
  final int? ttsSynthStartMs;
  final int? ttsFirstPcmMs;
  final int? audioFirstFrameMs;
  final int? playbackCompleteMs;
  final int? controllerIdleMs;

  const VoiceTurnLatencyMetrics({
    this.isColdTurn = false,
    this.micStopMs = 0,
    this.whisperReadyMs,
    this.sttStartMs,
    this.sttCompleteMs,
    this.sttUnloadMs,
    this.gemmaReadyMs,
    this.gemmaSubmitMs,
    this.gemmaFirstTokenMs,
    this.gemmaCompleteMs,
    this.ttsReadyMs,
    this.ttsSynthStartMs,
    this.ttsFirstPcmMs,
    this.audioFirstFrameMs,
    this.playbackCompleteMs,
    this.controllerIdleMs,
  });

  int? get sttDurationMs =>
      (sttStartMs != null && sttCompleteMs != null)
          ? sttCompleteMs! - sttStartMs!
          : null;

  int? get gemmaTtftMs =>
      (gemmaSubmitMs != null && gemmaFirstTokenMs != null)
          ? gemmaFirstTokenMs! - gemmaSubmitMs!
          : null;

  int? get gemmaGenerationMs =>
      (gemmaSubmitMs != null && gemmaCompleteMs != null)
          ? gemmaCompleteMs! - gemmaSubmitMs!
          : null;

  int? get timeToFirstAudioMs => audioFirstFrameMs ?? ttsFirstPcmMs;

  VoiceTurnLatencyMetrics copyWith({
    bool? isColdTurn,
    int? whisperReadyMs,
    int? sttStartMs,
    int? sttCompleteMs,
    int? sttUnloadMs,
    int? gemmaReadyMs,
    int? gemmaSubmitMs,
    int? gemmaFirstTokenMs,
    int? gemmaCompleteMs,
    int? ttsReadyMs,
    int? ttsSynthStartMs,
    int? ttsFirstPcmMs,
    int? audioFirstFrameMs,
    int? playbackCompleteMs,
    int? controllerIdleMs,
  }) {
    return VoiceTurnLatencyMetrics(
      isColdTurn: isColdTurn ?? this.isColdTurn,
      micStopMs: micStopMs,
      whisperReadyMs: whisperReadyMs ?? this.whisperReadyMs,
      sttStartMs: sttStartMs ?? this.sttStartMs,
      sttCompleteMs: sttCompleteMs ?? this.sttCompleteMs,
      sttUnloadMs: sttUnloadMs ?? this.sttUnloadMs,
      gemmaReadyMs: gemmaReadyMs ?? this.gemmaReadyMs,
      gemmaSubmitMs: gemmaSubmitMs ?? this.gemmaSubmitMs,
      gemmaFirstTokenMs: gemmaFirstTokenMs ?? this.gemmaFirstTokenMs,
      gemmaCompleteMs: gemmaCompleteMs ?? this.gemmaCompleteMs,
      ttsReadyMs: ttsReadyMs ?? this.ttsReadyMs,
      ttsSynthStartMs: ttsSynthStartMs ?? this.ttsSynthStartMs,
      ttsFirstPcmMs: ttsFirstPcmMs ?? this.ttsFirstPcmMs,
      audioFirstFrameMs: audioFirstFrameMs ?? this.audioFirstFrameMs,
      playbackCompleteMs: playbackCompleteMs ?? this.playbackCompleteMs,
      controllerIdleMs: controllerIdleMs ?? this.controllerIdleMs,
    );
  }

  String toLogLine() {
    return 'VOICE_LATENCY_BREAKDOWN cold=$isColdTurn micStop=$micStopMs '
        'whisperReady=$whisperReadyMs sttStart=$sttStartMs sttDone=$sttCompleteMs sttUnload=$sttUnloadMs '
        'gemmaReady=$gemmaReadyMs gemmaSubmit=$gemmaSubmitMs gemmaTTFT=$gemmaTtftMs gemmaDone=$gemmaCompleteMs '
        'ttsReady=$ttsReadyMs ttsSynthStart=$ttsSynthStartMs ttsFirstPcm=$ttsFirstPcmMs '
        'audioFirstFrame=$audioFirstFrameMs playDone=$playbackCompleteMs idle=$controllerIdleMs';
  }
}
