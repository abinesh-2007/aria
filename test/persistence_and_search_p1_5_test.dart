import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/conversation_repository.dart';
import 'package:ai_companion/core/ai/conversation_session.dart';
import 'package:ai_companion/core/search/domain/search_evidence_builder.dart';
import 'package:ai_companion/core/search/domain/search_relevance.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';

class _DelayedRecordingRepo implements ConversationRepository {
  final List<ModeConversationStoreData> savedSnapshots = [];
  int saveCalls = 0;
  Completer<void>? firstWriteGate;

  @override
  Future<void> clearModeData(AiMode mode) async {}

  @override
  Future<ModeConversationStoreData?> loadModeData(AiMode mode) async => null;

  @override
  Future<void> saveModeData(AiMode mode, ModeConversationStoreData data) async {
    saveCalls++;
    if (saveCalls == 1 && firstWriteGate != null && !firstWriteGate!.isCompleted) {
      await firstWriteGate!.future;
    } else {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    savedSnapshots.add(data);
  }
}

class _SimpleStreamRuntime implements AIRuntimeService {
  final List<String> chunks;
  final bool shouldThrow;
  _SimpleStreamRuntime({
    this.chunks = const ['Hello ', 'friend!'],
    this.shouldThrow = false,
  });

  @override
  bool get isModelLoaded => true;
  @override
  bool get isVisionReady => false;
  @override
  String get visionState => 'uninitialized';
  @override
  String? get visionFailureReason => null;
  @override
  String? get activeSessionKey => null;

  @override
  Future<String> getModelDirectory() async => '/tmp';
  @override
  Future<Map<String, dynamic>> getStorageInfo() async => {};
  @override
  Future<Map<String, dynamic>> validateModel(String modelPath) async => {
    'isValid': true,
  };
  @override
  Future<bool> initializeModel({
    required String modelPath,
    String backend = 'CPU',
  }) async => true;
  @override
  Future<bool> unloadModel() async => true;
  @override
  Future<Map<String, dynamic>> getStatus() async => {'isLoaded': true};

  @override
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  }) async => const AiResponse(text: '', latencyMs: 1, tokensGenerated: 0);

  @override
  Stream<String> generateStream({
    void Function(int generation, int conversation)? onNativeTrace,
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<List<int>>? imageBytes,
    List<List<int>>? audioBytes,
    List<String>? imagePaths,
  }) async* {
    for (final c in chunks) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      yield c;
    }
    if (shouldThrow) {
      throw StateError('Simulated stream error');
    }
  }
}

void main() {
  group('P1.5 persistence & search optimization regressions', () {
    test('skips placeholder write before stream and persists completed messages in order', () async {
      final repo = _DelayedRecordingRepo();
      final runtime = _SimpleStreamRuntime(chunks: ['Hi ', 'there!']);
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repo),
          aiRuntimeServiceProvider.overrideWithValue(runtime),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(companionChatProvider.notifier);
      await notifier.sendMessage('Hey Aria');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await notifier.flushPendingPersist();

      expect(repo.savedSnapshots, isNotEmpty);
      final latest = repo.savedSnapshots.last;
      final msgs = latest.conversations.first.messages;
      expect(msgs.any((m) => m.text == 'Hey Aria'), isTrue);
      expect(msgs.any((m) => m.text == 'Hi there!'), isTrue);
      // Should not write 3+ times for a single turn (coalesced + no placeholder write)
      expect(repo.saveCalls, lessThanOrEqualTo(2));
    });

    test('ordered concurrent writes prevent stale snapshots and flush on conversation switch', () async {
      final repo = _DelayedRecordingRepo()..firstWriteGate = Completer<void>();
      final runtime = _SimpleStreamRuntime(chunks: ['Reply 1']);
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repo),
          aiRuntimeServiceProvider.overrideWithValue(runtime),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(companionChatProvider.notifier);
      // Trigger first immediate write (blocked on firstWriteGate)
      notifier.renameConversation(
        container.read(companionChatProvider).activeConversationId,
        'Title 1',
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));

      // Queue newer mutations while first write is still in flight
      final firstId = container.read(companionChatProvider).activeConversationId;
      notifier.renameConversation(firstId, 'Title 2');
      notifier.startNewChat(title: 'Second Chat');

      // Release first write and flush queue
      repo.firstWriteGate!.complete();
      await notifier.flushPendingPersist();

      final latest = repo.savedSnapshots.last;
      expect(latest.conversations.length, 2);
      expect(
        latest.conversations.any((c) => c.id == firstId && c.title == 'Title 2'),
        isTrue,
      );
      expect(
        latest.conversations.any((c) => c.title == 'Second Chat'),
        isTrue,
      );
    });

    test('error during streaming persists partial response cleanly', () async {
      final repo = _DelayedRecordingRepo();
      final runtime = _SimpleStreamRuntime(
        chunks: ['Partial '],
        shouldThrow: true,
      );
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repo),
          aiRuntimeServiceProvider.overrideWithValue(runtime),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(companionChatProvider.notifier);
      await notifier.sendMessage('Test error');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await notifier.flushPendingPersist();

      final latest = repo.savedSnapshots.last;
      final msgs = latest.conversations.first.messages;
      expect(msgs.last.text, contains('Partial '));
      expect(msgs.last.text, contains('Inference interrupted'));
    });

    test('SearchEvidenceBuilder alreadyRanked fast path is byte-for-byte equivalent', () {
      const builder = SearchEvidenceBuilder();
      const relevance = SearchRelevance();
      final asOf = DateTime(2026, 11, 22);
      const query = 'Who is the current Chief Minister of Tamil Nadu?';
      final rawResults = [
        const SearchResult(
          index: 1,
          title: 'Former Chief Ministers List',
          url: 'https://example.com/former-cm',
          snippet: 'List of former Chief Ministers of Tamil Nadu from 1952.',
        ),
        const SearchResult(
          index: 2,
          title: 'Tamil Nadu Government Portal',
          url: 'https://www.tn.gov.in/cm',
          snippet: 'M. K. Stalin is the current Chief Minister of Tamil Nadu.',
        ),
        const SearchResult(
          index: 3,
          title: 'Duplicate TN Portal',
          url: 'https://www.tn.gov.in/cm/',
          snippet: 'Duplicate URL with trailing slash.',
        ),
      ];

      final ranked = relevance.select(
        query,
        rawResults,
        isCurrentOfficeholder: true,
        asOf: asOf,
      );

      final baseline = builder.buildEvidencePrompt(
        results: rawResults,
        userQuery: query,
        asOf: asOf,
        isCurrentOfficeholder: true,
        alreadyRanked: false,
      );
      final fastPath = builder.buildEvidencePrompt(
        results: ranked,
        userQuery: query,
        asOf: asOf,
        isCurrentOfficeholder: true,
        alreadyRanked: true,
      );

      expect(fastPath, isNotNull);
      expect(fastPath, equals(baseline));
      expect(fastPath, contains('https://www.tn.gov.in/cm'));
      expect(fastPath, contains('[2] Title: Tamil Nadu Government Portal'));
    });
  });
}
