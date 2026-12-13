#pragma once
#include <Arduino.h>
#include <math.h>
#include "../character/CharacterState.h"

namespace aria {

inline float clampf(float v, float lo = 0.0f, float hi = 1.0f) {
  if (!isfinite(v)) return lo;
  return v < lo ? lo : (v > hi ? hi : v);
}

inline float mixf(float a, float b, float k) {
  return a + (b - a) * k;
}

inline float smoothstep01(float v) {
  v = clampf(v);
  return v * v * (3.0f - 2.0f * v);
}

inline float dampCurve(float v) {
  v = clampf(v);
  constexpr float kNorm = 0.99270492f; // 1 - 8*exp(-7)
  return (1.0f - (1.0f + 7.0f * v) * expf(-7.0f * v)) / kNorm;
}

inline float springCurve(float v) {
  v = clampf(v);
  if (v >= 1.0f) return 1.0f;
  return 1.0f - expf(-6.0f * v) * (cosf(8.0f * v) + 0.75f * sinf(8.0f * v));
}

inline Pose blendPose(const Pose& a, const Pose& b, float k) {
  Pose out;
  out.l = mixf(a.l, b.l, k);
  out.r = mixf(a.r, b.r, k);
  out.width = mixf(a.width, b.width, k);
  out.angle = mixf(a.angle, b.angle, k);
  out.arch = mixf(a.arch, b.arch, k);
  out.iris = mixf(a.iris, b.iris, k);
  out.dx = mixf(a.dx, b.dx, k);
  out.dy = mixf(a.dy, b.dy, k);
  out.lift = mixf(a.lift, b.lift, k);
  out.roll = mixf(a.roll, b.roll, k);
  out.spread = mixf(a.spread, b.spread, k);
  out.mouth = mixf(a.mouth, b.mouth, k);
  out.smile = mixf(a.smile, b.smile, k);
  out.energy = mixf(a.energy, b.energy, k);
  out.softness = mixf(a.softness, b.softness, k);
  return out;
}

inline void addScaledPose(Pose& dst, const Pose& layer, float amt) {
  dst.l += layer.l * amt;
  dst.r += layer.r * amt;
  dst.width += layer.width * amt;
  dst.angle += layer.angle * amt;
  dst.arch += layer.arch * amt;
  dst.iris += layer.iris * amt;
  dst.dx += layer.dx * amt;
  dst.dy += layer.dy * amt;
  dst.lift += layer.lift * amt;
  dst.roll += layer.roll * amt;
  dst.spread += layer.spread * amt;
  dst.mouth += layer.mouth * amt;
  dst.smile += layer.smile * amt;
  dst.energy += layer.energy * amt;
  dst.softness += layer.softness * amt;
}

// Deterministic integer hash from choreography.ts
inline float deterministicNoise(uint32_t seed, int32_t n) {
  uint32_t x = seed ^ (static_cast<uint32_t>(n + 1) * 0x9e3779b1u);
  x = (x ^ (x >> 16)) * 0x21f0aaadu;
  x = (x ^ (x >> 15)) * 0x735a2d97u;
  x = x ^ (x >> 15);
  return static_cast<float>(x) / 4294967296.0f;
}

} // namespace aria
