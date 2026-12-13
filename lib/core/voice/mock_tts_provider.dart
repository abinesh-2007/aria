/// Reusable Mock Implementation of ExpressiveTtsProvider for Hermetic Unit & Widget Testing.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'tts_interface.dart';
import 'voice_state_models.dart';

class MockTtsProvider implements ExpressiveTtsProvider {
  bool _isReady = false;
  bool _isSpeaking = false;
  TtsSynthesisRequest? lastRequest;
  int synthesizeCallCount = 0;
  bool shouldFail = false;
  String? failMessage;
  Completer<void>? blockCompleter;

  @override
  String get providerId => 'mock_tts_provider';

  @override
  String get providerName => 'Mock Offline TTS';

  @override
  bool get isReady => _isReady;

  bool get isSpeaking => _isSpeaking;

  @override
  Future<void> initialize() async {
    _isReady = true;
  }

  @override
  Stream<TtsAudioChunk> synthesizeStream(TtsSynthesisRequest request) async* {
    synthesizeCallCount++;
    lastRequest = request;

    if (shouldFail) {
      throw Exception(failMessage ?? 'Simulated TTS failure');
    }

    _isSpeaking = true;
    for (int i = 0; i < 3; i++) {
      if (!_isSpeaking) break;
      if (blockCompleter != null && !blockCompleter!.isCompleted) {
        await blockCompleter!.future;
      }
      if (!_isSpeaking) break;
      yield TtsAudioChunk(
        pcmBytes: Uint8List(320),
        chunkIndex: i,
        isLastChunk: i == 2,
        sampleRate: 16000,
      );
    }
    _isSpeaking = false;
  }

  @override
  Future<AudioRecordingResult> synthesizeToFile(
    TtsSynthesisRequest request,
    String outputPath,
  ) async {
    synthesizeCallCount++;
    lastRequest = request;

    if (shouldFail) {
      throw Exception(failMessage ?? 'Simulated TTS failure');
    }

    // Write a dummy 44-byte WAV header + 320 bytes PCM
    final file = File(outputPath);
    file.parent.createSync(recursive: true);
    final bytes = List<int>.filled(364, 0);
    file.writeAsBytesSync(bytes);

    return AudioRecordingResult(
      filePath: outputPath,
      durationMs: 1200,
      fileSizeBytes: bytes.length,
      sampleRate: 16000,
      channels: 1,
      format: 'wav',
    );
  }

  @override
  Future<void> stop() async {
    _isSpeaking = false;
    if (blockCompleter != null && !blockCompleter!.isCompleted) {
      blockCompleter!.complete();
    }
  }

  @override
  Future<void> dispose() async {
    _isSpeaking = false;
    _isReady = false;
    if (blockCompleter != null && !blockCompleter!.isCompleted) {
      blockCompleter!.complete();
    }
  }
}
