import '../ai/ai_mode.dart';
import 'memory_category.dart';
import 'memory_item.dart';

/// Deterministic, privacy-filtered local memory candidate extractor.
///
/// Extracts structured facts and preference updates without requiring cloud APIs
/// or pretending local LLM extraction occurred when the model is unloaded.
class MemoryExtractor {
  const MemoryExtractor();

  static final List<RegExp> _sensitivePatterns = [
    RegExp(
      r'\b(password|passcode|pin|otp|api[_\s-]?key|secret[_\s-]?key|access[_\s-]?token|private[_\s-]?key)\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(credit\s*card|debit\s*card|cvv|iban|bank\s*account|routing\s*number|ssn|aadhaar|pan\s*card)\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(diagnosed\s+with|prescription|medical\s+record|blood\s+pressure|diabetes|medication\s+dose)\b',
      caseSensitive: false,
    ),
    // 12-19 digit card/account sequences
    RegExp(r'\b\d{4}[-\s]?\d{4}[-\s]?\d{4}(?:[-\s]?\d{4})?\b'),
  ];

  /// Returns true if [text] contains credentials, financial data, or sensitive health info.
  bool containsSensitiveInformation(String text) {
    for (final pattern in _sensitivePatterns) {
      if (pattern.hasMatch(text)) return true;
    }
    return false;
  }

