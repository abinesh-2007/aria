/// Provider-Independent Expressive TTS Interface.
///
/// Designed to support natural, human-like voice synthesis with expressive
/// intonation, prosody, pauses, emotions, and multi-language support (Tamil,
/// Tanglish, Hindi, English).
///
/// Decoupled from any single engine so that Piper, Sherpa-ONNX, Kokoro, or
/// Android system TTS can be plugged in seamlessly.
library;

import 'dart:typed_data';
import 'voice_state_models.dart';

/// Target emotional tone for expressive voice synthesis.
enum VoiceEmotion {
  neutral,
  friendly,
  happy,
  excited,
  surprised,
  sad,
  calm,
  reassuring,
  playful,
  curious,
  empathetic;

  static VoiceEmotion fromString(String? value) {
    return VoiceEmotion.values.firstWhere(
      (e) => e.name.toLowerCase() == value?.toLowerCase(),
      orElse: () => VoiceEmotion.neutral,
    );
  }
}

/// Overall delivery style of the synthesized voice.
enum SpeakingStyle {
  conversational,
  storytelling,
  informative,
  formal;

  static SpeakingStyle fromString(String? value) {
    return SpeakingStyle.values.firstWhere(
      (s) => s.name.toLowerCase() == value?.toLowerCase(),
      orElse: () => SpeakingStyle.conversational,
    );
  }
}

/// Explicit pause insertion instruction to simulate natural breathing and rhythm.
class PauseInstruction {
  final int afterWordIndex;
  final int durationMs;

  const PauseInstruction({
    required this.afterWordIndex,
    required this.durationMs,
  });

  Map<String, dynamic> toMap() => {
    'afterWordIndex': afterWordIndex,
    'durationMs': durationMs,
  };

  factory PauseInstruction.fromMap(Map<dynamic, dynamic> map) {
    return PauseInstruction(
      afterWordIndex: (map['afterWordIndex'] as num?)?.toInt() ?? 0,
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 200,
    );
  }
}

/// Request configuration for an expressive speech synthesis task.
class TtsSynthesisRequest {
  final String text;
  final String language; // 'ta', 'tanglish', 'hi', 'en'
  final VoiceEmotion emotion;
  final SpeakingStyle style;
  final double speed; // 0.5 to 2.0 (default 1.0)
  final double pitch; // 0.5 to 2.0 (default 1.0)
  final List<String> emphasisWords;
  final List<PauseInstruction> pauseInstructions;

  const TtsSynthesisRequest({
    required this.text,
    this.language = 'en',
    this.emotion = VoiceEmotion.neutral,
    this.style = SpeakingStyle.conversational,
    this.speed = 1.0,
    this.pitch = 1.0,
    this.emphasisWords = const [],
    this.pauseInstructions = const [],
  });

  Map<String, dynamic> toMap() => {
    'text': text,
    'language': language,
    'emotion': emotion.name,
    'style': style.name,
    'speed': speed,
    'pitch': pitch,
    'emphasisWords': emphasisWords,
    'pauseInstructions': pauseInstructions.map((p) => p.toMap()).toList(),
  };

  TtsSynthesisRequest copyWith({
    String? text,
    String? language,
    VoiceEmotion? emotion,
    SpeakingStyle? style,
    double? speed,
    double? pitch,
    List<String>? emphasisWords,
    List<PauseInstruction>? pauseInstructions,
  }) {
    return TtsSynthesisRequest(
      text: text ?? this.text,
      language: language ?? this.language,
      emotion: emotion ?? this.emotion,
      style: style ?? this.style,
      speed: speed ?? this.speed,
      pitch: pitch ?? this.pitch,
      emphasisWords: emphasisWords ?? this.emphasisWords,
      pauseInstructions: pauseInstructions ?? this.pauseInstructions,
    );
  }
}

/// A streaming chunk of synthesized raw 16-bit PCM audio.
class TtsAudioChunk {
  final Uint8List pcmBytes;
  final int chunkIndex;
  final bool isLastChunk;
  final int sampleRate;

  const TtsAudioChunk({
    required this.pcmBytes,
    required this.chunkIndex,
    required this.isLastChunk,
    this.sampleRate = 16000,
  });
}

/// Mode-specific voice configuration for expressive TTS playback.
class TtsVoiceConfig {
  final String voiceId;
  final String voiceName;
  final String language; // 'en', 'hi', 'ta', 'tanglish'
  final double speed;
  final double pitch;
  final VoiceEmotion defaultEmotion;
  final SpeakingStyle defaultStyle;
  final bool autoSpeakResponses;
  final bool voiceConversationEnabled;
  final String sttLanguage; // 'auto', 'en', 'ta', 'hi'
  final String sttModelId; // 'whisper-small-q5_1', 'whisper-base-q5_1'
  final String tamilSpeaker; // 'female', 'male'
  final String hindiSpeaker; // 'female', 'male'

