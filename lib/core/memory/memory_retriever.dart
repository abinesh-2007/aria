import '../ai/ai_mode.dart';
import 'memory_category.dart';
import 'memory_item.dart';
import 'memory_settings.dart';

/// Relevance-ranked, scope-isolated retriever for local long-term memories.
class MemoryRetriever {
  final int maxItems;
  final int maxMemoryChars;

  const MemoryRetriever({this.maxItems = 5, this.maxMemoryChars = 650});

  /// Retrieves only approved, non-expired memories within [mode]'s allowed scopes
  /// that are relevant to [query] and fit within [maxItems] / [maxMemoryChars].
  List<MemoryItem> retrieveRelevant({
    required String query,
    required AiMode mode,
    required List<MemoryItem> allMemories,
    required MemorySettings settings,
  }) {
    if (!settings.memoryEnabled) {
      return const [];
    }

    final allowedScopes = mode == AiMode.companion
        ? const {MemoryScope.shared, MemoryScope.companionOnly}
        : const {MemoryScope.shared, MemoryScope.aiChatOnly};

    final eligible = allMemories.where((item) {
      if (item.status != MemoryStatus.approved) return false;
      if (item.isExpired) return false;
      if (item.isVisual && !settings.visualMemoryEnabled) return false;
      return allowedScopes.contains(item.scope);
    }).toList();

    if (eligible.isEmpty) return const [];

    final queryTokens = _tokenize(query);

    final scored = <_ScoredMemory>[];
    for (final item in eligible) {
      final combinedText = item.visualEntities.isNotEmpty
          ? '${item.content} ${item.visualEntities.join(' ')}'
          : item.content;
      final itemTokens = _tokenize(combinedText);
      final overlap = _computeOverlap(queryTokens, itemTokens);

      // Personalization/identity/preference items receive a small baseline relevance
      // only when importance is high, while purely topical items require keyword match.
      final isCorePreference =
          item.category == MemoryCategory.preferences ||
          item.category == MemoryCategory.identity;

      if (overlap == 0 && !(isCorePreference && item.importance >= 0.85)) {
        continue;
      }

      final score =
          (overlap * 0.65) +
          (item.importance * 0.25) +
          (item.confidence * 0.10);
      scored.add(_ScoredMemory(item: item, score: score));
    }

    scored.sort((a, b) => b.score.compareTo(a.score));

    final selected = <MemoryItem>[];
    var usedChars = 0;
    for (final entry in scored) {
      if (selected.length >= maxItems) break;
      final lineLength = entry.item.content.length + 4;
      if (usedChars + lineLength > maxMemoryChars) continue;
      selected.add(entry.item);
      usedChars += lineLength;
    }

    return selected;
  }

  Set<String> _tokenize(String text) {
    return text
        .toLowerCase()
        .split(RegExp(r'[\s,.:;!?"()\-_/\\<>]+'))
        .where((t) => t.length > 2)
        .toSet();
  }

  double _computeOverlap(Set<String> queryTokens, Set<String> itemTokens) {
    if (queryTokens.isEmpty || itemTokens.isEmpty) return 0.0;
    var matches = 0;
    for (final token in queryTokens) {
      if (itemTokens.contains(token)) matches++;
    }
    if (matches == 0) return 0.0;
    return (matches / queryTokens.length).clamp(0.0, 1.0);
  }
}

class _ScoredMemory {
  final MemoryItem item;
  final double score;

  const _ScoredMemory({required this.item, required this.score});
}
