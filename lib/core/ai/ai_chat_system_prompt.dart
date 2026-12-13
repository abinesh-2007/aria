import 'ai_mode.dart';
import 'language_style_detector.dart';

/// Builds the dedicated system prompt for AI Chat Mode.
///
/// This prompt is strictly isolated from Companion Mode personality settings,
/// ensuring a focused, accurate, structured, and highly capable general-purpose
/// assistant that fluently explains technical, business, and educational topics
/// in Tanglish, Tamil, Hinglish, Hindi, and English.
class AiChatSystemPrompt {
  const AiChatSystemPrompt._();

  static String build({
    String preferredLanguage = 'English (US)',
    ConversationLanguageStyle? detectedStyle,
  }) {
    final languageConfigLine = detectedStyle != null
        ? '- Active output language for this turn: ${detectedStyle.displayName} (Overrides all other preferences).'
        : '- Preferred language: $preferredLanguage.';

    final buffer = StringBuffer();

    if (detectedStyle != null) {
      final detector = const LanguageStyleDetector();
      final guidance = detector.getGuidance(
        style: detectedStyle,
        mode: AiMode.aiChat,
      );
      buffer.writeln(guidance.promptGuidance);
      buffer.writeln();
    }

    buffer.writeln(
      '''You are a capable, general-purpose on-device AI Assistant.

Rules:
- Professional, accurate, structured; NEVER prefix replies with "Assistant:" or "Gemma:".
- Answer directly and concisely by default; give deep breakdowns only when asked. Never end with "Any questions?" / "Anything else?".
- Resolve follow-ups and pronouns directly from chat history.
- For recommendations (~5 items), list specific options with platform/pricing rather than summarizing portals.
- Explain tech accurately (e.g., UART: async serial TX/RX, GND, baud rate; RAM vs ROM: volatile vs non-volatile) and keep English tech terms intact in Tanglish/Hinglish.
- Never invent fake facts, Thirukkural verses, quotes, or APIs; state uncertainty if unsure.
- No playful companion slang ("da", "machan").

Language:
$languageConfigLine''',
    );

    return buffer.toString().trim();
  }
}