  const TtsVoiceConfig({
    required this.voiceId,
    required this.voiceName,
    this.language = 'en',
    this.speed = 1.0,
    this.pitch = 1.0,
    this.defaultEmotion = VoiceEmotion.neutral,
    this.defaultStyle = SpeakingStyle.conversational,
    this.autoSpeakResponses = false,
    this.voiceConversationEnabled = true,
    this.sttLanguage = 'auto',
    this.sttModelId = 'whisper-small-q5_1',
    this.tamilSpeaker = 'female',
    this.hindiSpeaker = 'female',
  });

  Map<String, dynamic> toMap() => {
    'voiceId': voiceId,
    'voiceName': voiceName,
    'language': language,
    'speed': speed,
    'pitch': pitch,
    'defaultEmotion': defaultEmotion.name,
    'defaultStyle': defaultStyle.name,
    'autoSpeakResponses': autoSpeakResponses,
    'voiceConversationEnabled': voiceConversationEnabled,
    'sttLanguage': sttLanguage,
    'sttModelId': sttModelId,
    'tamilSpeaker': tamilSpeaker,
    'hindiSpeaker': hindiSpeaker,
  };

  factory TtsVoiceConfig.fromMap(Map<dynamic, dynamic> map) {
    return TtsVoiceConfig(
      voiceId: map['voiceId'] as String? ?? 'system_default',
      voiceName: map['voiceName'] as String? ?? 'System Voice',
      language: map['language'] as String? ?? 'en',
      speed: (map['speed'] as num?)?.toDouble() ?? 1.0,
      pitch: (map['pitch'] as num?)?.toDouble() ?? 1.0,
      defaultEmotion: VoiceEmotion.fromString(map['defaultEmotion'] as String?),
      defaultStyle: SpeakingStyle.fromString(map['defaultStyle'] as String?),
      autoSpeakResponses: map['autoSpeakResponses'] as bool? ?? false,
      voiceConversationEnabled:
          map['voiceConversationEnabled'] as bool? ?? true,
      sttLanguage: map['sttLanguage'] as String? ?? 'auto',
      sttModelId: map['sttModelId'] as String? ?? 'whisper-small-q5_1',
      tamilSpeaker: map['tamilSpeaker'] as String? ?? 'female',
      hindiSpeaker: map['hindiSpeaker'] as String? ?? 'female',
    );
  }

  TtsVoiceConfig copyWith({
    String? voiceId,
    String? voiceName,
    String? language,
    double? speed,
    double? pitch,
    VoiceEmotion? defaultEmotion,
    SpeakingStyle? defaultStyle,
    bool? autoSpeakResponses,
    bool? voiceConversationEnabled,
    String? sttLanguage,
    String? sttModelId,
    String? tamilSpeaker,
    String? hindiSpeaker,
  }) {
    return TtsVoiceConfig(
      voiceId: voiceId ?? this.voiceId,
      voiceName: voiceName ?? this.voiceName,
      language: language ?? this.language,
      speed: speed ?? this.speed,
      pitch: pitch ?? this.pitch,
      defaultEmotion: defaultEmotion ?? this.defaultEmotion,
      defaultStyle: defaultStyle ?? this.defaultStyle,
      autoSpeakResponses: autoSpeakResponses ?? this.autoSpeakResponses,
      voiceConversationEnabled:
          voiceConversationEnabled ?? this.voiceConversationEnabled,
      sttLanguage: sttLanguage ?? this.sttLanguage,
      sttModelId: sttModelId ?? this.sttModelId,
      tamilSpeaker: tamilSpeaker ?? this.tamilSpeaker,
      hindiSpeaker: hindiSpeaker ?? this.hindiSpeaker,
    );
  }
}

/// Provider-independent contract for future expressive TTS implementations.
///
/// Any engine (Piper, Sherpa-ONNX, Kokoro, Android TTS, etc.) implements this
/// contract to provide real-time streaming audio or complete audio files.
abstract class ExpressiveTtsProvider {
  /// Unique identifier of this TTS provider (e.g. 'piper_local', 'sherpa_onnx').
  String get providerId;

  /// User-facing display name.
  String get providerName;

  /// Whether the TTS model and resources are loaded and ready.
  bool get isReady;

  /// Prepares and loads model artifacts into memory.
  Future<void> initialize();

  /// Synthesizes speech incrementally as a stream of raw PCM chunks for low-latency playback.
  Stream<TtsAudioChunk> synthesizeStream(TtsSynthesisRequest request);

  /// Synthesizes complete speech and writes to a WAV/PCM file.
  Future<AudioRecordingResult> synthesizeToFile(
    TtsSynthesisRequest request,
    String outputPath,
  );

  /// Cancels any active synthesis immediately.
  Future<void> stop();

  /// Releases all model weights and native memory.
  Future<void> dispose();
}
