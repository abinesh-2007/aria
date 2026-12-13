#pragma once
#include <Arduino.h>
#include "../character/CharacterState.h"
#include "../display/DisplayDriver.h"
#include "../themes/ColorPalette.h"

namespace aria {

constexpr uint8_t kMaxNavRoads = 12;
constexpr uint8_t kMaxRoadPts = 16;
constexpr uint8_t kMaxRoutePts = 24;

struct NavRoadVec {
  uint8_t pointCount = 0;
  int8_t xs[kMaxRoadPts] = {0};
  int8_t ys[kMaxRoadPts] = {0};
};

struct NavVectorFrame {
  bool active = false;
  bool routeAvailable = false;
  bool offRoute = false;
  bool gpsLost = false;
  bool arrived = false;
  bool rerouting = false;
  bool isDemoFixture = false;
  uint8_t maneuverCode = 0;
  int16_t headingDeg = 0;
  int16_t speedKmh = -1; // -1 = unavailable
  uint32_t distanceM = 0;
  uint8_t roadCount = 0;
  NavRoadVec roads[kMaxNavRoads];
  uint8_t routePointCount = 0;
  int8_t routeXs[kMaxRoutePts] = {0};
  int8_t routeYs[kMaxRoutePts] = {0};
  char maneuverLabel[28] = "Continue";
  uint32_t lastValidMs = 0;
  uint16_t lastSeqId = 0;
};

class CircularNavRenderer {
public:
  void renderVectorNav(DisplayDriver& drv,
                       const CompanionRuntimeState& state,
                       const NavVectorFrame& nav,
                       const ThemePalette& theme,
                       uint32_t nowMs);

  void renderLegacyV2Frame(DisplayDriver& drv,
                           const uint8_t* frame1024,
                           const ThemePalette& theme);
};

} // namespace aria
