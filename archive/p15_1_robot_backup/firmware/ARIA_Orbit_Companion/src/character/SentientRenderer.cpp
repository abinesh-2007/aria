#include "SentientRenderer.h"
#include "../animation/EasingAndMath.h"
#include "../config/BoardConfig.h"
#include <math.h>

namespace aria {

#if defined(ARIA_HW_PROFILE_GC9A01)

static void drawThickPolyline(LGFX_Sprite& g, const float* xs, const float* ys, int count,
                              int16_t yOff, float width, uint16_t col) {
  if (count < 2) return;
  float r = width * 0.5f;
  int16_t ri = static_cast<int16_t>(r);
  for (int i = 0; i < count - 1; ++i) {
    int16_t x0 = static_cast<int16_t>(roundf(xs[i]));
    int16_t y0 = static_cast<int16_t>(roundf(ys[i])) + yOff;
    int16_t x1 = static_cast<int16_t>(roundf(xs[i + 1]));
    int16_t y1 = static_cast<int16_t>(roundf(ys[i + 1])) + yOff;
    g.drawLine(x0, y0, x1, y1, col);
    if (width >= 1.8f) {
      g.drawLine(x0 + 1, y0, x1 + 1, y1, col);
      g.drawLine(x0, y0 + 1, x1, y1 + 1, col);
    }
    if (ri >= 2) {
      g.fillCircle(x0, y0, ri, col);
    }
  }
  if (ri >= 2) {
    g.fillCircle(static_cast<int16_t>(roundf(xs[count - 1])),
                 static_cast<int16_t>(roundf(ys[count - 1])) + yOff, ri, col);
  }
}

static void drawHeartShape(LGFX_Sprite& g, float cx, float cy, float r, float hScale,
                           int16_t yOff, uint16_t col) {
  int16_t lobeR = max(static_cast<int16_t>(2), static_cast<int16_t>(roundf(r * 0.48f)));
  int16_t lx = static_cast<int16_t>(roundf(cx - r * 0.42f));
  int16_t rx = static_cast<int16_t>(roundf(cx + r * 0.42f));
  int16_t ly = static_cast<int16_t>(roundf(cy - r * 0.25f * hScale)) + yOff;
  g.fillCircle(lx, ly, lobeR, col);
  g.fillCircle(rx, ly, lobeR, col);
  g.fillTriangle(
    static_cast<int16_t>(roundf(cx - r * 0.90f)), ly + lobeR / 4,
    static_cast<int16_t>(roundf(cx + r * 0.90f)), ly + lobeR / 4,
    static_cast<int16_t>(roundf(cx)), static_cast<int16_t>(roundf(cy + r * 0.92f * hScale)) + yOff,
    col
  );
}

static void drawStar4(LGFX_Sprite& g, float cx, float cy, float rx, float ry,
                      int16_t yOff, uint16_t col) {
  int16_t x = static_cast<int16_t>(roundf(cx));
  int16_t y = static_cast<int16_t>(roundf(cy)) + yOff;
  int16_t rxi = max(static_cast<int16_t>(1), static_cast<int16_t>(roundf(rx)));
  int16_t ryi = max(static_cast<int16_t>(1), static_cast<int16_t>(roundf(ry)));
  int16_t ix = max(static_cast<int16_t>(1), static_cast<int16_t>(roundf(rx * 0.25f)));
  int16_t iy = max(static_cast<int16_t>(1), static_cast<int16_t>(roundf(ry * 0.25f)));
  g.fillTriangle(x, y - ryi, x - ix, y, x + ix, y, col);
  g.fillTriangle(x, y + ryi, x - ix, y, x + ix, y, col);
  g.fillTriangle(x - rxi, y, x, y - iy, x, y + iy, col);
  g.fillTriangle(x + rxi, y, x, y - iy, x, y + iy, col);
}

void SentientRenderer::drawSeedInStripe(LGFX_Sprite& g, int16_t yOff,
                                      const Performance& perf, const ThemePalette& theme, float timeSec) {
  if (perf.seed <= 0.01f && perf.face > 0.85f) return;
  float alpha = perf.seed * (1.0f - smoothstep01(perf.face * 1.4f));
  if (alpha < 0.02f) return;
  float sep = 43.0f * perf.separation;
  float pulse = 1.0f + 0.14f * sinf(timeSec * 4.5f);
  float rOuter = (6.0f + 8.0f * perf.seed) * pulse;
  uint16_t col = mix565(theme.background, theme.primary, alpha);
  uint16_t hi = mix565(theme.background, theme.highlight, alpha);
  if (perf.separation < 0.05f) {
    g.fillCircle(120, 119 + yOff, static_cast<int16_t>(rOuter), col);
    g.fillCircle(120, 119 + yOff, static_cast<int16_t>(rOuter * 0.45f), hi);
  } else {
    g.fillCircle(static_cast<int16_t>(120.0f - sep), 119 + yOff, static_cast<int16_t>(rOuter * 0.7f), col);
    g.fillCircle(static_cast<int16_t>(120.0f + sep), 119 + yOff, static_cast<int16_t>(rOuter * 0.7f), col);
  }
}

void SentientRenderer::drawEyeInStripe(LGFX_Sprite& g, int16_t yOff,
                                     const CompanionRuntimeState& state,
                                     const Performance& perf,
                                     const ThemePalette& theme,
                                     float timeSec, int8_t side) {
  if (perf.face < 0.02f) return;
  const Pose& p = perf.pose;
  const ConceptId cid = state.conceptId;
  const float scale = max(0.015f, perf.scale);
  const float beat = state.reducedMotion ? 0.2f : 1.0f;
  const float phase = timeSec * (cid == ConceptId::LIVING_ORBIT ? 1.85f : 1.14f) + side * 0.52f;
  const float wave = sinf(phase) * beat;
  const float eyeOpen = clampf(1.0f + (side == -1 ? p.l : p.r), 0.0f, 1.55f);

  float rxMul = 1.0f;
  if (cid == ConceptId::LIVING_ORBIT) rxMul = 1.11f;
  else if (cid == ConceptId::DREAM_SPIRIT) rxMul = 1.13f;

  float ryMul = 1.0f;
  if (cid == ConceptId::CELESTIAL_ORBIT) ryMul = 0.92f;
  else if (cid == ConceptId::QUANTUM_COMPANION) ryMul = 0.86f;
  else if (cid == ConceptId::PAPER_LANTERN) ryMul = 1.08f;

  const float rx = 28.0f * scale * (1.0f + clampf(p.width, -0.26f, 0.28f)) * rxMul;
  const float ry = 31.0f * scale * ryMul;
  const float compression = clampf(eyeOpen, 0.035f, 1.44f);
  const float cx = 120.0f + side * (43.0f + p.spread) * perf.separation;
  const float cy = 119.0f + p.lift + side * sinf(p.roll) * 34.0f;
  const float rot = clampf(p.roll - side * p.angle, -0.88f, 0.88f);
  const float ca = cosf(rot), sa = sinf(rot);

  auto mapPt = [&](float u, float v, float& ox, float& oy) {
    float xx = u * rx;
    float yy = (v * compression + (p.arch * 0.23f * (u * u - 0.58f))) * ry;
    ox = cx + xx * ca - yy * sa;
    oy = cy + xx * sa + yy * ca;
  };

  auto shapePt = [&](float u, float scaleR, float& ox, float& oy) {
    float xx = cosf(u) * scaleR;
    float yy = sinf(u) * scaleR;
    if (cid == ConceptId::LIVING_ORBIT) {
      float bulge = 1.0f + 0.085f * sinf(2.0f * u + phase * 0.8f) * beat + 0.07f * cosf(3.0f * u - side * 0.8f);
      xx *= bulge; yy *= bulge; xx += side * 0.18f * yy;
    } else if (cid == ConceptId::LIQUID_INTELLIGENCE) {
      float w = 1.0f + 0.09f * cosf(3.0f * u + phase * 0.7f) * beat + 0.10f * sinf(u + 0.7f);
      xx *= w; yy *= w; xx += side * 0.26f * yy; yy += 0.085f * sinf(2.0f * u + phase) * beat;
    } else if (cid == ConceptId::DREAM_SPIRIT) {
      float sv = sinf(u);
      yy = (sv >= 0 ? 1.0f : -1.0f) * powf(fabsf(sv), 1.7f) * 0.86f * scaleR - 0.18f * side * xx;
      xx *= 1.07f;
    }
    mapPt(xx, yy, ox, oy);
  };

  const uint16_t primary = theme.primary;
  const uint16_t secondary = theme.secondary;
  const uint16_t hi = theme.highlight;
  const uint16_t rim = mix565(primary, hi, 0.14f);
  const uint16_t core = mix565(primary, secondary, 0.07f);

  // Closed lid bow curve
  if (eyeOpen < 0.20f) {
    float xs[17], ys[17];
    float bow = (fabsf(p.arch) < 0.001f) ? -0.13f : (p.arch * 0.27f);
    for (int k = 0; k <= 16; ++k) {
      float u = -0.94f + k * 1.88f / 16.0f;
      float xx = rx * u;
      float yy = ry * bow * (u * u - 1.0f);
      xs[k] = cx + xx * ca - yy * sa;
      ys[k] = cy + xx * sa + yy * ca;
    }
    float fade = 1.0f - smoothstep01((eyeOpen - 0.03f) / 0.18f);
    drawThickPolyline(g, xs, ys, 17, yOff, 5.2f * scale, mix565(theme.background, primary, fade * perf.face));
    if (eyeOpen < 0.055f) return;
  }

  float ringFade = (eyeOpen < 0.20f) ? smoothstep01((eyeOpen - 0.035f) / 0.165f) : 1.0f;
  ringFade *= perf.face;
  auto dimCol = [&](uint16_t c, float op = 1.0f) {
    return mix565(theme.background, c, clampf(op * ringFade));
  };

  auto drawRing = [&](float fromA, float toA, uint16_t col, float width, float op = 1.0f, float rScale = 1.0f) {
    constexpr int kSteps = 22;
    float xs[kSteps + 1], ys[kSteps + 1];
    for (int i = 0; i <= kSteps; ++i) {
      float u = mixf(fromA, toA, static_cast<float>(i) / kSteps);
      shapePt(u, rScale, xs[i], ys[i]);
    }
    drawThickPolyline(g, xs, ys, kSteps + 1, yOff, max(0.8f, width * scale), dimCol(col, op));
  };

  if (cid == ConceptId::PAPER_LANTERN) {
    float xs[4], ys[4];
    float sway = wave * 0.07f, tip = 1.08f + sway;
    const float top[4][2] = {{-1.0f, 0.06f}, {-0.53f, -0.75f}, {0.0f, -tip}, {0.66f, -0.61f}};
    for (int i = 0; i < 4; ++i) mapPt(top[i][0], top[i][1], xs[i], ys[i]);
    g.fillTriangle(xs[0], ys[0] + yOff, xs[1], ys[1] + yOff, xs[2], ys[2] + yOff, dimCol(mix565(primary, secondary, 0.5f)));
    g.fillTriangle(xs[1], ys[1] + yOff, xs[2], ys[2] + yOff, xs[3], ys[3] + yOff, dimCol(rim));
    const float bot[4][2] = {{-1.0f, 0.06f}, {0.0f, 1.03f}, {0.98f, 0.19f}, {0.59f, 0.69f}};
    for (int i = 0; i < 4; ++i) mapPt(bot[i][0], bot[i][1], xs[i], ys[i]);
    g.fillTriangle(xs[0], ys[0] + yOff, xs[1], ys[1] + yOff, xs[2], ys[2] + yOff, dimCol(secondary));
    g.fillTriangle(xs[1], ys[1] + yOff, xs[2], ys[2] + yOff, xs[3], ys[3] + yOff, dimCol(mix565(secondary, primary, 0.4f)));
  } else if (cid == ConceptId::QUANTUM_COMPANION) {
    float shift = wave * 0.026f;
    const float s1[4][2] = {{-0.95f, 0.3f}, {-0.95f, -0.42f + shift}, {-0.49f, -0.95f}, {0.43f, -0.95f}};
    const float s2[5][2] = {{0.65f, -0.75f}, {0.98f, -0.4f}, {0.98f, 0.39f}, {0.48f, 0.95f}, {-0.38f, 0.95f}};
    float xs[5], ys[5];
    for (int i = 0; i < 4; ++i) mapPt(s1[i][0], s1[i][1], xs[i], ys[i]);
    drawThickPolyline(g, xs, ys, 4, yOff, 6.0f * scale, dimCol(rim));
    for (int i = 0; i < 5; ++i) mapPt(s2[i][0], s2[i][1], xs[i], ys[i]);
    drawThickPolyline(g, xs, ys, 5, yOff, 5.8f * scale, dimCol(primary));
  } else if (cid == ConceptId::CELESTIAL_ORBIT) {
    float oxs[25], oys[25];
    for (int k = 0; k <= 24; ++k) {
      float u = 0.17f + static_cast<float>(k) / 24.0f * kTau;
      mapPt(1.22f * cosf(u), 0.48f * sinf(u) - side * 0.45f * cosf(u), oxs[k], oys[k]);
    }
    drawThickPolyline(g, oxs, oys, 25, yOff, 1.9f * scale, dimCol(secondary, 0.83f));
    drawRing(0.89f, 5.92f, rim, 5.25f);
    drawRing(0.06f, 0.51f, secondary, 4.6f);
    drawRing(3.88f, 4.94f, hi, 1.8f, 0.9f, 1.055f);
    float oa = side * phase * 0.57f, sx, sy;
    mapPt(1.22f * cosf(oa), 0.48f * sinf(oa) - side * 0.45f * cosf(oa), sx, sy);
    g.fillCircle(static_cast<int16_t>(sx), static_cast<int16_t>(sy) + yOff, max(2, static_cast<int>(3.1f * scale)), dimCol(hi));
  } else if (cid == ConceptId::KINETIC_HALO) {
    float rotA = (0.08f * sinf(phase * 0.7f) + p.dx * 0.011f) * beat;
    drawRing(0.6f + rotA, 3.35f + rotA, rim, 6.5f);
    drawRing(3.8f + rotA, 5.98f + rotA, primary, 5.3f);
    drawRing(0.26f, 2.86f, secondary, 2.2f, 0.92f, 0.74f);
    drawRing(4.39f, 5.21f, hi, 2.6f);
  } else if (cid == ConceptId::DREAM_SPIRIT) {
    drawRing(2.92f, 6.63f, rim, 5.8f);
    drawRing(0.57f, 2.60f, secondary, 4.2f);
    drawRing(3.87f, 4.97f, hi, 2.0f, 0.8f, 0.96f);
  } else {
    // Pure Orbit (Primary approved optical stack) + shared fallback for Living/Liquid
    drawRing(0.82f, 5.83f, secondary, 8.0f, 0.19f, 1.055f);
    drawRing(0.84f, 5.80f, primary, 6.6f, 1.0f, 1.0f);
    drawRing(3.65f, 5.10f, rim, 6.7f, 1.0f, 1.0f);
    drawRing(3.74f, 4.93f, hi, 2.15f, 0.94f, 1.035f);
    drawRing(0.055f, 0.49f, secondary, 5.9f, 1.0f, 1.0f);
    drawRing(0.09f, 0.35f, primary, 2.4f, 0.92f, 1.045f);
  }

  // Independent Pupil / Iris + Catchlight
  const float irisLevel = smoothstep01((eyeOpen - 0.06f) / 0.32f);
  if (irisLevel > 0.001f) {
    const float lag = sinf(timeSec * 1.61f + side * 0.7f) * 0.48f * beat;
    const float gx = clampf(p.dx + lag, -9.0f, 9.0f) * scale;
    const float gy = clampf(p.dy + 0.48f * sinf(timeSec * 1.2f + side * 0.5f) * beat, -8.0f, 8.0f) * scale;
    float ix, iy;
    mapPt(gx / (rx > 0.1f ? rx : 1.0f), gy / (ry > 0.1f ? ry : 1.0f), ix, iy);
    const float irisSize = clampf(1.0f + p.iris, 0.5f, 1.5f) * scale;
    const float irx = clampf(10.3f * irisSize, 1.0f, rx * 0.62f);
    const float iry = clampf(13.5f * irisSize, 1.0f, ry * 0.68f) * min(1.12f, compression);

    if (p.softness > 0.36f) {
      float strength = smoothstep01((p.softness - 0.36f) / 0.43f);
      drawHeartShape(g, ix, iy, irx * 1.28f, iry / (irx > 0.1f ? irx : 1.0f),
                     yOff, dimCol(core, strength * irisLevel));
    } else if (cid == ConceptId::DREAM_SPIRIT) {
      drawStar4(g, ix, iy, irx * 1.23f, iry * 1.1f, yOff, dimCol(primary, irisLevel));
      g.fillEllipse(static_cast<int16_t>(ix), static_cast<int16_t>(iy) + yOff,
                    max(1, static_cast<int>(irx * 0.52f)), max(1, static_cast<int>(iry * 0.48f)),
                    dimCol(core, irisLevel));
    } else {
      g.fillEllipse(static_cast<int16_t>(ix), static_cast<int16_t>(iy) + yOff,
                    max(1, static_cast<int>(irx)), max(1, static_cast<int>(iry)),
                    dimCol(secondary, irisLevel));
      g.fillEllipse(static_cast<int16_t>(ix - irx * 0.07f), static_cast<int16_t>(iy - iry * 0.09f) + yOff,
                    max(1, static_cast<int>(irx * 0.92f)), max(1, static_cast<int>(iry * 0.86f)),
                    dimCol(core, irisLevel));
    }
    if (cid != ConceptId::DREAM_SPIRIT && cid != ConceptId::PAPER_LANTERN) {
      g.fillEllipse(static_cast<int16_t>(ix - irx * 0.26f), static_cast<int16_t>(iy - iry * 0.37f) + yOff,
                    max(1, static_cast<int>(irx * 0.27f)), max(1, static_cast<int>(iry * 0.20f)),
                    dimCol(hi, irisLevel * 0.98f));
    }
  }
}

void SentientRenderer::drawMouthInStripe(LGFX_Sprite& g, int16_t yOff,
                                       const Performance& perf, const ThemePalette& theme) {
  const Pose& p = perf.pose;
  float amount = clampf(p.mouth);
  if (amount < 0.055f || perf.mouthShape == MouthShape::CLOSED) return;
  float mx = 120.0f + p.dx * 0.17f;
  float my = 155.0f + p.lift * 0.54f;
  bool wide = (perf.mouthShape == MouthShape::WIDE);
  bool round = (perf.mouthShape == MouthShape::ROUND);
  bool narrow = (perf.mouthShape == MouthShape::NARROW);
  float w = 3.0f + amount * (wide ? 13.0f : (round ? 5.0f : (narrow ? 7.0f : 7.4f)));
  float h = 2.0f + amount * (wide ? 3.0f : (narrow ? 2.5f : (round ? 8.0f : 7.4f)));
  float alpha = smoothstep01((amount - 0.055f) / 0.19f);
  uint16_t col = mix565(theme.background, theme.primary, alpha * 0.91f);
  if (p.smile > 0.4f || wide) {
    float xs[5] = {mx - w, mx - w * 0.5f, mx, mx + w * 0.5f, mx + w};
    float ys[5] = {my - h * 0.28f, my + h * 0.65f, my + h, my + h * 0.65f, my - h * 0.28f};
    drawThickPolyline(g, xs, ys, 5, yOff, 3.0f, col);
  } else {
    g.fillEllipse(static_cast<int16_t>(mx), static_cast<int16_t>(my) + yOff,
                  max(2, static_cast<int>(w)), max(2, static_cast<int>(h)), col);
    g.fillEllipse(static_cast<int16_t>(mx), static_cast<int16_t>(my - 0.4f) + yOff,
                  max(1, static_cast<int>(w * 0.55f)), max(1, static_cast<int>(h * 0.55f)),
                  mix565(theme.background, theme.secondary, 0.14f));
  }
}

void SentientRenderer::drawHaloInStripe(LGFX_Sprite& g, int16_t yOff,
                                      float timeSec, const CompanionRuntimeState& state,
                                      const Performance& perf, const ThemePalette& theme) {
  float amp = max(perf.halo, state.haloIntensity * (perf.primaryEffect == EffectType::SIGNAL || perf.primaryEffect == EffectType::SCAN ? perf.primaryAmount : 0.0f));
  if (state.phoneCharging && amp < 0.35f) amp = 0.35f;
  if (amp < 0.02f) return;

  bool kinetic = (state.conceptId == ConceptId::KINETIC_HALO);
  float spin = timeSec * (kinetic ? 0.24f : 0.79f);
  int pieces = kinetic ? 3 : 2;
  for (int i = 0; i < pieces; ++i) {
    float theta0 = spin + static_cast<float>(i) * kTau / pieces - 2.2f;
    float span = kinetic ? 1.31f : 0.72f;
    float xs[13], ys[13];
    for (int k = 0; k <= 12; ++k) {
      float a = theta0 + span * static_cast<float>(k) / 12.0f;
      xs[k] = 120.0f + 108.0f * cosf(a);
      ys[k] = 120.0f + 108.0f * sinf(a);
    }
    uint16_t arcCol = mix565(theme.background, (i == 1 ? theme.secondary : theme.primary), amp * (i == 1 ? 0.66f : 0.86f));
    drawThickPolyline(g, xs, ys, 13, yOff, kinetic ? 2.6f : 2.1f, arcCol);
    g.fillCircle(static_cast<int16_t>(xs[0]), static_cast<int16_t>(ys[0]) + yOff, 3, mix565(theme.background, theme.highlight, amp));
  }
}

void SentientRenderer::drawAccentsInStripe(LGFX_Sprite& g, int16_t yOff,
                                         EffectType kind, float amount,
                                         float timeSec, const CompanionRuntimeState& state,
                                         const Performance& perf, const ThemePalette& theme) {
  float a = clampf(amount);
  if (a < 0.025f || kind == EffectType::NONE) return;
  float t = timeSec * (state.reducedMotion ? 0.2f : 1.0f);

  if (kind == EffectType::BLUSH || kind == EffectType::HEART) {
    for (int8_t side : {-1, 1}) {
      float cx = 120.0f + side * 52.0f;
      float cy = 147.0f + perf.pose.lift * 0.7f + side * perf.pose.roll * 24.0f;
      for (int j = 0; j < 3; ++j) {
        float x = cx + (j - 1) * 5.0f;
        uint16_t col = mix565(theme.background, theme.particle3, a * (j == 1 ? 0.78f : 0.56f));
        g.drawLine(static_cast<int16_t>(x - 1), static_cast<int16_t>(cy + 2) + yOff,
                   static_cast<int16_t>(x + 1), static_cast<int16_t>(cy - 2) + yOff, col);
      }
    }
    if (kind == EffectType::BLUSH) return;
  }

  if (kind == EffectType::TEAR || kind == EffectType::SWEAT) {
    int count = (kind == EffectType::SWEAT) ? 1 : 2;
    for (int j = 0; j < count; ++j) {
      float u = fmodf(t / (kind == EffectType::TEAR ? 2.55f : 3.7f) + j * 0.52f, 1.0f);
      float down = smoothstep01((u - 0.22f) / 0.78f);
      float fade = smoothstep01(u / 0.16f) * (1.0f - smoothstep01((u - 0.72f) / 0.28f));
      float x = (kind == EffectType::SWEAT ? 183.0f : (j == 0 ? 61.0f : 179.0f)) + sinf(u * 3.0f) * 1.1f;
      float y = (kind == EffectType::SWEAT ? 88.0f : 140.0f) + down * (kind == EffectType::SWEAT ? 17.0f : 39.0f);
      float sz = (2.6f + u * 1.9f) * (kind == EffectType::SWEAT ? 0.88f : 1.0f);
      uint16_t col = mix565(theme.background, theme.primary, a * fade);
      g.fillCircle(static_cast<int16_t>(x), static_cast<int16_t>(y) + yOff, max(2, static_cast<int>(sz)), col);
      g.fillTriangle(static_cast<int16_t>(x - sz), static_cast<int16_t>(y) + yOff,
                     static_cast<int16_t>(x + sz), static_cast<int16_t>(y) + yOff,
                     static_cast<int16_t>(x), static_cast<int16_t>(y - sz * 1.7f) + yOff, col);
    }
    return;
  }

  if (kind == EffectType::SHOCK) {
    uint16_t col = mix565(theme.background, theme.primary, a * 0.85f);
    for (int8_t side : {-1, 1}) {
      for (int j = 0; j < 2; ++j) {
        float x = 120.0f + side * (56.0f + j * 7.0f);
        float y = 89.0f + j * 9.0f;
        g.drawLine(static_cast<int16_t>(x), static_cast<int16_t>(y) + yOff,
                   static_cast<int16_t>(x + side * (4.0f + 3.0f * a)), static_cast<int16_t>(y - (5 - j * 3)) + yOff, col);
      }
    }
    return;
  }

  if (kind == EffectType::CANDLE) {
    uint16_t wax = mix565(theme.background, theme.secondary, a);
    uint16_t flame = mix565(theme.background, theme.warning, a);
    g.fillRoundRect(116, 163 + yOff, 8, 15, 2, wax);
    float drift = sinf(t * 2.6f) * 1.2f;
    g.fillTriangle(116, 161 + yOff, 124, 161 + yOff, static_cast<int16_t>(120 + drift), 150 + yOff, flame);
    return;
  }

  // Bounded 8-slot particle pool (BURST, SPARK, HEART, NOTE, DREAM, RIBBON, SWIRL)
  const int count = (kind == EffectType::BURST) ? 8 : 5;
  const uint16_t pals[3] = {theme.primary, theme.highlight, theme.particle3};
  for (int j = 0; j < count; ++j) {
    float h = deterministicNoise(2772u, j);
    float v = deterministicNoise(3673u, j);
    float u = fmodf(t / (2.7f + h * 1.9f) + deterministicNoise(3012u, j), 1.0f);
    float fade = smoothstep01(u / 0.19f) * (1.0f - smoothstep01((u - 0.67f) / 0.33f)) * a;
    uint16_t col = mix565(theme.background, pals[j % 3], fade);
    if (kind == EffectType::BURST) {
      float theta = (j + 0.5f) * kTau / count - 1.61f;
      float rad = 42.0f + u * 58.0f;
      float px = 120.0f + rad * cosf(theta), py = 117.0f + rad * sinf(theta) + u * u * 8.0f;
      g.fillCircle(static_cast<int16_t>(px), static_cast<int16_t>(py) + yOff, 2, col);
    } else if (kind == EffectType::SPARK) {
      float theta = h * kTau, r = 57.0f + v * 41.0f;
      drawStar4(g, 120.0f + cosf(theta) * r, 116.0f + sinf(theta) * r - u * 5.0f, 3.0f + v * 2.0f, 4.0f + v * 2.0f, yOff, col);
    } else if (kind == EffectType::HEART) {
      drawHeartShape(g, 58.0f + h * 121.0f + sinf(u * 3.0f + v * 4.0f) * 4.0f,
                     131.0f - u * (49.0f + v * 25.0f), 3.5f + v * 2.0f, 1.0f, yOff, col);
    } else if (kind == EffectType::DREAM) {
      float px = 62.0f + h * 116.0f, py = 103.0f - u * (37.0f + v * 15.0f);
      g.drawCircle(static_cast<int16_t>(px), static_cast<int16_t>(py) + yOff, 3, col);
    } else if (kind == EffectType::NOTE) {
      float px = 48.0f + h * 144.0f, py = 112.0f - u * 53.0f;
      g.fillCircle(static_cast<int16_t>(px), static_cast<int16_t>(py) + yOff, 3, col);
      g.drawLine(static_cast<int16_t>(px + 2), static_cast<int16_t>(py) + yOff,
                 static_cast<int16_t>(px + 2), static_cast<int16_t>(py - 8) + yOff, col);
    }
  }
}

#endif // ARIA_HW_PROFILE_GC9A01

void SentientRenderer::renderCharacter(DisplayDriver& drv,
                                       const CompanionRuntimeState& state,
                                       const Performance& perf,
                                       const ThemePalette& theme,
                                       uint32_t nowMs) {
#if defined(ARIA_HW_PROFILE_GC9A01)
  float timeSec = static_cast<float>(nowMs - state.expressionStartMs) * 0.001f * state.speedScale;
  ThemePalette shaded = theme;
  if (perf.dark > 0.01f) {
    float k = 1.0f - clampf(perf.dark) * 0.72f;
    shaded.primary = scale565(shaded.primary, k);
    shaded.secondary = scale565(shaded.secondary, k);
    shaded.highlight = scale565(shaded.highlight, k);
    shaded.background = scale565(shaded.background, k);
  }

  LGFX_Sprite& g = drv.canvas();
  for (int16_t y0 = 0; y0 < 240; y0 += kStripeRows) {
    if (!drv.beginStripe(y0, kStripeRows, shaded.background)) break;
    int16_t yOff = -y0;
    drawHaloInStripe(g, yOff, timeSec, state, perf, shaded);
    drawSeedInStripe(g, yOff, perf, shaded, timeSec);
    drawEyeInStripe(g, yOff, state, perf, shaded, timeSec, -1);
    drawEyeInStripe(g, yOff, state, perf, shaded, timeSec, +1);
    drawMouthInStripe(g, yOff, perf, shaded);
    drawAccentsInStripe(g, yOff, perf.primaryEffect, perf.primaryAmount, timeSec, state, perf, shaded);
    drawAccentsInStripe(g, yOff, perf.secondaryEffect, perf.secondaryAmount, timeSec, state, perf, shaded);

    // Compact bottom phone battery badge when BLE connected (matches phoneOverlay)
    if (state.bleConnected && state.phoneBatteryPct >= 0 && y0 >= 180 && y0 < 216) {
      uint16_t batCol = state.phoneBatteryPct <= 5 ? shaded.critical
                      : (state.phoneBatteryPct <= 15 ? shaded.warning : shaded.muted);
      g.setTextDatum(MC_DATUM);
      g.setTextColor(batCol, shaded.background);
      char buf[16];
      snprintf(buf, sizeof(buf), "%s %d%%", state.phoneCharging ? "CHG" : "BAT", state.phoneBatteryPct);
      g.drawString(buf, 120, 200 + yOff, 2);
    }

    drv.clipToCircleStripe(y0, kStripeRows, shaded.background);
    drv.endStripe(y0, kStripeRows);
  }
#else
  // Legacy SSD1306 128x64 compatibility fallback
  Adafruit_SSD1306& oled = drv.oled();
  oled.clearDisplay();
  float openL = clampf(1.0f + perf.pose.l, 0.08f, 1.3f);
  float openR = clampf(1.0f + perf.pose.r, 0.08f, 1.3f);
  int lx = static_cast<int>(40 + perf.pose.dx * 0.5f);
  int rx = static_cast<int>(88 + perf.pose.dx * 0.5f);
  int ly = static_cast<int>(30 + perf.pose.dy * 0.5f + perf.pose.lift * 0.4f);
  int ry = static_cast<int>(30 + perf.pose.dy * 0.5f + perf.pose.lift * 0.4f);
  oled.fillRoundRect(lx - 14, ly - static_cast<int>(14 * openL), 28, max(3, static_cast<int>(28 * openL)), 6, SSD1306_WHITE);
  oled.fillRoundRect(rx - 14, ry - static_cast<int>(14 * openR), 28, max(3, static_cast<int>(28 * openR)), 6, SSD1306_WHITE);
  if (perf.pose.mouth > 0.1f) {
    oled.fillRoundRect(56, 50, 16, max(2, static_cast<int>(8 * perf.pose.mouth)), 2, SSD1306_WHITE);
  }
  oled.display();
#endif
}

} // namespace aria
