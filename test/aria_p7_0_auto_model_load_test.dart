import 'dart:async';
import 'dart:io';

import 'package:ai_companion/core/ai/conversation_repository.dart';
import 'package:ai_companion/core/search/data/search_settings_repository.dart';
import 'package:ai_companion/core/search/domain/aria_search_provider.dart';
import 'package:ai_companion/core/search/domain/search_result.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/search/presentation/search_settings_controller.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/core/services/background_download_service.dart';
import 'package:ai_companion/features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import 'package:ai_companion/features/ai_models/data/model_settings_repository.dart';
import 'package:ai_companion/features/ai_models/data/model_storage_manager.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/domain/download_state.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeRuntime implements AIRuntimeService {
  bool loaded = false;
  bool visionReady = true;
  bool nextLoadSuccess = true;
  String policyState = 'BALANCED';
  String? policyUnloadReason;
  int initializeCalls = 0;
  Completer<bool>? pendingLoadCompleter;
  final List<String> prompts = [];

  @override
  String? get activeSessionKey => loaded ? 'session_1' : null;

  @override
  bool get isModelLoaded => loaded;

  @override
  bool get isVisionReady => loaded && visionReady;

  @override
  String get visionState => loaded ? 'ready' : 'uninitialized';

  @override
  String? get visionFailureReason => null;

  @override
  Future<String> getModelDirectory() async => '/mock/models';

  @override
  Future<Map<String, dynamic>> getStorageInfo() async => {
        'availableBytes': 8000000000,
        'totalBytes': 16000000000,
        'modelsDirBytes': 2576980377,
        'modelsDirPath': '/mock/models',
      };

  @override
  Future<Map<String, dynamic>> validateModel(String modelPath) async => {
        'isValid': true,
        'fileSize': 2576980377,
      };

  @override
  Future<bool> initializeModel({
    required String modelPath,
    String backend = 'CPU',
  }) async {
    initializeCalls++;
    if (pendingLoadCompleter != null) {
      final result = await pendingLoadCompleter!.future;
      loaded = result;
      return result;
    }
    loaded = nextLoadSuccess;
    return nextLoadSuccess;
  }

  @override
  Future<bool> unloadModel() async {
    loaded = false;
    return true;
  }

  @override
  Future<Map<String, dynamic>> getStatus() async => {
        'isLoaded': loaded,
        'isTextReady': loaded,
        'isVisionReady': isVisionReady,
        'policyState': policyState,
        if (policyUnloadReason != null)
          'lastPolicyUnloadReason': policyUnloadReason,
      };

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
    prompts.add(prompt);
    yield 'Hello! I am ready to help [1].';
  }

  @override
  Future<AiResponse> generate({
    required String prompt,
    String? systemPrompt,
    String? sessionKey,
    List<String>? imagePaths,
  }) async =>
      const AiResponse(text: 'Hello!', isSuccess: true, latencyMs: 10);
}

class _FakeStorageManager extends ModelStorageManager {
  final Set<String> installedFiles;

  _FakeStorageManager(super.runtime, {this.installedFiles = const {'gemma-4-E2B-it.litertlm'}});

  @override
  Future<bool> modelFileExists(String fileName) async =>
      installedFiles.contains(fileName);
}

class _FakeDownloadService implements BackgroundDownloadService {
  int startDownloadCalls = 0;

  @override
  Stream<ModelDownloadState> get downloadStateStream => const Stream.empty();

  @override
  Future<ModelDownloadState> getDownloadStatus() async =>
      const ModelDownloadState();

  @override
  Future<bool> startDownload({
    required String modelId,
    required String downloadUrl,
    required String destinationFile,
    bool wifiOnly = true,
  }) async {
    startDownloadCalls++;
    return true;
  }

  @override
  Future<bool> pauseDownload() async => true;

  @override
  Future<bool> resumeDownload() async => true;

  @override
  Future<bool> cancelDownload() async => true;

  @override
  Future<bool> setWifiOnly(bool wifiOnly) async => true;
}

class _InMemoryModelSettingsRepo implements ModelSettingsRepository {
  ModelSettings _settings;
  _InMemoryModelSettingsRepo({ModelSettings initial = const ModelSettings()})
      : _settings = initial;

