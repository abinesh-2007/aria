import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/ai_chat/presentation/controllers/ai_chat_controller.dart';
import '../../features/ai_models/presentation/controllers/model_manager_controller.dart';
import '../../features/companion/presentation/controllers/companion_chat_controller.dart';
import '../../shared/models/chat_message.dart';
import '../ai/ai_mode.dart';
import '../ai/mode_chat_state.dart';
import '../logging/app_logger.dart';
import '../search/domain/search_diagnostics.dart';
import '../search/domain/search_state.dart';
import '../voice/voice_conversation_controller.dart';
import '../voice/voice_state_manager.dart';
import '../voice/voice_state_models.dart';

/// Real operational states visualized by the 3D ARIA Core.
///
/// Every state corresponds to a genuine on-device runtime condition —
/// never fabricated animations or simulated telemetry.
enum AriaCoreVisualState {
  idle('Idle', 'ARIA is ready'),
  modelLoading('Loading model', 'Loading local AI model'),
  listening('Listening', 'Listening to your microphone'),
  transcribing('Transcribing', 'Transcribing speech on-device'),
  thinking('Thinking', 'Preparing a response'),
  generating('Generating', 'Streaming response tokens'),
  searching('Searching', 'Discovering web sources'),
  speaking('Speaking', 'Speaking response aloud'),
  error('Attention needed', 'Action required');

  final String shortLabel;
  final String semanticDescription;

  const AriaCoreVisualState(this.shortLabel, this.semanticDescription);
}

/// Curated sizing and detail presets for ARIA Core placements across the app.
enum AriaCoreSizePreset {
  /// Primary centerpiece on Companion / Home hero views.
  heroLarge(
    diameter: 220.0,
    ringStrokeWidth: 1.5,
    subdivisions: 2,
    orbitalRingCount: 3,
  ),

  /// Stage-center interactive core for Voice Studio live sessions.
  immersiveVoice(
    diameter: 256.0,
    ringStrokeWidth: 1.75,
    subdivisions: 2,
    orbitalRingCount: 3,
  ),

  /// Compact sculptural emblem for AI Chat & Companion top bars.
  compactChat(
    diameter: 56.0,
    ringStrokeWidth: 1.0,
    subdivisions: 1,
    orbitalRingCount: 2,
  ),

  /// Lightweight crisp preview core for Onboarding & Appearance Studio.
  lightweightOnboarding(
    diameter: 168.0,
    ringStrokeWidth: 1.25,
    subdivisions: 2,
    orbitalRingCount: 2,
  );

  final double diameter;
  final double ringStrokeWidth;
  final int subdivisions;
  final int orbitalRingCount;

  const AriaCoreSizePreset({
    required this.diameter,
    required this.ringStrokeWidth,
    required this.subdivisions,
    required this.orbitalRingCount,
  });
}

/// Performance & visual fidelity tiers for the 3D ARIA Core.
enum AriaCoreQuality {
  /// Full GLSL 3D raymarched sculptural shader (34 steps) + multi-axis gyroscopic overlay at 60 FPS.
  high(
    displayName: 'High',
    description: 'Full 3D raymarched shader and volumetric rings',
    shaderSteps: 34,
    frameIntervalMs: 0,
  ),

  /// Optimized GLSL 3D raymarched shader (18 steps) + crisp gyroscopic overlay at smooth 60 FPS.
  balanced(
    displayName: 'Balanced',
    description: 'Smooth 3D shader tuned for everyday mobile efficiency',
    shaderSteps: 18,
    frameIntervalMs: 0,
  ),

  /// Pure Flutter Canvas 3D geodesic lattice (zero fragment shader GPU load, ~30 FPS).
  reduced(
    displayName: 'Reduced',
    description: 'Lightweight 3D geodesic mesh with low battery impact',
    shaderSteps: 0,
    frameIntervalMs: 33,
  ),

