#pragma once
#include <Arduino.h>

// ============================================================================
// ARIA P13 Hardware Profile Selection
// Define ARIA_HW_PROFILE_SSD1306 to build for legacy 128x64 I2C OLED.
// Default: 1.28" 240x240 GC9A01 Circular SPI TFT.
// ============================================================================
#ifndef ARIA_HW_PROFILE_SSD1306
#define ARIA_HW_PROFILE_GC9A01 1
#endif

namespace aria {

enum class DisplayHardwareType : uint8_t {
  SSD1306_OLED = 0,
  GC9A01_TFT   = 1,
};

struct BoardProfile {
  DisplayHardwareType displayType;
  uint16_t width;
  uint16_t height;
  bool isCircular;
  bool isColor565;

  // SPI TFT pins (GC9A01)
  int8_t tftCs;
  int8_t tftRst;
  int8_t tftDc;
  int8_t tftMosi;
  int8_t tftSclk;
  int8_t tftMiso;
  int8_t tftBl;
  uint32_t spiWriteHz;

  // Legacy I2C OLED pins (SSD1306)
  int8_t oledSda;
  int8_t oledScl;
  uint8_t oledAddr;
  uint32_t i2cHz;

  // Reserved I2S Audio Pins (NOT initialized unless ARIA_ENABLE_AUDIO_TEST)
  // Note: ESP32-C3 has ONE I2S0 peripheral; INMP441 & MAX98357A share BCLK/LRCLK.
  int8_t i2sSckBclk;
  int8_t i2sWsLrclk;
  int8_t i2sMicSd;
  int8_t i2sAmpDin;
  bool micHardwarePresent;
  bool spkHardwarePresent;
  bool audioInitialized;
};

#if defined(ARIA_HW_PROFILE_GC9A01)
constexpr BoardProfile kBoard = {
  DisplayHardwareType::GC9A01_TFT,
  240, 240, true, true,
  // TFT SPI (ESP32-C3 safe GPIOs; avoids strapping pins 2, 8, 9 and USB D-/D+ 18, 19)
  // Note: GPIO 21 is U0TXD; safe when using native USB CDC on boot (GPIO 18/19).
  3, 21, 7, 6, 4, -1, -1, 40000000UL,
  // Legacy OLED unused in TFT mode
  -1, -1, 0x3C, 400000UL,
  // Reserved I2S0 pins for INMP441 + MAX98357A (8-ohm 0.5W speaker)
  0, 1, 5, 10,
  true, true, false
};
#else
constexpr BoardProfile kBoard = {
  DisplayHardwareType::SSD1306_OLED,
  128, 64, false, false,
  -1, -1, -1, -1, -1, -1, -1, 0UL,
  4, 5, 0x3C, 400000UL,
  -1, -1, -1, -1,
  false, false, false
};
#endif

constexpr uint16_t kStripeRows = 12;
constexpr uint32_t kFrameTargetMs = 33;      // ~30 FPS ceiling
constexpr uint32_t kSleepFrameMs = 120;      // Low-CPU sleep pacing
constexpr uint32_t kStalePhoneMs = 15000;
constexpr uint32_t kStaleNavMs = 12000;
constexpr uint32_t kNavRxTimeoutMs = 2500;
constexpr uint32_t kAmplitudeTimeoutMs = 350;

constexpr float kPi = 3.14159265358979323846f;
constexpr float kTau = 6.28318530717958647692f;

} // namespace aria
