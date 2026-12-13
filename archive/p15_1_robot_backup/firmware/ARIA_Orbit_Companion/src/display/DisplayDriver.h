#pragma once
#include <Arduino.h>
#include "../config/BoardConfig.h"

#if defined(ARIA_HW_PROFILE_GC9A01)
#include <LovyanGFX.hpp>
#else
#include <Wire.h>
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>
#endif

namespace aria {

#if defined(ARIA_HW_PROFILE_GC9A01)
class AriaLgfxDevice : public lgfx::LGFX_Device {
  lgfx::Panel_GC9A01 _panel;
  lgfx::Bus_SPI _bus;
  lgfx::Light_PWM _light;

public:
  AriaLgfxDevice();
};
#endif

/**
 * Abstraction over GC9A01 240x240 TFT (12-row stripe sprite) and legacy SSD1306 128x64 OLED.
 */
class DisplayDriver {
public:
  bool begin();
  void setBrightness(uint8_t pct);
  uint16_t width() const { return kBoard.width; }
  uint16_t height() const { return kBoard.height; }

  // 240x240 Stripe API (zero full-frame heap allocation; 5,760B sprite buffer)
  bool beginStripe(int16_t yStart, int16_t stripeHeight, uint16_t bg565);
  void endStripe(int16_t yStart, int16_t stripeHeight);
  void clipToCircleStripe(int16_t yStart, int16_t stripeHeight, uint16_t bg565);

  // Basic test pattern verification (RGBBW + circular safe ring)
  void runHardwareSelfTest();
  void runTftDiagnostic(const char* mode);
  void setSpiWriteHz(uint32_t hz);

#if defined(ARIA_HW_PROFILE_GC9A01)
  LGFX_Sprite& canvas() { return _stripe; }
  AriaLgfxDevice& panel() { return _tft; }
#else
  Adafruit_SSD1306& oled() { return _oled; }
#endif

  uint32_t lastTransferUs() const { return _lastTransferUs; }

private:
#if defined(ARIA_HW_PROFILE_GC9A01)
  AriaLgfxDevice _tft;
  LGFX_Sprite _stripe{&_tft};
  bool _stripeReady = false;
#else
  Adafruit_SSD1306 _oled{128, 64, &Wire, -1, kBoard.i2cHz, kBoard.i2cHz};
#endif
  uint32_t _lastTransferUs = 0;
};

// Circular half-chord at row y in a 240x240 circle centered at (120,120) r=120
inline int16_t circleHalfSpan(int16_t y) {
  const float dy = (static_cast<float>(y) + 0.5f) - 120.0f;
  const float inside = 14400.0f - dy * dy;
  if (inside <= 0.0f) return 0;
  return static_cast<int16_t>(sqrtf(inside));
}

} // namespace aria
