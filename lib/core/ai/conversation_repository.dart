import 'dart:convert';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../logging/app_logger.dart';
import 'ai_mode.dart';
import 'conversation_session.dart';

/// Persistence contract for mode-isolated conversation histories.
abstract class ConversationRepository {
  Future<ModeConversationStoreData?> loadModeData(AiMode mode);
  Future<void> saveModeData(AiMode mode, ModeConversationStoreData data);
  Future<void> clearModeData(AiMode mode);
}

/// File-backed local persistence storing Companion and AI Chat histories in
/// completely separate JSON files on Android, with safe in-memory fallback.
class LocalConversationRepository implements ConversationRepository {
  final Future<String> Function()? _directoryResolver;
  final Map<AiMode, ModeConversationStoreData> _memoryFallback = {};

  LocalConversationRepository({Future<String> Function()? directoryResolver})
    : _directoryResolver = directoryResolver;

  Future<File?> _resolveFile(AiMode mode) async {
    try {
      final basePath = await (_directoryResolver?.call() ?? _defaultBaseDir());
      if (basePath.isEmpty) return null;
      final dir = Directory('$basePath/conversations');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final fileName = mode == AiMode.companion
          ? 'companion_conversations.json'
          : 'ai_chat_conversations.json';
      return File('${dir.path}/$fileName');
    } catch (e) {
      AppLogger.w(
        'Falling back to in-memory conversation store: $e',
        tag: 'ConversationRepo',
      );
      return null;
    }
  }

  Future<String> _defaultBaseDir() async {
    if (Platform.isAndroid) {
      return '/data/user/0/com.aicompanion.app.ai_companion/files';
    }
    return '';
  }

  @override
  Future<ModeConversationStoreData?> loadModeData(AiMode mode) async {
    final file = await _resolveFile(mode);
    if (file == null) {
      return _memoryFallback[mode];
    }

    try {
      if (!await file.exists()) {
        return _memoryFallback[mode];
      }
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final data = ModeConversationStoreData.fromJson(decoded);
      // Enforce mode isolation even if file contents were tampered with
      final filtered = data.conversations.where((c) => c.mode == mode).toList();
      final result = ModeConversationStoreData(
        activeConversationId: data.activeConversationId,
        conversations: filtered,
      );
      _memoryFallback[mode] = result;
      return result;
    } catch (e) {
      AppLogger.e(
        'Failed to load conversations for ${mode.id}: $e',
        tag: 'ConversationRepo',
      );
      return _memoryFallback[mode];
    }
  }

  @override
  Future<void> saveModeData(AiMode mode, ModeConversationStoreData data) async {
    // Strictly filter to prevent accidental cross-mode persistence
    final sanitized = ModeConversationStoreData(
      activeConversationId: data.activeConversationId,
      conversations: data.conversations.where((c) => c.mode == mode).toList(),
    );
    _memoryFallback[mode] = sanitized;

    final file = await _resolveFile(mode);
    if (file == null) return;

    try {
      await file.writeAsString(jsonEncode(sanitized.toJson()));
    } catch (e) {
      AppLogger.e(
        'Failed to save conversations for ${mode.id}: $e',
        tag: 'ConversationRepo',
      );
    }
  }

  @override
  Future<void> clearModeData(AiMode mode) async {
    _memoryFallback.remove(mode);
    final file = await _resolveFile(mode);
    if (file == null) return;

    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      AppLogger.e(
        'Failed to clear conversations for ${mode.id}: $e',
        tag: 'ConversationRepo',
      );
    }
  }
}

final conversationRepositoryProvider = Provider<ConversationRepository>((ref) {
  return LocalConversationRepository();
});
