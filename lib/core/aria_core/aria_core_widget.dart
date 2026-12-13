import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ai/ai_mode.dart';
import 'aria_core_math.dart';
import 'aria_core_mesh_prototype.dart';
import 'aria_core_shader_prototype.dart';
import 'aria_core_state.dart';

/// Signature interactive 3D centerpiece widget for **ARIA — LIVING INTELLIGENCE**.
///
/// Renders a luminous, theme-aware sculptural 3D sphere surrounded by depth-sorted
/// gyroscopic orbital rings, acoustic listening waves, source-discovery radar scan
/// arcs, and real token-arrival photon pulses.
///
/// Rendering engine selection:
/// - [AriaCoreQuality.high] & [AriaCoreQuality.balanced]: Prototype A (GLSL 3D
///   raymarched fragment shader + orbital overlay) with zero-flash automatic
///   fallback to Prototype B if the shader is loading or unsupported.
/// - [AriaCoreQuality.reduced]: Prototype B (pure Flutter Canvas 3D geodesic
///   icosahedral lattice at throttled ~30 FPS).
/// - [AriaCoreQuality.staticFallback] or `MediaQuery.disableAnimationsOf(context)`:
///   Zero-ticker static sculptural 3D emblem.
class AriaCore extends StatefulWidget {
  final AriaCoreVisualState state;
  final AriaCoreSizePreset sizePreset;

  /// Optional explicit logical pixel diameter overriding [sizePreset.diameter].
  final double? size;

  final AriaCoreQuality quality;

  /// Explicit material color palette. When omitted, automatically derives a
  /// contrast-tuned palette from `Theme.of(context).colorScheme`.
  final AriaCorePalette? palette;

  /// Real normalized microphone amplitude in `[0.0, 1.0]` during listening.
  final double amplitude;

  /// Real monotonic token arrival counter during streaming generation.
  /// Incrementing this emits a genuine outward photon pulse wave.
  final int tokenPulseCount;

  /// Optional deterministic load/download progress in `[0.0, 1.0]` during [AriaCoreVisualState.modelLoading].
  final double? progress;

  /// Enables non-blocking touch drag-to-rotate 3D inertia with spring recovery.
  /// Uses a passive [Listener] so parent scroll views are never blocked.
  final bool interactive;

  /// Optional tap callback for quick interactions (e.g. toggling voice or status sheet).
  final VoidCallback? onTap;

  /// Optional accessibility label overriding the state default.
  final String? semanticLabel;

  /// Excludes this visual element from semantics when a parent already describes it.
  final bool excludeSemantics;

  /// Allows forcing Prototype A or Prototype B directly for benchmarking or previews.
  final AriaCoreRenderEngine engineOverride;

  const AriaCore({
    super.key,
    this.state = AriaCoreVisualState.idle,
    this.sizePreset = AriaCoreSizePreset.heroLarge,
    this.size,
    this.quality = AriaCoreQuality.balanced,
    this.palette,
    this.amplitude = 0.0,
    this.tokenPulseCount = 0,
    this.progress,
    this.interactive = true,
    this.onTap,
    this.semanticLabel,
    this.excludeSemantics = false,
    this.engineOverride = AriaCoreRenderEngine.auto,
  });

  @override
  State<AriaCore> createState() => AriaCoreState();
}

