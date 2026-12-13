/// Voice Foundation Models for Phase 7 Audio Capture, Playback, and Speech-to-Text.
library;

import 'stt_interface.dart';
import 'tts_interface.dart';

/// High-level recording states for voice capture.
enum VoiceRecordingStatus {
  idle,
  requestingPermission,
  permissionDenied,
  permissionPermanentlyDenied,
  recording,
  stopping,
  transcribing,
  previewingTranscript,
  cancelled,
  interrupted,
  error,
}

/// System microphone permission status.
enum AudioPermissionStatus {
  granted,
  denied,
  permanentlyDenied,
  undetermined;

  static AudioPermissionStatus fromString(String? value) {
    switch (value?.toLowerCase()) {
      case 'granted':
        return AudioPermissionStatus.granted;
      case 'permanentlydenied':
        return AudioPermissionStatus.permanentlyDenied;
      case 'denied':
      default:
        return AudioPermissionStatus.denied;
    }
  }
}

/// Playback states for native AudioTrack streaming and file playback.
enum AudioPlaybackStatus {
  idle,
  buffering,
  playing,
  paused,
  stopped,
  completed,
  interrupted,
  error;

  static AudioPlaybackStatus fromString(String? value) {
    switch (value?.toLowerCase()) {
      case 'buffering':
        return AudioPlaybackStatus.buffering;
      case 'playing':
        return AudioPlaybackStatus.playing;
      case 'paused':
        return AudioPlaybackStatus.paused;
      case 'stopped':
        return AudioPlaybackStatus.stopped;
      case 'completed':
        return AudioPlaybackStatus.completed;
      case 'interrupted':
        return AudioPlaybackStatus.interrupted;
      case 'error':
        return AudioPlaybackStatus.error;
      case 'idle':
      default:
        return AudioPlaybackStatus.idle;
    }
  }
}

/// Metadata and file details for a completed or active audio recording.
class AudioRecordingResult {
  final String filePath;
  final int durationMs;
  final int fileSizeBytes;
  final int sampleRate;
  final int channels;
  final String format;

  const AudioRecordingResult({
    required this.filePath,
    required this.durationMs,
    required this.fileSizeBytes,
    this.sampleRate = 16000,
    this.channels = 1,
    this.format = 'wav',
  });

  Map<String, dynamic> toMap() => {
    'filePath': filePath,
    'durationMs': durationMs,
    'fileSizeBytes': fileSizeBytes,
    'sampleRate': sampleRate,
    'channels': channels,
    'format': format,
  };

  factory AudioRecordingResult.fromMap(Map<dynamic, dynamic> map) {
    return AudioRecordingResult(
      filePath: map['filePath'] as String? ?? '',
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      fileSizeBytes: (map['fileSizeBytes'] as num?)?.toInt() ?? 0,
      sampleRate: (map['sampleRate'] as num?)?.toInt() ?? 16000,
      channels: (map['channels'] as num?)?.toInt() ?? 1,
      format: map['format'] as String? ?? 'wav',
    );
  }

  @override
  String toString() =>
      'AudioRecordingResult(path: $filePath, duration: ${durationMs}ms, size: ${fileSizeBytes}B)';
}

/// Periodic progress event emitted during audio capture.
class AudioProgressEvent {
  final int durationMs;
  final double amplitude;

  const AudioProgressEvent({required this.durationMs, required this.amplitude});

  factory AudioProgressEvent.fromMap(Map<dynamic, dynamic> map) {
    return AudioProgressEvent(
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      amplitude: (map['amplitude'] as num?)?.toDouble() ?? 0.0,
    );
  }

  @override
  String toString() =>
      'AudioProgressEvent(duration: ${durationMs}ms, amp: ${amplitude.toStringAsFixed(2)})';
}

/// Aggregate state for the voice interaction system in a specific mode.
class VoiceState {
  final VoiceRecordingStatus recordingStatus;
  final int recordingDurationMs;
  final double recordingAmplitude;
  final AudioPlaybackStatus playbackStatus;
  final AudioRecordingResult? lastRecordingResult;
  final String? errorMessage;
  final bool isSpeaking;
  final String? pendingTranscript;
  final String? detectedLanguage;
  final SttLanguage selectedLanguage;
  final TtsVoiceConfig? ttsVoiceConfig;
  final String? currentSpokenText;
  final String? currentSpokenMessageId;
  final bool isTtsSpeaking;

  const VoiceState({
    this.recordingStatus = VoiceRecordingStatus.idle,
    this.recordingDurationMs = 0,
    this.recordingAmplitude = 0.0,
    this.playbackStatus = AudioPlaybackStatus.idle,
    this.lastRecordingResult,
    this.errorMessage,
    this.isSpeaking = false,
    this.pendingTranscript,
    this.detectedLanguage,
    this.selectedLanguage = SttLanguage.auto,
    this.ttsVoiceConfig,
    this.currentSpokenText,
    this.currentSpokenMessageId,
    this.isTtsSpeaking = false,
  });

  bool get isRecording => recordingStatus == VoiceRecordingStatus.recording;
  bool get isPlaying => playbackStatus == AudioPlaybackStatus.playing;
  bool get isTranscribing =>
      recordingStatus == VoiceRecordingStatus.transcribing;
  bool get hasPendingTranscript =>
      pendingTranscript != null && pendingTranscript!.trim().isNotEmpty;
  bool get isPreviewingTranscript =>
      recordingStatus == VoiceRecordingStatus.previewingTranscript;

  VoiceState copyWith({
    VoiceRecordingStatus? recordingStatus,
    int? recordingDurationMs,
    double? recordingAmplitude,
    AudioPlaybackStatus? playbackStatus,
    AudioRecordingResult? lastRecordingResult,
    bool clearRecordingResult = false,
    String? errorMessage,
    bool clearError = false,
    bool? isSpeaking,
    String? pendingTranscript,
    bool clearPendingTranscript = false,
    String? detectedLanguage,
    bool clearDetectedLanguage = false,
    SttLanguage? selectedLanguage,
    TtsVoiceConfig? ttsVoiceConfig,
    String? currentSpokenText,
    bool clearCurrentSpokenText = false,
    String? currentSpokenMessageId,
    bool clearCurrentSpokenMessageId = false,
    bool? isTtsSpeaking,
  }) {
    return VoiceState(
      recordingStatus: recordingStatus ?? this.recordingStatus,
      recordingDurationMs: recordingDurationMs ?? this.recordingDurationMs,
      recordingAmplitude: recordingAmplitude ?? this.recordingAmplitude,
      playbackStatus: playbackStatus ?? this.playbackStatus,
      lastRecordingResult: clearRecordingResult
          ? null
          : (lastRecordingResult ?? this.lastRecordingResult),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isSpeaking: isSpeaking ?? this.isSpeaking,
      pendingTranscript: clearPendingTranscript
          ? null
          : (pendingTranscript ?? this.pendingTranscript),
      detectedLanguage: clearDetectedLanguage
          ? null
          : (detectedLanguage ?? this.detectedLanguage),
      selectedLanguage: selectedLanguage ?? this.selectedLanguage,
      ttsVoiceConfig: ttsVoiceConfig ?? this.ttsVoiceConfig,
      currentSpokenText: clearCurrentSpokenText
          ? null
          : (currentSpokenText ?? this.currentSpokenText),
      currentSpokenMessageId: clearCurrentSpokenMessageId
          ? null
          : (currentSpokenMessageId ?? this.currentSpokenMessageId),
      isTtsSpeaking: isTtsSpeaking ?? this.isTtsSpeaking,
    );
  }
}