  /// Zero-ticker static sculptural 3D emblem (single paint pass, ideal for battery saver / reduced motion).
  staticFallback(
    displayName: 'Static',
    description: 'Crisp non-animated sculptural emblem for maximum battery life',
    shaderSteps: 0,
    frameIntervalMs: 0,
  );

  final String displayName;
  final String description;
  final int shaderSteps;
  final int frameIntervalMs;

  const AriaCoreQuality({
    required this.displayName,
    required this.description,
    required this.shaderSteps,
    required this.frameIntervalMs,
  });

  bool get prefersShader =>
      this == AriaCoreQuality.high || this == AriaCoreQuality.balanced;

  bool get isAnimated => this != AriaCoreQuality.staticFallback;
}

/// Engine selection mode allowing direct benchmarking and Appearance Studio comparison.
enum AriaCoreRenderEngine {
  /// Uses Prototype A (GLSL shader) for `high`/`balanced` with automatic fallback to Prototype B.
  auto,

  /// Forces Prototype A (GLSL raymarched fragment shader + orbital overlay; falls back safely if unavailable).
  shaderPrototypeA,

  /// Forces Prototype B (pure Flutter Canvas 3D-projected icosahedral geodesic mesh + specular shading).
  meshPrototypeB,
}

/// Theme-aware material color specification for the 3D ARIA Core.
@immutable
class AriaCorePalette {
  final Color primary;
  final Color secondary;
  final Color surface;
  final Color glow;
  final Color coreDark;
  final Color error;
  final bool isLightTheme;

  const AriaCorePalette({
    required this.primary,
    required this.secondary,
    required this.surface,
    required this.glow,
    required this.coreDark,
    this.error = const Color(0xFFEF4444),
    this.isLightTheme = false,
  });

  /// Solar Forge — Obsidian darkness, molten orange highlights, restrained electric lime.
  static const AriaCorePalette solarForge = AriaCorePalette(
    primary: Color(0xFFFF7145),
    secondary: Color(0xFFC9F66C),
    surface: Color(0xFF171B24),
    glow: Color(0xFFFFA57A),
    coreDark: Color(0xFF0E121A),
    error: Color(0xFFF87171),
    isLightTheme: false,
  );

  /// Abyss Bloom — Deep ocean obsidian, bioluminescent mint, warm champagne rim.
  static const AriaCorePalette abyssBloom = AriaCorePalette(
    primary: Color(0xFF55E9C7),
    secondary: Color(0xFFFFB979),
    surface: Color(0xFF0C282A),
    glow: Color(0xFF9DF7E2),
    coreDark: Color(0xFF051819),
    error: Color(0xFFF87171),
    isLightTheme: false,
  );

  /// Porcelain Voltage — Editorial light porcelain with electric cobalt & coral sculptural metal.
  static const AriaCorePalette porcelainVoltage = AriaCorePalette(
    primary: Color(0xFF2F55E7),
    secondary: Color(0xFFFC765D),
    surface: Color(0xFFFCFBF7),
    glow: Color(0xFF6B8BFF),
    coreDark: Color(0xFF131E3A),
    error: Color(0xFFDC2626),
    isLightTheme: true,
  );

  /// Velvet Plasma — Midnight velvet with rose plasma & ice mint iridescence.
  static const AriaCorePalette velvetPlasma = AriaCorePalette(
    primary: Color(0xFFF6A2DB),
    secondary: Color(0xFF92F2E1),
    surface: Color(0xFF22192E),
    glow: Color(0xFFFFD1F0),
    coreDark: Color(0xFF150E20),
    error: Color(0xFFF87171),
    isLightTheme: false,
  );

