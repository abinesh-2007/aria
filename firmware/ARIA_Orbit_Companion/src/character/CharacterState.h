#pragma once
#include <Arduino.h>

namespace aria {

enum class ConceptId : uint8_t {
  PURE_ORBIT = 0,
  LIVING_ORBIT,
  CELESTIAL_ORBIT,
  LIQUID_INTELLIGENCE,
  QUANTUM_COMPANION,
  DREAM_SPIRIT,
  KINETIC_HALO,
  PAPER_LANTERN,
  CONCEPT_COUNT
};

constexpr const char* kConceptNames[] = {
  "pure_orbit", "living_orbit", "celestial_orbit", "liquid_intelligence",
  "quantum_companion", "dream_spirit", "kinetic_halo", "paper_lantern"
};

enum class EffectType : uint8_t {
  NONE = 0, HEART, BLUSH, TEAR, SPARK, BURST, DREAM,
  SWEAT, SCAN, SIGNAL, SWIRL, RIBBON, NOTE, CANDLE, SHOCK
};

struct Pose {
  float l, r, width, angle, arch, iris;
  float dx, dy, lift, roll, spread, mouth;
  float smile, energy, softness;

  constexpr Pose(
      float l_ = 0, float r_ = 0, float width_ = 0, float angle_ = 0,
      float arch_ = 0, float iris_ = 0, float dx_ = 0, float dy_ = 0,
      float lift_ = 0, float roll_ = 0, float spread_ = 0, float mouth_ = 0,
      float smile_ = 0, float energy_ = 0, float softness_ = 0)
      : l(l_), r(r_), width(width_), angle(angle_), arch(arch_), iris(iris_),
        dx(dx_), dy(dy_), lift(lift_), roll(roll_), spread(spread_), mouth(mouth_),
        smile(smile_), energy(energy_), softness(softness_) {}
};

enum class DisplayMode : uint8_t {
  AUTO = 0,
  FACE,
  MUSIC_DASHBOARD,
  MUSIC_COMPANION,
  NAVIGATION,
  CLOCK,
  BATTERY,
  SYSTEM_STATUS
};

enum class MediaStatus : uint8_t {
  STOPPED = 0,
  PLAYING = 1,
  PAUSED = 2
};

enum class MouthShape : uint8_t {
  NONE = 0,
  CLOSED,
  OPEN,
  WIDE,
  ROUND,
  NARROW
};

struct Performance {
  Pose pose;
  EffectType primaryEffect = EffectType::NONE;
  float primaryAmount = 0.0f;
  EffectType secondaryEffect = EffectType::NONE;
  float secondaryAmount = 0.0f;
  float face = 1.0f;
  float scale = 1.0f;
  float separation = 1.0f;
  float seed = 0.0f;
  float halo = 0.0f;
  float swirl = 0.0f;
  float dark = 0.0f;
  MouthShape mouthShape = MouthShape::NONE;
};

struct CompanionRuntimeState {
  // Character & Animation State
  ConceptId conceptId = ConceptId::PURE_ORBIT;
  uint8_t themeIdx = 0; // arctic_cyan
  uint8_t expressionIdx = 0; // neutral
  uint8_t prevExpressionIdx = 0;
  uint8_t activityIdx = 0; // 0 = idle (matches expression neutral when idle)
  int8_t sequenceIdx = -1; // -1 = none
  bool sequenceLoop = false;
  uint32_t sequenceStartMs = 0;
  uint32_t expressionStartMs = 0;
  uint32_t transitionStartMs = 0;
  uint32_t transitionDurationMs = 580;
  float expressionIntensity = 0.78f;
  float gazeX = 0.0f;
  float gazeY = 0.0f;
  float speedScale = 1.0f;
  float haloIntensity = 0.65f;
  uint8_t brightnessPct = 100;
  bool reducedMotion = false;
  bool showcaseMode = false;
  uint32_t showcaseStartMs = 0;
  uint32_t lastInteractionMs = 0;

  // Speech / Audio Envelope
  int8_t speechAmplitude = -1; // 0..100 or -1 inactive
  uint32_t speechAmplitudeMs = 0;
  float smoothAmplitude = 0.0f;

  // Display Mode
  DisplayMode displayMode = DisplayMode::AUTO;
  uint8_t musicVariant = 0;   // 0=record, 1=orbit, 2=spectrum, 3=type
  uint8_t navStyle = 0;       // 0=dark, 1=contrast, 2=cockpit, 3=day, 4=night
  uint8_t clockVariant = 0;   // 0=digital, 1=analog, 2=date

  // Phone Battery & Media Telemetry
  bool bleConnected = false;
  uint32_t bleConnectedMs = 0;
  int8_t phoneBatteryPct = -1;
  bool phoneCharging = false;
  uint32_t lastBatteryMs = 0;

  MediaStatus mediaStatus = MediaStatus::STOPPED;
  uint32_t mediaPosMs = 0;
  uint32_t mediaDurMs = 0;
  char mediaTitle[52] = {0};
  char mediaArtist[40] = {0};
  uint32_t lastMediaMs = 0;

  // Phone Clock Sync
  uint64_t syncedEpochSec = 0;
  int16_t tzOffsetMin = 0;
  uint32_t clockSyncMillis = 0;
  bool hasClockSync = false;

  // System Notification Overlay (temporary)
  uint8_t systemVariant = 0;
  uint32_t systemUntilMs = 0;

  // Remote TFT Diagnostic Test Mode (BLE VL|TFT|<mode>)
  char pendingTftTest[16] = {0};
  uint32_t tftDiagnosticUntilMs = 0;
};

} // namespace aria
