#include "DashboardRenderer.h"
#include "../animation/EasingAndMath.h"
#include "../config/BoardConfig.h"
#include <math.h>
#include <stdio.h>

namespace aria {

#if defined(ARIA_HW_PROFILE_GC9A01)

static void formatTimecode(uint32_t sec, char* out, size_t outSz) {
  uint32_t m = sec / 60;
  uint32_t s = sec % 60;
  snprintf(out, outSz, "%lu:%02lu", static_cast<unsigned long>(m), static_cast<unsigned long>(s));
}

static void marqueeSlice(const char* src, size_t capacity, float timeSec, char* out, size_t outSz) {
  if (!src || !src[0]) { out[0] = '\0'; return; }
  size_t len = strlen(src);
  if (len <= capacity) {
    strncpy(out, src, outSz - 1);
    out[outSz - 1] = '\0';
    return;
  }
  size_t end = len - capacity;
  float period = 3.0f + static_cast<float>(end) / 3.0f;
  float phase = fmodf(max(0.0f, timeSec), period);
  size_t first = min(end, static_cast<size_t>(floorf(max(0.0f, phase - 1.5f) * 3.0f)));
  size_t copyLen = min(capacity, outSz - 1);
  memcpy(out, src + first, copyLen);
  out[copyLen] = '\0';
}

void DashboardRenderer::renderMusic(DisplayDriver& drv, const CompanionRuntimeState& s, const ThemePalette& p, uint32_t nowMs) {
  float t = static_cast<float>(nowMs) * 0.001f;
  uint32_t elapsedMs = s.mediaPosMs;
  if (s.mediaStatus == MediaStatus::PLAYING && nowMs > s.lastMediaMs) {
    elapsedMs += (nowMs - s.lastMediaMs);
    if (s.mediaDurMs > 0 && elapsedMs > s.mediaDurMs) elapsedMs = s.mediaDurMs;
  }
  uint32_t posSec = elapsedMs / 1000;
  uint32_t durSec = s.mediaDurMs / 1000;
  float frac = (s.mediaDurMs > 0) ? clampf(static_cast<float>(elapsedMs) / static_cast<float>(s.mediaDurMs)) : 0.0f;

  char titleBuf[28], artistBuf[28], posBuf[12], durBuf[12], batBuf[16];
  marqueeSlice(s.mediaTitle[0] ? s.mediaTitle : "No active track", 18, t, titleBuf, sizeof(titleBuf));
  marqueeSlice(s.mediaArtist[0] ? s.mediaArtist : "ARIA Media Sync", 20, t, artistBuf, sizeof(artistBuf));
  formatTimecode(posSec, posBuf, sizeof(posBuf));
  formatTimecode(durSec, durBuf, sizeof(durBuf));
  snprintf(batBuf, sizeof(batBuf), "%s %d%%", s.phoneCharging ? "CHG" : "Phone", s.phoneBatteryPct >= 0 ? s.phoneBatteryPct : 0);

  uint16_t discBg = mix565(p.background, p.primary, 0.14f);
  uint16_t sleeveBg = mix565(p.secondary, pack565(0x28, 0x17, 0x2F), 0.5f);
  uint16_t sleeveSun = mix565(p.primary, pack565(0xF5, 0xCF, 0x8B), 0.68f);

  LGFX_Sprite& g = drv.canvas();
  for (int16_t y0 = 0; y0 < 240; y0 += kStripeRows) {
    if (!drv.beginStripe(y0, kStripeRows, p.background)) break;
    int16_t yOff = -y0;

    // Subtle upper halo disc
    g.fillCircle(120, 100 + yOff, 82, mix565(p.background, p.primary, 0.03f));

    // Top status tag + Play/Pause icon
    if (s.mediaStatus == MediaStatus::PLAYING) {
      g.fillRect(78, 23 + yOff, 3, 8, p.primary);
      g.fillRect(83, 23 + yOff, 3, 8, p.primary);
    } else {
      g.fillTriangle(79, 22 + yOff, 79, 32 + yOff, 86, 27 + yOff, p.muted);
    }
    g.setTextDatum(ML_DATUM);
    g.setTextColor(p.muted, p.background);
    g.drawString("MUSIC SYNC", 92, 27 + yOff, 1);

    // Floating Vinyl Record (x=112, y=93, r=46)
    g.fillCircle(112, 93 + yOff, 46, discBg);
    g.drawCircle(112, 93 + yOff, 46, p.muted);
    for (int i = 0; i < 6; ++i) {
      g.drawCircle(112, 93 + yOff, 21 + i * 4, mix565(p.background, p.muted, 0.28f));
    }
    g.fillCircle(112, 93 + yOff, 16, sleeveBg);
    g.fillCircle(109, 90 + yOff, 7, sleeveSun);
    g.fillCircle(112, 93 + yOff, 2, p.background);
    // Tonearm
    g.fillCircle(166, 60 + yOff, 5, p.muted);
    g.drawLine(166, 60 + yOff, 165, 93 + yOff, p.text);
    g.drawLine(165, 93 + yOff, 154, 107 + yOff, p.text);

    // Title & Artist
    g.setTextDatum(MC_DATUM);
    g.setTextColor(p.text, p.background);
    g.drawString(titleBuf, 120, 152 + yOff, 2);
    g.setTextColor(p.muted, p.background);
    g.drawString(artistBuf, 120, 170 + yOff, 1);

    // Progress Deck
    g.fillRect(55, 187 + yOff, 130, 3, mix565(p.background, p.muted, 0.35f));
    int16_t fillW = static_cast<int16_t>(130.0f * frac);
    if (fillW > 0) g.fillRect(55, 187 + yOff, fillW, 3, p.primary);
    g.fillCircle(55 + fillW, 188 + yOff, 3, p.highlight);

    g.setTextDatum(ML_DATUM);
    g.drawString(posBuf, 55, 198 + yOff, 1);
    g.setTextDatum(MR_DATUM);
    g.drawString(durBuf, 185, 198 + yOff, 1);

    if (s.phoneBatteryPct >= 0) {
      g.setTextDatum(MC_DATUM);
      g.drawString(batBuf, 120, 217 + yOff, 1);
    }

    drv.clipToCircleStripe(y0, kStripeRows, p.background);
    drv.endStripe(y0, kStripeRows);
  }
}

void DashboardRenderer::renderBattery(DisplayDriver& drv, const CompanionRuntimeState& s, const ThemePalette& p, uint32_t nowMs) {
  int level = s.phoneBatteryPct >= 0 ? constrain(s.phoneBatteryPct, 0, 100) : 0;
  uint16_t accent = level <= 5 ? p.critical : (level <= 15 ? p.warning : p.primary);
  const char* statusStr = (level == 100) ? "Fully charged"
                        : (level <= 5 ? "Critical battery"
                        : (level <= 15 ? "Low battery"
                        : (s.phoneCharging ? "Charging" : "Battery level")));
  char pctBuf[8];
  snprintf(pctBuf, sizeof(pctBuf), "%d%%", level);

  float a0 = kPi * 0.76f, a1 = kPi * 2.24f;
  float endA = a0 + (a1 - a0) * (static_cast<float>(level) / 100.0f);
  float pulse = 0.55f + 0.25f * sinf(static_cast<float>(nowMs) * 0.002f);

  LGFX_Sprite& g = drv.canvas();
  for (int16_t y0 = 0; y0 < 240; y0 += kStripeRows) {
    if (!drv.beginStripe(y0, kStripeRows, p.background)) break;
    int16_t yOff = -y0;

    // 240-degree gauge arc
    for (int i = 0; i < 40; ++i) {
      float t0 = mixf(a0, a1, static_cast<float>(i) / 40.0f);
      float t1 = mixf(a0, a1, static_cast<float>(i + 1) / 40.0f);
      uint16_t segCol = (t0 < endA && level > 0) ? accent : mix565(p.background, p.muted, 0.22f);
      int16_t x0 = 120 + static_cast<int16_t>(84.0f * cosf(t0));
      int16_t yA = 117 + static_cast<int16_t>(84.0f * sinf(t0)) + yOff;
      int16_t x1 = 120 + static_cast<int16_t>(84.0f * cosf(t1));
      int16_t yB = 117 + static_cast<int16_t>(84.0f * sinf(t1)) + yOff;
      g.drawLine(x0, yA, x1, yB, segCol);
      g.drawLine(x0, yA + 1, x1, yB + 1, segCol);
    }
    g.fillCircle(120 + static_cast<int16_t>(84.0f * cosf(endA)),
                 117 + static_cast<int16_t>(84.0f * sinf(endA)) + yOff, 4, p.highlight);

    g.setTextDatum(MC_DATUM);
    g.setTextColor(p.muted, p.background);
    g.drawString("PHONE", 120, 76 + yOff, 2);
    g.setTextColor(p.text, p.background);
    g.drawString(pctBuf, 120, 114 + yOff, 6);
    g.setTextColor(accent, p.background);
    g.drawString(statusStr, 120, 150 + yOff, 2);

    if (s.phoneCharging) {
      uint16_t boltCol = mix565(p.background, accent, pulse);
      g.fillTriangle(124, 170 + yOff, 115, 184 + yOff, 122, 184 + yOff, boltCol);
      g.fillTriangle(122, 180 + yOff, 129, 180 + yOff, 118, 194 + yOff, boltCol);
    }
    g.setTextColor(p.muted, p.background);
    g.drawString(s.bleConnected ? "PHONE STATUS" : "NO PHONE LINK", 120, 212 + yOff, 1);

    drv.clipToCircleStripe(y0, kStripeRows, p.background);
    drv.endStripe(y0, kStripeRows);
  }
}

void DashboardRenderer::renderClock(DisplayDriver& drv, const CompanionRuntimeState& s, const ThemePalette& p, uint32_t nowMs) {
  uint64_t epoch = s.hasClockSync
      ? (s.syncedEpochSec + ((nowMs - s.clockSyncMillis) / 1000ULL) + static_cast<int64_t>(s.tzOffsetMin) * 60LL)
      : (nowMs / 1000ULL);
  uint32_t daySec = static_cast<uint32_t>(epoch % 86400ULL);
  uint8_t hh = static_cast<uint8_t>(daySec / 3600U);
  uint8_t mm = static_cast<uint8_t>((daySec % 3600U) / 60U);
  uint8_t ss = static_cast<uint8_t>(daySec % 60U);

  char timeBuf[12];
  snprintf(timeBuf, sizeof(timeBuf), "%02u:%02u", hh, mm);

  LGFX_Sprite& g = drv.canvas();
  for (int16_t y0 = 0; y0 < 240; y0 += kStripeRows) {
    if (!drv.beginStripe(y0, kStripeRows, p.background)) break;
    int16_t yOff = -y0;

    if (s.clockVariant == 1) { // Analog
      for (int i = 0; i < 12; ++i) {
        float a = static_cast<float>(i) / 12.0f * kTau - kPi * 0.5f;
        g.drawLine(120 + static_cast<int16_t>(96 * cosf(a)), 120 + static_cast<int16_t>(96 * sinf(a)) + yOff,
                   120 + static_cast<int16_t>(104 * cosf(a)), 120 + static_cast<int16_t>(104 * sinf(a)) + yOff, p.muted);
      }
      float ha = ((hh % 12) + mm / 60.0f) / 12.0f * kTau - kPi * 0.5f;
      float ma = (mm + ss / 60.0f) / 60.0f * kTau - kPi * 0.5f;
      float sa = ss / 60.0f * kTau - kPi * 0.5f;
      g.drawLine(120, 120 + yOff, 120 + static_cast<int16_t>(42 * cosf(ha)), 120 + static_cast<int16_t>(42 * sinf(ha)) + yOff, p.text);
      g.drawLine(120, 120 + yOff, 120 + static_cast<int16_t>(68 * cosf(ma)), 120 + static_cast<int16_t>(68 * sinf(ma)) + yOff, p.text);
      g.drawLine(120, 120 + yOff, 120 + static_cast<int16_t>(82 * cosf(sa)), 120 + static_cast<int16_t>(82 * sinf(sa)) + yOff, p.primary);
      g.fillCircle(120, 120 + yOff, 4, p.primary);
    } else { // Digital
      g.drawCircle(120, 120 + yOff, 99, mix565(p.background, p.muted, 0.25f));
      g.setTextDatum(MC_DATUM);
      g.setTextColor(p.primary, p.background);
      g.drawString(s.hasClockSync ? "LOCAL TIME" : "UPTIME CLOCK", 120, 74 + yOff, 2);
      g.setTextColor(p.text, p.background);
      g.drawString(timeBuf, 120, 118 + yOff, 6);
      if (s.phoneBatteryPct >= 0) {
        char bBuf[16];
        snprintf(bBuf, sizeof(bBuf), "Phone %d%%", s.phoneBatteryPct);
        g.setTextColor(p.muted, p.background);
        g.drawString(bBuf, 120, 166 + yOff, 2);
      }
    }

    drv.clipToCircleStripe(y0, kStripeRows, p.background);
    drv.endStripe(y0, kStripeRows);
  }
}

void DashboardRenderer::renderSystemStatus(DisplayDriver& drv, const CompanionRuntimeState& s, const ThemePalette& p, uint32_t nowMs) {
  (void)nowMs;
  const char* title = "System";
  const char* detail = "Ready";
  uint16_t col = p.primary;
  if (s.systemVariant == 1) { title = "Bluetooth"; detail = "Connected"; col = p.primary; }
  else if (s.systemVariant == 2) { title = "Bluetooth"; detail = "Disconnected"; col = p.warning; }
  else if (s.systemVariant == 3) { title = "Listening"; detail = "Audio ready"; col = p.primary; }
  else if (s.systemVariant == 4) { title = "Error"; detail = "Check input"; col = p.critical; }

  LGFX_Sprite& g = drv.canvas();
  for (int16_t y0 = 0; y0 < 240; y0 += kStripeRows) {
    if (!drv.beginStripe(y0, kStripeRows, p.background)) break;
    int16_t yOff = -y0;
    g.drawCircle(120, 96 + yOff, 24, col);
    g.setTextDatum(MC_DATUM);
    g.setTextColor(p.text, p.background);
    g.drawString(title, 120, 152 + yOff, 4);
    g.setTextColor(p.muted, p.background);
    g.drawString(detail, 120, 178 + yOff, 2);
    drv.clipToCircleStripe(y0, kStripeRows, p.background);
    drv.endStripe(y0, kStripeRows);
  }
}

#else // Legacy SSD1306
void DashboardRenderer::renderMusic(DisplayDriver& drv, const CompanionRuntimeState& s, const ThemePalette&, uint32_t) {
  Adafruit_SSD1306& oled = drv.oled();
  oled.clearDisplay();
  oled.setTextSize(1);
  oled.setTextColor(SSD1306_WHITE);
  oled.setCursor(0, 0);
  oled.print(s.mediaStatus == MediaStatus::PLAYING ? "PLAY " : "PAUSE ");
  if (s.phoneBatteryPct >= 0) { oled.print(s.phoneBatteryPct); oled.print("%"); }
  oled.setCursor(0, 16);
  oled.println(s.mediaTitle[0] ? s.mediaTitle : "Music");
  oled.println(s.mediaArtist);
  oled.display();
}
void DashboardRenderer::renderBattery(DisplayDriver& drv, const CompanionRuntimeState& s, const ThemePalette&, uint32_t) {
  Adafruit_SSD1306& oled = drv.oled();
  oled.clearDisplay(); oled.setTextSize(2); oled.setTextColor(SSD1306_WHITE);
  oled.setCursor(20, 24); oled.print(s.phoneBatteryPct); oled.print("%");
  oled.display();
}
void DashboardRenderer::renderClock(DisplayDriver& drv, const CompanionRuntimeState&, const ThemePalette& p, uint32_t nowMs) {
  renderBattery(drv, {}, p, nowMs);
}
void DashboardRenderer::renderSystemStatus(DisplayDriver& drv, const CompanionRuntimeState&, const ThemePalette& p, uint32_t nowMs) {
  renderBattery(drv, {}, p, nowMs);
}
#endif

} // namespace aria
