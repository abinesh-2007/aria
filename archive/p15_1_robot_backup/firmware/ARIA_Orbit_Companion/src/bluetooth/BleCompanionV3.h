#pragma once
#include <Arduino.h>
#include "../character/CharacterState.h"
#include "../navigation/CircularNavRenderer.h"
#include "../audio/I2sAudioEngine.h"
#include "../audio/VoiceLinkTransport.h"

namespace aria {

#define ARIA_BLE_DEVICE_NAME   "ARIA-Orbit"
#define ARIA_BLE_SERVICE_UUID  "b3a10001-7c9b-4a28-9f6b-55e5f8020001"
#define ARIA_BLE_WRITE_UUID    "b3a10002-7c9b-4a28-9f6b-55e5f8020001"
#define ARIA_BLE_MAP_UUID      "b3a10003-7c9b-4a28-9f6b-55e5f8020001"
#define ARIA_BLE_CAP_UUID      "b3a10004-7c9b-4a28-9f6b-55e5f8020001"

constexpr uint8_t PKT_FRAME_START  = 0x01;
constexpr uint8_t PKT_FRAME_CHUNK  = 0x02;
constexpr uint8_t PKT_FRAME_COMMIT = 0x03;
constexpr uint8_t PKT_NAV_STOP     = 0x04;
constexpr uint8_t PKT_CAP_REQ      = 0x05;
constexpr uint8_t PKT_NAV_VECTOR   = 0x10;

constexpr uint8_t RESP_CAP         = 0x81;
constexpr uint8_t RESP_ACK         = 0x82;
constexpr uint8_t RESP_VOICELINK   = 0x83;
constexpr uint8_t RESP_BLE_CHALLENGE = 0x84;
constexpr uint8_t RESP_SOFTAP_INFO = 0x85;
constexpr uint8_t RESP_DIAG_STATS  = 0x86;

constexpr uint8_t ACK_OK             = 0;
constexpr uint8_t ACK_CRC_ERR        = 1;
constexpr uint8_t ACK_INCOMPLETE     = 2;
constexpr uint8_t ACK_FRAME_MISMATCH = 3;
constexpr uint8_t ACK_LEN_ERR        = 4;
constexpr uint8_t ACK_TIMEOUT        = 5;

class BleCompanionV3 {
public:
  void begin();
  void attachAudio(I2sAudioEngine* audio, VoiceLinkTransport* voiceLink) {
    _audio = audio;
    _voiceLink = voiceLink;
  }
  void poll(CompanionRuntimeState& state, NavVectorFrame& navVec, uint32_t nowMs);
  void sendVoiceLinkStatus();

  bool hasLegacyV2Frame() const { return _navV2Valid; }
  const uint8_t* legacyV2Frame() const { return _navV2ActiveBuf; }
  uint32_t lastValidNavMs() const { return _lastValidNavMs; }

  void expireStale(CompanionRuntimeState& state, NavVectorFrame& navVec, uint32_t nowMs);
  void applyTextCommand(const char* line, CompanionRuntimeState& state, NavVectorFrame& navVec, uint32_t nowMs);

private:
  void sendCapabilityResponse();
  void sendBleChallenge();
  void sendSoftApInfo();
  void sendDiagStats();
  void sendAckResponse(uint16_t frameId, uint8_t status);
  void clearActiveNavigation(NavVectorFrame& navVec);

  uint8_t _navV2ActiveBuf[1024] = {0};
  bool _navV2Valid = false;
  uint32_t _lastValidNavMs = 0;
  I2sAudioEngine* _audio = nullptr;
  VoiceLinkTransport* _voiceLink = nullptr;
};

} // namespace aria
