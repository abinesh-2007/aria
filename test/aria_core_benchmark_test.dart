import 'package:ai_companion/core/ai/ai_mode.dart';
import 'package:ai_companion/core/ai/conversation_session.dart';
import 'package:ai_companion/core/ai/mode_chat_state.dart';
import 'package:ai_companion/core/aria_core/aria_core.dart';
import 'package:ai_companion/core/search/domain/search_state.dart';
import 'package:ai_companion/core/voice/voice_conversation_controller.dart';
import 'package:ai_companion/core/voice/voice_state_models.dart';
import 'package:ai_companion/features/ai_models/domain/download_state.dart';
import 'package:ai_companion/features/ai_models/domain/model_metadata.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/shared/models/chat_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _BenchmarkStats {
  final String label;
  final int frames;
  final double avgUs;
  final double p95Us;
  final int maxUs;

  const _BenchmarkStats({
    required this.label,
    required this.frames,
    required this.avgUs,
    required this.p95Us,
    required this.maxUs,
  });

  @override
  String toString() =>
      '$label ($frames frames): avg=${avgUs.toStringAsFixed(1)}us, '
      'p95=${p95Us.toStringAsFixed(1)}us, max=${maxUs}us';
}

Future<_BenchmarkStats> _measureFrames(
  WidgetTester tester, {
  required String label,
  required Widget widget,
  int warmupFrames = 6,
  int measuredFrames = 36,
  Duration step = const Duration(milliseconds: 16),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(body: Center(child: widget)),
    ),
  );

  // Allow async FragmentProgram asset loading + JIT warmup
  await tester.pump();
  for (var i = 0; i < warmupFrames; i++) {
    await tester.pump(step);
  }

  final samplesUs = <int>[];
  final sw = Stopwatch();
  for (var i = 0; i < measuredFrames; i++) {
    sw
      ..reset()
      ..start();
    await tester.pump(step);
    sw.stop();
    samplesUs.add(sw.elapsedMicroseconds);
  }

  samplesUs.sort();
  final totalUs = samplesUs.fold<int>(0, (sum, v) => sum + v);
  final avgUs = totalUs / samplesUs.length;
  final p95Index = ((samplesUs.length - 1) * 0.95).round();
  return _BenchmarkStats(
    label: label,
    frames: samplesUs.length,
    avgUs: avgUs,
    p95Us: samplesUs[p95Index].toDouble(),
    maxUs: samplesUs.last,
  );
}

ModelManagerState _sampleModelState({
  bool isLoading = false,
  bool isDownloading = false,
  double downloadProgress = 0.0,
  bool lastLoadFailed = false,
  bool isLoaded = true,
}) {
  return ModelManagerState(
    selectedModelId: 'gemma-4-e2b',
    isLoading: isLoading,
    lastLoadFailed: lastLoadFailed,
    downloadState: ModelDownloadState(
      status: isDownloading
          ? DownloadStatus.downloading
          : DownloadStatus.notStarted,
      downloadedBytes: isDownloading ? (downloadProgress * 1000).round() : 0,
      totalBytes: isDownloading ? 1000 : 0,
    ),
    models: [
      ModelMetadata(
        id: 'gemma-4-e2b',
        name: 'Gemma 4 E2B Mobile',
        version: '4.0.1',
        fileName: 'gemma-4-E2B-it.litertlm',
        downloadUrl: 'https://example.com/model.litertlm',
        sizeBytes: 2576980377,
        quantization: 'Int4',
        description: 'Test model',
        requiredRamMb: 3600,
        isDownloaded: true,
        isLoaded: isLoaded,
      ),
    ],
  );
}

