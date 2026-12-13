#pragma once
#include <Arduino.h>
#include "../character/CharacterState.h"
#include "../display/DisplayDriver.h"
#include "../themes/ColorPalette.h"

namespace aria {

/**
 * Renders the approved SENTIENT character (Pure Orbit + 7 alternate concepts),
 * Halo, Mouth, and fixed-pool particle/accent effects into 240x240 stripes
 * (or 128x64 legacy SSD1306 OLED when ARIA_HW_PROFILE_SSD1306 is active).
 */
class SentientRenderer {
public:
  void renderCharacter(DisplayDriver& drv,
                       const CompanionRuntimeState& state,
                       const Performance& perf,
                       const ThemePalette& theme,
                       uint32_t nowMs);

private:
#if defined(ARIA_HW_PROFILE_GC9A01)
  void drawEyeInStripe(LGFX_Sprite& g, int16_t yOff,
                       const CompanionRuntimeState& state,
                       const Performance& perf,
                       const ThemePalette& theme,
                       float timeSec, int8_t side);
  void drawMouthInStripe(LGFX_Sprite& g, int16_t yOff,
                         const Performance& perf, const ThemePalette& theme);
  void drawAccentsInStripe(LGFX_Sprite& g, int16_t yOff,
                           EffectType kind, float amount,
                           float timeSec, const CompanionRuntimeState& state,
                           const Performance& perf, const ThemePalette& theme);
  void drawHaloInStripe(LGFX_Sprite& g, int16_t yOff,
                        float timeSec, const CompanionRuntimeState& state,
                        const Performance& perf, const ThemePalette& theme);
  void drawSeedInStripe(LGFX_Sprite& g, int16_t yOff,
                        const Performance& perf, const ThemePalette& theme, float timeSec);
#endif
};

} // namespace aria