/// Public state class exposing inspection hooks for performance & interaction tests.
class AriaCoreState extends State<AriaCore>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker;
  final AriaRotationSpring _spring = AriaRotationSpring();
  final List<AriaPhotonPulse> _photonPulses = <AriaPhotonPulse>[];

  double _timeSeconds = 0.0;
  Duration _lastElapsed = Duration.zero;
  Duration _lastPaintElapsed = Duration.zero;

  late AriaCoreMotionProfile _currentProfile;
  late AriaCoreMotionProfile _targetProfile;
  AriaCorePalette? _currentPalette;
  AriaCorePalette? _targetPalette;

  double _smoothedAmplitude = 0.0;
  double _tokenPulseEnergy = 0.0;
  int _lastTokenPulseCount = 0;

  bool _isAppForeground = true;
  bool _reduceMotion = false;
  bool _tickerModeEnabled = true;

  @visibleForTesting
  double get currentYaw => _spring.yaw;

  @visibleForTesting
  double get currentPitch => _spring.pitch;

  @visibleForTesting
  bool get isTickerActive => _ticker.isActive;

  @visibleForTesting
  int get activePhotonPulseCount => _photonPulses.length;

  double get _effectiveDiameter => widget.size ?? widget.sizePreset.diameter;

  bool get _isStaticMode =>
      _reduceMotion || widget.quality == AriaCoreQuality.staticFallback;

  bool get _shouldAnimate =>
      !_isStaticMode && _isAppForeground && _tickerModeEnabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _targetProfile = AriaCoreMotionProfile.forState(widget.state);
    _currentProfile = _targetProfile;
    _lastTokenPulseCount = widget.tokenPulseCount;
    _ticker = createTicker(_onTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _tickerModeEnabled = TickerMode.of(context);

    final resolvedPalette =
        widget.palette ??
        AriaCorePalette.fromColorScheme(Theme.of(context).colorScheme);
    _targetPalette = resolvedPalette;
    _currentPalette ??= resolvedPalette;

    if (_isStaticMode) {
      _currentProfile = _targetProfile;
      _currentPalette = resolvedPalette;
    }

    _syncTickerState();
  }

  @override
  void didUpdateWidget(covariant AriaCore oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.state != widget.state) {
      _targetProfile = AriaCoreMotionProfile.forState(widget.state);
      if (_isStaticMode) {
        _currentProfile = _targetProfile;
      }
    }

    if (oldWidget.palette != widget.palette) {
      final resolved =
          widget.palette ??
          AriaCorePalette.fromColorScheme(Theme.of(context).colorScheme);
      _targetPalette = resolved;
      if (_isStaticMode) {
        _currentPalette = resolved;
      }
    }

    // Spawn genuine photon pulse waves strictly on real incoming token increments
    if (widget.tokenPulseCount > _lastTokenPulseCount) {
      final delta = (widget.tokenPulseCount - _lastTokenPulseCount).clamp(1, 3);
      for (var i = 0; i < delta; i++) {
        if (_photonPulses.length >= 6) {
          _photonPulses.removeAt(0);
        }
        final seed = (_lastTokenPulseCount + i + 1) * 2.399963229728653; // Golden angle
        _photonPulses.add(
          AriaPhotonPulse(
            angle: seed % (math.pi * 2.0),
            tilt: ((seed * 0.37) % 1.0) - 0.5,
          ),
        );
      }
      _tokenPulseEnergy = (_tokenPulseEnergy + 0.52).clamp(0.0, 1.0);
    }
    _lastTokenPulseCount = widget.tokenPulseCount;

    if (widget.state != AriaCoreVisualState.generating &&
        widget.tokenPulseCount == 0 &&
        _photonPulses.isNotEmpty &&
        _isStaticMode) {
      _photonPulses.clear();
      _tokenPulseEnergy = 0.0;
    }

    _syncTickerState();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_isAppForeground != foreground) {
      _isAppForeground = foreground;
      _syncTickerState();
    }
  }

  void _syncTickerState() {
    if (_shouldAnimate) {
      if (!_ticker.isActive) {
        _lastElapsed = Duration.zero;
        _lastPaintElapsed = Duration.zero;
        _ticker.start();
      }
    } else {
      if (_ticker.isActive) {
        _ticker.stop();
      }
    }
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    if (!_shouldAnimate) {
      _ticker.stop();
      return;
    }

    final frameIntervalMs = widget.quality.frameIntervalMs;
    if (frameIntervalMs > 0 && _lastPaintElapsed != Duration.zero) {
      final sincePaintMs = (elapsed - _lastPaintElapsed).inMilliseconds;
      if (sincePaintMs < frameIntervalMs) {
        return;
      }
    }

    final rawDt = _lastElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastElapsed).inMicroseconds / 1000000.0;
    _lastElapsed = elapsed;
    _lastPaintElapsed = elapsed;

    // Clamp dt to protect physics stability across tab switches or frame stalls
    final dt = rawDt.clamp(0.001, 0.05);
    _timeSeconds += dt;

    // Smooth sculptural profile morphing across state transitions
    final morphAlpha = 1.0 - math.exp(-dt * 7.2);
    _currentProfile = AriaCoreMotionProfile.lerp(
      _currentProfile,
      _targetProfile,
      morphAlpha,
    );

    // Smooth theme palette transitions
    if (_currentPalette != null &&
        _targetPalette != null &&
        _currentPalette != _targetPalette) {
      final colorAlpha = 1.0 - math.exp(-dt * 8.0);
      _currentPalette = AriaCorePalette.lerp(
        _currentPalette!,
        _targetPalette!,
        colorAlpha,
      );
    }

    // Fast-attack, smooth-release envelope for real microphone amplitude
    final targetAmp = widget.state == AriaCoreVisualState.listening
        ? widget.amplitude.clamp(0.0, 1.0)
        : 0.0;
    final ampRate = targetAmp > _smoothedAmplitude ? 18.0 : 8.5;
    _smoothedAmplitude +=
        (targetAmp - _smoothedAmplitude) * (1.0 - math.exp(-dt * ampRate));
    if (_smoothedAmplitude < 0.002 && targetAmp == 0.0) {
      _smoothedAmplitude = 0.0;
    }

    // Advance and decay real token-arrival photon pulses
    if (_photonPulses.isNotEmpty) {
      for (final pulse in _photonPulses) {
        pulse.ageSeconds += dt;
      }
      _photonPulses.removeWhere((p) => p.isExpired);
    }
    if (_tokenPulseEnergy > 0.0) {
      _tokenPulseEnergy *= math.exp(-dt * 3.8);
      if (_tokenPulseEnergy < 0.003) {
        _tokenPulseEnergy = 0.0;
      }
    }

    // Step 3D drag-to-rotate inertia & harmonic spring recovery
    _spring.step(dt);

    setState(() {});
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!widget.interactive || _isStaticMode) return;
    _spring.onDragStart();
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!widget.interactive || _isStaticMode) return;
    _spring.onDragDelta(event.delta, _effectiveDiameter);
    if (mounted) {
      setState(() {});
    }
  }

  void _handlePointerUpOrCancel() {
    if (!widget.interactive || _isStaticMode) return;
    _spring.onDragEnd();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    super.dispose();
  }

  bool _shouldUseShaderRenderer() {
    if (_isStaticMode) {
      return false;
    }
    return switch (widget.engineOverride) {
      AriaCoreRenderEngine.shaderPrototypeA => true,
      AriaCoreRenderEngine.meshPrototypeB => false,
      AriaCoreRenderEngine.auto => widget.quality.prefersShader,
    };
  }

  @override
  Widget build(BuildContext context) {
    final diameter = _effectiveDiameter;
    final palette =
        _currentPalette ??
        widget.palette ??
        AriaCorePalette.fromColorScheme(Theme.of(context).colorScheme);
    final isStatic = _isStaticMode;

    final useShader = _shouldUseShaderRenderer();
    final qualitySteps = widget.quality.shaderSteps > 0
        ? widget.quality.shaderSteps
        : AriaCoreQuality.balanced.shaderSteps;

    final int meshSubdivisions = widget.quality == AriaCoreQuality.reduced
        ? 1
        : widget.sizePreset.subdivisions;

    Widget coreVisual = useShader
        ? AriaCoreShaderPrototype(
            size: diameter,
            time: _timeSeconds,
            yaw: _spring.yaw,
            pitch: _spring.pitch,
            palette: palette,
            profile: _currentProfile,
            sizePreset: widget.sizePreset,
            qualitySteps: qualitySteps,
            amplitude: _smoothedAmplitude,
            tokenPulseEnergy: _tokenPulseEnergy,
            loadProgress: widget.state == AriaCoreVisualState.modelLoading
                ? widget.progress
                : null,
            photonPulses: _photonPulses,
            isStatic: isStatic,
          )
        : AriaCoreMeshPrototype(
            size: diameter,
            time: _timeSeconds,
            yaw: _spring.yaw,
            pitch: _spring.pitch,
            palette: palette,
            profile: _currentProfile,
            sizePreset: widget.sizePreset,
            amplitude: _smoothedAmplitude,
            tokenPulseEnergy: _tokenPulseEnergy,
            loadProgress: widget.state == AriaCoreVisualState.modelLoading
                ? widget.progress
                : null,
            photonPulses: _photonPulses,
            isStatic: isStatic,
            subdivisionsOverride: meshSubdivisions,
          );

    if (widget.interactive && !isStatic) {
      // Passive Listener enables smooth 3D drag-to-rotate without stealing the
      // gesture arena from parent vertical ListViews or scrollables.
      coreVisual = Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: _handlePointerDown,
        onPointerMove: _handlePointerMove,
        onPointerUp: (_) => _handlePointerUpOrCancel(),
        onPointerCancel: (_) => _handlePointerUpOrCancel(),
        child: coreVisual,
      );
    }

    if (widget.onTap != null) {
      coreVisual = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: widget.onTap,
        child: coreVisual,
      );
    }

    if (widget.excludeSemantics) {
      return ExcludeSemantics(child: coreVisual);
    }

    return Semantics(
      label: widget.semanticLabel ?? 'ARIA Core: ${widget.state.semanticDescription}',
      button: widget.onTap != null,
      child: coreVisual,
    );
  }
}

