/// Automatic Speech Expression Controller for ARIA Offline TTS.
///
/// Maps existing [ExpressiveSpeechMetadata] and conversational context into
/// conservative, engine-supported acoustic and prosodic delivery profiles
/// without overriding factual clarity or inventing a second emotion engine.
library;

import '../ai/expressive_speech_metadata.dart';
import 'tts_interface.dart';

/// Resolved engine-ready speech delivery profile for a single TTS turn.
class SpeechExpressionProfile {
  final VoiceEmotion expression;
  final SpeakingStyle style;

  /// Effective speaking rate multiplier (conservative range: 0.88 - 1.12).
  final double speed;

  /// Effective pitch multiplier for engines supporting pitch (conservative: 0.94 - 1.08).
  final double pitch;

  /// Natural pause between sentences in milliseconds.
  final int interSentencePauseMs;

  /// VITS acoustic variance scale (Sherpa-ONNX Piper).
  final double vitsNoiseScale;

  /// VITS phoneme duration variance scale (Sherpa-ONNX Piper).
  final double vitsNoiseScaleW;

  /// VITS inter-clause silence scale (Sherpa-ONNX Piper).
  final double vitsSilenceScale;

  /// Honest engine capability note: Piper VITS and Android Native TTS adjust
  /// prosody/variance rather than neural acting embeddings.
  final bool usesProsodyApproximationOnly;

  const SpeechExpressionProfile({
    required this.expression,
    required this.style,
    required this.speed,
    required this.pitch,
    required this.interSentencePauseMs,
    required this.vitsNoiseScale,
    required this.vitsNoiseScaleW,
    required this.vitsSilenceScale,
    this.usesProsodyApproximationOnly = true,
  });

  /// Inverse speed factor expected by VITS models.
  double get vitsLengthScale => (1.0 / speed).clamp(0.5, 2.0);
}

/// Deterministic coordinator converting [ExpressiveSpeechMetadata], mode, and
/// spoken context into conservative [SpeechExpressionProfile] settings.
class SpeechExpressionController {
  const SpeechExpressionController();

  static final RegExp _surprisePhraseRegex = RegExp(
    r'\b(wait\.{2,}\s*what|no\s+way|wait,\s*seriously|are\s+you\s+serious|whoa|unbelievable|incredible)\b',
    caseSensitive: false,
  );

  static final RegExp _curiousPhraseRegex = RegExp(
    r'\b(interesting\s+question|good\s+question|hmm+\b|let\x27?s\s+think|wonder\s+why|curious)\b',
    caseSensitive: false,
  );

  static final RegExp _reassuringPhraseRegex = RegExp(
    r'\b(it\x27?s\s+okay\s+to\s+feel|take\s+your\s+time|one\s+step\s+at\s+a\s+time|you\x27?ve\s+got\s+this|here\s+for\s+you)\b',
    caseSensitive: false,
  );

  /// Resolves the best conservative [SpeechExpressionProfile] for a turn.
  ///
  /// Priority order:
  /// 1. Safety & factual clarity (AI Chat mode, formal/informative style, or factual search).
  /// 2. Existing [ExpressiveSpeechMetadata] from conversation emotion detection.
  /// 3. Contextual lexical refinement (not punctuation alone) for surprise/curiosity/reassurance.
  /// 4. Companion mode warm default (`friendly`) vs AI Chat neutral default (`neutral`).
  SpeechExpressionProfile resolve({
    required String spokenText,
    required bool isCompanionMode,
    ExpressiveSpeechMetadata? metadata,
    TtsVoiceConfig? voiceConfig,
    bool hasFactualSearchSources = false,
  }) {
    final baseSpeed = voiceConfig?.speed ?? 1.0;
    final basePitch = voiceConfig?.pitch ?? 1.0;

    // 1. Safety & factual clarity priority: AI Chat, formal/serious, or grounded search facts
    if (!isCompanionMode) {
      return _buildProfile(
        expression: VoiceEmotion.neutral,
        style: metadata?.style ?? SpeakingStyle.informative,
        baseSpeed: baseSpeed,
        basePitch: basePitch,
      );
    }

    if (metadata?.style == SpeakingStyle.formal) {
      return _buildProfile(
        expression: VoiceEmotion.neutral,
        style: SpeakingStyle.formal,
        baseSpeed: baseSpeed,
        basePitch: basePitch,
      );
    }

    if (hasFactualSearchSources) {
      // Keep factual search responses warm yet clear and undistorted
      return _buildProfile(
        expression: VoiceEmotion.friendly,
        style: SpeakingStyle.informative,
        baseSpeed: baseSpeed,
        basePitch: basePitch,
      );
    }

    // 2. Existing emotion metadata from ConversationalEmotionDetector
    var expression =
        metadata?.emotion ??
        voiceConfig?.defaultEmotion ??
        VoiceEmotion.friendly;
    var style =
        metadata?.style ??
        voiceConfig?.defaultStyle ??
        SpeakingStyle.conversational;

    // 3. Careful lexical refinement (never punctuation alone) for Companion Mode
    final lower = spokenText.toLowerCase();
    if ((expression == VoiceEmotion.happy ||
            expression == VoiceEmotion.excited ||
            expression == VoiceEmotion.playful ||
            expression == VoiceEmotion.neutral ||
            expression == VoiceEmotion.friendly) &&
        _surprisePhraseRegex.hasMatch(lower)) {
      expression = VoiceEmotion.surprised;
    } else if ((expression == VoiceEmotion.neutral ||
            expression == VoiceEmotion.friendly) &&
        _curiousPhraseRegex.hasMatch(lower)) {
      expression = VoiceEmotion.curious;
    } else if ((expression == VoiceEmotion.calm ||
            expression == VoiceEmotion.neutral ||
            expression == VoiceEmotion.friendly) &&
        _reassuringPhraseRegex.hasMatch(lower)) {
      expression = VoiceEmotion.reassuring;
    } else if (expression == VoiceEmotion.neutral &&
        metadata == null &&
        isCompanionMode) {
      expression = VoiceEmotion.friendly;
    }

    // Apply metadata's gentle pace/pitch hints while respecting conservative bounds
    final hintSpeed = baseSpeed * (metadata?.pace ?? 1.0);
    final hintPitch = basePitch * (metadata?.pitch ?? 1.0);

    return _buildProfile(
      expression: expression,
      style: style,
      baseSpeed: hintSpeed,
      basePitch: hintPitch,
    );
  }

