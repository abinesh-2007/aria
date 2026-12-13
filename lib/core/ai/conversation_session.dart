import '../../shared/models/chat_message.dart';
import '../multimodal/media_models.dart';
import 'ai_mode.dart';

/// Represents an independent conversation thread belonging to a single [AiMode].
class ConversationSession {
  final String id;
  final AiMode mode;
  final String title;
  final List<ChatMessage> messages;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DocumentContext? activeDocument;
  final MediaAttachment? activeVideo;

  const ConversationSession({
    required this.id,
    required this.mode,
    required this.title,
    required this.messages,
    required this.createdAt,
    required this.updatedAt,
    this.activeDocument,
    this.activeVideo,
  });

  ConversationSession copyWith({
    String? id,
    AiMode? mode,
    String? title,
    List<ChatMessage>? messages,
    DateTime? createdAt,
    DateTime? updatedAt,
    DocumentContext? activeDocument,
    bool clearActiveDocument = false,
    MediaAttachment? activeVideo,
    bool clearActiveVideo = false,
  }) {
    return ConversationSession(
      id: id ?? this.id,
      mode: mode ?? this.mode,
      title: title ?? this.title,
      messages: messages ?? this.messages,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      activeDocument: clearActiveDocument
          ? null
          : (activeDocument ?? this.activeDocument),
      activeVideo: clearActiveVideo ? null : (activeVideo ?? this.activeVideo),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'mode': mode.id,
      'title': title,
      'messages': messages.map((m) => m.toJson()).toList(),
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'activeDocument': activeDocument?.toJson(),
      'activeVideo': activeVideo?.toJson(),
    };
  }

  factory ConversationSession.fromJson(Map<String, dynamic> json) {
    final modeId = json['mode'] as String? ?? 'ai_chat';
    final mode = modeId == AiMode.companion.id
        ? AiMode.companion
        : AiMode.aiChat;
    final rawMessages = (json['messages'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(ChatMessage.fromJson)
        .toList();

    return ConversationSession(
      id: json['id'] as String? ?? '',
      mode: mode,
      title: json['title'] as String? ?? 'Untitled Conversation',
      messages: rawMessages,
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now(),
      activeDocument: json['activeDocument'] != null
          ? DocumentContext.fromJson(
              json['activeDocument'] as Map<String, dynamic>,
            )
          : null,
      activeVideo: json['activeVideo'] != null
          ? MediaAttachment.fromJson(
              json['activeVideo'] as Map<String, dynamic>,
            )
          : null,
    );
  }
}

/// Snapshot of all conversations and the active conversation ID for one [AiMode].
class ModeConversationStoreData {
  final String activeConversationId;
  final List<ConversationSession> conversations;

  const ModeConversationStoreData({
    required this.activeConversationId,
    required this.conversations,
  });

  Map<String, dynamic> toJson() {
    return {
      'activeConversationId': activeConversationId,
      'conversations': conversations.map((c) => c.toJson()).toList(),
    };
  }

  factory ModeConversationStoreData.fromJson(Map<String, dynamic> json) {
    final sessions = (json['conversations'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(ConversationSession.fromJson)
        .toList();

    return ModeConversationStoreData(
      activeConversationId: json['activeConversationId'] as String? ?? '',
      conversations: sessions,
    );
  }
}
