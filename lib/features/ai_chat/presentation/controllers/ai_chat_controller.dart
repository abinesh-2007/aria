import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/ai/ai_mode.dart';
import '../../../../core/ai/mode_chat_state.dart';
import '../../../../shared/models/chat_message.dart';

final aiChatProvider = NotifierProvider<AIChatNotifier, ModeChatState>(() {
  return AIChatNotifier();
});

/// Independent controller for AI Chat Mode (general-purpose intelligent assistant).
class AIChatNotifier extends BaseModeChatNotifier {
  @override
  AiMode get aiMode => AiMode.aiChat;

  @override
  ChatSender get botSender => ChatSender.assistant;

  @override
  String get defaultTitle => 'New Assistant Chat';

  @override
  List<ChatMessage> buildInitialMessages() {
    return [
      ChatMessage(
        id: 'ai_chat_welcome_1',
        text:
            'Greetings. I am your local AI Assistant running on Gemma 4 E2B without cloud telemetry. Ask me about coding, engineering, study topics, or analysis.',
        sender: ChatSender.assistant,
        timestamp: DateTime.now().subtract(const Duration(minutes: 10)),
      ),
    ];
  }
}
