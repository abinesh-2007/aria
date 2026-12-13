#include "CircularNavRenderer.h"
#include "../animation/EasingAndMath.h"
#include "../config/BoardConfig.h"
#include <math.h>
#include <stdio.h>

namespace aria {

#if defined(ARIA_HW_PROFILE_GC9A01)

struct NavStyleInk {
  uint16_t ground, casing, street, route, plate, ink, muted;
};

static const NavStyleInk kNavStyles[5] = {
  // 0: dark (Obsidian map)
  {pack565(0x15,0x20,0x24), pack565(0x10,0x1A,0x1C), pack565(0x48,0x58,0x5A), pack565(0x72,0xEA,0xC4), pack565(0x10,0x1A,0x1D), pack565(0xF0,0xF6,0xED), pack565(0xB7,0xC9,0xC1)},
  // 1: contrast
  {pack565(0x10,0x10,0x10), pack565(0x10,0x10,0x10), pack565(0x88,0x88,0x88), pack565(0xFF,0xE1,0x66), pack565(0x09,0x09,0x09), 0xFFFF, pack565(0xDE,0xDE,0xDE)},
  // 2: cockpit
  {pack565(0x0B,0x20,0x28), pack565(0x0D,0x29,0x31), pack565(0x45,0x76,0x86), pack565(0xC8,0xFA,0x8D), pack565(0x0B,0x1D,0x24), pack565(0xE9,0xF7,0xEB), pack565(0xB2,0xCE,0xC7)},
  // 3: day
  {pack565(0xE5,0xE2,0xD2), pack565(0xB8,0xB8,0xA8), pack565(0xFC,0xFB,0xED), pack565(0x12,0x6F,0x71), pack565(0xF9,0xF7,0xE8), pack565(0x20,0x36,0x33), pack565(0x45,0x5C,0x53)},
  // 4: night
  {pack565(0x15,0x1A,0x25), pack565(0x15,0x1A,0x25), pack565(0x48,0x50,0x64), pack565(0xDF,0x9D,0x76), pack565(0x19,0x1E,0x28), pack565(0xE7,0xDF,0xD7), pack565(0xBA,0xC1,0xCA)}
};

static void drawNavTurnGlyph(LGFX_Sprite& g, int16_t cx, int16_t cy, int16_t yOff, uint8_t code, uint16_t col) {
  int16_t y = cy + yOff;
  if (code == 8) { // arrived
    g.drawLine(cx - 5, y + 9, cx - 5, y - 9, col);
    g.fillTriangle(cx - 5, y - 9, cx + 6, y - 5, cx - 5, y, col);
  } else if (code == 1 || code == 3) { // left / slight left
    g.drawLine(cx + 4, y + 9, cx + 4, y - 2, col);
    g.drawLine(cx + 4, y - 2, cx - 6, y - 2, col);
    g.fillTriangle(cx - 8, y - 2, cx - 3, y - 6, cx - 3, y + 2, col);
  } else if (code == 2 || code == 4) { // right / slight right
    g.drawLine(cx - 4, y + 9, cx - 4, y - 2, col);
    g.drawLine(cx - 4, y - 2, cx + 6, y - 2, col);
    g.fillTriangle(cx + 8, y - 2, cx + 3, y - 6, cx + 3, y + 2, col);
  } else if (code == 5) { // u-turn
    g.drawCircle(cx, y - 3, 5, col);
    g.drawLine(cx - 5, y - 3, cx - 5, y + 8, col);
    g.drawLine(cx + 5, y - 3, cx + 5, y + 6, col);
  } else if (code == 6) { // roundabout
    g.drawCircle(cx, y, 6, col);
    g.drawLine(cx, y - 6, cx, y - 11, col);
    g.drawLine(cx, y + 6, cx, y + 11, col);
  } else { // straight
    g.drawLine(cx, y + 9, cx, y - 8, col);
    g.fillTriangle(cx, y - 10, cx - 5, y - 4, cx + 5, y - 4, col);
  }
}

void CircularNavRenderer::renderVectorNav(DisplayDriver& drv,
                                          const CompanionRuntimeState& state,
                                          const NavVectorFrame& nav,
                                          const ThemePalette&,
                                          uint32_t nowMs) {
  (void)nowMs;
  const NavStyleInk& style = kNavStyles[state.navStyle < 5 ? state.navStyle : 0];
  char distBuf[16], speedBuf[12], batBuf[10];
  if (nav.distanceM >= 1000) {
    snprintf(distBuf, sizeof(distBuf), "%.1f km", static_cast<float>(nav.distanceM) / 1000.0f);
  } else {
    uint32_t rounded = ((nav.distanceM + 2) / 5) * 5;
    snprintf(distBuf, sizeof(distBuf), "%lu m", static_cast<unsigned long>(rounded));
  }
  if (nav.speedKmh >= 0) snprintf(speedBuf, sizeof(speedBuf), "%d", nav.speedKmh);
  else snprintf(speedBuf, sizeof(speedBuf), "--");
  snprintf(batBuf, sizeof(batBuf), "%d%%", state.phoneBatteryPct >= 0 ? state.phoneBatteryPct : 0);

  const char* roadFlag = nav.routeAvailable ? "Route shown"
                       : (nav.gpsLost ? "No GPS fix"
                       : (nav.rerouting ? "Route pending" : "Roads only"));

  LGFX_Sprite& g = drv.canvas();
  for (int16_t y0 = 0; y0 < 240; y0 += kStripeRows) {
    if (!drv.beginStripe(y0, kStripeRows, style.ground)) break;
    int16_t yOff = -y0;

    // 1. Surrounding authentic OSM roads (quantized screen-relative coords around ego (120, 143))
    for (uint8_t r = 0; r < nav.roadCount && r < kMaxNavRoads; ++r) {
      const NavRoadVec& road = nav.roads[r];
      for (uint8_t i = 0; i + 1 < road.pointCount && i + 1 < kMaxRoadPts; ++i) {
        int16_t xA = 120 + road.xs[i];
        int16_t yA = 143 + road.ys[i] + yOff;
        int16_t xB = 120 + road.xs[i + 1];
        int16_t yB = 143 + road.ys[i + 1] + yOff;
        g.drawLine(xA, yA, xB, yB, style.street);
        g.drawLine(xA + 1, yA, xB + 1, yB, style.street);
      }
    }

    // 2. Highlighted authentic route polyline ONLY when routeAvailable == true
    if (nav.routeAvailable && nav.routePointCount >= 2) {
      for (uint8_t i = 0; i + 1 < nav.routePointCount && i + 1 < kMaxRoutePts; ++i) {
        int16_t xA = 120 + nav.routeXs[i];
        int16_t yA = 143 + nav.routeYs[i] + yOff;
        int16_t xB = 120 + nav.routeXs[i + 1];
        int16_t yB = 143 + nav.routeYs[i + 1] + yOff;
        for (int dx = -1; dx <= 1; ++dx) {
          for (int dy = -1; dy <= 1; ++dy) {
            g.drawLine(xA + dx, yA + dy, xB + dx, yB + dy, style.route);
          }
        }
      }
    }

    // 3. Ego Position Marker at (120, 143)
    if (nav.gpsLost) {
      g.drawCircle(120, 143 + yOff, 12, style.muted);
      g.fillCircle(120, 143 + yOff, 4, style.muted);
    } else if (nav.arrived) {
      g.fillCircle(120, 143 + yOff, 11, style.plate);
      g.drawCircle(120, 143 + yOff, 11, style.route);
    } else {
      g.fillTriangle(120, 127 + yOff, 132, 155 + yOff, 108, 155 + yOff, style.plate);
      g.fillTriangle(120, 131 + yOff, 128, 151 + yOff, 112, 151 + yOff, style.route);
    }

    // 4. Top Status Pill
    g.fillRoundRect(60, 11 + yOff, 120, 18, 9, style.plate);
    g.setTextDatum(MC_DATUM);
    g.setTextColor(style.ink, style.plate);
    g.drawString(nav.isDemoFixture ? "NAV DEMO" : "NAV DATA", 112, 20 + yOff, 1);
    g.fillCircle(154, 20 + yOff, 3, state.bleConnected ? style.route : style.muted);

    // 5. Maneuver Card
    g.fillRoundRect(40, 36 + yOff, 160, 44, 9, style.plate);
    g.fillRoundRect(45, 41 + yOff, 36, 34, 6, mix565(style.plate, style.route, 0.2f));
    drawNavTurnGlyph(g, 63, 58, yOff, nav.maneuverCode, style.route);
    g.setTextDatum(ML_DATUM);
    g.setTextColor(style.ink, style.plate);
    g.drawString(nav.arrived ? "Arrived" : (nav.gpsLost ? "No GPS" : distBuf), 89, 50 + yOff, 2);
    g.setTextColor(style.muted, style.plate);
    g.drawString(nav.maneuverLabel, 89, 67 + yOff, 1);

    // 6. Bottom Telemetry Rail
    g.fillRoundRect(43, 181 + yOff, 154, 34, 9, style.plate);
    g.setTextColor(style.ink, style.plate);
    g.drawString(speedBuf, 54, 193 + yOff, 2);
    g.setTextColor(style.muted, style.plate);
    g.drawString("km/h", 54, 207 + yOff, 1);
    g.drawLine(92, 187 + yOff, 92, 208 + yOff, style.street);
    g.setTextColor(style.ink, style.plate);
    g.drawString(roadFlag, 100, 192 + yOff, 1);
    g.setTextColor(style.muted, style.plate);
    g.drawString(batBuf, 100, 206 + yOff, 1);

    drv.clipToCircleStripe(y0, kStripeRows, style.ground);
    drv.endStripe(y0, kStripeRows);
  }
}

void CircularNavRenderer::renderLegacyV2Frame(DisplayDriver& drv,
                                              const uint8_t* frame1024,
                                              const ThemePalette& theme) {
  // Upscale 128x64 legacy monochrome frame centered into 240x240 TFT cleanly
  LGFX_Sprite& g = drv.canvas();
  for (int16_t y0 = 0; y0 < 240; y0 += kStripeRows) {
    if (!drv.beginStripe(y0, kStripeRows, 0x0000)) break;
    int16_t yOff = -y0;
    for (int16_t y = y0; y < y0 + kStripeRows; ++y) {
      int16_t sy = (y - 56) / 2;
      if (sy < 0 || sy >= 64) continue;
      int16_t page = sy >> 3;
      uint8_t bitMask = static_cast<uint8_t>(1U << (sy & 7));
      for (int16_t sx = 0; sx < 120; ++sx) {
        if (frame1024[page * 128 + sx + 4] & bitMask) {
          g.fillRect(sx * 2, y + yOff, 2, 1, theme.primary);
        }
      }
    }
    drv.clipToCircleStripe(y0, kStripeRows, 0x0000);
    drv.endStripe(y0, kStripeRows);
  }
}

#else
void CircularNavRenderer::renderVectorNav(DisplayDriver& drv, const CompanionRuntimeState&, const NavVectorFrame& nav, const ThemePalette&, uint32_t) {
  Adafruit_SSD1306& oled = drv.oled();
  oled.clearDisplay();
  oled.setTextSize(1); oled.setTextColor(SSD1306_WHITE);
  oled.setCursor(0, 0); oled.println(nav.maneuverLabel);
  oled.print(nav.distanceM); oled.println(" m");
  oled.display();
}
void CircularNavRenderer::renderLegacyV2Frame(DisplayDriver& drv, const uint8_t* frame1024, const ThemePalette&) {
  Adafruit_SSD1306& oled = drv.oled();
  oled.clearDisplay();
  uint8_t* dst = oled.getBuffer();
  if (dst && frame1024) memcpy(dst, frame1024, 1024);
  oled.display();
}
#endif

} // namespace aria
