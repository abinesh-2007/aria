/*
  ARIA SENTIENT Companion Firmware (P13 — 240x240 Circular TFT + Legacy SSD1306)
  - MCU: ESP32-C3
  - Default Display: 1.28" 240x240 GC9A01 SPI TFT (LovyanGFX 12-row stripe sprite)
  - Legacy Profile: Define ARIA_HW_PROFILE_SSD1306 in src/config/BoardConfig.h
  - Audio Hardware Reserved (deferred to Voice Phase): INMP441 I2S Mic + MAX98357A Amp
  - BLE GATT Service: b3a10001-7c9b-4a28-9f6b-55e5f8020001 (V1/V2/V3 compatible)
*/

#include <Arduino.h>
#include "src/config/BoardConfig.h"
#include "src/display/DisplayDriver.h"
#include "src/themes/ColorPalette.h"
#include "src/character/CharacterState.h"
#include "src/character/SentientRenderer.h"
#include "src/animation/ChoreographyEngine.h"
#include "src/sequences/CinematicSequences.h"
#include "src/dashboards/DashboardRenderer.h"
#include "src/navigation/CircularNavRenderer.h"
#include "src/bluetooth/BleCompanionV3.h"
#include "src/diagnostics/SerialShowcase.h"
#include "src/audio/I2sAudioEngine.h"
#include "src/audio/VoiceLinkTransport.h"

namespace {
aria::DisplayDriver gDisplay;
aria::CompanionRuntimeState gState;
aria::NavVectorFrame gNavVec;
aria::ChoreographyEngine gChoreo;
aria::SentientRenderer gSentient;
aria::DashboardRenderer gDash;
aria::CircularNavRenderer gNavRender;
aria::BleCompanionV3 gBle;
aria::SerialShowcase gDiag;
aria::I2sAudioEngine gAudio;
aria::VoiceLinkTransport gVoiceLink;

uint32_t gLastFrameMs = 0;
uint8_t gLastAppliedBrightness = 100;
}

static uint8_t resolveLocalHour(const aria::CompanionRuntimeState& s, uint32_t nowMs) {
  if (!s.hasClockSync) return 12;
  uint64_t epoch = s.syncedEpochSec + ((nowMs - s.clockSyncMillis) / 1000ULL) + static_cast<int64_t>(s.tzOffsetMin) * 60LL;
  return static_cast<uint8_t>((epoch % 86400ULL) / 3600ULL);
}

void setup() {
  Serial.begin(115200);
  delay(80);
  Serial.println(F("ARIA SENTIENT Companion v3.0.0 booting..."));

  if (!gDisplay.begin()) {
    Serial.println(F("ERROR: Display init failed!"));
  }

  uint32_t now = millis();
  gState.expressionStartMs = now;
  gState.lastInteractionMs = now;

  // Non-blocking startup cinematic (BLE advertising begins immediately!)
  int8_t bootSeq = aria::findSequenceIndex("birth_of_intelligence");
  if (bootSeq >= 0) {
    gState.sequenceIdx = bootSeq;
    gState.sequenceStartMs = now;
    gState.sequenceLoop = false;
  }

  // Render first frame immediately so TFT never appears black during radio init
  {
    aria::Performance bootPerf = gChoreo.evaluate(gState, now);
    aria::ThemePalette bootTheme = aria::resolveThemePalette(gState.themeIdx, 12, 1.0f);
    gSentient.renderCharacter(gDisplay, gState, bootPerf, bootTheme, now);
  }

  gAudio.begin();
  gVoiceLink.begin();
  gBle.attachAudio(&gAudio, &gVoiceLink);
  gDiag.attachAudio(&gAudio, &gVoiceLink);
  gBle.begin();
  Serial.println(F("BLE GATT V3 + VoiceLink ready as 'ARIA-Orbit'. Type 'help' or 'audio_help'."));
}

