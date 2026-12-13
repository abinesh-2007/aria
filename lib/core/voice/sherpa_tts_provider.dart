/// Sherpa-ONNX VITS/Piper Text-to-Speech Provider.
///
/// Executes offline VITS neural speech synthesis via on-device ONNX Runtime.
/// Supports sentence streaming, prosodic length/noise variations for emotions,
/// and low-memory native resource release.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;
import '../logging/app_logger.dart';
import 'tts_interface.dart';
import 'tts_model_manager.dart';
import 'voice_state_models.dart';

class SherpaTtsProvider implements ExpressiveTtsProvider {
  static const String _tag = 'SherpaTtsProvider';

  final TtsModelManager _modelManager;
  sherpa.OfflineTts? _tts;
  String? _activeVoiceId;
  bool _isCancelled = false;

  SherpaTtsProvider({TtsModelManager? modelManager})
    : _modelManager = modelManager ?? TtsModelManager();

  @override
  String get providerId => 'sherpa_onnx_vits';

  @override
  String get providerName => 'Sherpa-ONNX Piper VITS';

  @override
  bool get isReady => _tts != null;

  String? get activeVoiceId => _activeVoiceId;

  /// Loads model weights for a specific voice into native ONNX memory.
  Future<bool> loadVoice(String voiceId) async {
    final info = TtsVoiceCatalog.getById(voiceId);
    if (info == null) {
      AppLogger.w('Voice $voiceId not found in catalog', tag: _tag);
      return false;
    }

    if (_activeVoiceId == voiceId && _tts != null) {
      return true; // Already loaded
    }

    // Release previously loaded voice if switching to keep single-voice memory budget
    await dispose();

    final voiceDir = await _modelManager.getVoiceDirectory(voiceId);
    final modelPath = '${voiceDir.path}/${info.modelFileName}';
    final tokensPath = '${voiceDir.path}/${info.tokensFileName}';
    final dataDirPath = '${voiceDir.path}/${info.dataDirName}';

    final modelFile = File(modelPath);
    final tokensFile = File(tokensPath);

    if (!modelFile.existsSync() || !tokensFile.existsSync()) {
      AppLogger.w(
        'Voice artifacts for $voiceId not found on disk ($modelPath)',
        tag: _tag,
      );
      return false;
    }

    try {
      final vitsConfig = sherpa.OfflineTtsVitsModelConfig(
        model: modelPath,
        tokens: tokensPath,
        dataDir: Directory(dataDirPath).existsSync() ? dataDirPath : '',
        noiseScale: 0.667,
        noiseScaleW: 0.8,
        lengthScale: 1.0,
      );

      final modelConfig = sherpa.OfflineTtsModelConfig(
        vits: vitsConfig,
        numThreads: 2,
        debug: false,
        provider: 'cpu',
      );

      final ttsConfig = sherpa.OfflineTtsConfig(
        model: modelConfig,
        maxNumSentences: 1,
      );

      _tts = sherpa.OfflineTts(ttsConfig);
      _activeVoiceId = voiceId;
      AppLogger.i('Sherpa-ONNX TTS voice loaded: $voiceId', tag: _tag);
      return true;
    } catch (e, stack) {
      AppLogger.e(
        'Failed to initialize Sherpa-ONNX TTS: $e\n$stack',
        tag: _tag,
      );
      _tts = null;
      _activeVoiceId = null;
      return false;
    }
  }

  @override
  Future<void> initialize() async {
    // Defaults to Companion Aria voice
    await loadVoice(TtsVoiceCatalog.ariaWarm.id);
  }

  /// Calculates VITS noise and length scale based on target emotion and style.
  (double noiseScale, double noiseScaleW, double lengthScale)
  _getAcousticParams(TtsSynthesisRequest request) {
    // Length scale: inverse of speed (shorter length = faster speech)
    final lengthScale = (1.0 / request.speed).clamp(0.5, 2.0);

    // Dynamic noise scales to vary pitch and phoneme expressiveness
    double noiseScale = 0.667;
    double noiseScaleW = 0.8;

    switch (request.emotion) {
      case VoiceEmotion.friendly:
        noiseScale = 0.70;
        noiseScaleW = 0.82;
        break;
      case VoiceEmotion.happy:
        noiseScale = 0.75;
        noiseScaleW = 0.85;
        break;
      case VoiceEmotion.excited:
        noiseScale = 0.82;
        noiseScaleW = 0.88;
        break;
      case VoiceEmotion.surprised:
        noiseScale = 0.84;
        noiseScaleW = 0.90;
        break;
      case VoiceEmotion.sad:
        noiseScale = 0.45;
        noiseScaleW = 0.65;
        break;
      case VoiceEmotion.calm:
      case VoiceEmotion.reassuring:
        noiseScale = 0.54;
        noiseScaleW = 0.72;
        break;
      case VoiceEmotion.playful:
        noiseScale = 0.78;
        noiseScaleW = 0.85;
        break;
      case VoiceEmotion.curious:
        noiseScale = 0.72;
        noiseScaleW = 0.82;
        break;
      case VoiceEmotion.empathetic:
        noiseScale = 0.58;
        noiseScaleW = 0.74;
        break;
      case VoiceEmotion.neutral:
        noiseScale = 0.667;
        noiseScaleW = 0.80;
        break;
    }

    return (noiseScale, noiseScaleW, lengthScale);
  }