  /// Extracts candidate memory items from a user message, filtering out sensitive
  /// content, temporary chatter, and duplicates, and linking conflicting records.
  List<MemoryItem> extractCandidates({
    required String userMessage,
    required AiMode mode,
    required List<MemoryItem> existingItems,
    String? conversationId,
    bool requireApproval = true,
  }) {
    final trimmed = userMessage.trim();
    if (trimmed.length < 6 || containsSensitiveInformation(trimmed)) {
      return const [];
    }

    final defaultScope = mode == AiMode.companion
        ? MemoryScope.companionOnly
        : MemoryScope.aiChatOnly;

    final candidates = <_RawCandidate>[];

    // 1. Studying / Education / Career
    final studyMatch = RegExp(
      r"\b(?:i am|i'm)\s+studying\s+([^.!?\n]+)",
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (studyMatch != null) {
      final subject = studyMatch.group(1)!.trim();
      candidates.add(
        _RawCandidate(
          content: 'User is studying $subject.',
          category: MemoryCategory.educationCareer,
          scope: MemoryScope.shared,
          importance: 0.85,
          confidence: 0.9,
          conflictTopic: 'studying',
        ),
      );
    }

    final goalMatch = RegExp(
      r'\bmy\s+(?:career\s+)?goal\s+is\s+(?:to\s+)?([^.!?\n]+)',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (goalMatch != null) {
      candidates.add(
        _RawCandidate(
          content: 'User\'s goal is ${goalMatch.group(1)!.trim()}.',
          category: MemoryCategory.educationCareer,
          scope: MemoryScope.shared,
          importance: 0.8,
          confidence: 0.85,
          conflictTopic: 'goal',
        ),
      );
    }

    // 2. Identity / Preferred Name
    final nameMatch = RegExp(
      r'\b(?:my name is|call me)\s+([A-Za-z][A-Za-z0-9 _-]{1,30})',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (nameMatch != null) {
      candidates.add(
        _RawCandidate(
          content: 'User prefers to be called ${nameMatch.group(1)!.trim()}.',
          category: MemoryCategory.identity,
          scope: MemoryScope.shared,
          importance: 0.9,
          confidence: 0.92,
          conflictTopic: 'name',
        ),
      );
    }

    // 3. Ongoing Projects & Technical Interests
    final projectMatch = RegExp(
      r"\b(?:i am|i'm)\s+(?:working on|building)\s+([^.!?\n]+)",
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (projectMatch != null) {
      candidates.add(
        _RawCandidate(
          content: 'User is working on ${projectMatch.group(1)!.trim()}.',
          category: MemoryCategory.interestsProjects,
          scope: defaultScope,
          importance: 0.8,
          confidence: 0.85,
        ),
      );
    }

    final langToolMatch = RegExp(
      r'\b(?:my favorite programming language is|i mostly code in|i primarily use)\s+([^.!?\n]+)',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (langToolMatch != null) {
      candidates.add(
        _RawCandidate(
          content: 'User primarily codes in ${langToolMatch.group(1)!.trim()}.',
          category: MemoryCategory.technicalContext,
          scope: MemoryScope.aiChatOnly,
          importance: 0.85,
          confidence: 0.88,
          conflictTopic: 'coding_language',
        ),
      );
    }

    // 4. Communication / Language / Explanation Preferences
    final prefMatch = RegExp(
      r'(?:from now on,?\s*)?\bi\s+prefer\s+([^.!?\n]+)',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (prefMatch != null) {
      final prefText = prefMatch.group(1)!.trim();
      final topic = _detectPreferenceTopic(prefText);
      candidates.add(
        _RawCandidate(
          content: 'User prefers $prefText.',
          category: MemoryCategory.preferences,
          scope: MemoryScope.shared,
          importance: 0.85,
          confidence: 0.9,
          conflictTopic: topic,
        ),
      );
    }

    final now = DateTime.now();
    final results = <MemoryItem>[];

    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      if (_isDuplicate(candidate.content, existingItems)) {
        continue;
      }

      final conflict = findConflictingMemory(
        candidateContent: candidate.content,
        category: candidate.category,
        existingItems: existingItems,
        explicitTopic: candidate.conflictTopic,
      );

      results.add(
        MemoryItem(
          id: 'mem_${now.microsecondsSinceEpoch}_$i',
          content: candidate.content,
          category: candidate.category,
          scope: candidate.scope,
          status: requireApproval
              ? MemoryStatus.pendingReview
              : MemoryStatus.approved,
          createdAt: now,
          updatedAt: now,
          importance: candidate.importance,
          confidence: candidate.confidence,
          sourceConversationId: conversationId,
          conflictWithId: conflict?.id,
        ),
      );
    }

    return results;
  }

  /// Checks if an identical or near-identical memory already exists.
  bool isDuplicate(String content, List<MemoryItem> existingItems) =>
      _isDuplicate(content, existingItems);

  bool _isDuplicate(String content, List<MemoryItem> existingItems) {
    final normalizedNew = _normalize(content);
    for (final item in existingItems) {
      if (item.status == MemoryStatus.rejected) continue;
      if (_normalize(item.content) == normalizedNew) {
        return true;
      }
    }
    return false;
  }

  /// Finds an existing approved memory that conflicts with [candidateContent].
  MemoryItem? findConflictingMemory({
    required String candidateContent,
    required MemoryCategory category,
    required List<MemoryItem> existingItems,
    String? explicitTopic,
  }) {
    final topic = explicitTopic ?? _detectConflictTopic(candidateContent);
    if (topic == null) return null;

    final normalizedNew = _normalize(candidateContent);
    for (final item in existingItems) {
      if (item.status != MemoryStatus.approved) continue;
      if (item.category != category) continue;
      if (_normalize(item.content) == normalizedNew) continue;

      final existingTopic = _detectConflictTopic(item.content);
      if (existingTopic == topic) {
        return item;
      }
    }
    return null;
  }

  /// Extracts a lightweight visual memory candidate when the user shares a
  /// personally meaningful image (e.g. "This is my college", "Look at what I built").
  /// Never stores raw image bytes or sensitive information, and always requires
  /// explicit user approval ([MemoryStatus.pendingReview]).
  MemoryItem? extractVisualMemoryCandidate({
    required String userMessage,
    String? aiDescription,
    String? attachmentName,
    required AiMode mode,
    required List<MemoryItem> existingItems,
    String? conversationId,
  }) {
    final trimmedUser = userMessage.trim();
    if (trimmedUser.isEmpty) return null;

    if (containsSensitiveInformation(trimmedUser)) return null;
    if (aiDescription != null && containsSensitiveInformation(aiDescription)) {
      return null;
    }

    final lower = trimmedUser.toLowerCase();
    final personalVisualCue = RegExp(
      r'\b(my college|my university|my school|my project|i built|i made|my pet|my dog|my cat|my bike|my car|my room|my setup|my desk|our trip|we visited|i visited|remember this|save this|this is my|look at what i)\b',
      caseSensitive: false,
    ).hasMatch(lower);

    if (!personalVisualCue) {
      return null; // Do not store generic or one-off photos automatically
    }

    // Build a concise user-centric caption without speculative attributes
    final cleanUserCaption = trimmedUser.replaceAll(RegExp(r'\s+'), ' ').trim();
    String summary = cleanUserCaption;
    if (aiDescription != null && aiDescription.trim().isNotEmpty) {
      final firstSentence = aiDescription
          .trim()
          .split(RegExp(r'[.!?\n]+'))
          .first
          .trim();
      if (firstSentence.isNotEmpty &&
          firstSentence.length <= 120 &&
          !firstSentence.toLowerCase().contains('unable') &&
          !firstSentence.toLowerCase().contains('unavailable')) {
        summary = '$cleanUserCaption ($firstSentence)';
      }
    }

    if (summary.length > 220) {
      summary = '${summary.substring(0, 217)}...';
    }

    if (_isDuplicate(summary, existingItems)) return null;

    const stopwords = {
      'this',
      'that',
      'with',
      'from',
      'have',
      'what',
      'look',
      'check',
      'photo',
      'image',
      'picture',
      'remember',
      'save',
      'about',
      'here',
      'there',
      'your',
      'mine',
      'they',
      'them',
      'very',
      'just',
      'like',
    };
    final entities =
        '${cleanUserCaption.toLowerCase()} ${(aiDescription ?? '').toLowerCase()}'
            .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
            .split(RegExp(r'\s+'))
            .where((w) => w.length > 2 && !stopwords.contains(w))
            .toSet()
            .take(6)
            .toList();

    final now = DateTime.now();
    return MemoryItem(
      id: 'vmem_${now.microsecondsSinceEpoch}',
      content: summary,
      category: MemoryCategory.visualMemory,
      scope: mode == AiMode.companion
          ? MemoryScope.companionOnly
          : MemoryScope.aiChatOnly,
      status: MemoryStatus.pendingReview, // Always require explicit approval
      createdAt: now,
      updatedAt: now,
      importance: 0.8,
      confidence: 0.9,
      sourceConversationId: conversationId,
      visualEntities: entities,
      sourceAttachmentName: attachmentName,
      isVisualMemory: true,
    );
  }

  String? _detectPreferenceTopic(String prefText) {
    final lower = prefText.toLowerCase();
    if (lower.contains('tamil') ||
        lower.contains('tanglish') ||
        lower.contains('hindi') ||
        lower.contains('english')) {
      return 'language_preference';
    }
    if (lower.contains('example') ||
        lower.contains('concise') ||
        lower.contains('short') ||
        lower.contains('detailed') ||
        lower.contains('step')) {
      return 'explanation_style';
    }
    return 'general_preference';
  }

  String? _detectConflictTopic(String content) {
    final lower = content.toLowerCase();
    if (lower.contains('studying')) return 'studying';
    if (lower.contains('prefers to be called')) return 'name';
    if (lower.contains('goal is')) return 'goal';
    if (lower.contains('primarily codes in')) return 'coding_language';
    if (lower.contains('prefers')) {
      return _detectPreferenceTopic(lower);
    }
    return null;
  }

  String _normalize(String text) {
    return text
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}

class _RawCandidate {
  final String content;
  final MemoryCategory category;
  final MemoryScope scope;
  final double importance;
  final double confidence;
  final String? conflictTopic;

  const _RawCandidate({
    required this.content,
    required this.category,
    required this.scope,
    required this.importance,
    required this.confidence,
    this.conflictTopic,
  });
}
