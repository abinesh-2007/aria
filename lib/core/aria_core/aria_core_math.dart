import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'aria_core_state.dart';

/// Lightweight immutable 3D vector for zero-dependency Flutter Canvas 3D projection.
@immutable
class AriaVec3 {
  final double x;
  final double y;
  final double z;

  const AriaVec3(this.x, this.y, this.z);

  double get length => math.sqrt(x * x + y * y + z * z);

  AriaVec3 normalized() {
    final len = length;
    if (len < 1e-8) return const AriaVec3(0, 0, 1);
    return AriaVec3(x / len, y / len, z / len);
  }

  AriaVec3 operator +(AriaVec3 o) => AriaVec3(x + o.x, y + o.y, z + o.z);
  AriaVec3 operator -(AriaVec3 o) => AriaVec3(x - o.x, y - o.y, z - o.z);
  AriaVec3 operator *(double s) => AriaVec3(x * s, y * s, z * s);

  double dot(AriaVec3 o) => x * o.x + y * o.y + z * o.z;

  AriaVec3 cross(AriaVec3 o) => AriaVec3(
    y * o.z - z * o.y,
    z * o.x - x * o.z,
    x * o.y - y * o.x,
  );

  /// Rotates this vector by 3D Euler yaw (Y-axis), pitch (X-axis), roll (Z-axis).
  AriaVec3 rotateEuler(double yaw, double pitch, [double roll = 0.0]) {
    // Yaw around Y
    final cy = math.cos(yaw);
    final sy = math.sin(yaw);
    final x1 = x * cy + z * sy;
    final z1 = -x * sy + z * cy;
    final y1 = y;

    // Pitch around X
    final cp = math.cos(pitch);
    final sp = math.sin(pitch);
    final y2 = y1 * cp - z1 * sp;
    final z2 = y1 * sp + z1 * cp;
    final x2 = x1;

    if (roll == 0.0) {
      return AriaVec3(x2, y2, z2);
    }

    // Roll around Z
    final cr = math.cos(roll);
    final sr = math.sin(roll);
    return AriaVec3(x2 * cr - y2 * sr, x2 * sr + y2 * cr, z2);
  }
}

/// Precomputed triangle index triple on a unit geodesic sphere.
@immutable
class AriaTri {
  final int a;
  final int b;
  final int c;

  const AriaTri(this.a, this.b, this.c);
}

/// Precomputed unit geodesic icosphere topology (computed once, reused every frame).
class AriaGeodesicMesh {
  final List<AriaVec3> vertices;
  final List<AriaTri> triangles;
  final List<(int, int)> edges;

  const AriaGeodesicMesh({
    required this.vertices,
    required this.triangles,
    required this.edges,
  });

  static final AriaGeodesicMesh level1 = _buildIcosphere(1);
  static final AriaGeodesicMesh level2 = _buildIcosphere(2);

  static AriaGeodesicMesh forSubdivisions(int subdivisions) {
    return subdivisions <= 1 ? level1 : level2;
  }

