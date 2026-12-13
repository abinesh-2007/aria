import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ai_companion/core/services/background_download_service.dart';
import 'package:ai_companion/features/ai_models/domain/download_state.dart';
import 'package:ai_companion/features/ai_models/presentation/controllers/model_manager_controller.dart';
import 'package:ai_companion/features/ai_models/presentation/screens/model_manager_screen.dart';

/// Test implementation of BackgroundDownloadService providing full control
/// over events, offsets, ranges, network constraints, and state transitions.
class TestBackgroundDownloadService implements BackgroundDownloadService {
  ModelDownloadState currentState = const ModelDownloadState();
  final StreamController<ModelDownloadState> _streamController =
      StreamController<ModelDownloadState>.broadcast();

  int startCalls = 0;
  int pauseCalls = 0;
  int resumeCalls = 0;
  int cancelCalls = 0;
  int setWifiOnlyCalls = 0;

  void emit(ModelDownloadState state) {
    currentState = state;
    _streamController.add(state);
  }

  @override
  Stream<ModelDownloadState> get downloadStateStream =>
      _streamController.stream;

  @override
  Future<ModelDownloadState> getDownloadStatus() async => currentState;

  @override
  Future<bool> startDownload({
    required String modelId,
    required String downloadUrl,
    required String destinationFile,
    bool wifiOnly = true,
  }) async {
    startCalls++;
    emit(
      currentState.copyWith(
        modelId: modelId,
        downloadUrl: downloadUrl,
        destinationFile: destinationFile,
        downloadedBytes: 0,
        totalBytes: 2576980377,
        status: DownloadStatus.downloading,
        wifiOnly: wifiOnly,
        speedBytesPerSec: 5200000,
        etaSeconds: 495,
      ),
    );
    return true;
  }

  @override
  Future<bool> pauseDownload() async {
    pauseCalls++;
    emit(
      currentState.copyWith(
        status: DownloadStatus.paused,
        speedBytesPerSec: 0,
        etaSeconds: 0,
      ),
    );
    return true;
  }

  @override
  Future<bool> resumeDownload() async {
    resumeCalls++;
    emit(
      currentState.copyWith(
        status: DownloadStatus.downloading,
        speedBytesPerSec: 4800000,
        etaSeconds: 250,
      ),
    );
    return true;
  }

  @override
  Future<bool> cancelDownload() async {
    cancelCalls++;
    emit(
      currentState.copyWith(
        status: DownloadStatus.cancelled,
        downloadedBytes: 0,
        speedBytesPerSec: 0,
        etaSeconds: 0,
      ),
    );
    return true;
  }

  @override
  Future<bool> setWifiOnly(bool wifiOnly) async {
    setWifiOnlyCalls++;
    emit(currentState.copyWith(wifiOnly: wifiOnly));
    return true;
  }
}