  SpeechExpressionProfile _buildProfile({
    required VoiceEmotion expression,
    required SpeakingStyle style,
    required double baseSpeed,
    required double basePitch,
  }) {
    // Conservative deltas so speech never sounds squeaky, robotic, or rushed
    double speedFactor = 1.0;
    double pitchFactor = 1.0;
    int pauseMs = 220;
    double noiseScale = 0.667;
    double noiseScaleW = 0.80;
    double silenceScale = 0.22;

    switch (expression) {
      case VoiceEmotion.friendly:
        speedFactor = 1.00;
        pitchFactor = 1.02;
        pauseMs = 210;
        noiseScale = 0.70;
        noiseScaleW = 0.82;
        silenceScale = 0.20;
        break;
      case VoiceEmotion.happy:
        speedFactor = 1.04;
        pitchFactor = 1.04;
        pauseMs = 190;
        noiseScale = 0.75;
        noiseScaleW = 0.85;
        silenceScale = 0.19;
        break;
      case VoiceEmotion.excited:
        speedFactor = 1.06;
        pitchFactor = 1.06;
        pauseMs = 180;
        noiseScale = 0.82;
        noiseScaleW = 0.88;
        silenceScale = 0.18;
        break;
      case VoiceEmotion.surprised:
        speedFactor = 1.03;
        pitchFactor = 1.07;
        pauseMs = 260; // Brief natural pause for surprised delivery
        noiseScale = 0.84;
        noiseScaleW = 0.90;
        silenceScale = 0.26;
        break;
      case VoiceEmotion.playful:
        speedFactor = 1.02;
        pitchFactor = 1.04;
        pauseMs = 200;
        noiseScale = 0.78;
        noiseScaleW = 0.85;
        silenceScale = 0.20;
        break;
      case VoiceEmotion.curious:
        speedFactor = 0.98;
        pitchFactor = 1.03;
        pauseMs = 250;
        noiseScale = 0.72;
        noiseScaleW = 0.82;
        silenceScale = 0.25;
        break;
      case VoiceEmotion.sad:
      case VoiceEmotion.empathetic:
        speedFactor = 0.92;
        pitchFactor = 0.96;
        pauseMs = 310;
        noiseScale = 0.48;
        noiseScaleW = 0.66;
        silenceScale = 0.30;
        break;
      case VoiceEmotion.calm:
      case VoiceEmotion.reassuring:
        speedFactor = 0.94;
        pitchFactor = 0.98;
        pauseMs = 290;
        noiseScale = 0.54;
        noiseScaleW = 0.72;
        silenceScale = 0.28;
        break;
      case VoiceEmotion.neutral:
        speedFactor = 1.00;
        pitchFactor = 1.00;
        pauseMs = 220;
        noiseScale = 0.667;
        noiseScaleW = 0.80;
        silenceScale = 0.22;
        break;
    }

    return SpeechExpressionProfile(
      expression: expression,
      style: style,
      speed: (baseSpeed * speedFactor).clamp(0.85, 1.15),
      pitch: (basePitch * pitchFactor).clamp(0.92, 1.08),
      interSentencePauseMs: pauseMs,
      vitsNoiseScale: noiseScale,
      vitsNoiseScaleW: noiseScaleW,
      vitsSilenceScale: silenceScale,
      usesProsodyApproximationOnly: true,
    );
  }
}
