/// Standardized response structure from local on-device AI inference.
class AiResponse {
  final String text;
  final int latencyMs;
  final int tokensGenerated;
  final bool isSuccess;
  final String? errorMessage;

  const AiResponse({
    required this.text,
    this.latencyMs = 0,
    this.tokensGenerated = 0,
    this.isSuccess = true,
    this.errorMessage,
  });

  factory AiResponse.failure(String error) {
    return AiResponse(text: '', isSuccess: false, errorMessage: error);
  }

  factory AiResponse.fromMap(Map<dynamic, dynamic> map) {
    final success = map['success'] as bool? ?? false;
    if (!success) {
      return AiResponse.failure(map['error'] as String? ?? 'Inference error');
    }
    return AiResponse(
      text: map['text'] as String? ?? '',
      latencyMs: (map['latencyMs'] as num?)?.toInt() ?? 0,
      tokensGenerated: (map['tokensGenerated'] as num?)?.toInt() ?? 0,
      isSuccess: true,
    );
  }
}