  static AriaGeodesicMesh _buildIcosphere(int subdivisions) {
    const phi = 1.618033988749895; // Golden ratio
    final verts = <AriaVec3>[
      const AriaVec3(-1, phi, 0).normalized(),
      const AriaVec3(1, phi, 0).normalized(),
      const AriaVec3(-1, -phi, 0).normalized(),
      const AriaVec3(1, -phi, 0).normalized(),
      const AriaVec3(0, -1, phi).normalized(),
      const AriaVec3(0, 1, phi).normalized(),
      const AriaVec3(0, -1, -phi).normalized(),
      const AriaVec3(0, 1, -phi).normalized(),
      const AriaVec3(phi, 0, -1).normalized(),
      const AriaVec3(phi, 0, 1).normalized(),
      const AriaVec3(-phi, 0, -1).normalized(),
      const AriaVec3(-phi, 0, 1).normalized(),
    ];

    var tris = <AriaTri>[
      const AriaTri(0, 11, 5),
      const AriaTri(0, 5, 1),
      const AriaTri(0, 1, 7),
      const AriaTri(0, 7, 10),
      const AriaTri(0, 10, 11),
      const AriaTri(1, 5, 9),
      const AriaTri(5, 11, 4),
      const AriaTri(11, 10, 2),
      const AriaTri(10, 7, 6),
      const AriaTri(7, 1, 8),
      const AriaTri(3, 9, 4),
      const AriaTri(3, 4, 2),
      const AriaTri(3, 2, 6),
      const AriaTri(3, 6, 8),
      const AriaTri(3, 8, 9),
      const AriaTri(4, 9, 5),
      const AriaTri(2, 4, 11),
      const AriaTri(6, 2, 10),
      const AriaTri(8, 6, 7),
      const AriaTri(9, 8, 1),
    ];

    for (var s = 0; s < subdivisions; s++) {
      final midpointCache = <int, int>{};

      int getMidpoint(int i1, int i2) {
        final smaller = math.min(i1, i2);
        final greater = math.max(i1, i2);
        final key = (smaller << 16) + greater;
        final cached = midpointCache[key];
        if (cached != null) return cached;

        final v1 = verts[i1];
        final v2 = verts[i2];
        final mid = AriaVec3(
          (v1.x + v2.x) * 0.5,
          (v1.y + v2.y) * 0.5,
          (v1.z + v2.z) * 0.5,
        ).normalized();
        final idx = verts.length;
        verts.add(mid);
        midpointCache[key] = idx;
        return idx;
      }

      final nextTris = <AriaTri>[];
      for (final t in tris) {
        final ab = getMidpoint(t.a, t.b);
        final bc = getMidpoint(t.b, t.c);
        final ca = getMidpoint(t.c, t.a);
        nextTris.add(AriaTri(t.a, ab, ca));
        nextTris.add(AriaTri(t.b, bc, ab));
        nextTris.add(AriaTri(t.c, ca, bc));
        nextTris.add(AriaTri(ab, bc, ca));
      }
      tris = nextTris;
    }

    // Deduplicate undirected mesh edges for wireframe rendering
    final edgeKeys = <int>{};
    final edges = <(int, int)>[];
    void addEdge(int a, int b) {
      final lo = math.min(a, b);
      final hi = math.max(a, b);
      final key = (lo << 16) + hi;
      if (edgeKeys.add(key)) {
        edges.add((lo, hi));
      }
    }

    for (final t in tris) {
      addEdge(t.a, t.b);
      addEdge(t.b, t.c);
      addEdge(t.c, t.a);
    }

    return AriaGeodesicMesh(
      vertices: List.unmodifiable(verts),
      triangles: List.unmodifiable(tris),
      edges: List.unmodifiable(edges),
    );
  }
}

/// Damped spring-inertia controller for tactile 3D touch drag-to-rotate interaction.
///
/// Tracks user pointer velocity while dragging and glides smoothly back to
/// neutral orientation via a critically-damped harmonic spring on release.
class AriaRotationSpring {
  double yaw = 0.0;
  double pitch = 0.0;
  double yawVelocity = 0.0;
  double pitchVelocity = 0.0;
  bool isDragging = false;

  static const double _maxPitch = 1.05; // ~60 degrees vertical tilt clamp
  static const double _maxYaw = 2.6;
  static const double _stiffness = 7.5;
  static const double _damping = 4.6;

  void onDragStart() {
    isDragging = true;
    yawVelocity = 0.0;
    pitchVelocity = 0.0;
  }

  void onDragDelta(Offset delta, double diameter) {
    final scale = 3.2 / math.max(diameter, 64.0);
    final dyaw = delta.dx * scale;
    final dpitch = -delta.dy * scale;
    yaw = (yaw + dyaw).clamp(-_maxYaw, _maxYaw);
    pitch = (pitch + dpitch).clamp(-_maxPitch, _maxPitch);
    // Exponential moving velocity estimate for smooth release inertia
    yawVelocity = yawVelocity * 0.45 + (dyaw * 45.0) * 0.55;
    pitchVelocity = pitchVelocity * 0.45 + (dpitch * 45.0) * 0.55;
  }

