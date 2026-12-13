#include "CinematicSequences.h"
#include "../animation/EasingAndMath.h"

namespace aria {

static constexpr Pose P_REST{};

static constexpr SeqShot S(float t, Pose p, float face = 1.0f, float sep = 1.0f, float sc = 1.0f,
                           float seed = 0.0f, float halo = 0.0f, float swirl = 0.0f, float dark = 0.0f,
                           EffectType fx = EffectType::NONE, float amp = 0.0f, float w = 1.0f,
                           CurveType c = CurveType::SMOOTH) {
  return {t, p, face, sep, sc, seed, halo, swirl, dark, fx, amp, w, c};
}

static constexpr Pose mkP(float l=0, float r=0, float w=0, float ang=0, float arch=0, float iris=0,
                          float dx=0, float dy=0, float lift=0, float roll=0, float spr=0,
                          float mouth=0, float smile=0, float energy=0, float soft=0) {
  return {l, r, w, ang, arch, iris, dx, dy, lift, roll, spr, mouth, smile, energy, soft};
}

const CinematicSeqDef kSequences[kSequenceCount] = {
  // 0: birth_of_intelligence
  {"birth_of_intelligence", 6.35f, 8, {
    S(0.00f, P_REST, 0.0f, 0.0f, 0.10f, 0.0f),
    S(0.95f, P_REST, 0.0f, 0.0f, 0.10f, 0.6f),
    S(2.15f, P_REST, 0.0f, 0.0f, 0.13f, 1.0f, 0.0f, 1.0f),
    S(3.35f, P_REST, 0.12f, 0.83f, 0.17f, 0.9f, 0.0f, 0.57f, 0.0f, EffectType::NONE, 0.0f, 1.0f, CurveType::DAMPED),
    S(4.50f, mkP(0.20f,0.16f,0,0,0,0.18f), 1.0f, 1.0f, 1.0f, 0.0f, 0.0f, 0.06f, 0.0f, EffectType::NONE, 0.0f, 1.0f, CurveType::SPRING),
    S(5.10f, mkP(-1.0f,-0.96f)),
    S(5.43f, mkP(0.06f,0.07f)),
    S(6.35f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f)
  }},
  // 1: neural_awakening
  {"neural_awakening", 6.00f, 6, {
    S(0.00f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f),
    S(1.05f, mkP(-0.3f,-0.25f,0,0,0,-0.3f,0,0,0,0,-3)),
    S(2.60f, mkP(0.13f,0.16f,0,0,0,0,0,-2), 1,1,1,0,0.95f,0.42f),
    S(3.80f, mkP(0,0,0,0,0,0.17f,3,0,0,0.06f), 1,1,1,0,0.80f,0.60f),
    S(5.20f, mkP(0,0,0,0.2f,0,-0.15f), 1,1,1,0,0.35f),
    S(6.00f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f)
  }},
  // 2: discovery
  {"discovery", 5.30f, 6, {
    S(0.00f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f),
    S(1.05f, mkP(0.25f,-0.14f,0,0,0,0,-6,-3,0,-0.17f)),
    S(1.84f, mkP(-0.45f,-0.36f,0,0,0,0,0,0,0,0,-3)),
    S(2.38f, mkP(0.39f,0.37f,0,0,0,0.49f,0,0,-5), 1,1,1,0,0,0,0,EffectType::SPARK,1.0f,1.0f,CurveType::SPRING),
    S(3.90f, mkP(-0.14f,-0.12f,0,0,0.46f), 1,1,1,0,0,0,0,EffectType::SPARK,0.3f),
    S(5.30f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f)
  }},
  // 3: stardust_love
  {"stardust_love", 6.50f, 5, {
    S(0.00f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f),
    S(1.40f, mkP(0,0,0,-0.15f,0,0.24f,0,0,0,0,-2,0,0,0,0.4f), 1,1,1,0,0,0,0,EffectType::HEART,0.35f),
    S(3.00f, mkP(-0.25f,-0.23f,0,0,0.68f,0.42f,0,0,0,0,0,0,0,0,1.0f), 1,1,1,0,0,0,0,EffectType::HEART,0.93f),
    S(4.80f, mkP(-0.21f,-0.18f,0,0,0.55f,0,0,0,0,-0.08f,0,0,0,0,0.85f), 1,1,1,0,0,0,0,EffectType::HEART,0.54f),
    S(6.50f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f)
  }},
  // 4: emotional_rain
  {"emotional_rain", 7.20f, 6, {
    S(0.00f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f),
    S(1.70f, mkP(-0.30f,-0.32f,0,-0.31f,0,0,0,4,3)),
    S(2.80f, mkP(-0.68f,-0.59f,0,-0.36f), 1,1,1,0,0,0,0,EffectType::TEAR,0.57f),
    S(4.20f, mkP(-0.31f,-0.40f,0,-0.38f,0,0,0,5,4), 1,1,1,0,0,0,0,EffectType::TEAR,1.0f),
    S(6.00f, mkP(-0.35f,-0.33f,0,-0.33f,0,0,0,4), 1,1,1,0,0,0,0,EffectType::TEAR,0.28f),
    S(7.20f, mkP(-0.14f,-0.13f,0,-0.16f))
  }},
  // 5: dream_journey
  {"dream_journey", 7.40f, 6, {
    S(0.00f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f),
    S(1.50f, mkP(-0.54f,-0.46f,0,0,0,0,0,0,3)),
    S(2.80f, mkP(-0.82f,-0.81f,0,0,0.62f,0,0,0,-4,0,0,1.0f,-0.6f)),
    S(4.20f, mkP(-0.67f,-0.65f,0,0,0,0,0,2,0,0,0,0.12f)),
    S(5.60f, mkP(-1.0f,-1.0f,0,0,-0.56f), 1,1,1,0,0,0,0.36f,EffectType::DREAM,0.58f),
    S(7.40f, mkP(-1.0f,-1.0f,0,0,-0.61f), 1,1,1,0,0,0,0.76f,EffectType::DREAM,0.30f)
  }},
  // 6: joy_explosion
  {"joy_explosion", 4.60f, 6, {
    S(0.00f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f),
    S(0.88f, mkP(-0.69f,-0.64f,0.13f,0,0,0,0,0,6,0,-4)),
    S(1.38f, mkP(0.36f,0.34f,-0.13f,0,0,0.32f,0,0,-10), 1,1,1,0,0,0,0,EffectType::BURST,1.0f,1.0f,CurveType::SPRING),
    S(1.86f, mkP(-0.75f,-0.73f,0,0,1.0f,0,0,0,3), 1,1,1,0,0,0,0,EffectType::BURST,0.91f),
    S(2.48f, mkP(-0.22f,-0.23f,0,0,0.53f,0,0,0,-3), 1,1,1,0,0,0,0,EffectType::BURST,0.52f),
    S(4.60f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f)
  }},
  // 7: connection_ritual
  {"connection_ritual", 5.20f, 6, {
    S(0.00f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f),
    S(1.15f, mkP(0,0,0,0,0,0,-4,-3), 1,1,1,0,0.82f),
    S(2.40f, mkP(0,0,0,0,0,0,4,1,0,0.1f), 1,1,1,0,1.0f),
    S(3.20f, mkP(-0.6f,-0.55f,0,0,0.71f,0,0,0,5), 1,1,1,0,0.48f),
    S(4.10f, mkP(0,0,0,0,0,0.22f,0,0,-2), 1,1,1,0,0.20f),
    S(5.20f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f)
  }},
  // 8: farewell
  {"farewell", 5.40f, 6, {
    S(0.00f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f),
    S(1.15f, mkP(-0.31f,-0.33f,0,0,0.55f,0,0,0,0,0.08f)),
    S(2.20f, mkP(-0.75f,-0.79f,0,0,0.65f,0,0,0,5)),
    S(3.35f, P_REST, 0.65f, 0.90f, 0.30f, 0.78f),
    S(4.10f, P_REST, 0.00f, 0.78f, 0.08f, 0.64f),
    S(5.40f, P_REST, 0.00f, 0.76f, 0.03f, 0.00f)
  }},
  // 9: birthday_celebration
  {"birthday_celebration", 7.00f, 7, {
    S(0.00f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f),
    S(1.25f, mkP(0,0,0,0,0,0.23f,0,6), 1,1,1,0,0,0,0,EffectType::CANDLE,0.8f),
    S(2.55f, mkP(-0.35f,-0.33f,0,0,0,0,0,0,-3,0,0,0.26f), 1,1,1,0,0,0,0,EffectType::CANDLE,1.0f),
    S(3.40f, mkP(-0.73f,-0.71f,0,0,0,0,0,0,0,0,0,0.60f,-0.65f), 1,1,1,0,0,0,0,EffectType::CANDLE,0.55f),
    S(4.05f, mkP(0.25f,0.26f,0,0,0,0,0,-3,-4), 1,1,1,0,0,0,0,EffectType::BURST,1.0f),
    S(5.55f, mkP(-0.60f,-0.58f,0,0,0.90f), 1,1,1,0,0,0,0,EffectType::BURST,0.62f),
    S(7.00f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f)
  }},
  // 10: surprise_reaction
  {"surprise_reaction", 3.60f, 6, {
    S(0.00f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f),
    S(0.55f, mkP(-0.39f,-0.36f,0,0,0,0,0,0,3,0,-3)),
    S(0.95f, mkP(0.46f,0.44f,0,0,0,0.29f,0,0,-4,0,0,0.86f), 1,1,1,0,0,0,0,EffectType::SHOCK,0.95f,1.0f,CurveType::SPRING),
    S(1.64f, mkP(0.28f,0.27f,0,0,0,0.22f,0,0,0,0,0,0.64f), 1,1,1,0,0,0,0,EffectType::SHOCK,0.3f),
    S(2.68f, mkP(-0.16f,-0.15f,0,0,0.42f,0,0,0,0,0,0,0.08f)),
    S(3.60f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f)
  }},
  // 11: wake_up_ritual
  {"wake_up_ritual", 5.40f, 7, {
    S(0.00f, mkP(-1.0f,-1.0f,0,0,-0.56f), 1,1,1,0,0,0,0.72f),
    S(1.22f, mkP(-0.41f,-0.89f,0,0,0,0,0,2), 1,1,1,0,0,0,0.43f),
    S(2.10f, mkP(-0.38f,-0.36f,0,0,0,0,0,0,-1), 1,1,1,0,0,0,0.14f),
    S(3.30f, mkP(0.29f,0.26f,-0.13f,0,0,0,0,0,-7,0,4)),
    S(3.98f, mkP(-0.96f,-1.0f)),
    S(4.35f, mkP(0.09f,0.11f,0,0,0,0.20f)),
    S(5.40f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f)
  }},
  // 12: firefly_encounter
  {"firefly_encounter", 6.25f, 6, {
    S(0.00f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f),
    S(1.15f, mkP(0.20f,-0.10f,0,0,0,0,-5,4,0,-0.08f), 1,1,1,0,0,0.42f),
    S(2.47f, mkP(-0.11f,0.26f,0,0,0,0,6,-3,0,0.14f), 1,1,1,0,0,0.78f),
    S(3.80f, mkP(0,0,0,0,0,0.35f,2,-6,0,0,-3), 1,1,1,0,0,0.54f,0,EffectType::SPARK,0.64f),
    S(5.12f, mkP(-0.56f,-0.59f,0,0,0.86f), 1,1,1,0,0,0,0,EffectType::SPARK,0.22f),
    S(6.25f, P_REST, 1,1,1,0,0,0,0,EffectType::NONE,0,0.0f)
  }}
};

int8_t findSequenceIndex(const char* id) {
  if (!id || !id[0]) return -1;
  for (uint8_t i = 0; i < kSequenceCount; ++i) {
    if (strcasecmp(kSequences[i].id, id) == 0) return static_cast<int8_t>(i);
  }
  return -1;
}

SeqSample sampleSequence(int8_t seqIdx, float elapsedSec) {
  SeqSample out;
  if (seqIdx < 0 || seqIdx >= kSequenceCount) return out;
  const CinematicSeqDef& seq = kSequences[seqIdx];
  out.active = true;
  float t = clampf(elapsedSec, 0.0f, seq.duration);
  uint8_t endIdx = 1;
  while (endIdx < seq.shotCount - 1 && seq.shots[endIdx].time < t) endIdx++;
  const SeqShot& a = seq.shots[endIdx > 0 ? endIdx - 1 : 0];
  const SeqShot& b = seq.shots[endIdx];
  float span = b.time - a.time;
  float raw = span > 0.0001f ? clampf((t - a.time) / span) : 1.0f;
  float k = b.curve == CurveType::SPRING ? springCurve(raw)
          : (b.curve == CurveType::DAMPED ? dampCurve(raw) : smoothstep01(raw));

  out.pose = blendPose(a.pose, b.pose, k);
  out.face = mixf(a.face, b.face, k);
  out.separation = mixf(a.separation, b.separation, k);
  out.scale = mixf(a.scale, b.scale, k);
  out.seed = mixf(a.seed, b.seed, k);
  out.halo = mixf(a.halo, b.halo, k);
  out.swirl = mixf(a.swirl, b.swirl, k);
  out.dark = mixf(a.dark, b.dark, k);
  out.weight = mixf(a.weight, b.weight, k);
  if (a.effect == b.effect) {
    out.fxA = a.effect;
    out.amtA = mixf(a.amplitude, b.amplitude, k);
  } else {
    out.fxA = a.effect; out.amtA = a.amplitude * (1.0f - k);
    out.fxB = b.effect; out.amtB = b.amplitude * k;
  }
  return out;
}

} // namespace aria
