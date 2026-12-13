/// Categories for structured local long-term memories.
enum MemoryCategory {
  identity('identity', 'Identity'),
  educationCareer('education_career', 'Education & Career'),
  interestsProjects('interests_projects', 'Projects & Interests'),
  preferences('preferences', 'Preferences'),
  companionNote('companion_note', 'Companion Note'),
  technicalContext('technical_context', 'Technical'),
  visualMemory('visual_memory', 'Visual Memory');

  final String id;
  final String label;

  const MemoryCategory(this.id, this.label);

  static MemoryCategory fromId(String? id) {
    for (final cat in MemoryCategory.values) {
      if (cat.id == id) return cat;
    }
    return MemoryCategory.preferences;
  }
}

/// Visibility boundary for a memory record across the two AI modes.
enum MemoryScope {
  shared('shared', 'Shared'),
  companionOnly('companion_only', 'Companion Only'),
  aiChatOnly('ai_chat_only', 'AI Chat Only');

  final String id;
  final String label;

  const MemoryScope(this.id, this.label);

  static MemoryScope fromId(String? id) {
    for (final scope in MemoryScope.values) {
      if (scope.id == id) return scope;
    }
    return MemoryScope.shared;
  }
}

/// Lifecycle approval status for privacy-first memory consent.
enum MemoryStatus {
  approved('approved'),
  pendingReview('pending_review'),
  rejected('rejected');

  final String id;

  const MemoryStatus(this.id);

  static MemoryStatus fromId(String? id) {
    for (final status in MemoryStatus.values) {
      if (status.id == id) return status;
    }
    return MemoryStatus.approved;
  }
}
