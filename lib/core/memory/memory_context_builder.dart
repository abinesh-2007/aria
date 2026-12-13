import '../ai/ai_mode.dart';
import '../ai/ai_prompt_manager.dart';
import '../ai/language_style_detector.dart';
import 'memory_item.dart';
import 'memory_retriever.dart';
import 'memory_settings.dart';

/// Builds mode-specific system prompts enriched with relevant approved local memories,
/// active multilingual adaptation, and personalization preferences without leaking cross-mode context.
class MemoryContextBuilder {
  final AiPromptManager _promptManager;
  final MemoryRetriever _retriever;

  const MemoryContextBuilder({
    AiPromptManager promptManager = const AiPromptManager(),
    MemoryRetriever retriever = const MemoryRetriever(),
  }) : _promptManager = promptManager,
       _retriever = retriever;

  /// Resolves relevant memories and constructs the effective system prompt for [mode].
  BuiltPromptWithMemory buildPrompt({
    required AiMode mode,
    required PromptConfiguration promptConfig,
    required String userQuery,
    required List<MemoryItem> allMemories,
    required MemorySettings settings,
    ConversationLanguageStyle? detectedStyle,
  }) {
    final baseSystemPrompt = _promptManager.getSystemPrompt(
      mode: mode,
      config: promptConfig,
      detectedStyle: detectedStyle,
    );

    if (!settings.memoryEnabled) {
      return BuiltPromptWithMemory(
        systemPrompt: baseSystemPrompt,
        retrievedMemories: const [],
      );
    }

    final relevant = _retriever.retrieveRelevant(
      query: userQuery,
      mode: mode,
      allMemories: allMemories,
      settings: settings,
    );

    final buffer = StringBuffer(baseSystemPrompt);
    buffer.writeln();
    buffer.writeln();
    buffer.writeln('Personalization Preferences:');
    buffer.writeln('- Response length: ${settings.preferredResponseLength}.');
    if (mode == AiMode.aiChat) {
      buffer.writeln(
        '- Explanation style: ${settings.preferredExplanationStyle}.',
      );
    }

    if (relevant.isNotEmpty) {
      buffer.writeln();
      buffer.writeln(
        'Relevant Approved User Context (use naturally only if helpful; never invent facts or claim to see an image that is not currently attached):',
      );
      for (final memory in relevant) {
        if (memory.isVisual) {
          final src = memory.sourceAttachmentName != null
              ? ' (${memory.sourceAttachmentName})'
              : '';
          buffer.writeln('- [Visual Memory$src] ${memory.content}');
        } else {
          buffer.writeln('- ${memory.content}');
        }
      }
    }

    return BuiltPromptWithMemory(
      systemPrompt: buffer.toString().trim(),
      retrievedMemories: relevant,
    );
  }
}

class BuiltPromptWithMemory {
  final String systemPrompt;
  final List<MemoryItem> retrievedMemories;

  const BuiltPromptWithMemory({
    required this.systemPrompt,
    required this.retrievedMemories,
  });
}