/// Drop-in Riverpod-connected ARIA Core wired directly to real on-device state
/// ([ariaCoreLiveStateProvider] or [ariaCoreLiveStateForModeProvider]) and the
/// persisted user performance setting ([ariaCoreQualityProvider]).
class LiveAriaCore extends ConsumerWidget {
  /// Optional mode scope (`AiMode.companion` or `AiMode.aiChat`).
  /// When null, reflects global application state via [ariaCoreLiveStateProvider].
  final AiMode? mode;

  final AriaCoreSizePreset sizePreset;
  final double? size;
  final AriaCorePalette? palette;
  final AriaCoreQuality? qualityOverride;
  final AriaCoreRenderEngine engineOverride;
  final bool interactive;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool excludeSemantics;

  const LiveAriaCore({
    super.key,
    this.mode,
    this.sizePreset = AriaCoreSizePreset.heroLarge,
    this.size,
    this.palette,
    this.qualityOverride,
    this.engineOverride = AriaCoreRenderEngine.auto,
    this.interactive = true,
    this.onTap,
    this.semanticLabel,
    this.excludeSemantics = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = mode == null
        ? ref.watch(ariaCoreLiveStateProvider)
        : ref.watch(ariaCoreLiveStateForModeProvider(mode!));
    final AriaCoreQuality quality =
        qualityOverride ?? ref.watch<AriaCoreQuality>(ariaCoreQualityProvider);

    return AriaCore(
      state: snapshot.state,
      sizePreset: sizePreset,
      size: size,
      quality: quality,
      palette: palette,
      amplitude: snapshot.amplitude,
      tokenPulseCount: snapshot.tokenPulseCount,
      progress: snapshot.modelLoadProgress,
      interactive: interactive,
      onTap: onTap,
      semanticLabel: semanticLabel ?? 'ARIA Core: ${snapshot.statusLabel}',
      excludeSemantics: excludeSemantics,
      engineOverride: engineOverride,
    );
  }
}
