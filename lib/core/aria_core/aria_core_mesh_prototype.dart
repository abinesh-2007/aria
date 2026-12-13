import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'aria_core_math.dart';
import 'aria_core_state.dart';

/// **Prototype B**: Pure Flutter Canvas 3D-projected geodesic/icosahedral sculptural
/// lattice + multi-axis gyroscopic rings + volumetric layered specular shading.
///
/// Zero fragment shader dependency. Used both for direct head-to-head benchmarking
/// against Prototype A (GLSL shader) and as the automatic fallback renderer for
/// `AriaCoreQuality.reduced`, `AriaCoreQuality.staticFallback`, reduced motion,
/// headless tests, or unsupported GPU backends.
class AriaCoreMeshPrototype extends StatelessWidget {
  final double size;
  final double time;
  final double yaw;
  final double pitch;
  final AriaCorePalette palette;
  final AriaCoreMotionProfile profile;
  final AriaCoreSizePreset sizePreset;
  final double amplitude;
  final double tokenPulseEnergy;
  final double? loadProgress;
  final List<AriaPhotonPulse> photonPulses;
  final bool isStatic;
  final int? subdivisionsOverride;

  const AriaCoreMeshPrototype({
    super.key,
    required this.size,
    required this.time,
    required this.yaw,
    required this.pitch,
    required this.palette,
    required this.profile,
    required this.sizePreset,
    this.amplitude = 0.0,
    this.tokenPulseEnergy = 0.0,
    this.loadProgress,
    this.photonPulses = const [],
    this.isStatic = false,
    this.subdivisionsOverride,
  });

