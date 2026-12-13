#pragma once
#include <Arduino.h>
#include "../config/BoardConfig.h"

namespace aria {

enum class AudioMode : uint8_t {
  IDLE = 0,
  MIC_RX = 1,
  SPK_TX = 2,
};

struct AudioCapabilityStatus {
  bool micPinReserved = kBoard.micHardwarePresent;
  bool spkPinReserved = kBoard.spkHardwarePresent;
  bool micInitialized = false;
  bool spkInitialized = false;
  bool micTested = false;
  bool spkTested = false;
  bool micMuted = false;
  bool spkMuted = false;
  AudioMode activeMode = AudioMode::IDLE;
  uint32_t sampleRateHz = 16000;
  uint8_t bitsPerSample = 16;
  uint8_t volumePct = 25;
  float maxSafeGain = 0.25f;      // Default safe gain for 0.5W 8-ohm speaker
  float hardCeilingGain = 0.35f;  // Firmware-enforced safety ceiling
};

struct MicDiagnostics {
  uint32_t totalSamples = 0;
  uint32_t chunksCaptured = 0;
  uint32_t overruns = 0;
  uint32_t clippedSamples = 0;
  float lastRms = 0.0f;         // 0.0 .. 1.0
  float lastPeak = 0.0f;        // 0.0 .. 1.0
  float noiseFloorRms = 0.0f;
  float clippingPct = 0.0f;
  uint32_t actualSampleRateHz = 0;
};

struct SpkDiagnostics {
  uint32_t totalSamplesPlayed = 0;
  uint32_t chunksPlayed = 0;
  uint32_t underruns = 0;
  float lastRms = 0.0f;         // 0.0 .. 1.0
  float lastPeak = 0.0f;        // 0.0 .. 1.0
  bool isPlaying = false;
};

} // namespace aria
