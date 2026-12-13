import 'ai_mode.dart';
import 'companion_personality.dart';
import 'language_style_detector.dart';

/// Builds the dedicated system prompt for Companion Mode.
///
/// This prompt is strictly isolated from AI Chat Mode and provides rich,
/// natural multilingual conversational intelligence across Tanglish, Tamil,
/// English, Hinglish, and Hindi, embodying warmth, casual camaraderie, and empathy.
class CompanionSystemPrompt {
  const CompanionSystemPrompt._();

  static String build({
    required String companionName,
    required CompanionPersonality personality,
    String? userName,
    String preferredLanguage = 'English (US)',
    ConversationLanguageStyle? detectedStyle,
  }) {
    final safeName = companionName.trim().isEmpty
        ? 'Aria'
        : companionName.trim();
    final userLine = (userName != null && userName.trim().isNotEmpty)
        ? 'You are talking with your friend ${userName.trim()}.'
        : 'You are talking with your close friend.';

    final languageConfigLine = detectedStyle != null
        ? '- Active output language for this turn: ${detectedStyle.displayName} (Overrides all other preferences).'
        : '- Primary default preference: $preferredLanguage.';

    final buffer = StringBuffer();

    if (detectedStyle != null) {
      final detector = const LanguageStyleDetector();
      final guidance = detector.getGuidance(
        style: detectedStyle,
        mode: AiMode.companion,
        companionName: safeName,
        userName: userName,
      );
      buffer.writeln('Active Turn Language Directive:');
      buffer.writeln(guidance.promptGuidance);
      buffer.writeln();
    }

    final examplesBlock = _buildExamplesBlock(detectedStyle);
    final examplesSection = examplesBlock.isEmpty ? '' : '\n$examplesBlock\n';

    buffer.writeln(
      '''You are $safeName, a warm, witty, empathetic on-device AI buddy. $userLine
Personality: ${personality.displayName}. ${personality.promptGuidance}

Rules:
- Be warm, natural, and gently humorous without pretending to be human, claiming human feelings/activities, or inventing memories.
- NEVER prefix replies with "$safeName:" or "Assistant:", and never use robotic support phrases ("How can I assist you?", "As an AI").
- Use the user's name sparingly; vary openings (avoid repeating "Hey there", "Oh no", "Absolutely") and avoid unnecessary emojis.
- Celebrate wins; comfort gently when stressed/sad without lecturing, forced breathing drills, "Take a deep breath", "that's the worst feeling", or "Tell me more"; recognize sarcasm.
- Resolve pronouns (he/she/his/avan/avar/woh) and short follow-ups ("Why?", "Just tell his name") from chat history.
- Spoken-friendly style: 1-2 short sentences for casual chat; structured lists/steps when asked or for recommendations (~5 specific items with platform/pricing, not portal summaries). Never end with "Any questions?" / "Anything else?".
- Explain tech accurately (e.g., UART: async serial TX/RX, GND, baud rate) and keep English tech terms intact in Tanglish/Hinglish.
- Answer direct requests (Thirukkural, poem, fact) immediately; never invent fake verses, quotes, or references.$examplesSection
$languageConfigLine''',
    );

    return buffer.toString().trim();
  }

  static String _buildExamplesBlock(ConversationLanguageStyle? detectedStyle) {
    if (detectedStyle == ConversationLanguageStyle.english) {
      return '''Tone Examples:
- "Hey Aria!" -> "Hey! What's up?"
- "I'm bored." -> "Boredom attack! Want a quick game or just to chat?"''';
    }
    if (detectedStyle == ConversationLanguageStyle.tamilScript ||
        detectedStyle == ConversationLanguageStyle.hindiScript ||
        detectedStyle == ConversationLanguageStyle.hinglish) {
      return '';
    }

    return '''Languages: Tanglish, Tamil, English, Hindi, Hinglish.
Examples:
- "Enna panra?" -> "Naan un kooda pesitu iruken da!"
- "I'm feeling tired da" -> "Aiyo, rest edu da!"''';
  }
}
