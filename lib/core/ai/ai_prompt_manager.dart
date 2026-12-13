import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../shared/providers/shared_providers.dart';
import 'ai_chat_system_prompt.dart';
import 'ai_mode.dart';
import 'companion_personality.dart';
import 'companion_system_prompt.dart';
import 'language_style_detector.dart';

/// Immutable snapshot of configuration used to resolve mode-specific prompts.
class PromptConfiguration {
  final String companionName;
  final CompanionPersonality companionPersonality;
  final String? userName;
  final String preferredLanguage;

  const PromptConfiguration({
    this.companionName = 'Aria',
    this.companionPersonality = CompanionPersonality.cheerful,
    this.userName,
    this.preferredLanguage = 'English (US)',
  });
}

/// Central prompt selector ensuring strict isolation between Companion Mode
/// and AI Chat Mode system instructions.
class AiPromptManager {
  const AiPromptManager();

  String getSystemPrompt({
    required AiMode mode,
    PromptConfiguration config = const PromptConfiguration(),
    ConversationLanguageStyle? detectedStyle,
  }) {
    switch (mode) {
      case AiMode.companion:
        return CompanionSystemPrompt.build(
          companionName: config.companionName,
          personality: config.companionPersonality,
          userName: config.userName,
          preferredLanguage: config.preferredLanguage,
          detectedStyle: detectedStyle,
        );
      case AiMode.aiChat:
        return AiChatSystemPrompt.build(
          preferredLanguage: config.preferredLanguage,
          detectedStyle: detectedStyle,
        );
    }
  }
}

final aiPromptManagerProvider = Provider<AiPromptManager>((ref) {
  return const AiPromptManager();
});

final promptConfigurationProvider = Provider<PromptConfiguration>((ref) {
  final profile = ref.watch(currentUserProvider);
  return PromptConfiguration(
    companionName: profile?.companionNickname ?? 'Aria',
    companionPersonality: CompanionPersonality.fromString(
      profile?.companionPersonality,
    ),
    userName: profile?.displayName,
    preferredLanguage: profile?.preferredLanguage ?? 'English (US)',
  );
});
