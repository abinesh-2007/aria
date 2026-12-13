/// Reusable, provider-neutral contracts for ARIA's offline P8 voice pipeline:
/// Microphone -> Whisper (STT) -> Gemma (LLM) -> Indic Tiny TTS -> Speaker.
library;

import 'dart:typed_data';
import 'tts_interface.dart';
import 'voice_state_models.dart';

/// Recognized speech result from an offline STT engine (e.g., Whisper).
class SpeechRecognitionResult {
  final String text;
  final String detectedLanguage;
  final double confidence;
  final int latencyMs;
  final bool isSuccess;
  final String? errorMessage;

  const SpeechRecognitionResult({
    required this.text,
    this.detectedLanguage = 'auto',
    this.confidence = 1.0,
    this.latencyMs = 0,
    this.isSuccess = true,
    this.errorMessage,
  });
}

/// Complete waveform synthesis output from an offline TTS synthesizer.
class TtsSynthesisResult {
  final Uint8List pcmBytes;
  final String? wavPath;
  final int sampleRate;
  final int sampleCount;
  final int durationMs;
  final int latencyMs;
  final double peakAmplitude;
  final double rmsAmplitude;
  final bool hasNaN;
  final int clippedSamples;
  final double silenceRatio;
  final bool isSuccess;
  final String? errorMessage;

  TtsSynthesisResult({
    Uint8List? pcmBytes,
    this.wavPath,
    this.sampleRate = 24000,
    this.sampleCount = 0,
    this.durationMs = 0,
    this.latencyMs = 0,
    this.peakAmplitude = 0.0,
    this.rmsAmplitude = 0.0,
    this.hasNaN = false,
    this.clippedSamples = 0,
    this.silenceRatio = 0.0,
    required this.isSuccess,
    this.errorMessage,
  }) : pcmBytes = pcmBytes ?? Uint8List(0);
}

/// Provider-neutral offline speech recognition interface (P8.2 Whisper).
abstract class SpeechRecognizer {
  String get recognizerId;
  bool get isReady;

  Future<bool> initialize({
    required String modelDirPath,
    String language = 'auto',
  });
  Future<SpeechRecognitionResult> transcribeAudioFile(String audioFilePath);
  Future<void> cancel();
  Future<void> dispose();
}

/// Provider-neutral offline speech synthesis interface (P8.1 Indic Tiny TTS & future voices).
abstract class SpeechSynthesizer {
  String get synthesizerId;
  bool get isReady;
  int get sampleRate;
  List<String> get supportedVoices;

  Future<bool> initializeModel({required String modelDirPath, int threads = 2});
  Future<TtsSynthesisResult> synthesize(
    TtsSynthesisRequest request, {
    String voice = 'female',
  });
  Future<void> stop();
  Future<void> dispose();
}

/// Provider-neutral audio playback interface (PCM / WAV speaker output).
abstract class AudioPlayback {
  Stream<AudioPlaybackStatus> get statusStream;
  AudioPlaybackStatus get currentStatus;
  bool get isPlaying;

  Future<void> playFile(String filePath);
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
}

/// High-level coordinator contract for end-to-end voice turns
/// (Microphone -> Whisper -> Gemma -> TTS -> Speaker).
abstract class VoiceConversationController {
  Future<void> startListening();
  Future<void> stopListeningAndRespond();
  Future<void> interruptSpeaking();
  Future<void> dispose();
}

/// Downloadable speech pack descriptor (STT & TTS models, pinned revisions & licenses).
class VoicePackDescriptor {
  final String id;
  final String name;
  final String kind; // 'tts' or 'stt'
  final String language;
  final String revision;
  final String license;
  final int totalSizeBytes;

  const VoicePackDescriptor({
    required this.id,
    required this.name,
    required this.kind,
    required this.language,
    required this.revision,
    required this.license,
    required this.totalSizeBytes,
  });
}

/// Manages discovery, verification, and local storage of downloadable voice packs.
abstract class VoicePackManager {
  List<VoicePackDescriptor> get catalog;
  Future<bool> isPackInstalled(String packId);
  Future<String> getPackDirectory(String packId);
  Future<void> deletePack(String packId);
}

/// Prepares LLM output (Gemma) for natural, citation-free spoken synthesis.
abstract class SpokenTextPreparer {
  String prepareForSpeech(String rawText);
  List<String> splitIntoSentences(String preparedText);
}