  void onDragEnd() {
    isDragging = false;
    yawVelocity = yawVelocity.clamp(-9.0, 9.0);
    pitchVelocity = pitchVelocity.clamp(-7.0, 7.0);
  }

  void step(double dt) {
    if (isDragging) return;
    final safeDt = dt.clamp(0.0, 0.05);
    // Damped spring returning gently toward neutral (0, 0)
    final yawAccel = -_stiffness * yaw - _damping * yawVelocity;
    final pitchAccel = -_stiffness * pitch - _damping * pitchVelocity;

    yawVelocity += yawAccel * safeDt;
    pitchVelocity += pitchAccel * safeDt;

    yaw = (yaw + yawVelocity * safeDt).clamp(-_maxYaw, _maxYaw);
    pitch = (pitch + pitchVelocity * safeDt).clamp(-_maxPitch, _maxPitch);

    if (yaw.abs() < 0.0005 && yawVelocity.abs() < 0.0005) {
      yaw = 0.0;
      yawVelocity = 0.0;
    }
    if (pitch.abs() < 0.0005 && pitchVelocity.abs() < 0.0005) {
      pitch = 0.0;
      pitchVelocity = 0.0;
    }
  }
}

/// Real photon pulse wave emitted whenever a genuine streaming token arrives.
class AriaPhotonPulse {
  double ageSeconds;
  final double angle;
  final double tilt;

  AriaPhotonPulse({
    required this.angle,
    required this.tilt,
    this.ageSeconds = 0.0,
  });

  static const double lifetimeSeconds = 0.85;

  double get progress => (ageSeconds / lifetimeSeconds).clamp(0.0, 1.0);
  bool get isExpired => ageSeconds >= lifetimeSeconds;
}

/// Shared 3D-projected gyroscopic orbital ring, source-discovery scan arc,
/// acoustic harmonic ring, and real token photon pulse renderer.
///
/// Drawn in two depth passes (`renderFrontHalf: false` behind the core sphere,
/// `renderFrontHalf: true` in front of the core sphere) for convincing 3D occlusion.
class AriaCoreOrbitalOverlayPainter extends CustomPainter {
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
  final bool renderFrontHalf;
  final bool isStatic;