  /// Derives a sculptural 3D material palette seamlessly from any Material 3 [ColorScheme].
  ///
  /// Automatically tunes dark obsidian core depth and glow intensity across both
  /// dark themes (Solar Forge, Abyss Bloom, Velvet Plasma) and editorial light
  /// themes (Porcelain Voltage) so the 3D sphere always retains tactile contrast.
  factory AriaCorePalette.fromColorScheme(ColorScheme scheme) {
    final isLight = scheme.brightness == Brightness.light;
    final primary = scheme.primary;
    final secondary = scheme.secondary;
    final surface = scheme.surface;

    // Luminous specular glow lifted cleanly from primary + secondary
    final glow = isLight
        ? Color.lerp(primary, const Color(0xFFFFFFFF), 0.32)!
        : Color.lerp(primary, const Color(0xFFFFFFFF), 0.42)!;

    // Deep sculptural body color: on light themes, keep a refined deep ink-tinted
    // metallic core derived from onSurface + primary so it never washes out!
    final coreDark = isLight
        ? Color.lerp(scheme.onSurface, primary, 0.22)!
        : Color.lerp(const Color(0xFF070A10), surface, 0.55)!;

    return AriaCorePalette(
      primary: primary,
      secondary: secondary,
      surface: surface,
      glow: glow,
      coreDark: coreDark,
      error: scheme.error,
      isLightTheme: isLight,
    );
  }

  static AriaCorePalette lerp(
    AriaCorePalette a,
    AriaCorePalette b,
    double t,
  ) {
    final clamped = t.clamp(0.0, 1.0);
    return AriaCorePalette(
      primary: Color.lerp(a.primary, b.primary, clamped) ?? b.primary,
      secondary: Color.lerp(a.secondary, b.secondary, clamped) ?? b.secondary,
      surface: Color.lerp(a.surface, b.surface, clamped) ?? b.surface,
      glow: Color.lerp(a.glow, b.glow, clamped) ?? b.glow,
      coreDark: Color.lerp(a.coreDark, b.coreDark, clamped) ?? b.coreDark,
      error: Color.lerp(a.error, b.error, clamped) ?? b.error,
      isLightTheme: clamped < 0.5 ? a.isLightTheme : b.isLightTheme,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is AriaCorePalette &&
            other.primary == primary &&
            other.secondary == secondary &&
            other.surface == surface &&
            other.glow == glow &&
            other.coreDark == coreDark &&
            other.error == error &&
            other.isLightTheme == isLightTheme);
  }

  @override
  int get hashCode => Object.hash(
    primary,
    secondary,
    surface,
    glow,
    coreDark,
    error,
    isLightTheme,
  );
}

/// Sculptural physics & optical parameters for a given [AriaCoreVisualState].
///
/// Smoothly interpolated across state transitions so ARIA Core morphs organically
/// without hard visual cuts.
@immutable
class AriaCoreMotionProfile {
  final double deform;
  final double gyroidSpeed;
  final double gyroidScale;
  final double orbitSpeed;
  final double ringSpread;
  final double glowBoost;
  final double searchScan;
  final double speakCadence;
  final double errorMix;
  final double listeningGain;

  const AriaCoreMotionProfile({
    required this.deform,
    required this.gyroidSpeed,
    required this.gyroidScale,
    required this.orbitSpeed,
    required this.ringSpread,
    required this.glowBoost,
    required this.searchScan,
    required this.speakCadence,
    required this.errorMix,
    required this.listeningGain,
  });