  @override
  Future<ModelSettings> loadSettings() async => _settings;

  @override
  Future<void> saveSettings(ModelSettings settings) async {
    _settings = settings;
  }
}

class _InMemorySearchSettingsRepo implements SearchSettingsRepository {
  SearchSettings _settings;
  _InMemorySearchSettingsRepo(this._settings);

  @override
  Future<SearchSettings> loadSettings() async => _settings;

  @override
  Future<void> resetSettings() async {}

  @override
  Future<void> saveSettings(SearchSettings settings) async {
    _settings = settings;
  }
}

class _FakeSearchProvider implements AriaSearchProvider {
  int searchCount = 0;
  @override
  String get id => 'fake_search';

  @override
  AriaSearchCapabilities get capabilities => const AriaSearchCapabilities(
        supportedCategories: {'general_web'},
        supportedLanguages: {'en'},
        supportsBreakingNews: true,
        supportsFullArticleEvidence: false,
        reliability: AriaSearchReliability.high,
        attributionSummary: 'Fake Search',
      );

  @override
  Future<bool> checkAvailability() async => true;

  @override
  void cancelSearch([dynamic cancellation]) {}

  @override
  Future<AriaSearchResponse> search(
    String query,
    AriaSearchOptions options,
  ) async {
    searchCount++;
    return const AriaSearchResponse(
      status: AriaSearchStatus.success,
      providerName: 'fake_search',
      results: [
        SearchResult(
          index: 1,
          title: 'Official News',
          url: 'https://example.com/news',
          snippet: 'Verified live search result.',
        ),
      ],
    );
  }
}

ProviderContainer _makeContainer({
  required _FakeRuntime runtime,
  Set<String> installedFiles = const {'gemma-4-E2B-it.litertlm'},
  _FakeDownloadService? downloadService,
  ModelSettings initialModelSettings = const ModelSettings(),
  ConversationRepository? conversationRepo,
  AriaSearchProvider? searchProvider,
}) {
  return ProviderContainer(
    overrides: [
      aiRuntimeServiceProvider.overrideWithValue(runtime),
      modelStorageManagerProvider.overrideWithValue(
        _FakeStorageManager(runtime, installedFiles: installedFiles),
      ),
      backgroundDownloadServiceProvider.overrideWithValue(
        downloadService ?? _FakeDownloadService(),
      ),
      modelSettingsRepositoryProvider.overrideWithValue(
        _InMemoryModelSettingsRepo(initial: initialModelSettings),
      ),
      if (conversationRepo != null)
        conversationRepositoryProvider.overrideWithValue(conversationRepo),
      if (searchProvider != null) ...[
        ariaSearchProvider.overrideWithValue(searchProvider),
        searchSettingsRepositoryProvider.overrideWithValue(
          _InMemorySearchSettingsRepo(
            const SearchSettings(
              isEnabled: true,
              routingMode: SearchRoutingMode.automatic,
              providerMode: SearchProviderMode.embeddedSearchMobExperimental,
            ),
          ),
        ),
      ],
    ],
  );
}

