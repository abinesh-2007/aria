import 'companion_state.dart';

enum AriaLinkWifiMethod {
  robotDirect('direct', 'Robot Direct Wi-Fi'),
  phoneHotspot('hotspot', 'Phone Hotspot (2.4 GHz)'),
  sameWifi('same_wifi', 'Same Wi-Fi Network');

  final String wire;
  final String label;
  const AriaLinkWifiMethod(this.wire, this.label);
}

enum AriaLinkVoiceStage {
  ready('Ready'),
  recording('Recording'),
  audioReceived('Audio received'),
  recognizing('Speech recognition'),
  thinking('AI thinking'),
  ttsGenerating('TTS generation'),
  buffering('Audio buffering'),
  speaking('Speaking'),
  completed('Completed'),
  cancelled('Cancelled'),
  failed('Failed');

  final String label;
  const AriaLinkVoiceStage(this.label);
}

class AriaLinkLatencyMetrics {
  final int? micActivationMs;
  final int? audioFinalizationMs;
  final int? sttMs;
  final int? gemmaFirstTokenMs;
  final int? ttsFirstPcmMs;
  final int? firstPlaybackMs;
  final int? totalResponseMs;

  const AriaLinkLatencyMetrics({
    this.micActivationMs,
    this.audioFinalizationMs,
    this.sttMs,
    this.gemmaFirstTokenMs,
    this.ttsFirstPcmMs,
    this.firstPlaybackMs,
    this.totalResponseMs,
  });

  AriaLinkLatencyMetrics copyWith({
    int? micActivationMs,
    int? audioFinalizationMs,
    int? sttMs,
    int? gemmaFirstTokenMs,
    int? ttsFirstPcmMs,
    int? firstPlaybackMs,
    int? totalResponseMs,
  }) {
    return AriaLinkLatencyMetrics(
      micActivationMs: micActivationMs ?? this.micActivationMs,
      audioFinalizationMs: audioFinalizationMs ?? this.audioFinalizationMs,
      sttMs: sttMs ?? this.sttMs,
      gemmaFirstTokenMs: gemmaFirstTokenMs ?? this.gemmaFirstTokenMs,
      ttsFirstPcmMs: ttsFirstPcmMs ?? this.ttsFirstPcmMs,
      firstPlaybackMs: firstPlaybackMs ?? this.firstPlaybackMs,
      totalResponseMs: totalResponseMs ?? this.totalResponseMs,
    );
  }
}

class AriaLinkState {
  final AriaLinkWifiMethod wifiMethod;
  final AudioRoutePreference micSource;
  final AudioRoutePreference speakerSource;
  final AriaLinkVoiceStage voiceStage;
  final int activeSessionId;
  final bool isSubmitting;
  final bool isTestRecording;
  final int recordingDurationMs;
  final double recordingAmplitude;
  final List<double> waveformSamples;
  final String? lastRecordingPath;
  final int lastRecordingDurationMs;
  final String? lastRecordingSourceLabel;
  final String recognizedText;
  final String aiResponseText;
  final String? errorMessage;
  final String? activeTestStatus;
  final bool syncExpressionsEnabled;
  final bool syncActivityEnabled;
  final AriaLinkLatencyMetrics latency;

  const AriaLinkState({
    this.wifiMethod = AriaLinkWifiMethod.robotDirect,
    this.micSource = AudioRoutePreference.robot,
    this.speakerSource = AudioRoutePreference.robot,
    this.voiceStage = AriaLinkVoiceStage.ready,
    this.activeSessionId = 0,
    this.isSubmitting = false,
    this.isTestRecording = false,
    this.recordingDurationMs = 0,
    this.recordingAmplitude = 0.0,
    this.waveformSamples = const [],
    this.lastRecordingPath,
    this.lastRecordingDurationMs = 0,
    this.lastRecordingSourceLabel,
    this.recognizedText = '',
    this.aiResponseText = '',
    this.errorMessage,
    this.activeTestStatus,
    this.syncExpressionsEnabled = true,
    this.syncActivityEnabled = true,
    this.latency = const AriaLinkLatencyMetrics(),
  });

  bool get isRecording => voiceStage == AriaLinkVoiceStage.recording;
  bool get isSpeaking =>
      voiceStage == AriaLinkVoiceStage.speaking ||
      voiceStage == AriaLinkVoiceStage.ttsGenerating ||
      voiceStage == AriaLinkVoiceStage.buffering;
  bool get isBusy =>
      isRecording ||
      isSubmitting ||
      isTestRecording ||
      voiceStage == AriaLinkVoiceStage.audioReceived ||
      voiceStage == AriaLinkVoiceStage.recognizing ||
      voiceStage == AriaLinkVoiceStage.thinking ||
      isSpeaking;

  AriaLinkState copyWith({
    AriaLinkWifiMethod? wifiMethod,
    AudioRoutePreference? micSource,
    AudioRoutePreference? speakerSource,
    AriaLinkVoiceStage? voiceStage,
    int? activeSessionId,
    bool? isSubmitting,
    bool? isTestRecording,
    int? recordingDurationMs,
    double? recordingAmplitude,
    List<double>? waveformSamples,
    String? lastRecordingPath,
    bool clearLastRecording = false,
    int? lastRecordingDurationMs,
    String? lastRecordingSourceLabel,
    String? recognizedText,
    String? aiResponseText,
    String? errorMessage,
    bool clearError = false,
    String? activeTestStatus,
    bool clearTestStatus = false,
    bool? syncExpressionsEnabled,
    bool? syncActivityEnabled,
    AriaLinkLatencyMetrics? latency,
  }) {
    return AriaLinkState(
      wifiMethod: wifiMethod ?? this.wifiMethod,
      micSource: micSource ?? this.micSource,
      speakerSource: speakerSource ?? this.speakerSource,
      voiceStage: voiceStage ?? this.voiceStage,
      activeSessionId: activeSessionId ?? this.activeSessionId,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      isTestRecording: isTestRecording ?? this.isTestRecording,
      recordingDurationMs: recordingDurationMs ?? this.recordingDurationMs,
      recordingAmplitude: recordingAmplitude ?? this.recordingAmplitude,
      waveformSamples: waveformSamples ?? this.waveformSamples,
      lastRecordingPath: clearLastRecording
          ? null
          : (lastRecordingPath ?? this.lastRecordingPath),
      lastRecordingDurationMs: clearLastRecording
          ? 0
          : (lastRecordingDurationMs ?? this.lastRecordingDurationMs),
      lastRecordingSourceLabel: clearLastRecording
          ? null
          : (lastRecordingSourceLabel ?? this.lastRecordingSourceLabel),
      recognizedText: recognizedText ?? this.recognizedText,
      aiResponseText: aiResponseText ?? this.aiResponseText,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      activeTestStatus: clearTestStatus
          ? null
          : (activeTestStatus ?? this.activeTestStatus),
      syncExpressionsEnabled:
          syncExpressionsEnabled ?? this.syncExpressionsEnabled,
      syncActivityEnabled: syncActivityEnabled ?? this.syncActivityEnabled,
      latency: latency ?? this.latency,
    );
  }
}
