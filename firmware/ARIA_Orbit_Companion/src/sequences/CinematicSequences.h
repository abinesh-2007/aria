#pragma once
#include <Arduino.h>
#include "../character/CharacterState.h"

namespace aria {

constexpr uint8_t kSequenceCount = 13;
constexpr uint8_t kMaxShotsPerSeq = 8;

enum class CurveType : uint8_t {
  SMOOTH = 0,
  DAMPED = 1,
  SPRING = 2
};

struct SeqShot {
  float time;
  Pose pose;
  float face;
  float separation;
  float scale;
  float seed;
  float halo;
  float swirl;
  float dark;
  EffectType effect;
  float amplitude;
  float weight;
  CurveType curve;
};

struct CinematicSeqDef {
  const char* id;
  float duration;
  uint8_t shotCount;
  SeqShot shots[kMaxShotsPerSeq];
};

struct SeqSample {
  bool active = false;
  Pose pose;
  float face = 1.0f;
  float separation = 1.0f;
  float scale = 1.0f;
  float seed = 0.0f;
  float halo = 0.0f;
  float swirl = 0.0f;
  float dark = 0.0f;
  EffectType fxA = EffectType::NONE;
  float amtA = 0.0f;
  EffectType fxB = EffectType::NONE;
  float amtB = 0.0f;
  float weight = 0.0f;
};

extern const CinematicSeqDef kSequences[kSequenceCount];

int8_t findSequenceIndex(const char* id);
SeqSample sampleSequence(int8_t seqIdx, float elapsedSec);

} // namespace aria