void loop() {
  uint32_t now = millis();

  // 1. Always service BLE, VoiceLink Audio, & Serial immediately without blocking
  gBle.poll(gState, gNavVec, now);
  gVoiceLink.poll(gAudio, gState, now);
  gDiag.pollSerial(gDisplay, gBle, gState, gNavVec, now);
  gDiag.stepShowcase(gState, gNavVec, now);

  if (gState.pendingTftTest[0] != '\0') {
    char mode[16];
    strncpy(mode, gState.pendingTftTest, sizeof(mode) - 1);
    mode[sizeof(mode) - 1] = '\0';
    gState.pendingTftTest[0] = '\0';
    if (strcasecmp(mode, "resume") == 0) {
      gState.tftDiagnosticUntilMs = 0;
    } else if (strcasecmp(mode, "selftest") == 0) {
      gDisplay.runHardwareSelfTest();
      gState.tftDiagnosticUntilMs = now + 4000;
    } else {
      gDisplay.runTftDiagnostic(mode);
      gState.tftDiagnosticUntilMs = now + 4000;
    }
  }

  if (gState.tftDiagnosticUntilMs > now) {
    delay(2);
    return;
  }

  if (gState.brightnessPct != gLastAppliedBrightness) {
    gLastAppliedBrightness = gState.brightnessPct;
    gDisplay.setBrightness(gLastAppliedBrightness);
  }

  // 2. Adaptive frame pacing (lower CPU when sleeping; yield headroom during live Wi-Fi audio)
  bool voiceActive = gVoiceLink.isRecording() || gVoiceLink.isPlaying() || gState.activityIdx > 0;
  uint32_t interval = (gState.expressionIdx == 50 /* sleeping */)
      ? aria::kSleepFrameMs
      : (voiceActive ? 45 : aria::kFrameTargetMs);
  if (now - gLastFrameMs < interval) {
    delay(2);
    return;
  }
  uint32_t renderStart = millis();
  gLastFrameMs = now;

  // 3. Evaluate procedural choreography & theme
  aria::Performance perf = gChoreo.evaluate(gState, now);
  float brightScale = static_cast<float>(gState.brightnessPct) / 100.0f;
  aria::ThemePalette theme = aria::resolveThemePalette(gState.themeIdx, resolveLocalHour(gState, now), brightScale);

  // 4. Centralized Display Priority Arbitration
  //    Priority 1: Active Valid Navigation (AUTO or NAVIGATION mode)
  //    Priority 2: Explicit User Mode (FACE, MUSIC_DASHBOARD, MUSIC_COMPANION, CLOCK, BATTERY)
  //    Priority 3: Active Voice Conversation (in AUTO mode, overrides Music Dashboard temporarily)
  //    Priority 4: Music Playback in AUTO mode
  //    Priority 5: Temporary System Status
  //    Priority 6: Living SENTIENT Character
  bool navValid = (gNavVec.active || gBle.hasLegacyV2Frame());
  bool hasMusic = (gState.mediaStatus == aria::MediaStatus::PLAYING || gState.mediaStatus == aria::MediaStatus::PAUSED);

  if (navValid && (gState.displayMode == aria::DisplayMode::AUTO || gState.displayMode == aria::DisplayMode::NAVIGATION)) {
    if (gNavVec.active) {
      gNavRender.renderVectorNav(gDisplay, gState, gNavVec, theme, now);
    } else {
      gNavRender.renderLegacyV2Frame(gDisplay, gBle.legacyV2Frame(), theme);
    }
  } else if (gState.displayMode == aria::DisplayMode::FACE) {
    gSentient.renderCharacter(gDisplay, gState, perf, theme, now);
  } else if (gState.displayMode == aria::DisplayMode::MUSIC_DASHBOARD ||
             gState.displayMode == aria::DisplayMode::MUSIC_COMPANION) {
    gDash.renderMusic(gDisplay, gState, theme, now);
  } else if (gState.displayMode == aria::DisplayMode::BATTERY) {
    gDash.renderBattery(gDisplay, gState, theme, now);
  } else if (gState.displayMode == aria::DisplayMode::CLOCK) {
    gDash.renderClock(gDisplay, gState, theme, now);
  } else if (gState.displayMode == aria::DisplayMode::AUTO && voiceActive) {
    gSentient.renderCharacter(gDisplay, gState, perf, theme, now);
  } else if (gState.displayMode == aria::DisplayMode::AUTO && hasMusic) {
    gDash.renderMusic(gDisplay, gState, theme, now);
  } else if (gState.displayMode == aria::DisplayMode::SYSTEM_STATUS && now < gState.systemUntilMs) {
    gDash.renderSystemStatus(gDisplay, gState, theme, now);
  } else {
    gSentient.renderCharacter(gDisplay, gState, perf, theme, now);
  }

  gDiag.recordFrameMetrics(millis() - renderStart, gDisplay.lastTransferUs());
}
