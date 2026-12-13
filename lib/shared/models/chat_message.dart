import '../../core/ai/expressive_speech_metadata.dart';
import '../../core/search/domain/search_result.dart';

enum ChatSender { user, companion, assistant }

/// Domain model for chat messages across Companion Mode and AI Chat.
class ChatMessage {
  final String id;
  final String text;
  final String? speechText;
  final String? detectedLanguage;
  final String? conversionStatus;
  final ExpressiveSpeechMetadata? speechMetadata;
  final ChatSender sender;
  final DateTime timestamp;
  final String? attachmentName;
  final String? attachmentPath;
  final List<String> attachmentPaths;
  final int? documentPageCount;
  final bool isSimulated;
  final List<SearchResult>? searchSources;
  final String? searchNotice;

  const ChatMessage({
    required this.id,
    required this.text,
    this.speechText,
    this.detectedLanguage,
    this.conversionStatus,
    this.speechMetadata,
    required this.sender,
    required this.timestamp,
    this.attachmentName,
    this.attachmentPath,
    this.attachmentPaths = const [],
    this.documentPageCount,
    this.isSimulated = false,
    this.searchSources,
    this.searchNotice,
  });

  /// Exact text shown in the chat UI.
  String get displayText => text;

  /// Speech-optimized text sent to the TTS engine, safely falling back to [text].
  String get effectiveSpeechText =>
      (speechText != null && speechText!.isNotEmpty) ? speechText! : text;

  bool get hasAttachments =>
      attachmentPath != null ||
      attachmentPaths.isNotEmpty ||
      attachmentName != null;

  bool get isPdfDocument =>
      attachmentName?.toLowerCase().endsWith('.pdf') == true ||
      attachmentPath?.toLowerCase().endsWith('.pdf') == true;

  List<String> get allAttachmentPaths {
    final list = <String>[];
    if (attachmentPath != null && attachmentPath!.isNotEmpty) {
      list.add(attachmentPath!);
    }
    for (final p in attachmentPaths) {
      if (!list.contains(p)) {
        list.add(p);
      }
    }
    return list;
  }

  ChatMessage copyWith({
    String? id,
    String? text,
    String? speechText,
    String? detectedLanguage,
    String? conversionStatus,
    ExpressiveSpeechMetadata? speechMetadata,
    ChatSender? sender,
    DateTime? timestamp,
    String? attachmentName,
    String? attachmentPath,
    List<String>? attachmentPaths,
    int? documentPageCount,
    bool? isSimulated,
    List<SearchResult>? searchSources,
    String? searchNotice,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      text: text ?? this.text,
      speechText: speechText ?? this.speechText,
      detectedLanguage: detectedLanguage ?? this.detectedLanguage,
      conversionStatus: conversionStatus ?? this.conversionStatus,
      speechMetadata: speechMetadata ?? this.speechMetadata,
      sender: sender ?? this.sender,
      timestamp: timestamp ?? this.timestamp,
      attachmentName: attachmentName ?? this.attachmentName,
      attachmentPath: attachmentPath ?? this.attachmentPath,
      attachmentPaths: attachmentPaths ?? this.attachmentPaths,
      documentPageCount: documentPageCount ?? this.documentPageCount,
      isSimulated: isSimulated ?? this.isSimulated,
      searchSources: searchSources ?? this.searchSources,
      searchNotice: searchNotice ?? this.searchNotice,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'text': text,
      if (searchNotice != null) 'searchNotice': searchNotice,
      if (speechText != null) 'speechText': speechText,
      if (detectedLanguage != null) 'detectedLanguage': detectedLanguage,
      if (conversionStatus != null) 'conversionStatus': conversionStatus,
      if (speechMetadata != null) 'speechMetadata': speechMetadata!.toJson(),
      'sender': sender.name,
      'timestamp': timestamp.toIso8601String(),
      if (attachmentName != null) 'attachmentName': attachmentName,
      if (attachmentPath != null) 'attachmentPath': attachmentPath,
      if (attachmentPaths.isNotEmpty) 'attachmentPaths': attachmentPaths,
      if (documentPageCount != null) 'documentPageCount': documentPageCount,
      'isSimulated': isSimulated,
      if (searchSources != null && searchSources!.isNotEmpty)
        'searchSources': searchSources!.map((s) => s.toJson()).toList(),
    };
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final senderStr = json['sender'] as String? ?? 'assistant';
    final sender = ChatSender.values.firstWhere(
      (e) => e.name == senderStr,
      orElse: () => ChatSender.assistant,
    );

    final pathsRaw = json['attachmentPaths'];
    final paths = pathsRaw is List
        ? pathsRaw.map((e) => e.toString()).toList()
        : <String>[];

    ExpressiveSpeechMetadata? speechMeta;
    final metaJson = json['speechMetadata'];
    if (metaJson is Map<String, dynamic>) {
      speechMeta = ExpressiveSpeechMetadata.fromJson(metaJson);
    } else if (metaJson is Map) {
      speechMeta = ExpressiveSpeechMetadata.fromJson(
        metaJson.cast<String, dynamic>(),
      );
    }

    List<SearchResult>? sources;
    final sourcesRaw = json['searchSources'];
    if (sourcesRaw is List) {
      sources = sourcesRaw
          .whereType<Map>()
          .map((m) => SearchResult.fromJson(m.cast<String, dynamic>()))
          .toList();
    }

    return ChatMessage(
      id: json['id'] as String? ?? '',
      text: json['text'] as String? ?? '',
      speechText: json['speechText'] as String?,
      detectedLanguage: json['detectedLanguage'] as String?,
      conversionStatus: json['conversionStatus'] as String?,
      speechMetadata: speechMeta,
      sender: sender,
      timestamp:
          DateTime.tryParse(json['timestamp'] as String? ?? '') ??
          DateTime.now(),
      attachmentName: json['attachmentName'] as String?,
      attachmentPath: json['attachmentPath'] as String?,
      attachmentPaths: paths,
      documentPageCount: json['documentPageCount'] as int?,
      isSimulated: json['isSimulated'] as bool? ?? false,
      searchSources: sources,
      searchNotice: json['searchNotice'] as String?,
    );
  }
}