  const AriaCoreOrbitalOverlayPainter({
    required this.time,
    required this.yaw,
    required this.pitch,
    required this.palette,
    required this.profile,
    required this.sizePreset,
    required this.amplitude,
    required this.tokenPulseEnergy,
    required this.loadProgress,
    required this.photonPulses,
    required this.renderFrontHalf,
    this.isStatic = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final minDim = math.min(size.width, size.height);
    final baseRadius = minDim * 0.34;
    final strokeBase = sizePreset.ringStrokeWidth * (minDim / sizePreset.diameter).clamp(0.65, 1.35);

    final activePrimary =
        Color.lerp(palette.primary, palette.error, profile.errorMix * 0.82)!;
    final activeSecondary =
        Color.lerp(palette.secondary, palette.error, profile.errorMix * 0.55)!;
    final activeGlow =
        Color.lerp(palette.glow, palette.error, profile.errorMix * 0.72)!;

    // 1. Multi-axis 3D gyroscopic orbital rings
    final ringCount = sizePreset.orbitalRingCount;
    for (var rIdx = 0; rIdx < ringCount; rIdx++) {
      final isPrimaryRing = rIdx == 0;
      final isOuterRing = rIdx == 2;
      final ringRadius =
          baseRadius *
          (1.16 + rIdx * 0.14) *
          profile.ringSpread *
          (1.0 + amplitude * 0.08 * (rIdx + 1) * 0.5);

      final ringYaw =
          yaw +
          (isStatic ? 0.35 : time * profile.orbitSpeed * (rIdx.isEven ? 1.0 : -0.82)) +
          rIdx * 1.05;
      final ringPitch =
          pitch +
          0.48 +
          rIdx * 0.58 +
          (isStatic ? 0.0 : math.sin(time * 0.65 + rIdx * 1.7) * 0.16);
      final ringRoll =
          rIdx * 0.72 + (isStatic ? 0.0 : time * profile.orbitSpeed * 0.35 * (rIdx == 1 ? -1.0 : 1.0));

      final ringColor = isPrimaryRing
          ? activePrimary
          : (isOuterRing ? activeGlow : activeSecondary);

      final baseAlpha = palette.isLightTheme
          ? (isPrimaryRing ? 0.52 : 0.34)
          : (isPrimaryRing ? 0.68 : 0.42);

      _drawProjectedRing(
        canvas: canvas,
        center: center,
        ringRadius: ringRadius,
        ringYaw: ringYaw,
        ringPitch: ringPitch,
        ringRoll: ringRoll,
        color: ringColor,
        glowColor: activeGlow,
        strokeWidth: strokeBase * (isPrimaryRing ? 1.15 : 0.85),
        alpha: (baseAlpha + profile.glowBoost * 0.22 + tokenPulseEnergy * 0.2).clamp(0.0, 0.95),
        segments: sizePreset == AriaCoreSizePreset.compactChat ? 36 : 56,
        nodeAngle: (isStatic ? 0.8 : time * (1.2 + profile.orbitSpeed * 1.5)) + rIdx * 2.1,
      );
    }

    if (!renderFrontHalf) return;

    // 2. Real microphone amplitude acoustic ripples (only when listening)
    if (profile.listeningGain > 0.05 && amplitude > 0.01) {
      final rippleRadius = baseRadius * (1.06 + amplitude * 0.38);
      final ripplePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeBase * 1.4
        ..color = activeSecondary.withValues(
          alpha: (0.28 + amplitude * 0.52) * profile.listeningGain,
        );
      canvas.drawCircle(center, rippleRadius, ripplePaint);
    }

    // 3. Source-discovery sweeping radar scan arcs (only during `searching`)
    if (profile.searchScan > 0.05) {
      _drawSearchScanArcs(
        canvas: canvas,
        center: center,
        radius: baseRadius * 1.34,
        color: activeSecondary,
        accent: activePrimary,
        strokeWidth: strokeBase * 1.5,
        intensity: profile.searchScan,
      );
    }

    // 4. Model loading deterministic or indeterminate progress arc
    if (loadProgress != null && loadProgress! > 0.0) {
      final arcRect = Rect.fromCircle(center: center, radius: baseRadius * 1.24);
      final bgArc = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeBase * 1.4
        ..color = activePrimary.withValues(alpha: 0.18);
      canvas.drawArc(arcRect, 0, math.pi * 2, false, bgArc);

      final fgArc = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = strokeBase * 2.0
        ..color = activeGlow.withValues(alpha: 0.9);
      canvas.drawArc(
        arcRect,
        -math.pi * 0.5,
        math.pi * 2 * loadProgress!.clamp(0.0, 1.0),
        false,
        fgArc,
      );
    }

    // 5. Real token-arrival photon pulse waves (spawned strictly on real tokenPulseCount increments)
    for (final pulse in photonPulses) {
      final p = pulse.progress;
      final fade = (1.0 - p) * (1.0 - p);
      if (fade <= 0.01) continue;

      final waveRadius = baseRadius * (0.94 + p * 0.58);
      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeBase * (1.8 * (1.0 - p * 0.5))
        ..color = activeGlow.withValues(alpha: fade * 0.65);
      canvas.drawCircle(center, waveRadius, ringPaint);

      // Travelling luminous photon spark along the wave perimeter
      final sparkX = center.dx + math.cos(pulse.angle + p * 1.1) * waveRadius;
      final sparkY = center.dy + math.sin(pulse.angle + p * 1.1) * waveRadius * 0.72;
      final sparkPaint = Paint()
        ..color = activeGlow.withValues(alpha: fade * 0.92)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0);
      canvas.drawCircle(
        Offset(sparkX, sparkY),
        strokeBase * (2.2 * (1.0 - p * 0.4)),
        sparkPaint,
      );
    }
  }

