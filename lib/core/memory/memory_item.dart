import 'memory_category.dart';

/// Audit record capturing a prior version of an updated memory.
class MemoryRevision {
  final String previousContent;
  final DateTime updatedAt;
  final String reason;

  const MemoryRevision({
    required this.previousContent,
    required this.updatedAt,
    this.reason = 'Updated by user',
  });

  Map<String, dynamic> toJson() {
    return {
      'previousContent': previousContent,
      'updatedAt': updatedAt.toIso8601String(),
      'reason': reason,
    };
  }

  factory MemoryRevision.fromJson(Map<String, dynamic> json) {
    return MemoryRevision(
      previousContent: json['previousContent'] as String? ?? '',
      updatedAt:
          DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now(),
      reason: json['reason'] as String? ?? 'Updated',
    );
  }
}

/// Structured on-device long-term memory record.
class MemoryItem {
  final String id;
  final String content;
  final MemoryCategory category;
  final MemoryScope scope;
  final MemoryStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final double importance;
  final double confidence;
  final String? sourceConversationId;
  final DateTime? expiresAt;
  final String? conflictWithId;
  final List<MemoryRevision> updateHistory;
  final List<String> visualEntities;
  final String? sourceAttachmentName;
  final bool isVisualMemory;

  const MemoryItem({
    required this.id,
    required this.content,
    required this.category,
    this.scope = MemoryScope.shared,
    this.status = MemoryStatus.approved,
    required this.createdAt,
    required this.updatedAt,
    this.importance = 0.7,
    this.confidence = 0.85,
    this.sourceConversationId,
    this.expiresAt,
    this.conflictWithId,
    this.updateHistory = const [],
    this.visualEntities = const [],
    this.sourceAttachmentName,
    this.isVisualMemory = false,
  });

  bool get isExpired => expiresAt != null && DateTime.now().isAfter(expiresAt!);
  bool get isVisual =>
      isVisualMemory || category == MemoryCategory.visualMemory;

  MemoryItem copyWith({
    String? id,
    String? content,
    MemoryCategory? category,
    MemoryScope? scope,
    MemoryStatus? status,
    DateTime? createdAt,
    DateTime? updatedAt,
    double? importance,
    double? confidence,
    String? sourceConversationId,
    DateTime? expiresAt,
    bool clearExpiresAt = false,
    String? conflictWithId,
    bool clearConflictWithId = false,
    List<MemoryRevision>? updateHistory,
    List<String>? visualEntities,
    String? sourceAttachmentName,
    bool? isVisualMemory,
  }) {
    return MemoryItem(
      id: id ?? this.id,
      content: content ?? this.content,
      category: category ?? this.category,
      scope: scope ?? this.scope,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      importance: importance ?? this.importance,
      confidence: confidence ?? this.confidence,
      sourceConversationId: sourceConversationId ?? this.sourceConversationId,
      expiresAt: clearExpiresAt ? null : (expiresAt ?? this.expiresAt),
      conflictWithId: clearConflictWithId
          ? null
          : (conflictWithId ?? this.conflictWithId),
      updateHistory: updateHistory ?? this.updateHistory,
      visualEntities: visualEntities ?? this.visualEntities,
      sourceAttachmentName: sourceAttachmentName ?? this.sourceAttachmentName,
      isVisualMemory: isVisualMemory ?? this.isVisualMemory,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'content': content,
      'category': category.id,
      'scope': scope.id,
      'status': status.id,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'importance': importance,
      'confidence': confidence,
      if (sourceConversationId != null)
        'sourceConversationId': sourceConversationId,
      if (expiresAt != null) 'expiresAt': expiresAt!.toIso8601String(),
      if (conflictWithId != null) 'conflictWithId': conflictWithId,
      if (updateHistory.isNotEmpty)
        'updateHistory': updateHistory.map((r) => r.toJson()).toList(),
      if (visualEntities.isNotEmpty) 'visualEntities': visualEntities,
      if (sourceAttachmentName != null)
        'sourceAttachmentName': sourceAttachmentName,
      if (isVisualMemory) 'isVisualMemory': true,
    };
  }

  /// Parses a JSON map into a [MemoryItem], returning null for corrupted records.
  static MemoryItem? tryFromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    final content = json['content'] as String?;
    if (id == null ||
        id.trim().isEmpty ||
        content == null ||
        content.trim().isEmpty) {
      return null;
    }

    final created = DateTime.tryParse(json['createdAt'] as String? ?? '');
    final updated = DateTime.tryParse(json['updatedAt'] as String? ?? '');
    if (created == null || updated == null) {
      return null;
    }

    final rawHistory = (json['updateHistory'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(MemoryRevision.fromJson)
        .toList();

    return MemoryItem(
      id: id,
      content: content.trim(),
      category: MemoryCategory.fromId(json['category'] as String?),
      scope: MemoryScope.fromId(json['scope'] as String?),
      status: MemoryStatus.fromId(json['status'] as String?),
      createdAt: created,
      updatedAt: updated,
      importance:
          (json['importance'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0.7,
      confidence:
          (json['confidence'] as num?)?.toDouble().clamp(0.0, 1.0) ?? 0.85,
      sourceConversationId: json['sourceConversationId'] as String?,
      expiresAt: json['expiresAt'] != null
          ? DateTime.tryParse(json['expiresAt'] as String)
          : null,
      conflictWithId: json['conflictWithId'] as String?,
      updateHistory: rawHistory,
      visualEntities: (json['visualEntities'] as List<dynamic>? ?? [])
          .whereType<String>()
          .toList(),
      sourceAttachmentName: json['sourceAttachmentName'] as String?,
      isVisualMemory: json['isVisualMemory'] as bool? ?? false,
    );
  }
}
