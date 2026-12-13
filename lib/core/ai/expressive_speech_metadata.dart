import '../voice/tts_interface.dart';

/// Lightweight, structured, and backward-compatible speech metadata
/// representing emotional delivery, pacing, intonation, and pauses for TTS.
///
/// This does not replace or modify the existing offline TTS engine; it provides
/// an extensible representation to support expressive voice synthesis in future TTS work.
class ExpressiveSpeechMetadata {
  final VoiceEmotion emotion;
  final SpeakingStyle style;
  final double pace;
  final double pitch;
  final List<PauseInstruction> pauses;
  final String? deliveryNote;

  const ExpressiveSpeechMetadata({
    this.emotion = VoiceEmotion.neutral,
    this.style = SpeakingStyle.conversational,
    this.pace = 1.0,
    this.pitch = 1.0,
    this.pauses = const [],
    this.deliveryNote,
  });

  Map<String, dynamic> toJson() => {
    'emotion': emotion.name,
    'style': style.name,
    'pace': pace,
    'pitch': pitch,
    if (pauses.isNotEmpty) 'pauses': pauses.map((p) => p.toMap()).toList(),
    if (deliveryNote != null) 'deliveryNote': deliveryNote,
  };

  factory ExpressiveSpeechMetadata.fromJson(Map<String, dynamic> json) {
    final rawPauses = json['pauses'];
    final pausesList = rawPauses is List
        ? rawPauses
              .whereType<Map>()
              .map((p) => PauseInstruction.fromMap(p))
              .toList()
        : const <PauseInstruction>[];

    return ExpressiveSpeechMetadata(
      emotion: VoiceEmotion.fromString(json['emotion'] as String?),
      style: SpeakingStyle.fromString(json['style'] as String?),
      pace: (json['pace'] as num?)?.toDouble() ?? 1.0,
      pitch: (json['pitch'] as num?)?.toDouble() ?? 1.0,
      pauses: pausesList,
      deliveryNote: json['deliveryNote'] as String?,
    );
  }

  ExpressiveSpeechMetadata copyWith({
    VoiceEmotion? emotion,
    SpeakingStyle? style,
    double? pace,
    double? pitch,
    List<PauseInstruction>? pauses,
    String? deliveryNote,
  }) {
    return ExpressiveSpeechMetadata(
      emotion: emotion ?? this.emotion,
      style: style ?? this.style,
      pace: pace ?? this.pace,
      pitch: pitch ?? this.pitch,
      pauses: pauses ?? this.pauses,
      deliveryNote: deliveryNote ?? this.deliveryNote,
    );
  }
}