  void _drawProjectedRing({
    required Canvas canvas,
    required Offset center,
    required double ringRadius,
    required double ringYaw,
    required double ringPitch,
    required double ringRoll,
    required Color color,
    required Color glowColor,
    required double strokeWidth,
    required double alpha,
    required int segments,
    required double nodeAngle,
  }) {
    final path = Path();
    var penDown = false;
    const cameraZ = 3.2;

    for (var i = 0; i <= segments; i++) {
      final theta = (i / segments) * math.pi * 2.0;
      final local = AriaVec3(math.cos(theta), 0.0, math.sin(theta));
      final rotated = local.rotateEuler(ringYaw, ringPitch, ringRoll);

      final isFront = rotated.z >= 0.0;
      if (isFront != renderFrontHalf) {
        penDown = false;
        continue;
      }

      final persp = cameraZ / (cameraZ - rotated.z * 0.78);
      final pt = Offset(
        center.dx + rotated.x * ringRadius * persp,
        center.dy + rotated.y * ringRadius * persp,
      );

      if (!penDown) {
        path.moveTo(pt.dx, pt.dy);
        penDown = true;
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }

    final depthAlpha = renderFrontHalf ? alpha : alpha * 0.42;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = renderFrontHalf ? strokeWidth : strokeWidth * 0.8
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: depthAlpha.clamp(0.0, 1.0));

    canvas.drawPath(path, paint);

    // Subtle luminous orbital node riding the gyroscopic ring
    final nodeLocal = AriaVec3(math.cos(nodeAngle), 0.0, math.sin(nodeAngle));
    final nodeRot = nodeLocal.rotateEuler(ringYaw, ringPitch, ringRoll);
    if ((nodeRot.z >= 0.0) == renderFrontHalf) {
      final persp = cameraZ / (cameraZ - nodeRot.z * 0.78);
      final nodePos = Offset(
        center.dx + nodeRot.x * ringRadius * persp,
        center.dy + nodeRot.y * ringRadius * persp,
      );
      final nodeRadius = strokeWidth * (renderFrontHalf ? 2.1 : 1.4);
      final nodePaint = Paint()
        ..color = glowColor.withValues(
          alpha: (renderFrontHalf ? 0.92 : 0.42) * alpha.clamp(0.4, 1.0),
        );
      canvas.drawCircle(nodePos, nodeRadius, nodePaint);
    }
  }

  void _drawSearchScanArcs({
    required Canvas canvas,
    required Offset center,
    required double radius,
    required Color color,
    required Color accent,
    required double strokeWidth,
    required double intensity,
  }) {
    final sweepOffset = isStatic ? 0.4 : time * 2.1;
    final rect1 = Rect.fromCircle(center: center, radius: radius);
    final rect2 = Rect.fromCircle(center: center, radius: radius * 1.12);

    final p1 = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth
      ..color = color.withValues(alpha: (0.78 * intensity).clamp(0.0, 1.0));

    final p2 = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth * 0.75
      ..color = accent.withValues(alpha: (0.52 * intensity).clamp(0.0, 1.0));

    canvas.drawArc(rect1, sweepOffset, math.pi * 0.42, false, p1);
    canvas.drawArc(rect1, sweepOffset + math.pi, math.pi * 0.34, false, p1);
    canvas.drawArc(rect2, -sweepOffset * 0.8 + 0.6, math.pi * 0.28, false, p2);
    canvas.drawArc(
      rect2,
      -sweepOffset * 0.8 + math.pi + 0.6,
      math.pi * 0.24,
      false,
      p2,
    );
  }

  @override
  bool shouldRepaint(covariant AriaCoreOrbitalOverlayPainter oldDelegate) {
    return oldDelegate.time != time ||
        oldDelegate.yaw != yaw ||
        oldDelegate.pitch != pitch ||
        oldDelegate.palette != palette ||
        oldDelegate.amplitude != amplitude ||
        oldDelegate.tokenPulseEnergy != tokenPulseEnergy ||
        oldDelegate.loadProgress != loadProgress ||
        oldDelegate.renderFrontHalf != renderFrontHalf ||
        oldDelegate.isStatic != isStatic ||
        oldDelegate.photonPulses.length != photonPulses.length ||
        oldDelegate.profile.deform != profile.deform ||
        oldDelegate.profile.searchScan != profile.searchScan ||
        oldDelegate.profile.errorMix != profile.errorMix;
  }
}
