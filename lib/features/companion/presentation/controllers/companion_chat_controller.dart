import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/ai/ai_mode.dart';
import '../../../../core/ai/mode_chat_state.dart';
import '../../../../shared/models/chat_message.dart';
import '../../../../shared/providers/shared_providers.dart';

final companionChatProvider =
    NotifierProvider<CompanionChatNotifier, ModeChatState>(() {
      return CompanionChatNotifier();
    });

/// Independent controller for Companion Mode (friendly, personality-driven companion).
class CompanionChatNotifier extends BaseModeChatNotifier {
  @override
  AiMode get aiMode => AiMode.companion;

  @override
  ChatSender get botSender => ChatSender.companion;

  @override
  String get defaultTitle => 'Companion Chat';

  @override
  List<ChatMessage> buildInitialMessages() {
    final companionName =
        ref.read(currentUserProvider)?.companionNickname ?? 'Aria';
    return [
      ChatMessage(
        id: 'companion_welcome_1',
        text:
            'Hey there! I\'m $companionName, your on-device companion. How\'s your day going so far?',
        sender: ChatSender.companion,
        timestamp: DateTime.now().subtract(const Duration(minutes: 5)),
        isSimulated: true,
      ),
    ];
  }
}
