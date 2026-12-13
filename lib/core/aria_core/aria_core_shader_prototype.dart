import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../logging/app_logger.dart';
import 'aria_core_math.dart';
import 'aria_core_mesh_prototype.dart';
import 'aria_core_state.dart';

/// Singleton asset cache for the compiled `shaders/aria_core.frag` [ui.FragmentProgram].
///
/// Ensures the GLSL program is compiled once per process and safely records
/// unavailability (for example on unsupported software GPUs) so widgets fall back
/// immediately to Prototype B without repeated failed asset loads.
class AriaCoreShaderRegistry {
  AriaCoreShaderRegistry._();

  static const String assetPath = 'shaders/aria_core.frag';
  static const String _tag = 'AriaCoreShader';

  static ui.FragmentProgram? _cachedProgram;
  static Future<ui.FragmentProgram?>? _inFlightLoad;
  static bool _failed = false;

  static ui.FragmentProgram? get cachedProgram => _cachedProgram;
  static bool get isUnavailable => _failed;

  static Future<ui.FragmentProgram?> loadProgram() {
    if (_cachedProgram != null) {
      return Future.value(_cachedProgram);
    }
    if (_failed) {
      return Future.value(null);
    }
    _inFlightLoad ??= _loadInternal();
    return _inFlightLoad!;
  }

  static Future<ui.FragmentProgram?> _loadInternal() async {
    try {
      final program = await ui.FragmentProgram.fromAsset(assetPath);
      _cachedProgram = program;
      return program;
    } catch (e) {
      _failed = true;
      AppLogger.w(
        'GLSL fragment shader unavailable ($e); falling back to 3D Canvas mesh renderer.',
        tag: _tag,
      );
      return null;
    } finally {
      _inFlightLoad = null;
    }
  }

  /// Resets cached state (intended for unit/benchmark test isolation).
  @visibleForTesting
  static void resetForTesting() {
    _cachedProgram = null;
    _inFlightLoad = null;
    _failed = false;
  }
}

/// **Prototype A**: Real Flutter GLSL Fragment Shader (`shaders/aria_core.frag`)
/// rendering a raymarched SDF deformed liquid-metal sphere with internal gyroid
/// light waves, Fresnel edge iridescence, studio specular highlights, smooth
/// state morphing, touch drag-to-rotate 3D yaw/pitch uniforms, and theme-aware
/// material colors — sandwiched between depth-sorted 3D-projected gyroscopic
/// orbital rings, source-discovery scan arcs, and real token photon pulses.
///
/// Automatically falls back to [AriaCoreMeshPrototype] while the shader loads on
/// frame 1 or if the host GPU/test harness does not support runtime effects.
class AriaCoreShaderPrototype extends StatefulWidget {
  final double size;
  final double time;
  final double yaw;
  final double pitch;
  final AriaCorePalette palette;
  final AriaCoreMotionProfile profile;
  final AriaCoreSizePreset sizePreset;
  final int qualitySteps;
  final double amplitude;
  final double tokenPulseEnergy;
  final double? loadProgress;
  final List<AriaPhotonPulse> photonPulses;
  final bool isStatic;

  const AriaCoreShaderPrototype({
    super.key,
    required this.size,
    required this.time,
    required this.yaw,
    required this.pitch,
    required this.palette,
    required this.profile,
    required this.sizePreset,
    this.qualitySteps = 18,
    this.amplitude = 0.0,
    this.tokenPulseEnergy = 0.0,
    this.loadProgress,
    this.photonPulses = const [],
    this.isStatic = false,
  });

  @override
  State<AriaCoreShaderPrototype> createState() =>
      _AriaCoreShaderPrototypeState();
}

class _AriaCoreShaderPrototypeState extends State<AriaCoreShaderPrototype> {
  ui.FragmentShader? _shader;
  bool _shaderAttempted = false;

  @override
  void initState() {
    super.initState();
    _initShader();
  }

