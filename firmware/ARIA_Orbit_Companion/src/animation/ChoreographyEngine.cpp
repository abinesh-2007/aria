#include "ChoreographyEngine.h"
#include "EasingAndMath.h"
#include "../expressions/ExpressionCatalog.h"
#include "../sequences/CinematicSequences.h"
#include "../config/BoardConfig.h"

namespace aria {

static float blinkPulse(float t, float at, float span) {
  if (t < at || t > at + span) return 0.0f;
  float k = (t - at) / (span > 0.01f ? span : 0.01f);
  return k < 0.36f ? smoothstep01(k / 0.36f) : (1.0f - smoothstep01((k - 0.36f) / 0.64f));
}

float ChoreographyEngine::lifeBlink(uint32_t seed, float timeSec, int side) const {
  constexpr float kPeriod = 5.4f;
  float t = timeSec < 0.0f ? 0.0f : timeSec;
  int32_t slot = static_cast<int32_t>(floorf(t / kPeriod));
  float u = fmodf(t, kPeriod);
  float jitter = deterministicNoise(seed + 71u, slot);
  float delay = side == 1 ? (0.018f + 0.02f * deterministicNoise(seed + 199u, slot)) : 0.0f;
  float at = 0.8f + 2.9f * jitter + delay;
  float span = 0.18f + deterministicNoise(seed + 102u, slot) * 0.11f;
  bool wink = (deterministicNoise(seed + 516u, slot) < 0.09f) && (side == 1);
  float amount = wink ? 0.24f * blinkPulse(u, at, span) : blinkPulse(u, at, span);
  if (deterministicNoise(seed + 332u, slot) < 0.2f) {
    float second = blinkPulse(u, at + 0.34f, span * 0.91f);
    if (second > amount) amount = second;
  }
  return amount;
}

void ChoreographyEngine::applyIdle(const CompanionRuntimeState& s, float timeSec, float idleSec, uint32_t seed, Pose& p) const {
  int32_t slot = static_cast<int32_t>(floorf(idleSec / 7.5f));
  float local = idleSec - static_cast<float>(slot) * 7.5f;
  // Weighted selection: gaze(5), curiosity(1.25), playful(0.65), rest(3) -> total 9.9
  float uChoice = deterministicNoise(seed + 993u, slot) * 9.9f;
  uint8_t ev = (uChoice < 5.0f) ? 0 : (uChoice < 6.25f ? 1 : (uChoice < 6.90f ? 2 : 3));

  float start = 0.95f + deterministicNoise(seed + 903u, slot) * 2.3f;
  float u = local - start;
  float amount = u < 0.0f ? 0.0f : dampCurve(u / 0.55f) * (1.0f - smoothstep01((u - 1.5f) / 1.05f));
  if (amount > 0.001f) {
    float dir = deterministicNoise(seed + 210u, slot) * 2.0f - 1.0f;
    float dy = deterministicNoise(seed + 211u, slot) * 2.0f - 1.0f;
    if (ev == 0) { // gaze
      p.dx += dir * 3.8f * amount;
      p.dy += dy * 3.0f * amount;
    } else if (ev == 1) { // curiosity
      p.roll += dir * 0.10f * amount;
      p.l += 0.12f * amount;
      p.r -= 0.08f * amount;
      p.dx += dir * 3.0f * amount;
      p.iris += 0.11f * amount;
    } else if (ev == 2) { // playful
      p.l -= 0.51f * amount;
      p.roll -= 0.085f * amount;
      p.arch += 0.55f * amount;
      p.dx += 1.4f * amount;
    }
  }

  // Gradual sleepiness -> yawn -> nap -> wake after 55s idle when neutral
  if (idleSec > 55.0f && s.expressionIdx == 0 && s.activityIdx == 0) {
    float sleepT = fmodf(idleSec - 55.0f, 125.0f);
    float drowsy = smoothstep01(sleepT / 16.0f) * (1.0f - smoothstep01((sleepT - 32.0f) / 9.0f));
    p.l -= 0.52f * drowsy; p.r -= 0.49f * drowsy; p.dy += 2.0f * drowsy;
    float yawn = smoothstep01((sleepT - 16.0f) / 2.0f) * (1.0f - smoothstep01((sleepT - 19.0f) / 3.0f));
    p.mouth += 0.87f * yawn; p.l -= 0.27f * yawn; p.r -= 0.28f * yawn;
    float asleep = smoothstep01((sleepT - 28.0f) / 9.0f) * (1.0f - smoothstep01((sleepT - 92.0f) / 9.0f));
    p.l = mixf(p.l, -1.0f, asleep); p.r = mixf(p.r, -1.0f, asleep);
    p.arch = mixf(p.arch, -0.55f, asleep);
    float stretch = smoothstep01((sleepT - 99.0f) / 2.0f) * (1.0f - smoothstep01((sleepT - 102.0f) / 3.0f));
    p.lift -= 4.0f * stretch; p.l += 0.18f * stretch; p.r += 0.21f * stretch;
  }

  float breath = sinf(timeSec * 1.37f + deterministicNoise(seed, 100) * 3.0f) + 0.28f * sinf(timeSec * 2.15f);
  p.lift += breath * 0.65f;
  p.spread += breath * 0.27f;
}

Performance ChoreographyEngine::evaluateSingle(const CompanionRuntimeState& s,
                                               uint8_t exprIdx,
                                               float exprTimeSec,
                                               float seqTimeSec,
                                               float idleSec,
                                               uint32_t seed) const {
  Performance perf;
  const ExpressionDef& e = kExpressions[exprIdx < kExpressionCount ? exprIdx : 0];
  Pose raw = sampleExpressionPose(exprIdx, exprTimeSec);
  Pose zero{};
  Pose p = blendPose(zero, raw, clampf(s.expressionIntensity, 0.0f, 1.25f));
  if (s.reducedMotion) {
    Pose anchor = blendPose(zero, e.keys[0].pose, clampf(s.expressionIntensity, 0.0f, 1.25f));
    p = blendPose(anchor, p, 0.46f);
  }
  // Preserve full lid closure for blinking/sleeping/winking/sneezing/waking_up
  if (raw.l < -0.78f && raw.l < p.l) p.l = raw.l;
  if (raw.r < -0.78f && raw.r < p.r) p.r = raw.r;

  // Layered activity overlay (listening, thinking, searching, talking, sleeping)
  if (s.activityIdx > 0 && s.activityIdx < kExpressionCount && s.activityIdx != exprIdx) {
    float w = (strcmp(kExpressions[s.activityIdx].id, "sleeping") == 0) ? 1.0f
            : (strcmp(kExpressions[s.activityIdx].id, "thinking") == 0 ? 0.52f : 0.43f);
    Pose actPose = sampleExpressionPose(s.activityIdx, exprTimeSec);
    addScaledPose(p, actPose, w);
  }

  perf.primaryEffect = e.effect;
  perf.primaryAmount = p.energy;

  if (s.activityIdx > 0 && s.activityIdx < kExpressionCount && s.activityIdx != exprIdx) {
    const ExpressionDef& actDef = kExpressions[s.activityIdx];
    if (actDef.effect != EffectType::NONE) {
      perf.secondaryEffect = actDef.effect;
      perf.secondaryAmount = 0.30f + clampf(s.smoothAmplitude) * 0.45f;
    }
  }

  Pose beforeIdle = p;
  applyIdle(s, exprTimeSec, idleSec, seed, p);
  if (s.reducedMotion) {
    p = blendPose(beforeIdle, p, 0.3f);
  }

  // Talking mouth driven by actual amplitude (or fallback gentle cadence when talking expr active)
  bool isTalking = (strcmp(e.id, "talking") == 0) ||
                   (s.activityIdx < kExpressionCount && strcmp(kExpressions[s.activityIdx].id, "talking") == 0);
  if (s.smoothAmplitude > 0.03f) {
    p.mouth = max(p.mouth, clampf(s.smoothAmplitude * 1.15f));
    p.lift -= s.smoothAmplitude * 1.6f;
    p.iris += s.smoothAmplitude * 0.1f;
    perf.mouthShape = s.smoothAmplitude > 0.65f ? MouthShape::OPEN : MouthShape::WIDE;
  } else if (isTalking) {
    float fallback = 0.25f + 0.25f * sinf(exprTimeSec * 8.5f);
    p.mouth = max(p.mouth, fallback);
    perf.mouthShape = MouthShape::WIDE;
  } else if (p.mouth > 0.055f) {
    perf.mouthShape = (p.smile > 0.4f) ? MouthShape::WIDE : MouthShape::OPEN;
  }

  // Cinematic sequence blend
  if (s.sequenceIdx >= 0 && s.sequenceIdx < kSequenceCount) {
    SeqSample film = sampleSequence(s.sequenceIdx, seqTimeSec);
    if (film.active) {
      float w = clampf(film.weight);
      p = blendPose(p, film.pose, w);
      perf.face = clampf(film.face);
      perf.scale = film.scale;
      perf.separation = film.separation;
      perf.seed = clampf(film.seed);
      perf.halo = clampf(film.halo);
      perf.swirl = clampf(film.swirl);
      perf.dark = clampf(film.dark);
      perf.primaryAmount *= (1.0f - w);
      if (film.fxA != EffectType::NONE && film.amtA > 0.02f) {
        perf.secondaryEffect = film.fxA;
        perf.secondaryAmount = film.amtA;
      }
    }
  }

  float motion = s.reducedMotion ? 0.2f : 1.0f;
  float eyeMotion = motion * perf.face;
  p.lift *= s.reducedMotion ? 0.5f : 1.0f;
  p.roll *= s.reducedMotion ? 0.55f : 1.0f;
  p.dx += s.gazeX * 8.0f;
  p.dy += s.gazeY * 7.0f;

  // Natural blinking when not in a cinematic sequence or sleeping
  bool isSleeping = (strcmp(e.id, "sleeping") == 0) ||
                    (s.activityIdx < kExpressionCount && strcmp(kExpressions[s.activityIdx].id, "sleeping") == 0);
  if (s.sequenceIdx < 0 && strcmp(e.id, "blinking") != 0 && !isSleeping) {
    float kBlink = min(1.0f, eyeMotion + 0.3f);
    p.l = mixf(p.l, -1.0f, lifeBlink(seed, exprTimeSec, 0) * kBlink);
    p.r = mixf(p.r, -1.0f, lifeBlink(seed, exprTimeSec, 1) * kBlink);
  }

  perf.pose = p;
  return perf;
}

Performance ChoreographyEngine::evaluate(CompanionRuntimeState& s, uint32_t nowMs) const {
  // Smooth audio amplitude decay
  if (s.speechAmplitude >= 0 && (nowMs - s.speechAmplitudeMs <= kAmplitudeTimeoutMs)) {
    float target = clampf(static_cast<float>(s.speechAmplitude) / 100.0f);
    s.smoothAmplitude += (target - s.smoothAmplitude) * 0.45f;
  } else {
    s.smoothAmplitude *= 0.80f;
    if (s.smoothAmplitude < 0.01f) s.smoothAmplitude = 0.0f;
  }

  float exprTimeSec = (static_cast<float>(nowMs - s.expressionStartMs) * 0.001f) * s.speedScale;
  float seqTimeSec = (s.sequenceIdx >= 0) ? (static_cast<float>(nowMs - s.sequenceStartMs) * 0.001f) : 0.0f;
  float idleSec = static_cast<float>(nowMs - s.lastInteractionMs) * 0.001f;

  // Auto-finish non-looping cinematic sequences
  if (s.sequenceIdx >= 0 && s.sequenceIdx < kSequenceCount) {
    float dur = kSequences[s.sequenceIdx].duration;
    if (seqTimeSec >= dur) {
      if (s.sequenceLoop) {
        s.sequenceStartMs = nowMs;
        seqTimeSec = 0.0f;
      } else {
        s.sequenceIdx = -1;
      }
    }
  }

  Performance cur = evaluateSingle(s, s.expressionIdx, exprTimeSec, seqTimeSec, idleSec, 2749u);

  if (s.prevExpressionIdx != s.expressionIdx && s.transitionDurationMs > 0) {
    uint32_t elapsedMs = nowMs - s.transitionStartMs;
    if (elapsedMs < s.transitionDurationMs) {
      float u = static_cast<float>(elapsedMs) / static_cast<float>(s.transitionDurationMs);
      float k = smoothstep01(u);
      Performance prev = evaluateSingle(s, s.prevExpressionIdx, exprTimeSec, -1.0f, idleSec, 2749u);
      float ant = s.reducedMotion ? 0.0f : sinf(kPi * clampf(u / 0.25f)) * (1.0f - k);
      cur.pose = blendPose(prev.pose, cur.pose, k);
      cur.pose.l -= ant * 0.035f;
      cur.pose.r -= ant * 0.035f;
      cur.pose.lift += ant * 0.45f;
      cur.primaryAmount *= k;
    } else {
      s.prevExpressionIdx = s.expressionIdx;
    }
  }

  return cur;
}

} // namespace aria
