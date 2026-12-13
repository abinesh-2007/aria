#pragma once
#include <Arduino.h>
#include "../character/CharacterState.h"

namespace aria {

class ChoreographyEngine {
public:
  Performance evaluate(CompanionRuntimeState& state, uint32_t nowMs) const;

private:
  Performance evaluateSingle(const CompanionRuntimeState& state,
                             uint8_t exprIdx,
                             float exprTimeSec,
                             float seqTimeSec,
                             float idleSec,
                             uint32_t seed) const;
  void applyIdle(const CompanionRuntimeState& state, float timeSec, float idleSec, uint32_t seed, Pose& p) const;
  float lifeBlink(uint32_t seed, float timeSec, int side) const;
};

} // namespace aria