  factory AriaCoreMotionProfile.forState(AriaCoreVisualState state) {
    return switch (state) {
      AriaCoreVisualState.idle => const AriaCoreMotionProfile(
        deform: 0.032,
        gyroidSpeed: 0.55,
        gyroidScale: 2.35,
        orbitSpeed: 0.24,
        ringSpread: 1.0,
        glowBoost: 0.0,
        searchScan: 0.0,
        speakCadence: 0.0,
        errorMix: 0.0,
        listeningGain: 0.0,
      ),
      AriaCoreVisualState.modelLoading => const AriaCoreMotionProfile(
        deform: 0.048,
        gyroidSpeed: 1.15,
        gyroidScale: 2.95,
        orbitSpeed: 0.72,
        ringSpread: 0.94,
        glowBoost: 0.22,
        searchScan: 0.20,
        speakCadence: 0.0,
        errorMix: 0.0,
        listeningGain: 0.0,
      ),
      AriaCoreVisualState.listening => const AriaCoreMotionProfile(
        deform: 0.052,
        gyroidSpeed: 1.05,
        gyroidScale: 2.75,
        orbitSpeed: 0.52,
        ringSpread: 1.08,
        glowBoost: 0.34,
        searchScan: 0.0,
        speakCadence: 0.0,
        errorMix: 0.0,
        listeningGain: 1.0,
      ),
      AriaCoreVisualState.transcribing => const AriaCoreMotionProfile(
        deform: 0.062,
        gyroidSpeed: 1.65,
        gyroidScale: 3.45,
        orbitSpeed: 1.05,
        ringSpread: 0.96,
        glowBoost: 0.38,
        searchScan: 0.35,
        speakCadence: 0.0,
        errorMix: 0.0,
        listeningGain: 0.15,
      ),
      AriaCoreVisualState.thinking => const AriaCoreMotionProfile(
        deform: 0.072,
        gyroidSpeed: 1.45,
        gyroidScale: 3.15,
        orbitSpeed: 0.88,
        ringSpread: 1.02,
        glowBoost: 0.42,
        searchScan: 0.0,
        speakCadence: 0.0,
        errorMix: 0.0,
        listeningGain: 0.0,
      ),
      AriaCoreVisualState.generating => const AriaCoreMotionProfile(
        deform: 0.066,
        gyroidSpeed: 1.95,
        gyroidScale: 3.30,
        orbitSpeed: 1.18,
        ringSpread: 1.06,
        glowBoost: 0.55,
        searchScan: 0.0,
        speakCadence: 0.0,
        errorMix: 0.0,
        listeningGain: 0.0,
      ),
      AriaCoreVisualState.searching => const AriaCoreMotionProfile(
        deform: 0.054,
        gyroidSpeed: 1.30,
        gyroidScale: 3.60,
        orbitSpeed: 0.95,
        ringSpread: 1.14,
        glowBoost: 0.45,
        searchScan: 1.0,
        speakCadence: 0.0,
        errorMix: 0.0,
        listeningGain: 0.0,
      ),
      AriaCoreVisualState.speaking => const AriaCoreMotionProfile(
        deform: 0.056,
        gyroidSpeed: 1.10,
        gyroidScale: 2.55,
        orbitSpeed: 0.56,
        ringSpread: 1.05,
        glowBoost: 0.32,
        searchScan: 0.0,
        speakCadence: 1.0,
        errorMix: 0.0,
        listeningGain: 0.0,
      ),
      AriaCoreVisualState.error => const AriaCoreMotionProfile(
        deform: 0.044,
        gyroidSpeed: 0.38,
        gyroidScale: 4.10,
        orbitSpeed: 0.12,
        ringSpread: 0.92,
        glowBoost: 0.12,
        searchScan: 0.0,
        speakCadence: 0.0,
        errorMix: 1.0,
        listeningGain: 0.0,
      ),
    };
  }

  static AriaCoreMotionProfile lerp(
    AriaCoreMotionProfile a,
    AriaCoreMotionProfile b,
    double t,
  ) {
    final c = t.clamp(0.0, 1.0);
    return AriaCoreMotionProfile(
      deform: lerpDouble(a.deform, b.deform, c)!,
      gyroidSpeed: lerpDouble(a.gyroidSpeed, b.gyroidSpeed, c)!,
      gyroidScale: lerpDouble(a.gyroidScale, b.gyroidScale, c)!,
      orbitSpeed: lerpDouble(a.orbitSpeed, b.orbitSpeed, c)!,
      ringSpread: lerpDouble(a.ringSpread, b.ringSpread, c)!,
      glowBoost: lerpDouble(a.glowBoost, b.glowBoost, c)!,
      searchScan: lerpDouble(a.searchScan, b.searchScan, c)!,
      speakCadence: lerpDouble(a.speakCadence, b.speakCadence, c)!,
      errorMix: lerpDouble(a.errorMix, b.errorMix, c)!,
      listeningGain: lerpDouble(a.listeningGain, b.listeningGain, c)!,
    );
  }
}

