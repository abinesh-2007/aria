import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tracks the active native conversation session and system prompt in LiteRT-LM.
///
/// Ensures strict synchronization between Dart and Kotlin:
/// 1. A session is only warm if both [sessionKey] AND [systemPrompt] match.
/// 2. If [systemPrompt] changes (e.g. language or persona change), the session is marked cold,
///    allowing Dart to provide bounded conversation history for clean replay and Kotlin to recreate
///    the native LiteRT-LM conversation with the updated system instruction.
/// 3. Mode switching between Companion and AI Chat changes [sessionKey], cleanly isolating KV caches
///    and preventing cross-mode state leakage or context amnesia.
/// 4. Search failures invalidate the warm session so temporary failure notices never linger in KV cache.
class NativeSessionTracker {
  String? _activeSessionKey;
  String? _activeSystemPrompt;

  /// The currently active native session key.
  String? get activeSessionKey => _activeSessionKey;

  /// The currently active native system prompt.
  String? get activeSystemPrompt => _activeSystemPrompt;

  /// Returns true only if the native conversation is primed with the exact same
  /// [sessionKey] and [systemPrompt].
  bool isWarmSession({
    required String sessionKey,
    required String systemPrompt,
  }) {
    if (_activeSessionKey == null || _activeSystemPrompt == null) {
      return false;
    }
    return _activeSessionKey == sessionKey &&
        _activeSystemPrompt == systemPrompt;
  }

  /// Marks the native session as warm with the given [sessionKey] and [systemPrompt].
  void markWarm({required String sessionKey, required String systemPrompt}) {
    _activeSessionKey = sessionKey;
    _activeSystemPrompt = systemPrompt;
  }

  /// Invalidate and reset the active native session state.
  /// If [sessionKey] is provided, only resets if it matches the active session.
  void reset([String? sessionKey]) {
    if (sessionKey == null || _activeSessionKey == sessionKey) {
      _activeSessionKey = null;
      _activeSystemPrompt = null;
    }
  }
}

/// Global provider for [NativeSessionTracker] across all conversation modes.
final nativeSessionTrackerProvider = Provider<NativeSessionTracker>((ref) {
  return NativeSessionTracker();
});
