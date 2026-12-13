/// User-controlled privacy, consent, and personalization preferences for local memory.
class MemorySettings {
  final bool memoryEnabled;
  final bool autoSuggestMemories;
  final bool requireApproval;
  final bool visualMemoryEnabled;
  final String preferredResponseLength;
  final String preferredExplanationStyle;

  const MemorySettings({
    this.memoryEnabled = true,
    this.autoSuggestMemories = true,
    this.requireApproval = true,
    this.visualMemoryEnabled = true,
    this.preferredResponseLength = 'Balanced',
    this.preferredExplanationStyle = 'Clear with examples',
  });

  MemorySettings copyWith({
    bool? memoryEnabled,
    bool? autoSuggestMemories,
    bool? requireApproval,
    bool? visualMemoryEnabled,
    String? preferredResponseLength,
    String? preferredExplanationStyle,
  }) {
    return MemorySettings(
      memoryEnabled: memoryEnabled ?? this.memoryEnabled,
      autoSuggestMemories: autoSuggestMemories ?? this.autoSuggestMemories,
      requireApproval: requireApproval ?? this.requireApproval,
      visualMemoryEnabled: visualMemoryEnabled ?? this.visualMemoryEnabled,
      preferredResponseLength:
          preferredResponseLength ?? this.preferredResponseLength,
      preferredExplanationStyle:
          preferredExplanationStyle ?? this.preferredExplanationStyle,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'memoryEnabled': memoryEnabled,
      'autoSuggestMemories': autoSuggestMemories,
      'requireApproval': requireApproval,
      'visualMemoryEnabled': visualMemoryEnabled,
      'preferredResponseLength': preferredResponseLength,
      'preferredExplanationStyle': preferredExplanationStyle,
    };
  }

  factory MemorySettings.fromJson(Map<String, dynamic> json) {
    return MemorySettings(
      memoryEnabled: json['memoryEnabled'] as bool? ?? true,
      autoSuggestMemories: json['autoSuggestMemories'] as bool? ?? true,
      requireApproval: json['requireApproval'] as bool? ?? true,
      visualMemoryEnabled: json['visualMemoryEnabled'] as bool? ?? true,
      preferredResponseLength:
          json['preferredResponseLength'] as String? ?? 'Balanced',
      preferredExplanationStyle:
          json['preferredExplanationStyle'] as String? ?? 'Clear with examples',
    );
  }
}
