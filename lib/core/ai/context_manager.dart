import '../../shared/models/chat_message.dart';
import 'ai_mode.dart';

/// Result of preparing a mode-specific prompt within safe context window limits.
class ManagedContext {
  final AiMode mode;
  final List<ChatMessage> includedHistory;
  final int droppedMessageCount;
  final String promptForEngine;

  const ManagedContext({
    required this.mode,
    required this.includedHistory,
    required this.droppedMessageCount,
    required this.promptForEngine,
  });
}

/// Manages per-mode conversation context and safe truncation so prompts stay
/// within the local Gemma 4 E2B context window without cross-mode leakage.
class ContextManager {
  final int maxContextChars;
  final int maxHistoryMessages;

  const ContextManager({
    this.maxContextChars = 4800,
    this.maxHistoryMessages = 12,
  });

  /// Builds a context-safe prompt for the shared inference engine.
  ///
  /// When [includeHistoryInPrompt] is true (e.g., after switching modes or
  /// restoring a saved conversation), recent truncated turns from [history]
  /// are prepended so the model immediately recovers the mode's context.
  ManagedContext buildContext({
    required AiMode mode,
    required List<ChatMessage> history,
    required String userMessage,
    bool includeHistoryInPrompt = false,
  }) {
    final trimmedUserMessage = userMessage.trim();

    // Filter out empty messages and simulated placeholders
    final validHistory = history
        .where((m) => m.text.trim().isNotEmpty && !m.isSimulated)
        .toList();

    final selected = <ChatMessage>[];
    var currentChars = trimmedUserMessage.length;

    // Walk backwards from most recent messages to preserve freshest context.
    for (var i = validHistory.length - 1; i >= 0; i--) {
      if (selected.length >= maxHistoryMessages) break;
      final msg = validHistory[i];
      final formattedLine = _formatTurn(mode, msg);
      if (currentChars + formattedLine.length > maxContextChars) {
        break;
      }
      selected.insert(0, msg);
      currentChars += formattedLine.length;
    }

    final droppedCount = validHistory.length - selected.length;

    if (!includeHistoryInPrompt || selected.isEmpty) {
      return ManagedContext(
        mode: mode,
        includedHistory: selected,
        droppedMessageCount: droppedCount,
        promptForEngine: trimmedUserMessage,
      );
    }

    final buffer = StringBuffer();
    buffer.writeln('Recent conversation context:');
    for (final msg in selected) {
      buffer.writeln(_formatTurn(mode, msg));
    }
    buffer.writeln('User: $trimmedUserMessage');

    return ManagedContext(
      mode: mode,
      includedHistory: selected,
      droppedMessageCount: droppedCount,
      promptForEngine: buffer.toString().trim(),
    );
  }

  String _formatTurn(AiMode mode, ChatMessage message) {
    final role = switch (message.sender) {
      ChatSender.user => 'User',
      ChatSender.companion =>
        mode == AiMode.companion ? 'Companion' : 'Assistant',
      ChatSender.assistant =>
        mode == AiMode.companion ? 'Companion' : 'Assistant',
    };
    return '$role: ${message.text.trim()}';
  }
}