  @override
  Stream<TtsAudioChunk> synthesizeStream(TtsSynthesisRequest request) async* {
    if (!isReady || _tts == null) {
      final ok = await loadVoice(TtsVoiceCatalog.ariaWarm.id);
      if (!ok) return;
    }

    _isCancelled = false;
    final (noiseScale, noiseScaleW, lengthScale) = _getAcousticParams(request);
    AppLogger.d(
      'Synthesizing with noiseScale=$noiseScale, noiseScaleW=$noiseScaleW, lengthScale=$lengthScale',
      tag: _tag,
    );

    try {
      final genConfig = sherpa.OfflineTtsGenerationConfig(
        speed: request.speed,
        silenceScale: 0.2,
        extra: {
          'noise_scale': noiseScale,
          'noise_scale_w': noiseScaleW,
          'length_scale': lengthScale,
        },
      );

      final generated = _tts!.generateWithConfig(
        text: request.text,
        config: genConfig,
      );

      if (_isCancelled) return;

      final floatSamples = generated.samples;
      final sampleRate = generated.sampleRate;

      if (floatSamples.isNotEmpty) {
        // Convert Float32 samples [-1.0, 1.0] to 16-bit PCM bytes
        final pcmBytes = _float32ToPcm16(floatSamples);
        yield TtsAudioChunk(
          pcmBytes: pcmBytes,
          chunkIndex: 0,
          isLastChunk: true,
          sampleRate: sampleRate,
        );
      }
    } catch (e) {
      AppLogger.e('Error during Sherpa-ONNX TTS generation: $e', tag: _tag);
    }
  }

  @override
  Future<AudioRecordingResult> synthesizeToFile(
    TtsSynthesisRequest request,
    String outputPath,
  ) async {
    if (!isReady || _tts == null) {
      final ok = await loadVoice(TtsVoiceCatalog.ariaWarm.id);
      if (!ok) {
        return AudioRecordingResult(
          filePath: outputPath,
          durationMs: 0,
          fileSizeBytes: 0,
          format: 'error',
        );
      }
    }

    try {
      final genConfig = sherpa.OfflineTtsGenerationConfig(
        speed: request.speed,
        silenceScale: 0.2,
      );

      final generated = _tts!.generateWithConfig(
        text: request.text,
        config: genConfig,
      );

      final floatSamples = generated.samples;
      final sampleRate = generated.sampleRate;

      sherpa.writeWave(
        filename: outputPath,
        samples: floatSamples,
        sampleRate: sampleRate,
      );

      final outputFile = File(outputPath);
      final size = outputFile.existsSync() ? outputFile.lengthSync() : 0;
      final durationMs =
          (floatSamples.length * 1000) ~/ (sampleRate > 0 ? sampleRate : 16000);

      return AudioRecordingResult(
        filePath: outputPath,
        durationMs: durationMs,
        fileSizeBytes: size,
        sampleRate: sampleRate,
        format: 'wav',
      );
    } catch (e) {
      AppLogger.e('Failed to synthesizeToFile with Sherpa-ONNX: $e', tag: _tag);
      return AudioRecordingResult(
        filePath: outputPath,
        durationMs: 0,
        fileSizeBytes: 0,
        format: 'error',
      );
    }
  }

  /// Converts float32 audio samples in [-1.0, 1.0] to little-endian 16-bit signed PCM.
  Uint8List _float32ToPcm16(Float32List samples) {
    final pcmBytes = Uint8List(samples.length * 2);
    final byteData = ByteData.sublistView(pcmBytes);

    for (var i = 0; i < samples.length; i++) {
      final sample = samples[i].clamp(-1.0, 1.0);
      final intSample = (sample < 0 ? sample * 32768 : sample * 32767).toInt();
      byteData.setInt16(i * 2, intSample, Endian.little);
    }

    return pcmBytes;
  }

  @override
  Future<void> stop() async {
    _isCancelled = true;
  }

  @override
  Future<void> dispose() async {
    _isCancelled = true;
    try {
      _tts?.free();
    } catch (_) {}
    _tts = null;
    _activeVoiceId = null;
    AppLogger.i('Sherpa-ONNX TTS engine released from memory', tag: _tag);
  }
}