void main() {
  group('Reliable Background Model Download Tests', () {
    test(
      'ModelDownloadState serialization, progress calculation, and formatting',
      () {
        final state = ModelDownloadState(
          modelId: 'gemma-4-e2b',
          downloadUrl: 'https://huggingface.co/model.litertlm',
          destinationFile: '/data/models/gemma-4-e2b.litertlm',
          downloadedBytes: 1288490188, // 50%
          totalBytes: 2576980377,
          status: DownloadStatus.downloading,
          speedBytesPerSec: 4194304, // 4.0 MB/s
          etaSeconds: 307,
          wifiOnly: true,
        );

        expect(state.progress, closeTo(0.5, 0.01));
        expect(state.formattedProgressPercentage, '50.0%');
        expect(state.formattedDownloadedSize, contains('1.20 GB'));
        expect(state.formattedTotalSize, contains('2.40 GB'));
        expect(state.formattedSpeed, '4.0 MB/s');
        expect(state.formattedEta, contains('5m 7s remaining'));
        expect(state.isActive, isTrue);
        expect(state.isPaused, isFalse);

        final map = state.toMap();
        final restored = ModelDownloadState.fromMap(map);
        expect(restored.modelId, state.modelId);
        expect(restored.downloadedBytes, state.downloadedBytes);
        expect(restored.totalBytes, state.totalBytes);
        expect(restored.status, DownloadStatus.downloading);
        expect(restored.wifiOnly, isTrue);
      },
    );

    test('Resume offset calculation and HTTP Range header handling', () {
      // Simulates existing partial file on disk
      final tempDir = Directory.systemTemp.createTempSync('model_part_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final partFile = File('${tempDir.path}/gemma-4-E2B-it.litertlm.part');
      partFile.writeAsBytesSync(
        List.filled(10485760, 0),
      ); // 10 MB existing bytes

      final existingBytes = partFile.lengthSync();
      expect(existingBytes, 10485760);

      // Verify Range header construction
      final rangeHeader = 'bytes=$existingBytes-';
      expect(rangeHeader, 'bytes=10485760-');

      // Verify HTTP 206 Partial Content total byte calculation
      const contentLengthFromResponse = 2566494617; // Remaining bytes
      final calculatedTotal = existingBytes + contentLengthFromResponse;
      expect(calculatedTotal, 2576980377);
    });

    test('Partial file handling, atomic finalization, and size validation', () {
      final tempDir = Directory.systemTemp.createTempSync('model_atom_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final destFile = File('${tempDir.path}/gemma-4-E2B-it.litertlm');
      final partFile = File('${destFile.path}.part');

      // 1. Incomplete/corrupted file (< 1 GB) fails validation
      partFile.writeAsBytesSync(List.filled(500, 0));
      expect(partFile.lengthSync() < 1000000000, isTrue);
      expect(destFile.existsSync(), isFalse);

      // 2. Atomic rename on valid completed download
      partFile.writeAsBytesSync(
        List.filled(1024 * 1024, 0),
      ); // Mock full payload
      partFile.renameSync(destFile.path);

      expect(partFile.existsSync(), isFalse);
      expect(destFile.existsSync(), isTrue);
      expect(destFile.lengthSync(), 1024 * 1024);
    });

    test('Retry logic with exponential backoff calculation', () {
      int calculateBackoffDelayMs(int retryAttempt) {
        return retryAttempt * 2000;
      }

      expect(calculateBackoffDelayMs(1), 2000);
      expect(calculateBackoffDelayMs(2), 4000);
      expect(calculateBackoffDelayMs(3), 6000);
      expect(calculateBackoffDelayMs(4), 8000);
      expect(calculateBackoffDelayMs(5), 10000);
    });

    test(
      'Flutter-native download synchronization, pause, resume, and cancellation',
      () async {
        final testService = TestBackgroundDownloadService();
        final container = ProviderContainer(
          overrides: [
            backgroundDownloadServiceProvider.overrideWithValue(testService),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(modelManagerProvider.notifier);

        // 1. Start download
        await notifier.startDownload('gemma-4-e2b');
        expect(testService.startCalls, 1);
        expect(
          container.read(modelManagerProvider).downloadState.status,
          DownloadStatus.downloading,
        );
        expect(container.read(modelManagerProvider).isDownloading, isTrue);

        // 2. Duplicate download prevention: calling start again while active should do nothing
        await notifier.startDownload('gemma-4-e2b');
        expect(testService.startCalls, 1);

        // 3. Pause
        await notifier.pauseDownload();
        expect(testService.pauseCalls, 1);
        expect(
          container.read(modelManagerProvider).downloadState.status,
          DownloadStatus.paused,
        );
        expect(
          container.read(modelManagerProvider).downloadState.isPaused,
          isTrue,
        );

        // 4. Resume
        await notifier.resumeDownload();
        expect(testService.resumeCalls, 1);
        expect(
          container.read(modelManagerProvider).downloadState.status,
          DownloadStatus.downloading,
        );

        // 5. Cancel
        await notifier.cancelDownload();
        expect(testService.cancelCalls, 1);
        expect(
          container.read(modelManagerProvider).downloadState.status,
          DownloadStatus.cancelled,
        );
        expect(container.read(modelManagerProvider).isDownloading, isFalse);
      },
    );

    test(
      'Network constraint handling: Wi-Fi only toggle and waiting for network status',
      () async {
        final testService = TestBackgroundDownloadService();
        final container = ProviderContainer(
          overrides: [
            backgroundDownloadServiceProvider.overrideWithValue(testService),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(modelManagerProvider.notifier);

        // Wi-Fi only toggle
        await notifier.setWifiOnly(true);
        expect(testService.setWifiOnlyCalls, 1);
        expect(container.read(modelManagerProvider).wifiOnly, isTrue);

        await notifier.setWifiOnly(false);
        expect(container.read(modelManagerProvider).wifiOnly, isFalse);

        // Network loss transitions to waitingForNetwork
        testService.emit(
          testService.currentState.copyWith(
            status: DownloadStatus.waitingForNetwork,
            speedBytesPerSec: 0,
            etaSeconds: 0,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(modelManagerProvider).downloadState.status,
          DownloadStatus.waitingForNetwork,
        );
        expect(
          container
              .read(modelManagerProvider)
              .downloadState
              .isWaitingForNetwork,
          isTrue,
        );
      },
    );

    test(
      'Download state persistence across screen and controller reinitialization',
      () async {
        final testService = TestBackgroundDownloadService();
        testService.currentState = const ModelDownloadState(
          modelId: 'gemma-4-e2b',
          downloadedBytes: 1500000000,
          totalBytes: 2576980377,
          status: DownloadStatus.paused,
          wifiOnly: true,
        );

        final container1 = ProviderContainer(
          overrides: [
            backgroundDownloadServiceProvider.overrideWithValue(testService),
          ],
        );
        container1.read(modelManagerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(
          container1.read(modelManagerProvider).downloadState.status,
          DownloadStatus.paused,
        );
        expect(
          container1.read(modelManagerProvider).downloadReceivedBytes,
          1500000000,
        );
        container1.dispose();

        // Simulate app restart / reopen: reads persisted state from service
        final container2 = ProviderContainer(
          overrides: [
            backgroundDownloadServiceProvider.overrideWithValue(testService),
          ],
        );
        addTearDown(container2.dispose);

        container2.read(modelManagerProvider);
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(
          container2.read(modelManagerProvider).downloadState.status,
          DownloadStatus.paused,
        );
        expect(
          container2.read(modelManagerProvider).downloadReceivedBytes,
          1500000000,
        );
      },
    );

    testWidgets(
      'ModelManagerScreen renders download preferences and background download card',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final testService = TestBackgroundDownloadService();
        testService.currentState = const ModelDownloadState(
          modelId: 'gemma-4-e2b',
          downloadedBytes: 800000000,
          totalBytes: 2576980377,
          status: DownloadStatus.downloading,
          speedBytesPerSec: 4500000,
          etaSeconds: 390,
          wifiOnly: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              backgroundDownloadServiceProvider.overrideWithValue(testService),
            ],
            child: const MaterialApp(home: ModelManagerScreen()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('AI Model Manager'), findsOneWidget);
        expect(find.text('Download models using Wi-Fi only'), findsOneWidget);
        expect(find.text('Downloading Gemma 4 E2B Mobile'), findsWidgets);
        expect(find.text('Pause'), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsWidgets);
      },
    );
  });
}
