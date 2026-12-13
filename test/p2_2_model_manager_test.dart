import 'dart:async';
import 'package:ai_companion/core/services/gemma_engine.dart';
import 'package:ai_companion/features/ai_models/domain/model_metadata.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/ai_models/presentation/screens/model_manager_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Runtime extends GemmaEngine {
  bool allowUnload = false;
  final calls = <String>[];

  @override
  Future<bool> unloadModel() async {
    calls.add('unload');
    return allowUnload;
  }

  @override
  Future<Map<String, dynamic>> validateModel(String modelPath) async {
    calls.add('validate');
    return {'isValid': true};
  }

  @override
  Future<bool> initializeModel({
    required String modelPath,
    String backend = 'CPU',
  }) async {
    calls.add('load:$backend');
    return true;
  }
}

class _InstalledModelManager extends ModelManagerNotifier {
  @override
  ModelManagerState build() => const ModelManagerState(
    selectedModelId: 'gemma-4-e2b',
    models: [
      ModelMetadata(
        id: 'gemma-4-e2b',
        name: 'Gemma 4 E2B Mobile',
        fileName: 'gemma.litertlm',
        version: '4',
        downloadUrl: '',
        sizeBytes: 1,
        requiredRamMb: 3600,
        quantization: 'Int4',
        description: 'Test model',
        isDownloaded: true,
        isLoaded: true,
      ),
    ],
  );
}

void main() {
  test(
    'trace metadata stays with its stream and cancellation reaches the native subscription',
    () async {
      final ids = <(int, int)>[];
      final tokens = <String>[];
      final cancelled = Completer<void>();
      final events = StreamController<dynamic>(onCancel: cancelled.complete);
      final stream = GemmaEngine.decodeTokenEvents(
        events.stream,
        (g, c) => ids.add((g, c)),
      );
      final sub = stream.listen(tokens.add);
      events.add('answer');
      events.add({'gen': 43, 'conv': 7});
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(cancelled.isCompleted, isTrue);
      await events.close();
      expect(tokens, ['answer']);
      expect(ids, [(43, 7)]);
    },
  );

  testWidgets('Manager reports unload failure, retries and reloads on CPU', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final runtime = _Runtime();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          aiRuntimeServiceProvider.overrideWithValue(runtime),
          modelManagerProvider.overrideWith(_InstalledModelManager.new),
        ],
        child: const MaterialApp(home: ModelManagerScreen()),
      ),
    );
    expect(find.text('AI Model Manager'), findsOneWidget);
    Future<void> tap(String label) async {
      final button = find.text(label);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await tap('Unload Model');
    expect(find.textContaining('unload failed'), findsOneWidget);
    runtime.allowUnload = true;
    await tap('Unload Model');
    await tap('Load (CPU)');
    expect(find.text('Unload Model'), findsOneWidget);
    expect(runtime.calls, ['unload', 'unload', 'validate', 'load:CPU']);
  });
}
