#pragma once
#include <Arduino.h>
#include "../character/CharacterState.h"
#include "../navigation/CircularNavRenderer.h"
#include "../display/DisplayDriver.h"
#include "../bluetooth/BleCompanionV3.h"
#include "../audio/I2sAudioEngine.h"
#include "../audio/VoiceLinkTransport.h"

namespace aria {

class SerialShowcase {
public:
  void attachAudio(I2sAudioEngine* audio, VoiceLinkTransport* voiceLink) {
    _audio = audio;
    _voiceLink = voiceLink;
  }

  void pollSerial(DisplayDriver& drv,
                  BleCompanionV3& ble,
                  CompanionRuntimeState& state,
                  NavVectorFrame& navVec,
                  uint32_t nowMs);

  void stepShowcase(CompanionRuntimeState& state,
                    NavVectorFrame& navVec,
                    uint32_t nowMs);

  void recordFrameMetrics(uint32_t frameMs, uint32_t spiUs);

private:
  char _line[128] = {0};
  size_t _len = 0;
  uint32_t _lastMetricFrameMs = 0;
  uint32_t _lastMetricSpiUs = 0;
  I2sAudioEngine* _audio = nullptr;
  VoiceLinkTransport* _voiceLink = nullptr;
};

} // namespace aria