/// Real-time operational snapshot consumed by [AriaCore] and [LiveAriaCore].
@immutable
class AriaCoreLiveSnapshot {
  final AriaCoreVisualState state;

  /// Real normalized microphone input amplitude in `[0.0, 1.0]` during `listening`.
  /// Always `0.0` when not actively capturing microphone audio.
  final double amplitude;

  /// Real incremental token counter derived from live streaming response text.
  /// Always `0` when not actively streaming tokens.
  final int tokenPulseCount;

  /// True only when [amplitude] reflects real native microphone audio input.
  final bool hasLiveMicAmplitude;

  /// Always false unless native audio playback exposes real RMS output levels.
  /// During [AriaCoreVisualState.speaking], the core renders a generic smooth
  /// vocal cadence pulse rather than claiming live playback waveform reactivity.
  final bool hasLivePlaybackAmplitude;

  /// Real download progress `[0.0, 1.0]` when downloading a model; null when loading from disk.
  final double? modelLoadProgress;

  /// Number of real search sources attached to the active turn (0 if none).
  final int activeSourcesCount;

  /// Concise human-readable status text for accessibility & status chips.
  final String statusLabel;

  const AriaCoreLiveSnapshot({
    this.state = AriaCoreVisualState.idle,
    this.amplitude = 0.0,
    this.tokenPulseCount = 0,
    this.hasLiveMicAmplitude = false,
    this.hasLivePlaybackAmplitude = false,
    this.modelLoadProgress,
    this.activeSourcesCount = 0,
    this.statusLabel = 'ARIA is ready',
  });

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is AriaCoreLiveSnapshot &&
            other.state == state &&
            other.amplitude == amplitude &&
            other.tokenPulseCount == tokenPulseCount &&
            other.hasLiveMicAmplitude == hasLiveMicAmplitude &&
            other.hasLivePlaybackAmplitude == hasLivePlaybackAmplitude &&
            other.modelLoadProgress == modelLoadProgress &&
            other.activeSourcesCount == activeSourcesCount &&
            other.statusLabel == statusLabel);
  }

  @override
  int get hashCode => Object.hash(
    state,
    amplitude,
    tokenPulseCount,
    hasLiveMicAmplitude,
    hasLivePlaybackAmplitude,
    modelLoadProgress,
    activeSourcesCount,
    statusLabel,
  );
}

// -----------------------------------------------------------------------------
// Persisted Performance Quality Provider
// -----------------------------------------------------------------------------

/// Manages and persists the user's selected [AriaCoreQuality] tier.
///
/// Persists locally to Android app storage (`/files/settings/aria_core_quality.json`)
/// and safely skips disk I/O under `FLUTTER_TEST` or non-Android platforms.
final ariaCoreQualityProvider =
    NotifierProvider<AriaCoreQualityNotifier, AriaCoreQuality>(() {
      return AriaCoreQualityNotifier();
    });

class AriaCoreQualityNotifier extends Notifier<AriaCoreQuality> {
  static const String _tag = 'AriaCoreQuality';
  bool _hasLoadedFromDisk = false;

  @override
  AriaCoreQuality build() {
    if (!_hasLoadedFromDisk) {
      _hasLoadedFromDisk = true;
      unawaited(_loadPersistedQuality());
    }
    return AriaCoreQuality.balanced;
  }

  void setQuality(AriaCoreQuality quality) {
    if (state == quality) return;
    state = quality;
    unawaited(_persistQuality(quality));
  }

