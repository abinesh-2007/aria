import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/search/data/embedded_searchmob_provider.dart';
import 'package:ai_companion/core/search/data/search_mob_client.dart';
import 'package:ai_companion/core/search/domain/aria_search_provider.dart';
import 'package:ai_companion/core/search/domain/search_cancellation.dart';
import 'package:ai_companion/core/search/domain/search_mob_result.dart';
import 'package:ai_companion/core/search/domain/search_settings.dart';
import 'package:ai_companion/core/search/domain/search_state.dart';
import 'package:ai_companion/core/search/presentation/search_settings_controller.dart';
import 'package:ai_companion/core/services/ai_runtime_service.dart';
import 'package:ai_companion/features/ai_models/domain/ai_response.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/companion/presentation/controllers/companion_chat_controller.dart';

class _CountingSearchMobClient extends SearchMobClient {
  int calls = 0;

  @override
  Future<SearchMobResult> search(
    String query, {
    int port = 8787,
    int maxResults = 5,
    String? languageCode,
    SearchCancellation? cancellation,
  }) async {
    calls++;
    return SearchMobResult.unavailable('Should not hit localhost:8787');
  }
}

class _FakeRuntime implements AIRuntimeService {
  final List<String> prompts = [];

  @override
  bool get isModelLoaded => true;
  @override
  bool get isVisionReady => false;
  @override
  String get visionState => 'uninitialized';
  @override
  String? get visionFailureReason => null;
  @override
  String? get activeSessionKey => 'companion:test';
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
  }) async => const AiResponse(text: 'ok', latencyMs: 1, tokensGenerated: 1);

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
    yield 'Chennai is the capital city of Tamil Nadu [1].';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('P6.2 Embedded SearchMob Provider', () {
    const channel = MethodChannel('com.aicompanion.app/embedded_search_test');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('1. Maps MethodChannel results, timestamps, and availability cleanly', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'isAvailable') return true;
            if (call.method == 'search') {
              return <String, dynamic>{
                'status': 'success',
                'query': call.arguments['query'],
                'results': [
                  {
                    'title': 'Chennai - Wikipedia',
                    'url': 'https://en.wikipedia.org/wiki/Chennai',
                    'snippet': 'Chennai is the capital of Tamil Nadu, India.',
                    'engine': 'wikipedia',
                    'publishedMillis': 1732924800000,
                  },
                  {
                    'title': 'Unsafe',
                    'url': 'http://insecure.example.com',
                    'snippet': 'Filtered out',
                    'engine': 'ddg',
                  },
                ],
              };
            }
            return null;
          });

      final provider = EmbeddedSearchMobProvider(channel: channel);
      expect(await provider.checkAvailability(), isTrue);

      final resp = await provider.search(
        'Tell me about Chennai',
        const AriaSearchOptions(),
      );
      expect(resp.status, AriaSearchStatus.success);
      expect(resp.results.length, 1);
      expect(resp.results.first.title, 'Chennai - Wikipedia');
      expect(resp.results.first.publishedDate, isNotNull);
    });

    test('2. Handles cancellation, timeout, and release-stub unavailable', () async {
      final cancelledCalls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'cancel') {
              cancelledCalls.add(call.arguments['requestId'] as String);
              return true;
            }
            if (call.method == 'search') {
              await Future<void>.delayed(const Duration(milliseconds: 60));
              return <String, dynamic>{'status': 'cancelled'};
            }
            return null;
          });

      final provider = EmbeddedSearchMobProvider(channel: channel);
      final token = SearchCancellation();
      final future = provider.search(
        'Latest AI news',
        AriaSearchOptions(cancellation: token),
      );
      token.cancel();
      final cancelResp = await future;
      expect(cancelResp.status, AriaSearchStatus.cancelled);
      expect(cancelledCalls, isNotEmpty);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'isAvailable') return false;
            return <String, dynamic>{
              'status': 'unavailable',
              'errorMessage': 'Embedded SearchMob is disabled in release builds.',
            };
          });
      expect(await provider.checkAvailability(), isFalse);
      final releaseResp = await provider.search(
        'Who is Albert Einstein?',
        const AriaSearchOptions(),
      );
      expect(releaseResp.status, AriaSearchStatus.unavailable);
    });

    test('3. ModeChatNotifier uses embeddedSearchMobExperimental with zero port 8787 calls', () async {
      final countingSearchMob = _CountingSearchMobClient();
      final runtime = _FakeRuntime();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'isAvailable') return true;
            if (call.method == 'search') {
              return <String, dynamic>{
                'status': 'success',
                'query': call.arguments['query'],
                'results': [
                  {
                    'title': 'Chennai - Wikipedia',
                    'url': 'https://en.wikipedia.org/wiki/Chennai',
                    'snippet': 'Chennai is the capital city of Tamil Nadu.',
                    'engine': 'wikipedia',
                  },
                ],
              };
            }
            return null;
          });

      final container = ProviderContainer(
        overrides: [
          aiRuntimeServiceProvider.overrideWithValue(runtime),
          searchMobClientProvider.overrideWithValue(countingSearchMob),
          ariaSearchProvider.overrideWithValue(
            EmbeddedSearchMobProvider(channel: channel),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(searchSettingsProvider.notifier)
          .setProviderMode(SearchProviderMode.embeddedSearchMobExperimental);

      final chat = container.read(companionChatProvider.notifier);
      await chat.sendMessage('Tell me about Chennai', forceSearch: true);
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(
        container.read(companionChatProvider).searchState,
        SearchExecutionState.searchCompleted,
      );
      expect(countingSearchMob.calls, 0);
      expect(runtime.prompts.last, contains('Chennai - Wikipedia'));
    });
  });
}