  @override
  Widget build(BuildContext context) {
    final subdivisions = subdivisionsOverride ?? sizePreset.subdivisions;
    return SizedBox(
      width: size,
      height: size,
      child: RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: AriaCoreOrbitalOverlayPainter(
                time: time,
                yaw: yaw,
                pitch: pitch,
                palette: palette,
                profile: profile,
                sizePreset: sizePreset,
                amplitude: amplitude,
                tokenPulseEnergy: tokenPulseEnergy,
                loadProgress: loadProgress,
                photonPulses: photonPulses,
                renderFrontHalf: false,
                isStatic: isStatic,
              ),
            ),
            CustomPaint(
              painter: AriaCoreMeshPainter(
                time: time,
                yaw: yaw,
                pitch: pitch,
                palette: palette,
                profile: profile,
                amplitude: amplitude,
                tokenPulseEnergy: tokenPulseEnergy,
                subdivisions: subdivisions,
                isStatic: isStatic,
              ),
            ),
            CustomPaint(
              painter: AriaCoreOrbitalOverlayPainter(
                time: time,
                yaw: yaw,
                pitch: pitch,
                palette: palette,
                profile: profile,
                sizePreset: sizePreset,
                amplitude: amplitude,
                tokenPulseEnergy: tokenPulseEnergy,
                loadProgress: loadProgress,
                photonPulses: photonPulses,
                renderFrontHalf: true,
                isStatic: isStatic,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// CustomPainter rendering the 3D-projected geodesic lattice sphere with
/// real-time vertex wave displacement, depth-sorted faceted shading, Fresnel rim
/// iridescence, and studio specular highlights.
class AriaCoreMeshPainter extends CustomPainter {
  final double time;
  final double yaw;
  final double pitch;
  final AriaCorePalette palette;
  final AriaCoreMotionProfile profile;
  final double amplitude;
  final double tokenPulseEnergy;
  final int subdivisions;
  final bool isStatic;

  static final AriaVec3 _keyLight = const AriaVec3(-0.58, -0.68, 0.72).normalized();
  static final AriaVec3 _rimLight = const AriaVec3(0.76, 0.45, -0.25).normalized();

  const AriaCoreMeshPainter({
    required this.time,
    required this.yaw,
    required this.pitch,
    required this.palette,
    required this.profile,
    required this.amplitude,
    required this.tokenPulseEnergy,
    required this.subdivisions,
    this.isStatic = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final minDim = math.min(size.width, size.height);
    final baseRadius = minDim * 0.315;

    final activePrimary =
        Color.lerp(palette.primary, palette.error, profile.errorMix * 0.85)!;
    final activeSecondary =
        Color.lerp(palette.secondary, palette.error, profile.errorMix * 0.60)!;
    final activeGlow =
        Color.lerp(palette.glow, palette.error, profile.errorMix * 0.75)!;

    final effectiveTime = isStatic ? 1.2 : time;
    final effectiveYaw = isStatic ? 0.38 : (yaw + time * profile.orbitSpeed * 0.55);
    final effectivePitch = isStatic ? -0.22 : (pitch + math.sin(time * 0.45) * 0.14);

    final speakWave = profile.speakCadence > 0.01 && !isStatic
        ? (0.5 + 0.5 * math.sin(effectiveTime * 4.2)) * profile.speakCadence
        : 0.0;
    final breathScale = isStatic
        ? 1.0
        : 1.0 +
              0.022 * math.sin(effectiveTime * 1.45) +
              0.055 * amplitude +
              0.032 * speakWave +
              0.038 * tokenPulseEnergy;

    // 1. Volumetric atmospheric aura (controlled on editorial light themes)
    final auraRadius = minDim * 0.47;
    final auraAlpha = palette.isLightTheme
        ? (0.20 + profile.glowBoost * 0.10 + amplitude * 0.12)
        : (0.36 + profile.glowBoost * 0.18 + amplitude * 0.18 + tokenPulseEnergy * 0.16);
    final auraPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          activePrimary.withValues(alpha: auraAlpha.clamp(0.0, 0.85)),
          activeSecondary.withValues(alpha: (auraAlpha * 0.42).clamp(0.0, 0.65)),
          activePrimary.withValues(alpha: 0.0),
        ],
        stops: const [0.22, 0.62, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: auraRadius));
    canvas.drawCircle(center, auraRadius, auraPaint);

    // 2. Deep sculptural liquid-obsidian core sphere backing
    final bodyRadius = baseRadius * breathScale * 0.96;
    final bodyGradCenter = Alignment(
      (-0.35 + math.sin(effectiveYaw) * 0.14).clamp(-0.6, 0.6),
      (-0.38 + math.sin(effectivePitch) * 0.14).clamp(-0.6, 0.6),
    );
    final bodyPaint = Paint()
      ..shader = RadialGradient(
        center: bodyGradCenter,
        radius: 1.12,
        colors: [
          Color.lerp(palette.coreDark, activePrimary, 0.28 + profile.glowBoost * 0.25)!,
          Color.lerp(palette.coreDark, activeSecondary, 0.14)!,
          palette.coreDark,
        ],
        stops: const [0.0, 0.56, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: bodyRadius));
    canvas.drawCircle(center, bodyRadius, bodyPaint);

    // 3. Transform and displace 3D geodesic vertices
    final mesh = AriaGeodesicMesh.forSubdivisions(subdivisions);
    final vertCount = mesh.vertices.length;
    final transformed = List<AriaVec3>.filled(vertCount, const AriaVec3(0, 0, 0));
    final projected = List<Offset>.filled(vertCount, Offset.zero);
    const cameraZ = 3.15;

    final phase = effectiveTime * profile.gyroidSpeed;
    for (var i = 0; i < vertCount; i++) {
      final v = mesh.vertices[i];
      // Gyroid-inspired 3D surface wave displacement
      final g =
          math.sin(v.x * profile.gyroidScale + phase * 0.7) *
              math.cos(v.y * profile.gyroidScale - phase * 0.5) +
          math.sin(v.z * profile.gyroidScale + phase * 0.6) *
              math.cos(v.x * profile.gyroidScale);
      final acoustic = math.sin(v.y * 8.0 - effectiveTime * 8.0) * amplitude * 0.08;
      final rFactor = breathScale * (1.0 + g * profile.deform * 0.85 + acoustic);

      final displaced = v * rFactor;
      final rot = displaced.rotateEuler(effectiveYaw, effectivePitch);
      transformed[i] = rot;

      final persp = cameraZ / (cameraZ - rot.z * 0.82);
      projected[i] = Offset(
        center.dx + rot.x * baseRadius * persp,
        center.dy + rot.y * baseRadius * persp,
      );
    }

    // 4. Collect front-facing triangles and depth-sort (painter's algorithm)
    final visibleFaces = <_LitFace>[];
    for (final tri in mesh.triangles) {
      final va = transformed[tri.a];
      final vb = transformed[tri.b];
      final vc = transformed[tri.c];

      final ab = vb - va;
      final ac = vc - va;
      final normal = ab.cross(ac).normalized();
      // View vector is +Z toward viewer; cull back-facing facets
      if (normal.z <= -0.05) continue;

      final avgZ = (va.z + vb.z + vc.z) / 3.0;
      final ndv = normal.z.clamp(0.0, 1.0);
      final fresnel = math.pow(1.0 - ndv, 2.2).toDouble();
      final keyDiff = math.max(0.0, normal.dot(_keyLight));
      final rimDiff = math.max(0.0, normal.dot(_rimLight));

      visibleFaces.add(
        _LitFace(
          tri: tri,
          avgZ: avgZ,
          keyDiff: keyDiff,
          rimDiff: rimDiff,
          fresnel: fresnel,
        ),
      );
    }

    visibleFaces.sort((a, b) => a.avgZ.compareTo(b.avgZ));

    // 5. Render depth-sorted sculpted liquid-metal facets (reusing Path to avoid per-face GC)
    final facetPaint = Paint()..style = PaintingStyle.fill;
    final wirePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = minDim < 80 ? 0.65 : 0.95;
    final path = Path();

    for (final face in visibleFaces) {
      final pa = projected[face.tri.a];
      final pb = projected[face.tri.b];
      final pc = projected[face.tri.c];

      path
        ..reset()
        ..moveTo(pa.dx, pa.dy)
        ..lineTo(pb.dx, pb.dy)
        ..lineTo(pc.dx, pc.dy)
        ..close();

      final accentTint = Color.lerp(
        activePrimary,
        activeSecondary,
        (0.35 + face.rimDiff * 0.65).clamp(0.0, 1.0),
      )!;

      var fillCol = Color.lerp(
        palette.coreDark,
        accentTint,
        (0.16 + face.keyDiff * 0.34 + face.fresnel * 0.52 + profile.glowBoost * 0.14)
            .clamp(0.0, 0.92),
      )!;
      if (face.fresnel > 0.45 || tokenPulseEnergy > 0.1) {
        fillCol = Color.lerp(
          fillCol,
          activeGlow,
          (face.fresnel * 0.32 + tokenPulseEnergy * 0.25).clamp(0.0, 0.65),
        )!;
      }

      facetPaint.color = fillCol.withValues(alpha: 0.78);
      canvas.drawPath(path, facetPaint);

      // Luminous geodesic lattice edge highlight
      final edgeAlpha = (0.14 + face.fresnel * 0.44 + tokenPulseEnergy * 0.25).clamp(
        0.0,
        0.85,
      );
      wirePaint.color = Color.lerp(activePrimary, activeGlow, face.fresnel)!
          .withValues(alpha: edgeAlpha);
      canvas.drawPath(path, wirePaint);
    }

    // 6. Luminous nodal vertices on front hemisphere
    final nodePaint = Paint();
    final nodeSize = minDim < 80 ? 1.1 : 1.65;
    for (var i = 0; i < vertCount; i++) {
      final rot = transformed[i];
      if (rot.z <= 0.15) continue;
      final prominence = ((rot.z - 0.15) / 0.95).clamp(0.0, 1.0);
      nodePaint.color = activeGlow.withValues(
        alpha: (prominence * (0.58 + tokenPulseEnergy * 0.35)).clamp(0.0, 0.95),
      );
      canvas.drawCircle(projected[i], nodeSize * (0.7 + prominence * 0.5), nodePaint);
    }

    // 7. Crisp studio specular rim & glass highlight crescent
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = minDim < 80 ? 1.2 : 2.1
      ..shader = SweepGradient(
        startAngle: 0.0,
        endAngle: math.pi * 2.0,
        transform: GradientRotation(effectiveYaw * 0.6),
        colors: [
          activeGlow.withValues(alpha: 0.72),
          activePrimary.withValues(alpha: 0.28),
          activeSecondary.withValues(alpha: 0.66),
          activePrimary.withValues(alpha: 0.22),
          activeGlow.withValues(alpha: 0.72),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: bodyRadius));
    canvas.drawCircle(center, bodyRadius * 1.01, rimPaint);

    // Top-left sculptural studio specular sheen
    final specCenter = Offset(
      center.dx - bodyRadius * 0.32,
      center.dy - bodyRadius * 0.34,
    );
    final specRadius = bodyRadius * 0.34;
    final specPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.white.withValues(alpha: palette.isLightTheme ? 0.62 : 0.48),
          activeGlow.withValues(alpha: 0.18),
          Colors.white.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(Rect.fromCircle(center: specCenter, radius: specRadius));
    canvas.drawCircle(specCenter, specRadius, specPaint);
  }

  @override
  bool shouldRepaint(covariant AriaCoreMeshPainter oldDelegate) {
    return oldDelegate.time != time ||
        oldDelegate.yaw != yaw ||
        oldDelegate.pitch != pitch ||
        oldDelegate.palette != palette ||
        oldDelegate.amplitude != amplitude ||
        oldDelegate.tokenPulseEnergy != tokenPulseEnergy ||
        oldDelegate.subdivisions != subdivisions ||
        oldDelegate.isStatic != isStatic ||
        oldDelegate.profile.deform != profile.deform ||
        oldDelegate.profile.errorMix != profile.errorMix;
  }
}

class _LitFace {
  final AriaTri tri;
  final double avgZ;
  final double keyDiff;
  final double rimDiff;
  final double fresnel;

  const _LitFace({
    required this.tri,
    required this.avgZ,
    required this.keyDiff,
    required this.rimDiff,
    required this.fresnel,
  });
}