  File? _resolveStorageFile() {
    try {
      if (!Platform.isAndroid ||
          Platform.environment.containsKey('FLUTTER_TEST')) {
        return null;
      }
      final dir = Directory(
        '/data/user/0/com.aicompanion.app.ai_companion/files/settings',
      );
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      return File('${dir.path}/aria_core_quality.json');
    } catch (e) {
      AppLogger.w('ARIA Core quality persistence unavailable: $e', tag: _tag);
      return null;
    }
  }

  Future<void> _loadPersistedQuality() async {
    final file = _resolveStorageFile();
    if (file == null) return;
    try {
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final parsed = parseQuality(decoded['quality'] as String?);
        if (parsed != null && parsed != state && ref.mounted) {
          state = parsed;
        }
      }
    } catch (e) {
      AppLogger.w('Failed to load saved ARIA Core quality: $e', tag: _tag);
    }
  }

  Future<void> _persistQuality(AriaCoreQuality quality) async {
    final file = _resolveStorageFile();
    if (file == null) return;
    try {
      await file.writeAsString(jsonEncode({'quality': quality.name}));
    } catch (e) {
      AppLogger.w('Failed to persist ARIA Core quality: $e', tag: _tag);
    }
  }

  static AriaCoreQuality? parseQuality(String? raw) {
    return switch (raw) {
      'high' => AriaCoreQuality.high,
      'balanced' => AriaCoreQuality.balanced,
      'reduced' => AriaCoreQuality.reduced,
      'staticFallback' => AriaCoreQuality.staticFallback,
      _ => null,
    };
  }
}

// -----------------------------------------------------------------------------
// Real Runtime State Derivation (Zero Fake Audio / Zero Fake AI States)
// -----------------------------------------------------------------------------

bool _isVoiceError(VoiceState voice, VoiceConversationState conv) {
  return conv.phase == VoiceTurnPhase.error ||
      conv.phase == VoiceTurnPhase.missingModel ||
      voice.recordingStatus == VoiceRecordingStatus.error ||
      voice.recordingStatus == VoiceRecordingStatus.permissionDenied ||
      voice.recordingStatus == VoiceRecordingStatus.permissionPermanentlyDenied ||
      voice.playbackStatus == AudioPlaybackStatus.error;
}

bool _isVoiceListening(VoiceState voice, VoiceConversationState conv) {
  return conv.phase == VoiceTurnPhase.listening || voice.isRecording;
}

bool _isVoiceTranscribing(VoiceState voice, VoiceConversationState conv) {
  return conv.phase == VoiceTurnPhase.transcribing ||
      voice.isTranscribing ||
      conv.phase == VoiceTurnPhase.preparing ||
      voice.recordingStatus == VoiceRecordingStatus.stopping;
}

bool _isVoiceSpeaking(VoiceState voice, VoiceConversationState conv) {
  return conv.phase == VoiceTurnPhase.speaking ||
      voice.isTtsSpeaking ||
      voice.isSpeaking;
}

int _extractStreamingTokenCount(ModeChatState chat) {
  if (!chat.isGenerating || chat.messages.isEmpty) return 0;
  final last = chat.messages.last;
  final isBot =
      last.sender == ChatSender.companion ||
      last.sender == ChatSender.assistant;
  if (!isBot || last.text.isEmpty) return 0;
  // Mirrors BaseModeChatNotifier's real token estimator (~4 chars/token)
  // while ensuring the very first streamed chunk immediately emits pulse >= 1.
  return (last.text.length ~/ 4) + 1;
}

