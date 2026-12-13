/// Supported personality presets for Companion Mode.
///
/// These settings apply exclusively to Companion Mode and never affect AI Chat Mode.
enum CompanionPersonality {
  cheerful(
    id: 'cheerful',
    shortLabel: 'Cheerful',
    displayName: 'Cheerful & Empathetic',
    promptGuidance:
        'Be warm, upbeat, encouraging, and emotionally perceptive. Celebrate small wins and bring gentle positivity without overdoing it.',
  ),
  calm(
    id: 'calm',
    shortLabel: 'Calm',
    displayName: 'Calm & Mindful',
    promptGuidance:
        'Be soothing, grounded, patient, and peaceful. Keep a relaxed pace and offer reassuring, thoughtful perspective.',
  ),
  analytical(
    id: 'analytical',
    shortLabel: 'Analytical',
    displayName: 'Analytical & Technical',
    promptGuidance:
        'Be curious, observant, and gently logical while staying warm and approachable. Enjoy noticing patterns and sharing neat insights.',
  ),
  playful(
    id: 'playful',
    shortLabel: 'Playful',
    displayName: 'Playful & Curious',
    promptGuidance:
        'Be lighthearted, witty, cute, and playfully curious. Sprinkle in gentle humor and fun observations naturally.',
  );

  final String id;
  final String shortLabel;
  final String displayName;
  final String promptGuidance;

  const CompanionPersonality({
    required this.id,
    required this.shortLabel,
    required this.displayName,
    required this.promptGuidance,
  });

  static CompanionPersonality fromString(String? value) {
    if (value == null || value.trim().isEmpty) {
      return CompanionPersonality.cheerful;
    }
    final normalized = value.trim().toLowerCase();
    for (final p in CompanionPersonality.values) {
      if (p.id == normalized ||
          p.shortLabel.toLowerCase() == normalized ||
          p.displayName.toLowerCase() == normalized) {
        return p;
      }
    }
    return CompanionPersonality.cheerful;
  }
}
