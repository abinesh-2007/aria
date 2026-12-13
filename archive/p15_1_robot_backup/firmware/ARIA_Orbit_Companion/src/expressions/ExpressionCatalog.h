#pragma once
#include <Arduino.h>
#include "../character/CharacterState.h"

namespace aria {

constexpr uint8_t kExpressionCount = 76;
constexpr uint8_t kMaxKeysPerExpr = 7;

struct PoseKey {
  float phase;
  Pose pose;
};

struct ExpressionDef {
  const char* id;
  float duration;
  EffectType effect;
  uint8_t keyCount;
  PoseKey keys[kMaxKeysPerExpr];
};

extern const ExpressionDef kExpressions[kExpressionCount];

int8_t findExpressionIndex(const char* rawInput);
Pose sampleExpressionPose(uint8_t exprIdx, float timeSec);

} // namespace aria
