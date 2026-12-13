#pragma once
#include <Arduino.h>
#include "../character/CharacterState.h"
#include "../display/DisplayDriver.h"
#include "../themes/ColorPalette.h"

namespace aria {

class DashboardRenderer {
public:
  void renderMusic(DisplayDriver& drv, const CompanionRuntimeState& s, const ThemePalette& p, uint32_t nowMs);
  void renderBattery(DisplayDriver& drv, const CompanionRuntimeState& s, const ThemePalette& p, uint32_t nowMs);
  void renderClock(DisplayDriver& drv, const CompanionRuntimeState& s, const ThemePalette& p, uint32_t nowMs);
  void renderSystemStatus(DisplayDriver& drv, const CompanionRuntimeState& s, const ThemePalette& p, uint32_t nowMs);
};

} // namespace aria