void main() {
  group('ARIA P7.0 — Automatic Gemma Model Loading', () {
    test('1. Model installed -> automatic load on startup', () async {
      final runtime = _FakeRuntime();
      final container = _makeContainer(runtime: runtime);
      addTearDown(container.dispose);

      container.read(modelManagerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      final state = container.read(modelManagerProvider);
      expect(runtime.initializeCalls, 1);
      expect(state.isAnyModelLoaded, isTrue);
      expect(state.readinessStatus, ModelReadinessStatus.ready);
    });

    test('2. Model missing -> no automatic download and no load', () async {
      final runtime = _FakeRuntime();
      final dl = _FakeDownloadService();
      final container = _makeContainer(
        runtime: runtime,
        installedFiles: const {},
        downloadService: dl,
      );
      addTearDown(container.dispose);

      container.read(modelManagerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(runtime.initializeCalls, 0);
      expect(dl.startDownloadCalls, 0);
      expect(
        container.read(modelManagerProvider).readinessStatus,
        ModelReadinessStatus.unavailable,
      );
    });

    test('3. Model already loaded -> no duplicate loading', () async {
      final runtime = _FakeRuntime()..loaded = true;
      final container = _makeContainer(runtime: runtime);
      addTearDown(container.dispose);

      container.read(modelManagerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(runtime.initializeCalls, 0);
      expect(container.read(modelManagerProvider).isAnyModelLoaded, isTrue);
    });

    test('4. Model currently loading -> single-flight deduplication', () async {
      final runtime = _FakeRuntime();
      final completer = Completer<bool>();
      runtime.pendingLoadCompleter = completer;

      final container = _makeContainer(runtime: runtime);
      addTearDown(container.dispose);

      container.read(modelManagerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(
        container.read(modelManagerProvider).readinessStatus,
        ModelReadinessStatus.loading,
      );

      final f1 = container
          .read(modelManagerProvider.notifier)
          .loadModel('gemma-4-e2b');
      final f2 = container
          .read(modelManagerProvider.notifier)
          .ensureModelLoadedForConversation();

      completer.complete(true);
      final results = await Future.wait([f1, f2]);

      expect(results, [true, true]);
      expect(runtime.initializeCalls, 1);
    });

    test('5. Switching between Companion and AI Chat reuses loaded model', () async {
      final runtime = _FakeRuntime();
      final container = _makeContainer(
        runtime: runtime,
        conversationRepo: LocalConversationRepository(),
      );
      addTearDown(container.dispose);

      container.listen(companionChatProvider, (_, _) {});
      container.listen(aiChatProvider, (_, _) {});
      container.read(modelManagerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(runtime.initializeCalls, 1);

      await container
          .read(companionChatProvider.notifier)
          .sendMessage('What is RAM?');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await container
          .read(aiChatProvider.notifier)
          .sendMessage('Explain ROM briefly');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(runtime.initializeCalls, 1);
      expect(
        container.read(companionChatProvider).messages.last.text,
        contains('Hello!'),
      );
      expect(
        container.read(aiChatProvider).messages.last.text,
        contains('Hello!'),
      );
      expect(runtime.prompts.length, 2);
    });

    test('6. Background & foreground recovery reuses loaded or reloads P3 unload', () async {
      final runtime = _FakeRuntime();
      final container = _makeContainer(runtime: runtime);
      addTearDown(container.dispose);

      container.read(modelManagerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(runtime.initializeCalls, 1);

      // Resume while still loaded -> reuse without reload
      await container.read(modelManagerProvider.notifier).handleAppResumed();
      expect(runtime.initializeCalls, 1);

      // Simulate P3 background unload due to low RAM, then recovery on resume
      runtime.loaded = false;
      runtime.policyUnloadReason = 'low_available_ram_800mb';
      runtime.policyState = 'BALANCED';
      await container.read(modelManagerProvider.notifier).handleAppResumed();

      expect(runtime.initializeCalls, 2);
      expect(container.read(modelManagerProvider).isAnyModelLoaded, isTrue);
    });

    test('7. Memory-constrained device skips auto-load safely', () async {
      final runtime = _FakeRuntime()
        ..policyState = 'RESOURCE_CONSTRAINED'
        ..policyUnloadReason = 'low_available_ram_700mb';
      final container = _makeContainer(runtime: runtime);
      addTearDown(container.dispose);

      container.read(modelManagerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(runtime.initializeCalls, 0);
      expect(
        container.read(modelManagerProvider).readinessStatus,
        ModelReadinessStatus.unloadedByPolicy,
      );
    });

    test('8. Thermal restriction skips auto-load safely', () async {
      final runtime = _FakeRuntime()
        ..policyState = 'RESOURCE_CONSTRAINED'
        ..policyUnloadReason = 'thermal_severe';
      final container = _makeContainer(runtime: runtime);
      addTearDown(container.dispose);

      container.read(modelManagerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(runtime.initializeCalls, 0);
      expect(
        container.read(modelManagerProvider).lastPolicyUnloadReason,
        'thermal_severe',
      );
    });

    test('9. Model load failure sets loadFailed and explicit retry recovers', () async {
      final runtime = _FakeRuntime()..nextLoadSuccess = false;
      final container = _makeContainer(runtime: runtime);
      addTearDown(container.dispose);

      container.read(modelManagerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(runtime.initializeCalls, 1);
      expect(
        container.read(modelManagerProvider).readinessStatus,
        ModelReadinessStatus.loadFailed,
      );

      // Resume should NOT loop failed loads automatically
      await container.read(modelManagerProvider.notifier).handleAppResumed();
      expect(runtime.initializeCalls, 1);

      // Explicit user retry succeeds
      runtime.nextLoadSuccess = true;
      final retried = await container
          .read(modelManagerProvider.notifier)
          .ensureModelLoadedForConversation(allowRetryAfterFailure: true);
      expect(retried, isTrue);
      expect(runtime.initializeCalls, 2);
      expect(
        container.read(modelManagerProvider).readinessStatus,
        ModelReadinessStatus.ready,
      );
    });

    test('10. Auto-load setting disabled preserves manual loading and persists', () async {
      final runtime = _FakeRuntime();
      final container = _makeContainer(
        runtime: runtime,
        initialModelSettings: const ModelSettings(autoLoadOnStartup: false),
      );
      addTearDown(container.dispose);

      container.read(modelManagerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(runtime.initializeCalls, 0);
      expect(container.read(modelManagerProvider).autoLoadOnStartup, isFalse);

      await container
          .read(modelManagerProvider.notifier)
          .setAutoLoadOnStartup(true);
      expect(container.read(modelManagerProvider).autoLoadOnStartup, isTrue);

      final manualOk = await container
          .read(modelManagerProvider.notifier)
          .loadModel('gemma-4-e2b');
      expect(manualOk, isTrue);
      expect(runtime.initializeCalls, 1);
    });

    test('11. App startup with previous conversations preserves history', () async {
      final tempDir = await Directory.systemTemp.createTemp('aria_p7_conv_');
      addTearDown(() async {
        for (var i = 0; i < 5; i++) {
          try {
            if (tempDir.existsSync()) {
              await tempDir.delete(recursive: true);
            }
            return;
          } catch (_) {
            await Future<void>.delayed(const Duration(milliseconds: 30));
          }
        }
      });
      final repo = LocalConversationRepository(
        directoryResolver: () async => tempDir.path,
      );
      final runtime = _FakeRuntime();

      final c1 = _makeContainer(runtime: runtime, conversationRepo: repo);
      c1.read(modelManagerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await c1.read(companionChatProvider.notifier).sendMessage('Remember me');
      await c1.read(companionChatProvider.notifier).flushPendingPersist();
      c1.dispose();

      final runtime2 = _FakeRuntime();
      final c2 = _makeContainer(runtime: runtime2, conversationRepo: repo);
      addTearDown(c2.dispose);
      c2.read(modelManagerProvider);
      c2.read(companionChatProvider);
      for (var i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (runtime2.initializeCalls >= 1 &&
            !c2.read(companionChatProvider).isRestoring &&
            c2
                .read(companionChatProvider)
                .messages
                .any((m) => m.text.contains('Remember me'))) {
          break;
        }
      }
      await c2.read(companionChatProvider.notifier).flushPendingPersist();

      expect(runtime2.initializeCalls, 1);
      expect(
        c2
            .read(companionChatProvider)
            .messages
            .any((m) => m.text.contains('Remember me')),
        isTrue,
      );
    });

    test('12. Search functionality works after automatic loading', () async {
      final runtime = _FakeRuntime();
      final searchProvider = _FakeSearchProvider();
      final container = _makeContainer(
        runtime: runtime,
        searchProvider: searchProvider,
      );
      addTearDown(container.dispose);

      container.read(modelManagerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(container.read(modelManagerProvider).isAnyModelLoaded, isTrue);

      await container
          .read(aiChatProvider.notifier)
          .sendMessage('What is the latest news today?');

      expect(searchProvider.searchCount, greaterThanOrEqualTo(1));
      final lastMsg = container.read(aiChatProvider).messages.last;
      expect(lastMsg.searchSources, isNotNull);
      expect(lastMsg.searchSources!.length, 1);
    });
  });
}