/// Pure deterministic derivation of [AriaCoreLiveSnapshot] from real app providers.
AriaCoreLiveSnapshot deriveAriaCoreLiveSnapshot({
  required ModelManagerState modelState,
  required List<VoiceState> voiceStates,
  required List<VoiceConversationState> voiceConversations,
  required List<ModeChatState> chatStates,
  List<SearchDiagnosticTurn> searchDiagnostics = const [],
}) {
  final sourcesCount = () {
    for (final chat in chatStates) {
      final count = chat.lastSearchSources?.length ?? 0;
      if (count > 0) return count;
    }
    if (searchDiagnostics.isNotEmpty) {
      return searchDiagnostics.last.searchSourcesCount;
    }
    return 0;
  }();

  // 1. Live Microphone Listening (highest immediacy for real mic amplitude)
  for (var i = 0; i < voiceStates.length && i < voiceConversations.length; i++) {
    final voice = voiceStates[i];
    final conv = voiceConversations[i];
    if (_isVoiceListening(voice, conv)) {
      final amp = voice.recordingAmplitude.clamp(0.0, 1.0);
      return AriaCoreLiveSnapshot(
        state: AriaCoreVisualState.listening,
        amplitude: amp,
        hasLiveMicAmplitude: true,
        hasLivePlaybackAmplitude: false,
        activeSourcesCount: sourcesCount,
        statusLabel: 'Listening',
      );
    }
  }

  // 2. Active On-Device Speech Transcription (Whisper STT)
  for (var i = 0; i < voiceStates.length && i < voiceConversations.length; i++) {
    final voice = voiceStates[i];
    final conv = voiceConversations[i];
    if (_isVoiceTranscribing(voice, conv)) {
      return AriaCoreLiveSnapshot(
        state: AriaCoreVisualState.transcribing,
        activeSourcesCount: sourcesCount,
        statusLabel: 'Transcribing speech',
      );
    }
  }

  // 3. Active Web Source Discovery (SearchMob / live evidence pipeline)
  for (final chat in chatStates) {
    if (chat.searchState == SearchExecutionState.searchingWeb) {
      return AriaCoreLiveSnapshot(
        state: AriaCoreVisualState.searching,
        activeSourcesCount: chat.lastSearchSources?.length ?? sourcesCount,
        statusLabel: 'Searching sources',
      );
    }
  }

  // 4. Active On-Device Token Streaming vs Pre-Token Thinking
  for (final chat in chatStates) {
    if (chat.isGenerating) {
      final tokenCount = _extractStreamingTokenCount(chat);
      if (tokenCount > 0) {
        return AriaCoreLiveSnapshot(
          state: AriaCoreVisualState.generating,
          tokenPulseCount: tokenCount,
          activeSourcesCount: chat.lastSearchSources?.length ?? sourcesCount,
          statusLabel: 'Generating response',
        );
      }
      return AriaCoreLiveSnapshot(
        state: AriaCoreVisualState.thinking,
        activeSourcesCount: chat.lastSearchSources?.length ?? sourcesCount,
        statusLabel: chat.processingMessage ?? 'Thinking',
      );
    }
  }

  // Voice conversation thinking phase (between transcript submit and chat generation)
  for (final conv in voiceConversations) {
    if (conv.phase == VoiceTurnPhase.thinking) {
      return AriaCoreLiveSnapshot(
        state: AriaCoreVisualState.thinking,
        activeSourcesCount: sourcesCount,
        statusLabel: 'Thinking',
      );
    }
  }

  // 5. Active Offline TTS / Audio Playback Speaking
  // Note: Playback RMS amplitude is not exposed by native TTS, so amplitude
  // remains 0.0 and hasLivePlaybackAmplitude is explicitly false (generic smooth cadence).
  for (var i = 0; i < voiceStates.length && i < voiceConversations.length; i++) {
    final voice = voiceStates[i];
    final conv = voiceConversations[i];
    if (_isVoiceSpeaking(voice, conv)) {
      return AriaCoreLiveSnapshot(
        state: AriaCoreVisualState.speaking,
        amplitude: 0.0,
        hasLiveMicAmplitude: false,
        hasLivePlaybackAmplitude: false,
        activeSourcesCount: sourcesCount,
        statusLabel: 'Speaking',
      );
    }
  }

  // 6. On-Device Model Loading or Active Model Download
  if (modelState.isLoading || modelState.isDownloading) {
    return AriaCoreLiveSnapshot(
      state: AriaCoreVisualState.modelLoading,
      modelLoadProgress: modelState.isDownloading
          ? modelState.downloadProgress.clamp(0.0, 1.0)
          : null,
      activeSourcesCount: sourcesCount,
      statusLabel: modelState.isDownloading
          ? 'Downloading model'
          : 'Loading local model',
    );
  }

  // 7. Genuine Runtime Error Conditions (Voice error or Model load failure)
  for (var i = 0; i < voiceStates.length && i < voiceConversations.length; i++) {
    final voice = voiceStates[i];
    final conv = voiceConversations[i];
    if (_isVoiceError(voice, conv)) {
      return AriaCoreLiveSnapshot(
        state: AriaCoreVisualState.error,
        activeSourcesCount: sourcesCount,
        statusLabel:
            conv.errorMessage ?? voice.errorMessage ?? 'Voice attention needed',
      );
    }
  }

  if (modelState.readinessStatus == ModelReadinessStatus.loadFailed) {
    return AriaCoreLiveSnapshot(
      state: AriaCoreVisualState.error,
      activeSourcesCount: sourcesCount,
      statusLabel: 'Model load failed',
    );
  }

  // 8. Calm Ready / Idle State
  return AriaCoreLiveSnapshot(
    state: AriaCoreVisualState.idle,
    activeSourcesCount: sourcesCount,
    statusLabel: modelState.isAnyModelLoaded
        ? 'On-device AI ready'
        : 'ARIA ready',
  );
}

