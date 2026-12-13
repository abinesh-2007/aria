import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../ai/ai_mode.dart';
import 'memory_category.dart';
import 'memory_extractor.dart';
import 'memory_item.dart';
import 'memory_repository.dart';
import 'memory_settings.dart';

/// Immutable UI and domain state for the local memory system.
class MemoryManagerState {
  final List<MemoryItem> items;
  final MemorySettings settings;
  final String searchQuery;
  final MemoryCategory? selectedCategory;

  const MemoryManagerState({
    this.items = const [],
    this.settings = const MemorySettings(),
    this.searchQuery = '',
    this.selectedCategory,
  });

  List<MemoryItem> get approvedMemories => items
      .where((i) => i.status == MemoryStatus.approved && !i.isExpired)
      .toList();

  List<MemoryItem> get pendingSuggestions =>
      items.where((i) => i.status == MemoryStatus.pendingReview).toList();

  List<MemoryItem> get filteredApprovedMemories {
    final query = searchQuery.trim().toLowerCase();
    return approvedMemories.where((item) {
      if (selectedCategory != null && item.category != selectedCategory) {
        return false;
      }
      if (query.isNotEmpty && !item.content.toLowerCase().contains(query)) {
        return false;
      }
      return true;
    }).toList();
  }

  MemoryItem? findById(String id) {
    for (final item in items) {
      if (item.id == id) return item;
    }
    return null;
  }

  MemoryManagerState copyWith({
    List<MemoryItem>? items,
    MemorySettings? settings,
    String? searchQuery,
    MemoryCategory? selectedCategory,
    bool clearSelectedCategory = false,
  }) {
    return MemoryManagerState(
      items: items ?? this.items,
      settings: settings ?? this.settings,
      searchQuery: searchQuery ?? this.searchQuery,
      selectedCategory: clearSelectedCategory
          ? null
          : (selectedCategory ?? this.selectedCategory),
    );
  }
}

enum AddMemoryOutcome {
  added,
  duplicateSkipped,
  blockedSensitive,
  emptyRejected,
}

final memoryManagerProvider =
    NotifierProvider<MemoryManagerNotifier, MemoryManagerState>(() {
      return MemoryManagerNotifier();
    });

/// Coordinates local memory extraction, privacy filtering, consent approval,
/// conflict resolution, and persistent storage.
class MemoryManagerNotifier extends Notifier<MemoryManagerState> {
  final MemoryExtractor _extractor = const MemoryExtractor();
  bool _hasMutatedSinceBuild = false;

  @override
  MemoryManagerState build() {
    _hasMutatedSinceBuild = false;
    Future.microtask(_restore);
    return const MemoryManagerState();
  }

  Future<void> _restore() async {
    if (!ref.mounted) return;
    final repo = ref.read(memoryRepositoryProvider);
    final snapshot = await repo.loadStore();
    if (!ref.mounted || _hasMutatedSinceBuild) return;

    state = state.copyWith(items: snapshot.items, settings: snapshot.settings);
  }

  Future<void> _persist() async {
    final repo = ref.read(memoryRepositoryProvider);
    await repo.saveStore(
      MemoryStoreSnapshot(settings: state.settings, items: state.items),
    );
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void setSelectedCategory(MemoryCategory? category) {
    if (category == null) {
      state = state.copyWith(clearSelectedCategory: true);
    } else {
      state = state.copyWith(selectedCategory: category);
    }
  }

  Future<void> updateSettings(MemorySettings settings) async {
    _hasMutatedSinceBuild = true;
    state = state.copyWith(settings: settings);
    await _persist();
  }

  /// Manually adds an approved memory record after privacy and duplicate checks.
  Future<AddMemoryOutcome> addMemoryManual({
    required String content,
    required MemoryCategory category,
    MemoryScope scope = MemoryScope.shared,
    double importance = 0.8,
  }) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) return AddMemoryOutcome.emptyRejected;
    if (_extractor.containsSensitiveInformation(trimmed)) {
      return AddMemoryOutcome.blockedSensitive;
    }
    if (_extractor.isDuplicate(trimmed, state.items)) {
      return AddMemoryOutcome.duplicateSkipped;
    }

    _hasMutatedSinceBuild = true;
    final now = DateTime.now();
    final item = MemoryItem(
      id: 'mem_${now.microsecondsSinceEpoch}',
      content: trimmed,
      category: category,
      scope: scope,
      status: MemoryStatus.approved,
      createdAt: now,
      updatedAt: now,
      importance: importance.clamp(0.0, 1.0),
      confidence: 1.0,
    );