ModeChatState _sampleChatState({
  bool isGenerating = false,
  SearchExecutionState searchState = SearchExecutionState.idle,
  String? botText,
}) {
  final now = DateTime(2026, 12, 3, 12, 0);
  final messages = <ChatMessage>[
    ChatMessage(
      id: 'u1',
      text: 'Hello ARIA',
      sender: ChatSender.user,
      timestamp: now,
    ),
    if (botText != null)
      ChatMessage(
        id: 'b1',
        text: botText,
        sender: ChatSender.companion,
        timestamp: now,
      ),
  ];

  return ModeChatState(
    mode: AiMode.companion,
    activeConversationId: 'c1',
    conversations: [
      ConversationSession(
        id: 'c1',
        mode: AiMode.companion,
        title: 'Test',
        messages: messages,
        createdAt: now,
        updatedAt: now,
      ),
    ],
    isGenerating: isGenerating,
    searchState: searchState,
  );
}

void main() {
  group('ARIA Core GLSL Shader & Prototypes', () {
    testWidgets(
      'compiles and loads shaders/aria_core.frag via FragmentProgram.fromAsset',
      (tester) async {
        AriaCoreShaderRegistry.resetForTesting();

        final program = await tester.runAsync(
          () => AriaCoreShaderRegistry.loadProgram(),
        );
        expect(
          program,
          isNotNull,
          reason:
              'shaders/aria_core.frag must compile cleanly with Flutter impellerc and load from asset bundle.',
        );
        final shader = program!.fragmentShader();
        expect(shader, isNotNull);
        shader.dispose();

        // Render Prototype A directly with loaded shader across several frames
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: Scaffold(
              body: Center(
                child: AriaCoreShaderPrototype(
                  size: 220,
                  time: 1.5,
                  yaw: 0.25,
                  pitch: -0.15,
                  palette: AriaCorePalette.solarForge,
                  profile: AriaCoreMotionProfile.forState(
                    AriaCoreVisualState.generating,
                  ),
                  sizePreset: AriaCoreSizePreset.heroLarge,
                  qualitySteps: 34,
                  tokenPulseEnergy: 0.75,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull);
        expect(find.byType(AriaCoreShaderPrototype), findsOneWidget);
      },
    );

    testWidgets(
      'renders Prototype B geodesic mesh cleanly with zero shader dependency',
      (tester) async {
        expect(AriaGeodesicMesh.level1.vertices.length, 42);
        expect(AriaGeodesicMesh.level1.triangles.length, 80);
        expect(AriaGeodesicMesh.level2.vertices.length, 162);
        expect(AriaGeodesicMesh.level2.triangles.length, 320);

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: Scaffold(
              body: Center(
                child: AriaCoreMeshPrototype(
                  size: 220,
                  time: 2.0,
                  yaw: -0.3,
                  pitch: 0.2,
                  palette: AriaCorePalette.abyssBloom,
                  profile: AriaCoreMotionProfile.forState(
                    AriaCoreVisualState.searching,
                  ),
                  sizePreset: AriaCoreSizePreset.heroLarge,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull);
        expect(find.byType(AriaCoreMeshPrototype), findsOneWidget);
      },
    );
  });

  group('ARIA Core Matrix Coverage (4 Qualities x 9 States x 4 Presets x 4 Palettes)', () {
    testWidgets('renders all 4 quality modes without exceptions', (tester) async {
      for (final quality in AriaCoreQuality.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: Scaffold(
              body: Center(
                child: AriaCore(
                  key: ValueKey('quality_${quality.name}'),
                  state: AriaCoreVisualState.thinking,
                  quality: quality,
                  palette: AriaCorePalette.solarForge,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 34));
        expect(tester.takeException(), isNull);

        final state = tester.state<AriaCoreState>(find.byType(AriaCore));
        if (quality == AriaCoreQuality.staticFallback) {
          expect(state.isTickerActive, isFalse);
        } else {
          expect(state.isTickerActive, isTrue);
        }
      }
    });

    testWidgets('renders all 9 visual states cleanly with smooth morphing', (
      tester,
    ) async {
      var tokenCounter = 0;
      for (final visualState in AriaCoreVisualState.values) {
        if (visualState == AriaCoreVisualState.generating) {
          tokenCounter += 2;
        }
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: Scaffold(
              body: Center(
                child: AriaCore(
                  state: visualState,
                  quality: AriaCoreQuality.balanced,
                  amplitude: visualState == AriaCoreVisualState.listening
                      ? 0.68
                      : 0.0,
                  tokenPulseCount: tokenCounter,
                  progress: visualState == AriaCoreVisualState.modelLoading
                      ? 0.62
                      : null,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 32));
        expect(
          tester.takeException(),
          isNull,
          reason: 'State ${visualState.name} must render cleanly',
        );
      }
    });

    testWidgets('renders all 4 size presets with exact bounding dimensions', (
      tester,
    ) async {
      for (final preset in AriaCoreSizePreset.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: Scaffold(
              body: Center(
                child: AriaCore(
                  sizePreset: preset,
                  quality: AriaCoreQuality.balanced,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
        final renderSize = tester.getSize(find.byType(AriaCore));
        expect(renderSize.width, closeTo(preset.diameter, 0.01));
        expect(renderSize.height, closeTo(preset.diameter, 0.01));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
      'adapts cleanly to all 4 Living Intelligence themes and ColorScheme light/dark',
      (tester) async {
        final palettes = <AriaCorePalette>[
          AriaCorePalette.solarForge,
          AriaCorePalette.abyssBloom,
          AriaCorePalette.porcelainVoltage,
          AriaCorePalette.velvetPlasma,
          AriaCorePalette.fromColorScheme(
            ColorScheme.fromSeed(
              seedColor: const Color(0xFFFF7145),
              brightness: Brightness.dark,
            ),
          ),
          AriaCorePalette.fromColorScheme(
            ColorScheme.fromSeed(
              seedColor: const Color(0xFF2F55E7),
              brightness: Brightness.light,
            ),
          ),
        ];

        for (final palette in palettes) {
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(
                colorScheme: ColorScheme.fromSeed(
                  seedColor: palette.primary,
                  brightness: palette.isLightTheme
                      ? Brightness.light
                      : Brightness.dark,
                ),
              ),
              home: Scaffold(
                body: Center(
                  child: AriaCore(
                    palette: palette,
                    quality: AriaCoreQuality.balanced,
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('ARIA Core Interaction, Lifecycle & Reduced Motion', () {
    testWidgets(
      'drag-to-rotate applies 3D yaw/pitch inertia, springs back, and does not block vertical scroll',
      (tester) async {
        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: Scaffold(
              body: ListView(
                controller: scrollController,
                children: [
                  const SizedBox(height: 120),
                  const Center(
                    child: AriaCore(
                      sizePreset: AriaCoreSizePreset.heroLarge,
                      quality: AriaCoreQuality.balanced,
                      interactive: true,
                    ),
                  ),
                  const SizedBox(height: 1200),
                ],
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));

        final coreFinder = find.byType(AriaCore);
        final coreState = tester.state<AriaCoreState>(coreFinder);
        expect(coreState.currentYaw, 0.0);
        expect(coreState.currentPitch, 0.0);

        // Drag diagonally on the core -> updates yaw & pitch AND scrolls ListView vertically
        final gesture = await tester.startGesture(tester.getCenter(coreFinder));
        await gesture.moveBy(const Offset(54, -42));
        await tester.pump(const Duration(milliseconds: 16));

        final yawDuringDrag = coreState.currentYaw;
        final pitchDuringDrag = coreState.currentPitch;
        expect(yawDuringDrag.abs(), greaterThan(0.15));
        expect(pitchDuringDrag.abs(), greaterThan(0.10));

        await gesture.up();
        // Verify scroll was not blocked by AriaCore's passive Listener
        expect(scrollController.offset, greaterThan(0.0));

        // Let harmonic spring recover smoothly toward neutral (0, 0)
        for (var i = 0; i < 140; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(coreState.currentYaw.abs(), lessThan(0.05));
        expect(coreState.currentPitch.abs(), lessThan(0.05));
      },
    );

    testWidgets(
      'spawns real token-arrival photon pulses strictly when tokenPulseCount increases',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Center(
                child: AriaCore(
                  state: AriaCoreVisualState.generating,
                  tokenPulseCount: 0,
                  quality: AriaCoreQuality.balanced,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
        final coreState = tester.state<AriaCoreState>(find.byType(AriaCore));
        expect(coreState.activePhotonPulseCount, 0);

        // Real token chunk arrives -> counter increments
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Center(
                child: AriaCore(
                  state: AriaCoreVisualState.generating,
                  tokenPulseCount: 2,
                  quality: AriaCoreQuality.balanced,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
        expect(coreState.activePhotonPulseCount, greaterThanOrEqualTo(2));

        // Pulses expire naturally after lifetime (~0.85s)
        for (var i = 0; i < 65; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(coreState.activePhotonPulseCount, 0);
      },
    );

    testWidgets(
      'respects MediaQuery.disableAnimations by stopping Ticker and rendering crisp static emblem',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: true),
              child: Scaffold(
                body: Center(
                  child: AriaCore(
                    state: AriaCoreVisualState.listening,
                    quality: AriaCoreQuality.high,
                    amplitude: 0.7,
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        final coreState = tester.state<AriaCoreState>(find.byType(AriaCore));
        expect(coreState.isTickerActive, isFalse);
        expect(find.byType(AriaCoreMeshPrototype), findsOneWidget);
      },
    );

    testWidgets(
      'pauses Ticker automatically when TickerMode is disabled or app is backgrounded',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: TickerMode(
              enabled: true,
              child: Scaffold(
                body: Center(child: AriaCore(quality: AriaCoreQuality.balanced)),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 16));
        final coreState = tester.state<AriaCoreState>(find.byType(AriaCore));
        expect(coreState.isTickerActive, isTrue);

        // Backgrounding app pauses ticker
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(coreState.isTickerActive, isFalse);

        // Resuming app restarts ticker
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        expect(coreState.isTickerActive, isTrue);

        // Offstage / invisible route (TickerMode disabled) pauses ticker
        await tester.pumpWidget(
          const MaterialApp(
            home: TickerMode(
              enabled: false,
              child: Scaffold(
                body: Center(child: AriaCore(quality: AriaCoreQuality.balanced)),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(coreState.isTickerActive, isFalse);
      },
    );
  });

  group('ARIA Core Real State Derivation & Persisted Quality Provider', () {
    test('derives all 9 honest states without fake audio or fake AI state', () {
      // 1. Listening passes real mic amplitude
      final listening = deriveAriaCoreLiveSnapshot(
        modelState: _sampleModelState(),
        voiceStates: const [
          VoiceState(
            recordingStatus: VoiceRecordingStatus.recording,
            recordingAmplitude: 0.74,
          ),
        ],
        voiceConversations: const [
          VoiceConversationState(phase: VoiceTurnPhase.listening),
        ],
        chatStates: [_sampleChatState()],
      );
      expect(listening.state, AriaCoreVisualState.listening);
      expect(listening.amplitude, closeTo(0.74, 0.001));
      expect(listening.hasLiveMicAmplitude, isTrue);

      // 2. Transcribing
      final transcribing = deriveAriaCoreLiveSnapshot(
        modelState: _sampleModelState(),
        voiceStates: const [
          VoiceState(recordingStatus: VoiceRecordingStatus.transcribing),
        ],
        voiceConversations: const [
          VoiceConversationState(phase: VoiceTurnPhase.transcribing),
        ],
        chatStates: [_sampleChatState()],
      );
      expect(transcribing.state, AriaCoreVisualState.transcribing);
      expect(transcribing.amplitude, 0.0);

      // 3. Searching web
      final searching = deriveAriaCoreLiveSnapshot(
        modelState: _sampleModelState(),
        voiceStates: const [VoiceState()],
        voiceConversations: const [VoiceConversationState()],
        chatStates: [
          _sampleChatState(
            isGenerating: true,
            searchState: SearchExecutionState.searchingWeb,
          ),
        ],
      );
      expect(searching.state, AriaCoreVisualState.searching);

      // 4. Thinking (generating before first token)
      final thinking = deriveAriaCoreLiveSnapshot(
        modelState: _sampleModelState(),
        voiceStates: const [VoiceState()],
        voiceConversations: const [VoiceConversationState()],
        chatStates: [_sampleChatState(isGenerating: true, botText: '')],
      );
      expect(thinking.state, AriaCoreVisualState.thinking);
      expect(thinking.tokenPulseCount, 0);

      // 5. Generating (real incoming tokens -> non-zero tokenPulseCount)
      final generating = deriveAriaCoreLiveSnapshot(
        modelState: _sampleModelState(),
        voiceStates: const [VoiceState()],
        voiceConversations: const [VoiceConversationState()],
        chatStates: [
          _sampleChatState(
            isGenerating: true,
            botText: 'Local Gemma 4 E2B is streaming tokens live.',
          ),
        ],
      );
      expect(generating.state, AriaCoreVisualState.generating);
      expect(generating.tokenPulseCount, greaterThan(5));

      // 6. Speaking (honest generic cadence: amplitude=0, hasLivePlaybackAmplitude=false)
      final speaking = deriveAriaCoreLiveSnapshot(
        modelState: _sampleModelState(),
        voiceStates: const [VoiceState(isTtsSpeaking: true)],
        voiceConversations: const [
          VoiceConversationState(phase: VoiceTurnPhase.speaking),
        ],
        chatStates: [_sampleChatState()],
      );
      expect(speaking.state, AriaCoreVisualState.speaking);
      expect(speaking.amplitude, 0.0);
      expect(speaking.hasLivePlaybackAmplitude, isFalse);

      // 7. Model loading / downloading
      final loading = deriveAriaCoreLiveSnapshot(
        modelState: _sampleModelState(
          isDownloading: true,
          downloadProgress: 0.42,
          isLoaded: false,
        ),
        voiceStates: const [VoiceState()],
        voiceConversations: const [VoiceConversationState()],
        chatStates: [_sampleChatState()],
      );
      expect(loading.state, AriaCoreVisualState.modelLoading);
      expect(loading.modelLoadProgress, closeTo(0.42, 0.001));

      // 8. Error (genuine model load failure)
      final error = deriveAriaCoreLiveSnapshot(
        modelState: _sampleModelState(lastLoadFailed: true, isLoaded: false),
        voiceStates: const [VoiceState()],
        voiceConversations: const [VoiceConversationState()],
        chatStates: [_sampleChatState()],
      );
      expect(error.state, AriaCoreVisualState.error);

      // 9. Idle
      final idle = deriveAriaCoreLiveSnapshot(
        modelState: _sampleModelState(),
        voiceStates: const [VoiceState()],
        voiceConversations: const [VoiceConversationState()],
        chatStates: [_sampleChatState()],
      );
      expect(idle.state, AriaCoreVisualState.idle);
      expect(idle.amplitude, 0.0);
      expect(idle.tokenPulseCount, 0);
    });

    test('ariaCoreQualityProvider defaults to balanced and updates cleanly', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(ariaCoreQualityProvider), AriaCoreQuality.balanced);

      container
          .read(ariaCoreQualityProvider.notifier)
          .setQuality(AriaCoreQuality.high);
      expect(container.read(ariaCoreQualityProvider), AriaCoreQuality.high);

      container
          .read(ariaCoreQualityProvider.notifier)
          .setQuality(AriaCoreQuality.reduced);
      expect(container.read(ariaCoreQualityProvider), AriaCoreQuality.reduced);

      container
          .read(ariaCoreQualityProvider.notifier)
          .setQuality(AriaCoreQuality.staticFallback);
      expect(
        container.read(ariaCoreQualityProvider),
        AriaCoreQuality.staticFallback,
      );
    });

    testWidgets('LiveAriaCore mounts and reflects ariaCoreQualityProvider', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ariaCoreLiveStateProvider.overrideWithValue(
              const AriaCoreLiveSnapshot(
                state: AriaCoreVisualState.idle,
                statusLabel: 'On-device AI ready',
              ),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: Center(
                child: LiveAriaCore(
                  sizePreset: AriaCoreSizePreset.lightweightOnboarding,
                  qualityOverride: AriaCoreQuality.staticFallback,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AriaCore), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Prototype A vs Prototype B Frame-Timing Benchmark', () {
    testWidgets(
      'benchmarks Prototype A (High/Balanced) vs Prototype B (Mesh/Reduced/Static)',
      (tester) async {
        // Ensure GLSL shader program is loaded before measuring Prototype A
        await tester.runAsync(() => AriaCoreShaderRegistry.loadProgram());

        final protoAHigh = await _measureFrames(
          tester,
          label: 'Prototype A (GLSL High, 34 steps, 220dp)',
          widget: const AriaCore(
            state: AriaCoreVisualState.generating,
            sizePreset: AriaCoreSizePreset.heroLarge,
            quality: AriaCoreQuality.high,
            engineOverride: AriaCoreRenderEngine.shaderPrototypeA,
            palette: AriaCorePalette.solarForge,
          ),
        );

        final protoABalanced = await _measureFrames(
          tester,
          label: 'Prototype A (GLSL Balanced, 18 steps, 220dp)',
          widget: const AriaCore(
            state: AriaCoreVisualState.generating,
            sizePreset: AriaCoreSizePreset.heroLarge,
            quality: AriaCoreQuality.balanced,
            engineOverride: AriaCoreRenderEngine.shaderPrototypeA,
            palette: AriaCorePalette.solarForge,
          ),
        );

        final protoBMeshL2 = await _measureFrames(
          tester,
          label: 'Prototype B (Canvas Geodesic L2, 320 tris, 220dp)',
          widget: const AriaCore(
            state: AriaCoreVisualState.generating,
            sizePreset: AriaCoreSizePreset.heroLarge,
            quality: AriaCoreQuality.balanced,
            engineOverride: AriaCoreRenderEngine.meshPrototypeB,
            palette: AriaCorePalette.solarForge,
          ),
        );

        final protoBReduced = await _measureFrames(
          tester,
          label: 'Prototype B (Reduced L1, 80 tris, ~30fps, 220dp)',
          widget: const AriaCore(
            state: AriaCoreVisualState.generating,
            sizePreset: AriaCoreSizePreset.heroLarge,
            quality: AriaCoreQuality.reduced,
            engineOverride: AriaCoreRenderEngine.meshPrototypeB,
            palette: AriaCorePalette.solarForge,
          ),
        );

        final staticMode = await _measureFrames(
          tester,
          label: 'Static Fallback (Zero-Ticker Emblem, 220dp)',
          widget: const AriaCore(
            state: AriaCoreVisualState.idle,
            sizePreset: AriaCoreSizePreset.heroLarge,
            quality: AriaCoreQuality.staticFallback,
            palette: AriaCorePalette.solarForge,
          ),
        );

        final compactChat = await _measureFrames(
          tester,
          label: 'AriaCore Compact Chat (Balanced, 56dp)',
          widget: const AriaCore(
            state: AriaCoreVisualState.thinking,
            sizePreset: AriaCoreSizePreset.compactChat,
            quality: AriaCoreQuality.balanced,
            palette: AriaCorePalette.porcelainVoltage,
          ),
        );

        debugPrint('=== ARIA CORE BENCHMARK RESULTS ===');
        debugPrint(protoAHigh.toString());
        debugPrint(protoABalanced.toString());
        debugPrint(protoBMeshL2.toString());
        debugPrint(protoBReduced.toString());
        debugPrint(staticMode.toString());
        debugPrint(compactChat.toString());
        debugPrint('===================================');

        // Sanity bounds (generous for CI/Windows test host while catching hangs/regressions)
        expect(protoAHigh.avgUs, lessThan(50000));
        expect(protoABalanced.avgUs, lessThan(50000));
        expect(protoBMeshL2.avgUs, lessThan(50000));
        expect(protoBReduced.avgUs, lessThan(50000));
        expect(staticMode.avgUs, lessThan(20000));
        expect(compactChat.avgUs, lessThan(50000));
      },
    );
  });
}