  void _initShader() {
    final cached = AriaCoreShaderRegistry.cachedProgram;
    if (cached != null) {
      _shader = _safeCreateShader(cached);
      _shaderAttempted = true;
      return;
    }
    if (AriaCoreShaderRegistry.isUnavailable) {
      _shaderAttempted = true;
      return;
    }
    unawaited(
      AriaCoreShaderRegistry.loadProgram().then((program) {
        if (!mounted) return;
        setState(() {
          _shaderAttempted = true;
          if (program != null) {
            _shader?.dispose();
            _shader = _safeCreateShader(program);
          }
        });
      }),
    );
  }

  ui.FragmentShader? _safeCreateShader(ui.FragmentProgram program) {
    try {
      return program.fragmentShader();
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    _shader = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeShader = _shader;
    if (activeShader == null) {
      // Seamless zero-flash fallback to Prototype B during initial async load
      // or whenever fragment shaders are unsupported on the current backend.
      return AriaCoreMeshPrototype(
        size: widget.size,
        time: widget.time,
        yaw: widget.yaw,
        pitch: widget.pitch,
        palette: widget.palette,
        profile: widget.profile,
        sizePreset: widget.sizePreset,
        amplitude: widget.amplitude,
        tokenPulseEnergy: widget.tokenPulseEnergy,
        loadProgress: widget.loadProgress,
        photonPulses: widget.photonPulses,
        isStatic: widget.isStatic,
        subdivisionsOverride: _shaderAttempted ? null : 1,
      );
    }

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Back-half 3D orbital rings (occluded behind raymarched core)
            CustomPaint(
              painter: AriaCoreOrbitalOverlayPainter(
                time: widget.time,
                yaw: widget.yaw,
                pitch: widget.pitch,
                palette: widget.palette,
                profile: widget.profile,
                sizePreset: widget.sizePreset,
                amplitude: widget.amplitude,
                tokenPulseEnergy: widget.tokenPulseEnergy,
                loadProgress: widget.loadProgress,
                photonPulses: widget.photonPulses,
                renderFrontHalf: false,
                isStatic: widget.isStatic,
              ),
            ),
            // Real-time GLSL 3D raymarched sculptural sphere
            CustomPaint(
              painter: AriaCoreShaderPainter(
                shader: activeShader,
                time: widget.time,
                yaw: widget.yaw,
                pitch: widget.pitch,
                palette: widget.palette,
                profile: widget.profile,
                qualitySteps: widget.qualitySteps,
                amplitude: widget.amplitude,
                tokenPulseEnergy: widget.tokenPulseEnergy,
                loadProgress: widget.loadProgress ?? 0.0,
                isStatic: widget.isStatic,
              ),
            ),
            // Front-half 3D orbital rings, radar scan arcs & token photon pulses
            CustomPaint(
              painter: AriaCoreOrbitalOverlayPainter(
                time: widget.time,
                yaw: widget.yaw,
                pitch: widget.pitch,
                palette: widget.palette,
                profile: widget.profile,
                sizePreset: widget.sizePreset,
                amplitude: widget.amplitude,
                tokenPulseEnergy: widget.tokenPulseEnergy,
                loadProgress: widget.loadProgress,
                photonPulses: widget.photonPulses,
                renderFrontHalf: true,
                isStatic: widget.isStatic,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// CustomPainter that binds all 31 GLSL float uniforms to `shaders/aria_core.frag`
/// and renders the raymarched sculptural core in a single full-quad GPU draw call.
class AriaCoreShaderPainter extends CustomPainter {
  final ui.FragmentShader shader;
  final double time;
  final double yaw;
  final double pitch;
  final AriaCorePalette palette;
  final AriaCoreMotionProfile profile;
  final int qualitySteps;
  final double amplitude;
  final double tokenPulseEnergy;
  final double loadProgress;
  final bool isStatic;

  const AriaCoreShaderPainter({
    required this.shader,
    required this.time,
    required this.yaw,
    required this.pitch,
    required this.palette,
    required this.profile,
    required this.qualitySteps,
    required this.amplitude,
    required this.tokenPulseEnergy,
    required this.loadProgress,
    this.isStatic = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final effectiveTime = isStatic ? 1.2 : time;
    final effectiveYaw = isStatic
        ? 0.38
        : (yaw + time * profile.orbitSpeed * 0.42);
    final effectivePitch = isStatic
        ? -0.22
        : (pitch + math.sin(time * 0.42) * 0.12);

    // Generic smooth vocal cadence pulse when speaking (never claiming live playback RMS)
    final speakPulse = profile.speakCadence > 0.01 && !isStatic
        ? (0.5 +
                  0.32 * math.sin(effectiveTime * 4.4) +
                  0.18 * math.sin(effectiveTime * 7.1 + 0.8)) *
              profile.speakCadence
        : 0.0;

    // Bind exact uniform layout declared in shaders/aria_core.frag (slots 0..30)
    shader
      // [0..1] uSize
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      // [2] uTime
      ..setFloat(2, effectiveTime)
      // [3] uYaw
      ..setFloat(3, effectiveYaw)
      // [4] uPitch
      ..setFloat(4, effectivePitch)
      // [5] uDeform
      ..setFloat(5, profile.deform)
      // [6] uGyroidSpeed
      ..setFloat(6, profile.gyroidSpeed)
      // [7] uGyroidScale
      ..setFloat(7, profile.gyroidScale)
      // [8] uAmplitude (strictly real mic amplitude or 0.0)
      ..setFloat(8, (amplitude * profile.listeningGain).clamp(0.0, 1.0))
      // [9] uTokenPulse
      ..setFloat(9, tokenPulseEnergy.clamp(0.0, 1.0))
      // [10] uSearchScan
      ..setFloat(10, profile.searchScan.clamp(0.0, 1.0))
      // [11] uSpeakPulse
      ..setFloat(11, speakPulse.clamp(0.0, 1.0))
      // [12] uErrorMix
      ..setFloat(12, profile.errorMix.clamp(0.0, 1.0))
      // [13] uLoadProgress
      ..setFloat(13, loadProgress.clamp(0.0, 1.0))
      // [14] uQualitySteps
      ..setFloat(14, qualitySteps.toDouble())
      // [15] uIsLightTheme
      ..setFloat(15, palette.isLightTheme ? 1.0 : 0.0)
      // [16..18] uPrimary
      ..setFloat(16, palette.primary.r)
      ..setFloat(17, palette.primary.g)
      ..setFloat(18, palette.primary.b)
      // [19..21] uSecondary
      ..setFloat(19, palette.secondary.r)
      ..setFloat(20, palette.secondary.g)
      ..setFloat(21, palette.secondary.b)
      // [22..24] uGlow
      ..setFloat(22, palette.glow.r)
      ..setFloat(23, palette.glow.g)
      ..setFloat(24, palette.glow.b)
      // [25..27] uCoreDark
      ..setFloat(25, palette.coreDark.r)
      ..setFloat(26, palette.coreDark.g)
      ..setFloat(27, palette.coreDark.b)
      // [28..30] uErrorColor
      ..setFloat(28, palette.error.r)
      ..setFloat(29, palette.error.g)
      ..setFloat(30, palette.error.b);

    final paint = Paint()..shader = shader;
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant AriaCoreShaderPainter oldDelegate) {
    return oldDelegate.shader != shader ||
        oldDelegate.time != time ||
        oldDelegate.yaw != yaw ||
        oldDelegate.pitch != pitch ||
        oldDelegate.palette != palette ||
        oldDelegate.qualitySteps != qualitySteps ||
        oldDelegate.amplitude != amplitude ||
        oldDelegate.tokenPulseEnergy != tokenPulseEnergy ||
        oldDelegate.loadProgress != loadProgress ||
        oldDelegate.isStatic != isStatic ||
        oldDelegate.profile.deform != profile.deform ||
        oldDelegate.profile.searchScan != profile.searchScan ||
        oldDelegate.profile.errorMix != profile.errorMix;
  }
}