/// Global live ARIA Core state derived read-only from real model, voice, chat,
/// and search diagnostics providers across the application.
final ariaCoreLiveStateProvider = Provider<AriaCoreLiveSnapshot>((ref) {
  final modelState = ref.watch(modelManagerProvider);
  final companionVoice = ref.watch(companionVoiceProvider);
  final aiChatVoice = ref.watch(aiChatVoiceProvider);
  final companionVoiceConv = ref.watch(companionVoiceConversationProvider);
  final aiChatVoiceConv = ref.watch(aiChatVoiceConversationProvider);
  final companionChat = ref.watch(companionChatProvider);
  final aiChat = ref.watch(aiChatProvider);
  final searchDiagnostics = ref.watch(searchDiagnosticsProvider);

  return deriveAriaCoreLiveSnapshot(
    modelState: modelState,
    voiceStates: [companionVoice, aiChatVoice],
    voiceConversations: [companionVoiceConv, aiChatVoiceConv],
    chatStates: [companionChat, aiChat],
    searchDiagnostics: searchDiagnostics,
  );
});

/// Mode-scoped live ARIA Core state (for Companion Screen or AI Chat Screen)
/// so each conversation surface reflects its own voice/chat/search activity
/// alongside shared on-device model readiness.
final ariaCoreLiveStateForModeProvider =
    Provider.family<AriaCoreLiveSnapshot, AiMode>((ref, mode) {
      final modelState = ref.watch(modelManagerProvider);
      final voiceState = ref.watch(
        mode == AiMode.companion ? companionVoiceProvider : aiChatVoiceProvider,
      );
      final voiceConv = ref.watch(
        mode == AiMode.companion
            ? companionVoiceConversationProvider
            : aiChatVoiceConversationProvider,
      );
      final chatState = ref.watch(
        mode == AiMode.companion ? companionChatProvider : aiChatProvider,
      );
      final searchDiagnostics = ref.watch(searchDiagnosticsProvider);

      return deriveAriaCoreLiveSnapshot(
        modelState: modelState,
        voiceStates: [voiceState],
        voiceConversations: [voiceConv],
        chatStates: [chatState],
        searchDiagnostics: searchDiagnostics,
      );
    });