    state = state.copyWith(items: [item, ...state.items]);
    await _persist();
    return AddMemoryOutcome.added;
  }

  /// Processes a user conversation turn for automatic memory suggestions.
  ///
  /// Respects [MemorySettings.memoryEnabled], [MemorySettings.autoSuggestMemories],
  /// and [MemoryExtractor] privacy rules.
  Future<List<MemoryItem>> processUserMessage(
    String userMessage, {
    required AiMode mode,
    String? conversationId,
  }) async {
    if (!state.settings.memoryEnabled || !state.settings.autoSuggestMemories) {
      return const [];
    }

    final candidates = _extractor.extractCandidates(
      userMessage: userMessage,
      mode: mode,
      existingItems: state.items,
      conversationId: conversationId,
      requireApproval: state.settings.requireApproval,
    );

    if (candidates.isEmpty) return const [];

    _hasMutatedSinceBuild = true;
    final updatedItems = List<MemoryItem>.from(state.items);
    final added = <MemoryItem>[];

    for (final candidate in candidates) {
      // If approval is not required AND there's a conflict, still hold for review
      // so important facts are never silently overwritten.
      final effectiveCandidate =
          (candidate.conflictWithId != null &&
              candidate.status == MemoryStatus.approved)
          ? candidate.copyWith(status: MemoryStatus.pendingReview)
          : candidate;

      updatedItems.insert(0, effectiveCandidate);
      added.add(effectiveCandidate);
    }

    state = state.copyWith(items: updatedItems);
    await _persist();
    return added;
  }

  /// Proposes a pending visual memory suggestion from a shared image turn.
  /// Always requires explicit user approval and respects [MemorySettings.visualMemoryEnabled].
  Future<MemoryItem?> proposeVisualMemory({
    required String userMessage,
    String? aiDescription,
    String? attachmentName,
    required AiMode mode,
    String? conversationId,
  }) async {
    if (!state.settings.memoryEnabled || !state.settings.visualMemoryEnabled) {
      return null;
    }

    final candidate = _extractor.extractVisualMemoryCandidate(
      userMessage: userMessage,
      aiDescription: aiDescription,
      attachmentName: attachmentName,
      mode: mode,
      existingItems: state.items,
      conversationId: conversationId,
    );

    if (candidate == null) return null;

    _hasMutatedSinceBuild = true;
    state = state.copyWith(items: [candidate, ...state.items]);
    await _persist();
    return candidate;
  }

  /// Approves a pending suggestion. If it conflicts with an existing memory,
  /// updates that existing record with a [MemoryRevision] instead of duplicating.
  Future<void> approveSuggestion(String suggestionId) async {
    final suggestion = state.findById(suggestionId);
    if (suggestion == null) return;

    _hasMutatedSinceBuild = true;
    final now = DateTime.now();
    final conflictId = suggestion.conflictWithId;

    if (conflictId != null && state.findById(conflictId) != null) {
      final updated = <MemoryItem>[];
      for (final item in state.items) {
        if (item.id == suggestionId) continue; // Remove merged suggestion
        if (item.id == conflictId) {
          final revision = MemoryRevision(
            previousContent: item.content,
            updatedAt: now,
            reason: 'Approved update from conversation',
          );
          updated.add(
            item.copyWith(
              content: suggestion.content,
              updatedAt: now,
              confidence: suggestion.confidence,
              sourceConversationId:
                  suggestion.sourceConversationId ?? item.sourceConversationId,
              updateHistory: [...item.updateHistory, revision],
            ),
          );
        } else {
          updated.add(item);
        }
      }
      state = state.copyWith(items: updated);
    } else {
      final updated = state.items.map((item) {
        if (item.id == suggestionId) {
          return item.copyWith(
            status: MemoryStatus.approved,
            updatedAt: now,
            clearConflictWithId: true,
          );
        }
        return item;
      }).toList();
      state = state.copyWith(items: updated);
    }

    await _persist();
  }

  Future<void> rejectSuggestion(String suggestionId) async {
    _hasMutatedSinceBuild = true;
    final updated = state.items.where((i) => i.id != suggestionId).toList();
    state = state.copyWith(items: updated);
    await _persist();
  }

  Future<bool> updateMemory(
    String id, {
    required String content,
    MemoryCategory? category,
    MemoryScope? scope,
    double? importance,
  }) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty || _extractor.containsSensitiveInformation(trimmed)) {
      return false;
    }

    _hasMutatedSinceBuild = true;
    final now = DateTime.now();
    final updated = state.items.map((item) {
      if (item.id != id) return item;
      final history = item.content == trimmed
          ? item.updateHistory
          : [
              ...item.updateHistory,
              MemoryRevision(
                previousContent: item.content,
                updatedAt: now,
                reason: 'Edited in Memory Manager',
              ),
            ];
      return item.copyWith(
        content: trimmed,
        category: category ?? item.category,
        scope: scope ?? item.scope,
        importance: importance ?? item.importance,
        updatedAt: now,
        updateHistory: history,
      );
    }).toList();

    state = state.copyWith(items: updated);
    await _persist();
    return true;
  }

  Future<void> deleteMemory(String id) async {
    _hasMutatedSinceBuild = true;
    final updated = state.items.where((i) => i.id != id).toList();
    state = state.copyWith(items: updated);
    await _persist();
  }

  Future<void> clearAllMemories() async {
    _hasMutatedSinceBuild = true;
    state = state.copyWith(items: const []);
    final repo = ref.read(memoryRepositoryProvider);
    await repo.clearAll();
  }
}
