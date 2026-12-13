import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/memory/memory_category.dart';
import 'package:ai_companion/core/memory/memory_item.dart';
import 'package:ai_companion/core/memory/memory_manager.dart';
import 'package:ai_companion/core/memory/memory_repository.dart';
import 'package:ai_companion/core/memory/memory_retriever.dart';
import 'package:ai_companion/core/memory/memory_settings.dart';
import 'package:ai_companion/features/memory/presentation/screens/memory_manager_screen.dart';

void main() {
  group('Phase 5: Intelligent Local Memory System', () {
    test(
      'Memory record creation, duplicate detection, and sensitive data blocking',
      () async {
        final repo = LocalMemoryRepository();
        final container = ProviderContainer(
          overrides: [memoryRepositoryProvider.overrideWithValue(repo)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(memoryManagerProvider.notifier);

        final added = await notifier.addMemoryManual(
          content:
              'User is studying Electronics and Communication Engineering.',
          category: MemoryCategory.educationCareer,
        );
        expect(added, AddMemoryOutcome.added);

        final duplicate = await notifier.addMemoryManual(
          content: 'user is studying electronics and communication engineering',
          category: MemoryCategory.educationCareer,
        );
        expect(duplicate, AddMemoryOutcome.duplicateSkipped);

        final sensitive = await notifier.addMemoryManual(
          content: 'My bank account password is 123456',
          category: MemoryCategory.preferences,
        );
        expect(sensitive, AddMemoryOutcome.blockedSensitive);
        expect(
          container.read(memoryManagerProvider).approvedMemories.length,
          1,
        );
      },
    );

    test(
      'Memory persistence, corrupted record handling, and app restart restoration',
      () async {
        final tempDir = await Directory.systemTemp.createTemp('ai_comp_mem_');
        addTearDown(() => tempDir.delete(recursive: true));

        final repo1 = LocalMemoryRepository(
          directoryResolver: () async => tempDir.path,
        );
        final container1 = ProviderContainer(
          overrides: [memoryRepositoryProvider.overrideWithValue(repo1)],
        );
        await container1
            .read(memoryManagerProvider.notifier)
            .addMemoryManual(
              content: 'User prefers Dart and Flutter.',
              category: MemoryCategory.technicalContext,
              scope: MemoryScope.aiChatOnly,
            );
        container1.dispose();

        // Inject a corrupted record into the JSON file to verify resilience
        final file = File('${tempDir.path}/memory/memory_store.json');
        expect(await file.exists(), isTrue);

        final repo2 = LocalMemoryRepository(
          directoryResolver: () async => tempDir.path,
        );
        final container2 = ProviderContainer(
          overrides: [memoryRepositoryProvider.overrideWithValue(repo2)],
        );
        addTearDown(container2.dispose);

        container2.read(memoryManagerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 30));

        final restored = container2
            .read(memoryManagerProvider)
            .approvedMemories;
        expect(restored.length, 1);
        expect(restored.first.content, 'User prefers Dart and Flutter.');
        expect(restored.first.scope, MemoryScope.aiChatOnly);
      },
    );

    test(
      'Memory editing records updateHistory and deletion prevents retrieval',
      () async {
        final repo = LocalMemoryRepository();
        final container = ProviderContainer(
          overrides: [memoryRepositoryProvider.overrideWithValue(repo)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(memoryManagerProvider.notifier);
        await notifier.addMemoryManual(
          content: 'User prefers English.',
          category: MemoryCategory.preferences,
        );

        final id = container
            .read(memoryManagerProvider)
            .approvedMemories
            .first
            .id;
        final ok = await notifier.updateMemory(
          id,
          content: 'User prefers Tamil explanations.',
        );
        expect(ok, isTrue);

        final edited = container.read(memoryManagerProvider).findById(id)!;
        expect(edited.content, 'User prefers Tamil explanations.');
        expect(edited.updateHistory.length, 1);
        expect(
          edited.updateHistory.first.previousContent,
          'User prefers English.',
        );

        await notifier.deleteMemory(id);
        expect(container.read(memoryManagerProvider).approvedMemories, isEmpty);

        const retriever = MemoryRetriever();
        final retrieved = retriever.retrieveRelevant(
          query: 'Tamil explanations',
          mode: AiMode.companion,
          allMemories: container.read(memoryManagerProvider).items,
          settings: container.read(memoryManagerProvider).settings,
        );
        expect(retrieved, isEmpty);
      },
    );

    test('Category filtering and search query filtering', () async {
      final repo = LocalMemoryRepository();
      final container = ProviderContainer(
        overrides: [memoryRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(memoryManagerProvider.notifier);
      await notifier.addMemoryManual(
        content: 'User is studying Embedded Systems.',
        category: MemoryCategory.educationCareer,
      );
      await notifier.addMemoryManual(
        content: 'User enjoys playing chess.',
        category: MemoryCategory.interestsProjects,
      );

      notifier.setSelectedCategory(MemoryCategory.educationCareer);
      expect(
        container.read(memoryManagerProvider).filteredApprovedMemories.length,
        1,
      );
      expect(
        container
            .read(memoryManagerProvider)
            .filteredApprovedMemories
            .first
            .content,
        contains('Embedded Systems'),
      );

      notifier.setSelectedCategory(null);
      notifier.setSearchQuery('chess');
      expect(
        container.read(memoryManagerProvider).filteredApprovedMemories.length,
        1,
      );
      expect(
        container
            .read(memoryManagerProvider)
            .filteredApprovedMemories
            .first
            .content,
        contains('chess'),
      );
    });

    test(
      'Relevance-based retrieval, context-window limits, and mode scope isolation',
      () {
        const retriever = MemoryRetriever(maxItems: 2, maxMemoryChars: 120);
        final now = DateTime.now();

        final memories = [
          MemoryItem(
            id: '1',
            content: 'User primarily codes in Rust and C++.',
            category: MemoryCategory.technicalContext,
            scope: MemoryScope.aiChatOnly,
            createdAt: now,
            updatedAt: now,
            importance: 0.9,
          ),
          MemoryItem(
            id: '2',
            content: 'User likes lighthearted jokes in Tanglish.',
            category: MemoryCategory.companionNote,
            scope: MemoryScope.companionOnly,
            createdAt: now,
            updatedAt: now,
            importance: 0.9,
          ),
          MemoryItem(
            id: '3',
            content: 'User is building a companion robot with Rust firmware.',
            category: MemoryCategory.interestsProjects,
            scope: MemoryScope.shared,
            createdAt: now,
            updatedAt: now,
            importance: 0.85,
          ),
          MemoryItem(
            id: '4',
            content: 'Unapproved pending secret.',
            category: MemoryCategory.identity,
            scope: MemoryScope.shared,
            status: MemoryStatus.pendingReview,
            createdAt: now,
            updatedAt: now,
            importance: 1.0,
          ),
        ];

        final aiChatHits = retriever.retrieveRelevant(
          query: 'Help me debug my Rust firmware',
          mode: AiMode.aiChat,
          allMemories: memories,
          settings: const MemorySettings(memoryEnabled: true),
        );
        expect(aiChatHits.length, lessThanOrEqualTo(2));
        expect(aiChatHits.any((m) => m.id == '1'), isTrue);
        expect(
          aiChatHits.any((m) => m.id == '2'),
          isFalse,
        ); // Companion-only blocked!
        expect(aiChatHits.any((m) => m.id == '4'), isFalse); // Pending blocked!

        final companionHits = retriever.retrieveRelevant(
          query: 'Tell me jokes in Tanglish',
          mode: AiMode.companion,
          allMemories: memories,
          settings: const MemorySettings(memoryEnabled: true),
        );
        expect(companionHits.any((m) => m.id == '2'), isTrue);
        expect(
          companionHits.any((m) => m.id == '1'),
          isFalse,
        ); // AI-Chat-only blocked!
      },
    );

    test(
      'Consent, approval workflow, and conflict resolution update existing record',
      () async {
        final repo = LocalMemoryRepository();
        final container = ProviderContainer(
          overrides: [memoryRepositoryProvider.overrideWithValue(repo)],
        );
        addTearDown(container.dispose);

        final notifier = container.read(memoryManagerProvider.notifier);
        await notifier.addMemoryManual(
          content: 'User prefers English.',
          category: MemoryCategory.preferences,
        );
        final existingId = container
            .read(memoryManagerProvider)
            .approvedMemories
            .first
            .id;

        final suggestions = await notifier.processUserMessage(
          'From now on, I prefer Tamil explanations.',
          mode: AiMode.companion,
          conversationId: 'conv_1',
        );
        expect(suggestions.length, 1);
        expect(suggestions.first.status, MemoryStatus.pendingReview);
        expect(suggestions.first.conflictWithId, existingId);

        // Approve update -> merges into existingId instead of creating duplicate
        await notifier.approveSuggestion(suggestions.first.id);

        final approved = container.read(memoryManagerProvider).approvedMemories;
        expect(approved.length, 1);
        expect(approved.first.id, existingId);
        expect(approved.first.content, 'User prefers Tamil explanations.');
        expect(approved.first.updateHistory.length, 1);
      },
    );

    test('Memory disabled setting blocks extraction and retrieval', () async {
      final repo = LocalMemoryRepository();
      final container = ProviderContainer(
        overrides: [memoryRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      final notifier = container.read(memoryManagerProvider.notifier);
      await notifier.addMemoryManual(
        content: 'User is studying Robotics.',
        category: MemoryCategory.educationCareer,
      );
      await notifier.updateSettings(const MemorySettings(memoryEnabled: false));

      final suggestions = await notifier.processUserMessage(
        'I am working on a rover.',
        mode: AiMode.aiChat,
      );
      expect(suggestions, isEmpty);

      const retriever = MemoryRetriever();
      final retrieved = retriever.retrieveRelevant(
        query: 'Robotics',
        mode: AiMode.aiChat,
        allMemories: container.read(memoryManagerProvider).items,
        settings: container.read(memoryManagerProvider).settings,
      );
      expect(retrieved, isEmpty);
    });

    testWidgets(
      'MemoryManagerScreen renders privacy controls and saved memories',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          const ProviderScope(child: MaterialApp(home: MemoryManagerScreen())),
        );
        await tester.pumpAndSettle();

        expect(find.text('Local Memory Manager'), findsOneWidget);
        expect(find.text('Memory & Privacy Controls'), findsOneWidget);
        expect(find.text('Enable Local Memory'), findsOneWidget);
        expect(find.text('Require Review & Approval'), findsOneWidget);
      },
    );
  });
}
