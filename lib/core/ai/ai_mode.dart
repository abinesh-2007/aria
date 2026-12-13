/// Identifies the two independent AI operating modes sharing the local Gemma engine.
enum AiMode {
  companion(id: 'companion', displayName: 'Companion Mode'),
  aiChat(id: 'ai_chat', displayName: 'AI Chat Mode');

  final String id;
  final String displayName;

  const AiMode({required this.id, required this.displayName});
}
