#include "BleCompanionV3.h"
#include "../config/BoardConfig.h"
#include "../expressions/ExpressionCatalog.h"
#include "../sequences/CinematicSequences.h"
#include "../themes/ColorPalette.h"
#include "../audio/AudioCapability.h"
#include "../animation/EasingAndMath.h"

#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>

namespace aria {

static BLEServer* sServer = nullptr;
static BLECharacteristic* sWriteChar = nullptr;
static BLECharacteristic* sMapChar = nullptr;
static BLECharacteristic* sCapChar = nullptr;

static volatile bool sBleConnected = false;
static volatile bool sNeedRestartAdv = false;
static uint32_t sAdvRestartAtMs = 0;

static portMUX_TYPE sRxMux = portMUX_INITIALIZER_UNLOCKED;
static char sRxBuf[256];
static size_t sRxLen = 0;
static bool sRxOverflow = false;
static char sPendingCmd[256];
static volatile bool sHasPendingCmd = false;

static portMUX_TYPE sNavMux = portMUX_INITIALIZER_UNLOCKED;
static uint8_t sV2Staging[1024];
static uint8_t sV2ActiveCopy[1024];
static uint8_t sChunkMask[64];
static bool sV2InProg = false;
static uint16_t sV2FrameId = 0;
static uint8_t sV2TotalChunks = 0, sV2NextChunk = 0;
static uint16_t sV2ExpectedBytes = 0;
static uint32_t sV2ExpectedCrc = 0;
static uint32_t sV2StartMs = 0;
static size_t sV2Cursor = 0;
static volatile bool sV2Committed = false;
static volatile bool sV2StopReq = false;

static NavVectorFrame sPendingVec;
static volatile bool sHasPendingVec = false;

static volatile bool sPendingCap = false;
static volatile bool sPendingAck = false;
static volatile uint16_t sAckFrameId = 0;
static volatile uint8_t sAckStatus = 0;
static volatile uint32_t sLastNavValidMs = 0;
static bool sBleSessionAuth = false;
static uint8_t sBleNonce[16] = {0};

static uint16_t readU16LE(const uint8_t* p) {
  return static_cast<uint16_t>(p[0]) | (static_cast<uint16_t>(p[1]) << 8);
}
static int16_t readI16LE(const uint8_t* p) {
  return static_cast<int16_t>(readU16LE(p));
}
static uint32_t readU32LE(const uint8_t* p) {
  return static_cast<uint32_t>(p[0]) | (static_cast<uint32_t>(p[1]) << 8) |
         (static_cast<uint32_t>(p[2]) << 16) | (static_cast<uint32_t>(p[3]) << 24);
}
static uint32_t crc32Ieee(const uint8_t* data, size_t len) {
  uint32_t crc = 0xFFFFFFFFu;
  for (size_t i = 0; i < len; ++i) {
    crc ^= data[i];
    for (int b = 0; b < 8; ++b) {
      crc = (crc & 1u) ? ((crc >> 1) ^ 0xEDB88320u) : (crc >> 1);
    }
  }
  return ~crc;
}

class ServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer*) override {
    sBleConnected = true;
    sNeedRestartAdv = false;
  }
  void onDisconnect(BLEServer*) override {
    sBleConnected = false;
    sNeedRestartAdv = true;
    sAdvRestartAtMs = millis() + 150;
    portENTER_CRITICAL(&sNavMux);
    sV2InProg = false;
    sV2StopReq = true;
    portEXIT_CRITICAL(&sNavMux);
  }
};

class WriteCharCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* c) override {
    std::string val = c->getValue();
    if (val.empty()) return;
    portENTER_CRITICAL(&sRxMux);
    for (size_t i = 0; i < val.size(); ++i) {
      char ch = val[i];
      if (ch == '\n' || ch == '\r') {
        if (!sRxOverflow && sRxLen > 0) {
          sRxBuf[sRxLen] = '\0';
          memcpy(sPendingCmd, sRxBuf, sRxLen + 1);
          sHasPendingCmd = true;
        }
        sRxLen = 0; sRxOverflow = false;
      } else if (sRxLen + 1 < sizeof(sRxBuf)) {
        sRxBuf[sRxLen++] = ch;
      } else {
        sRxOverflow = true;
      }
    }
    portEXIT_CRITICAL(&sRxMux);
  }
};

class MapCharCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* c) override {
    std::string val = c->getValue();
    if (val.empty()) return;
    const uint8_t* d = reinterpret_cast<const uint8_t*>(val.data());
    size_t len = val.size();
    uint8_t pktType = d[0];

    if (pktType == PKT_CAP_REQ) {
      sPendingCap = true;
      return;
    }
    if (pktType == PKT_NAV_STOP) {
      portENTER_CRITICAL(&sNavMux);
      sV2InProg = false;
      sV2StopReq = true;
      portEXIT_CRITICAL(&sNavMux);
      return;
    }
    if (pktType == PKT_NAV_VECTOR) {
      // Compact V3 circular vector navigation packet
      if (len < 16) return;
      NavVectorFrame f;
      uint16_t seqId = readU16LE(d + 2);
      uint8_t flags = d[4];
      f.active = (flags & 0x01) != 0;
      f.routeAvailable = (flags & 0x02) != 0;
      f.offRoute = (flags & 0x04) != 0;
      f.gpsLost = (flags & 0x08) != 0;
      f.arrived = (flags & 0x10) != 0;
      f.rerouting = (flags & 0x20) != 0;
      f.isDemoFixture = (flags & 0x40) != 0;
      f.maneuverCode = d[5];
      f.headingDeg = readI16LE(d + 6);
      f.speedKmh = readI16LE(d + 8);
      f.distanceM = readU32LE(d + 10);
      f.lastSeqId = seqId;
      size_t idx = 14;
      uint8_t rc = d[idx++];
      f.roadCount = min(rc, kMaxNavRoads);
      for (uint8_t r = 0; r < rc; ++r) {
        if (idx >= len) break;
        uint8_t pc = d[idx++];
        uint8_t keep = min(pc, kMaxRoadPts);
        if (r < kMaxNavRoads) f.roads[r].pointCount = keep;
        for (uint8_t p = 0; p < pc; ++p) {
          if (idx + 2 > len) break;
          int8_t rx = static_cast<int8_t>(d[idx++]);
          int8_t ry = static_cast<int8_t>(d[idx++]);
          if (r < kMaxNavRoads && p < kMaxRoadPts) {
            f.roads[r].xs[p] = rx;
            f.roads[r].ys[p] = ry;
          }
        }
      }
      if (idx < len) {
        uint8_t rpc = d[idx++];
        f.routePointCount = min(rpc, kMaxRoutePts);
        for (uint8_t p = 0; p < rpc; ++p) {
          if (idx + 2 > len) break;
          int8_t rx = static_cast<int8_t>(d[idx++]);
          int8_t ry = static_cast<int8_t>(d[idx++]);
          if (p < kMaxRoutePts) {
            f.routeXs[p] = rx;
            f.routeYs[p] = ry;
          }
        }
      }
      if (idx < len) {
        uint8_t lblLen = d[idx++];
        size_t copyLen = min(static_cast<size_t>(lblLen), min(len - idx, sizeof(f.maneuverLabel) - 1));
        memcpy(f.maneuverLabel, d + idx, copyLen);
        f.maneuverLabel[copyLen] = '\0';
      }
      f.lastValidMs = millis();
      portENTER_CRITICAL(&sNavMux);
      sPendingVec = f;
      sHasPendingVec = true;
      sLastNavValidMs = f.lastValidMs;
      sAckFrameId = seqId; sAckStatus = ACK_OK; sPendingAck = true;
      portEXIT_CRITICAL(&sNavMux);
      return;
    }

    // Legacy V2 1024B monochrome framebuffer assembly
    if (pktType == PKT_FRAME_START && len >= 12) {
      uint16_t fid = readU16LE(d + 2);
      uint16_t totBytes = readU16LE(d + 4);
      uint8_t totChunks = d[6];
      uint32_t crc = readU32LE(d + 8);
      if (totBytes != 1024 || totChunks == 0 || totChunks > 64) {
        sAckFrameId = fid; sAckStatus = ACK_LEN_ERR; sPendingAck = true; return;
      }
      portENTER_CRITICAL(&sNavMux);
      sV2InProg = true; sV2FrameId = fid; sV2ExpectedBytes = totBytes;
      sV2TotalChunks = totChunks; sV2NextChunk = 0; sV2Cursor = 0;
      sV2ExpectedCrc = crc; sV2StartMs = millis();
      memset(sChunkMask, 0, sizeof(sChunkMask));
      portEXIT_CRITICAL(&sNavMux);
    } else if (pktType == PKT_FRAME_CHUNK && len > 4) {
      uint8_t chunkIdx = d[1];
      uint16_t fid = readU16LE(d + 2);
      size_t payLen = len - 4;
      portENTER_CRITICAL(&sNavMux);
      if (sV2InProg && fid == sV2FrameId && chunkIdx == sV2NextChunk && sV2Cursor + payLen <= 1024) {
        memcpy(sV2Staging + sV2Cursor, d + 4, payLen);
        sV2Cursor += payLen;
        sChunkMask[chunkIdx] = 1;
        sV2NextChunk++;
      }
      portEXIT_CRITICAL(&sNavMux);
    } else if (pktType == PKT_FRAME_COMMIT && len >= 7) {
      uint16_t fid = readU16LE(d + 1);
      uint32_t crc = readU32LE(d + 3);
      portENTER_CRITICAL(&sNavMux);
      bool ok = sV2InProg && fid == sV2FrameId && sV2Cursor == 1024 && crc == sV2ExpectedCrc;
      if (ok && crc32Ieee(sV2Staging, 1024) == crc) {
        memcpy(sV2ActiveCopy, sV2Staging, 1024);
        sV2Committed = true;
        sLastNavValidMs = millis();
        sAckFrameId = fid; sAckStatus = ACK_OK; sPendingAck = true;
      } else {
        sAckFrameId = fid; sAckStatus = ACK_CRC_ERR; sPendingAck = true;
      }
      sV2InProg = false;
      portEXIT_CRITICAL(&sNavMux);
    }
  }
};

void BleCompanionV3::begin() {
  BLEDevice::init(ARIA_BLE_DEVICE_NAME);
  BLEDevice::setMTU(185);
  sServer = BLEDevice::createServer();
  sServer->setCallbacks(new ServerCallbacks());
  BLEService* svc = sServer->createService(ARIA_BLE_SERVICE_UUID);

  sWriteChar = svc->createCharacteristic(ARIA_BLE_WRITE_UUID, BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR);
  sWriteChar->setCallbacks(new WriteCharCallbacks());
  sWriteChar->addDescriptor(new BLE2902());

  sMapChar = svc->createCharacteristic(ARIA_BLE_MAP_UUID, BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR);
  sMapChar->setCallbacks(new MapCharCallbacks());
  sMapChar->addDescriptor(new BLE2902());

  sCapChar = svc->createCharacteristic(ARIA_BLE_CAP_UUID, BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_NOTIFY);
  sCapChar->addDescriptor(new BLE2902());

  svc->start();
  BLEAdvertising* adv = BLEDevice::getAdvertising();
  adv->addServiceUUID(ARIA_BLE_SERVICE_UUID);
  adv->setScanResponse(true);
  BLEDevice::startAdvertising();
}

void BleCompanionV3::sendCapabilityResponse() {
  if (!sCapChar) return;
  AudioCapabilityStatus aud = _audio ? _audio->status() : AudioCapabilityStatus{};
  uint8_t resp[16];
  resp[0] = RESP_CAP;
  resp[1] = 3; // Protocol Version 3
  resp[2] = static_cast<uint8_t>(min<uint16_t>(240, kBoard.width));
  resp[3] = static_cast<uint8_t>(min<uint16_t>(240, kBoard.height));
  resp[4] = 0x03 | (kBoard.isColor565 ? 0x04 : 0x00) | 0x08 | 0x10 | (aud.micPinReserved ? 0x20 : 0x00);
  resp[5] = 0x00; resp[6] = 0x04; // 1024 LE (V2 fallback compat)
  resp[7] = static_cast<uint8_t>(kBoard.displayType);
  resp[8] = kExpressionCount;
  resp[9] = kThemeCount;
  resp[10] = static_cast<uint8_t>(ConceptId::CONCEPT_COUNT);
  resp[11] = kSequenceCount;
  resp[12] = (aud.micPinReserved ? 0x01 : 0) | (aud.spkPinReserved ? 0x02 : 0) |
             (aud.micInitialized ? 0x04 : 0) | (aud.spkInitialized ? 0x08 : 0) |
             (aud.micTested ? 0x10 : 0) | (aud.spkTested ? 0x20 : 0) |
             ((_voiceLink && _voiceLink->isClientAuthenticated()) ? 0x40 : 0) |
             (sBleSessionAuth ? 0x80 : 0);
  resp[13] = 3; resp[14] = 2; resp[15] = 0; // FW v3.2.0 (P15 Seamless Intelligence)
  sCapChar->setValue(resp, sizeof(resp));
  sCapChar->notify();
  sendBleChallenge();
}

void BleCompanionV3::sendBleChallenge() {
  if (!sCapChar || !sBleConnected) return;
  esp_fill_random(sBleNonce, sizeof(sBleNonce));
  uint8_t msg[17];
  msg[0] = RESP_BLE_CHALLENGE;
  memcpy(msg + 1, sBleNonce, 16);
  sCapChar->setValue(msg, sizeof(msg));
  sCapChar->notify();
}

void BleCompanionV3::sendVoiceLinkStatus() {
  if (!sCapChar || !sBleConnected) return;
  AudioCapabilityStatus aud = _audio ? _audio->status() : AudioCapabilityStatus{};
  uint8_t net = _voiceLink ? static_cast<uint8_t>(_voiceLink->netState()) : 0;
  uint32_t ip = _voiceLink ? _voiceLink->localIpU32() : 0;
  uint8_t flags = (aud.micPinReserved ? 0x01 : 0) |
                  (aud.spkPinReserved ? 0x02 : 0) |
                  (aud.micInitialized ? 0x04 : 0) |
                  (aud.spkInitialized ? 0x08 : 0) |
                  (aud.micMuted ? 0x10 : 0) |
                  (aud.spkMuted ? 0x20 : 0) |
                  ((_voiceLink && _voiceLink->hasLinkKey()) ? 0x40 : 0) |
                  ((_voiceLink && _voiceLink->isClientAuthenticated()) ? 0x80 : 0);
  uint16_t micRms = _audio ? static_cast<uint16_t>(min(1000.0f, _audio->micDiag().lastRms * 1000.0f)) : 0;
  uint8_t resp[12];
  resp[0] = RESP_VOICELINK;
  resp[1] = net;
  resp[2] = flags;
  resp[3] = aud.volumePct;
  resp[4] = static_cast<uint8_t>(ip & 0xFF);
  resp[5] = static_cast<uint8_t>((ip >> 8) & 0xFF);
  resp[6] = static_cast<uint8_t>((ip >> 16) & 0xFF);
  resp[7] = static_cast<uint8_t>((ip >> 24) & 0xFF);
  resp[8] = static_cast<uint8_t>(kVoiceLinkTcpPort & 0xFF);
  resp[9] = static_cast<uint8_t>((kVoiceLinkTcpPort >> 8) & 0xFF);
  resp[10] = static_cast<uint8_t>(micRms & 0xFF);
  resp[11] = static_cast<uint8_t>((micRms >> 8) & 0xFF);
  sCapChar->setValue(resp, sizeof(resp));
  sCapChar->notify();
}

void BleCompanionV3::sendAckResponse(uint16_t frameId, uint8_t status) {
  if (!sCapChar) return;
  uint8_t resp[4] = {RESP_ACK, static_cast<uint8_t>(frameId & 0xFF), static_cast<uint8_t>(frameId >> 8), status};
  sCapChar->setValue(resp, sizeof(resp));
  sCapChar->notify();
}

void BleCompanionV3::sendSoftApInfo() {
  if (!sCapChar || !sBleConnected || !_voiceLink) return;
  const char* ssid = _voiceLink->softApSsid();
  size_t ssidLen = strlen(ssid);
  if (ssidLen > 32) ssidLen = 32;
  char apPass[17] = {0};
  _voiceLink->getSoftApPass(apPass, sizeof(apPass));
  size_t passLen = strlen(apPass);
  if (passLen == 0 || passLen > 16) return;

  uint32_t ip = _voiceLink->localIpU32();
  uint8_t resp[96];
  size_t pos = 0;
  resp[pos++] = RESP_SOFTAP_INFO;
  resp[pos++] = static_cast<uint8_t>(ip & 0xFF);
  resp[pos++] = static_cast<uint8_t>((ip >> 8) & 0xFF);
  resp[pos++] = static_cast<uint8_t>((ip >> 16) & 0xFF);
  resp[pos++] = static_cast<uint8_t>((ip >> 24) & 0xFF);
  resp[pos++] = static_cast<uint8_t>(kVoiceLinkTcpPort & 0xFF);
  resp[pos++] = static_cast<uint8_t>((kVoiceLinkTcpPort >> 8) & 0xFF);
  resp[pos++] = static_cast<uint8_t>(ssidLen);
  memcpy(resp + pos, ssid, ssidLen);
  pos += ssidLen;
  const size_t aadLen = pos;

  uint8_t* noncePtr = resp + pos;
  pos += 12;
  resp[pos++] = static_cast<uint8_t>(passLen);
  uint8_t* cipherPtr = resp + pos;
  pos += passLen;
  uint8_t* tagPtr = resp + pos;
  pos += 16;

  if (!_voiceLink->encryptSoftApPassAead(apPass, passLen, resp, aadLen, noncePtr, cipherPtr, tagPtr)) {
    memset(apPass, 0, sizeof(apPass));
    return;
  }
  memset(apPass, 0, sizeof(apPass));
  sCapChar->setValue(resp, pos);
  sCapChar->notify();
}

void BleCompanionV3::sendDiagStats() {
  if (!sCapChar || !sBleConnected) return;
  uint32_t freeHeap = ESP.getFreeHeap();
  uint32_t maxBlock = ESP.getMaxAllocHeap();
  uint32_t micSamples = _audio ? _audio->micDiag().totalSamples : 0;
  uint32_t spkSamples = _audio ? _audio->spkDiag().totalSamplesPlayed : 0;
  uint32_t spkUnder = _audio ? _audio->spkDiag().underruns : 0;
  uint32_t micOver = _audio ? _audio->micDiag().overruns : 0;
  uint32_t txBytes = _voiceLink ? _voiceLink->bytesSent() : 0;
  uint32_t rxBytes = _voiceLink ? _voiceLink->bytesReceived() : 0;
  uint32_t drops = _voiceLink ? _voiceLink->droppedPackets() : 0;
  uint32_t authFails = _voiceLink ? _voiceLink->authFailures() : 0;

  uint8_t resp[41];
  resp[0] = RESP_DIAG_STATS;
  auto putU32 = [&](size_t off, uint32_t v) {
    resp[off + 0] = static_cast<uint8_t>(v & 0xFF);
    resp[off + 1] = static_cast<uint8_t>((v >> 8) & 0xFF);
    resp[off + 2] = static_cast<uint8_t>((v >> 16) & 0xFF);
    resp[off + 3] = static_cast<uint8_t>((v >> 24) & 0xFF);
  };
  putU32(1, freeHeap);
  putU32(5, maxBlock);
  putU32(9, micSamples);
  putU32(13, spkSamples);
  putU32(17, spkUnder);
  putU32(21, micOver);
  putU32(25, txBytes);
  putU32(29, rxBytes);
  putU32(33, drops);
  putU32(37, authFails);
  sCapChar->setValue(resp, sizeof(resp));
  sCapChar->notify();
}

void BleCompanionV3::clearActiveNavigation(NavVectorFrame& navVec) {
  navVec.active = false;
  navVec.routeAvailable = false;
  navVec.roadCount = 0;
  navVec.routePointCount = 0;
  _navV2Valid = false;
  _lastValidNavMs = 0;
}

void BleCompanionV3::expireStale(CompanionRuntimeState& state, NavVectorFrame& navVec, uint32_t nowMs) {
  if (state.bleConnected && state.lastBatteryMs > 0 && (nowMs - state.lastBatteryMs > kStalePhoneMs)) {
    state.phoneBatteryPct = -1;
    state.phoneCharging = false;
  }
  if (state.mediaStatus != MediaStatus::STOPPED && state.lastMediaMs > 0 && (nowMs - state.lastMediaMs > kStalePhoneMs)) {
    state.mediaStatus = MediaStatus::STOPPED;
    state.mediaTitle[0] = '\0';
    state.mediaArtist[0] = '\0';
  }
  if ((navVec.active || _navV2Valid) && !navVec.isDemoFixture && _lastValidNavMs > 0 && (nowMs - _lastValidNavMs > kStaleNavMs)) {
    clearActiveNavigation(navVec);
  }
}

void BleCompanionV3::applyTextCommand(const char* raw, CompanionRuntimeState& s, NavVectorFrame& navVec, uint32_t nowMs) {
  if (!raw || !raw[0]) return;
  char cmd[256];
  strncpy(cmd, raw, sizeof(cmd) - 1);
  cmd[sizeof(cmd) - 1] = '\0';
  s.lastInteractionMs = nowMs;

  if (strncmp(cmd, "B|", 2) == 0) {
    char* bar = strchr(cmd + 2, '|');
    if (bar) {
      *bar = '\0';
      s.phoneBatteryPct = static_cast<int8_t>(constrain(atoi(cmd + 2), 0, 100));
      s.phoneCharging = (atoi(bar + 1) != 0);
      s.lastBatteryMs = nowMs;
    }
  } else if (strncmp(cmd, "M|", 2) == 0) {
    char* f[6] = {nullptr}; int count = 0;
    char* p = cmd + 2;
    f[count++] = p;
    while (*p && count < 6) {
      if (*p == '|') { *p = '\0'; f[count++] = p + 1; }
      p++;
    }
    if (count >= 1) {
      char st = f[0][0];
      s.mediaStatus = (st == 'P') ? MediaStatus::PLAYING : (st == 'A' ? MediaStatus::PAUSED : MediaStatus::STOPPED);
      s.mediaPosMs = (count >= 2) ? static_cast<uint32_t>(strtoul(f[1], nullptr, 10)) : 0;
      s.mediaDurMs = (count >= 3) ? static_cast<uint32_t>(strtoul(f[2], nullptr, 10)) : 0;
      if (s.mediaStatus == MediaStatus::STOPPED) {
        s.mediaTitle[0] = '\0'; s.mediaArtist[0] = '\0';
      } else {
        strncpy(s.mediaTitle, (count >= 4 && f[3]) ? f[3] : "", sizeof(s.mediaTitle) - 1);
        strncpy(s.mediaArtist, (count >= 5 && f[4]) ? f[4] : "", sizeof(s.mediaArtist) - 1);
      }
      s.lastMediaMs = nowMs;
    }
  } else if (strncmp(cmd, "V|", 2) == 0) {
    char m = static_cast<char>(toupper(static_cast<unsigned char>(cmd[2])));
    s.showcaseMode = false;
    if (m == 'F') s.displayMode = DisplayMode::FACE;
    else if (m == 'M') s.displayMode = DisplayMode::MUSIC_DASHBOARD;
    else if (m == 'C') s.displayMode = DisplayMode::MUSIC_COMPANION;
    else if (m == 'N') s.displayMode = DisplayMode::NAVIGATION;
    else if (m == 'K') s.displayMode = DisplayMode::CLOCK;
    else if (m == 'B') s.displayMode = DisplayMode::BATTERY;
    else s.displayMode = DisplayMode::AUTO;
  } else if (strncmp(cmd, "F|", 2) == 0 || strncmp(cmd, "E|", 2) == 0) {
    char* bar = strchr(cmd + 2, '|');
    if (bar) {
      *bar = '\0';
      s.expressionIntensity = clampf(static_cast<float>(atoi(bar + 1)) / 100.0f, 0.1f, 1.25f);
    }
    int8_t idx = findExpressionIndex(cmd + 2);
    if (idx >= 0) {
      s.prevExpressionIdx = s.expressionIdx;
      s.expressionIdx = static_cast<uint8_t>(idx);
      s.transitionStartMs = nowMs;
      s.transitionDurationMs = s.reducedMotion ? 220 : 580;
      s.expressionStartMs = nowMs;
      s.sequenceIdx = -1;
      s.showcaseMode = false;
    }
  } else if (strncmp(cmd, "A|", 2) == 0) {
    s.speechAmplitude = static_cast<int8_t>(constrain(atoi(cmd + 2), 0, 100));
    s.speechAmplitudeMs = nowMs;
  } else if (strncmp(cmd, "T|", 2) == 0) {
    int8_t tid = findThemeIndex(cmd + 2);
    if (tid >= 0) s.themeIdx = static_cast<uint8_t>(tid);
  } else if (strncmp(cmd, "C|", 2) == 0) {
    for (uint8_t i = 0; i < static_cast<uint8_t>(ConceptId::CONCEPT_COUNT); ++i) {
      if (strcasecmp(kConceptNames[i], cmd + 2) == 0) { s.conceptId = static_cast<ConceptId>(i); break; }
    }
  } else if (strncmp(cmd, "S|", 2) == 0) {
    int8_t sid = findSequenceIndex(cmd + 2);
    if (sid >= 0) { s.sequenceIdx = sid; s.sequenceLoop = false; s.sequenceStartMs = nowMs; }
  } else if (strncmp(cmd, "Y|", 2) == 0) {
    if (strcasecmp(cmd + 2, "idle") == 0) s.activityIdx = 0;
    else {
      int8_t aid = findExpressionIndex(cmd + 2);
      if (aid >= 0) s.activityIdx = static_cast<uint8_t>(aid);
    }
  } else if (strncmp(cmd, "G|", 2) == 0) {
    char* bar = strchr(cmd + 2, '|');
    if (bar) {
      *bar = '\0';
      s.gazeX = clampf(static_cast<float>(atoi(cmd + 2)) / 100.0f, -1.0f, 1.0f);
      s.gazeY = clampf(static_cast<float>(atoi(bar + 1)) / 100.0f, -1.0f, 1.0f);
    }
  } else if (strncmp(cmd, "H|", 2) == 0) {
    s.haloIntensity = clampf(static_cast<float>(atoi(cmd + 2)) / 100.0f, 0.0f, 1.0f);
  } else if (strncmp(cmd, "L|", 2) == 0) {
    s.brightnessPct = static_cast<uint8_t>(constrain(atoi(cmd + 2), 5, 100));
  } else if (strncmp(cmd, "R|", 2) == 0) {
    s.reducedMotion = (atoi(cmd + 2) != 0);
  } else if (strncmp(cmd, "K|", 2) == 0) {
    char* bar = strchr(cmd + 2, '|');
    if (bar) {
      *bar = '\0';
      s.syncedEpochSec = strtoull(cmd + 2, nullptr, 10);
      s.tzOffsetMin = static_cast<int16_t>(atoi(bar + 1));
      s.clockSyncMillis = nowMs;
      s.hasClockSync = true;
    }
  } else if (strncmp(cmd, "D|", 2) == 0) {
    if (strcasecmp(cmd + 2, "showcase") == 0) {
      s.showcaseMode = true; s.showcaseStartMs = nowMs;
    } else if (strcasecmp(cmd + 2, "stop") == 0) {
      s.showcaseMode = false; clearActiveNavigation(navVec);
    }
  } else if (strncmp(cmd, "VL|", 3) == 0 && _audio && _voiceLink) {
    const char* sub = cmd + 3;
    if (strncmp(sub, "AUTH|", 5) == 0) {
      if (_voiceLink->verifyBleAuthHex(sub + 5, sBleNonce, sizeof(sBleNonce))) {
        sBleSessionAuth = true;
      }
      sendVoiceLinkStatus();
      return;
    }
    if (strncmp(sub, "KEY|", 4) == 0) {
      bool wasEmpty = !_voiceLink->hasLinkKey();
      if (_voiceLink->setLinkKeyHex(sub + 4) && wasEmpty) {
        sBleSessionAuth = true;
      }
      sendVoiceLinkStatus();
      return;
    }
    if (strcmp(sub, "NET|STATUS") == 0) {
      sendVoiceLinkStatus();
      return;
    }
    // Enforce BLE session authentication for sensitive VoiceLink & Wi-Fi commands
    if (_voiceLink->hasLinkKey() && !sBleSessionAuth) {
      _voiceLink->recordAuthFailure();
      sendBleChallenge();
      return;
    }
    if (strncmp(sub, "WIFI|", 5) == 0) {
      char buf[160];
      strncpy(buf, sub + 5, sizeof(buf) - 1);
      buf[sizeof(buf) - 1] = '\0';
      char* bar = strchr(buf, '|');
      if (bar) {
        *bar = '\0';
        _voiceLink->setWifiCredentials(buf, bar + 1);
      } else {
        _voiceLink->setWifiCredentials(buf, "");
      }
      sendVoiceLinkStatus();
    } else if (strcmp(sub, "NET|AP") == 0) {
      _voiceLink->startSoftAp();
      sendVoiceLinkStatus();
      sendSoftApInfo();
    } else if (strcmp(sub, "AP|INFO") == 0) {
      sendSoftApInfo();
    } else if (strcmp(sub, "DIAG|GET") == 0) {
      sendDiagStats();
    } else if (strncmp(sub, "TFT|", 4) == 0) {
      strncpy(s.pendingTftTest, sub + 4, sizeof(s.pendingTftTest) - 1);
      s.pendingTftTest[sizeof(s.pendingTftTest) - 1] = '\0';
    } else if (strcmp(sub, "NET|OFF") == 0) {
      _voiceLink->disconnectWifi();
      sendVoiceLinkStatus();
    } else if (strncmp(sub, "MIC|START|", 10) == 0) {
      uint32_t sid = static_cast<uint32_t>(strtoul(sub + 10, nullptr, 10));
      _voiceLink->startMicSession(sid, *_audio, s, nowMs);
      sendVoiceLinkStatus();
    } else if (strncmp(sub, "MIC|STOP|", 9) == 0) {
      uint32_t sid = static_cast<uint32_t>(strtoul(sub + 9, nullptr, 10));
      _voiceLink->stopMicSession(sid, *_audio, s);
      sendVoiceLinkStatus();
    } else if (strncmp(sub, "SPK|START|", 10) == 0) {
      uint32_t sid = static_cast<uint32_t>(strtoul(sub + 10, nullptr, 10));
      _voiceLink->startSpkSession(sid, *_audio, s, nowMs);
      sendVoiceLinkStatus();
    } else if (strncmp(sub, "SPK|STOP|", 9) == 0) {
      uint32_t sid = static_cast<uint32_t>(strtoul(sub + 9, nullptr, 10));
      _voiceLink->stopSpkSession(sid, *_audio, s, true);
      sendVoiceLinkStatus();
    } else if (strncmp(sub, "CANCEL|", 7) == 0) {
      (void)sub;
      _voiceLink->cancelAll(*_audio, s);
      sendVoiceLinkStatus();
    } else if (strncmp(sub, "VOL|", 4) == 0) {
      _audio->setVolumePct(static_cast<uint8_t>(atoi(sub + 4)));
      sendVoiceLinkStatus();
    } else if (strncmp(sub, "MUTE|MIC|", 9) == 0) {
      _audio->setMicMuted(atoi(sub + 9) != 0);
      sendVoiceLinkStatus();
    } else if (strncmp(sub, "MUTE|SPK|", 9) == 0) {
      _audio->setSpkMuted(atoi(sub + 9) != 0);
      sendVoiceLinkStatus();
    } else if (strcmp(sub, "TEST|MIC") == 0) {
      _audio->startMicCapture();
      sendVoiceLinkStatus();
    } else if (strcmp(sub, "TEST|MIC|STOP") == 0) {
      _audio->stopMicCapture();
      sendVoiceLinkStatus();
    } else if (strcmp(sub, "TEST|SPK") == 0) {
      _audio->startSafeTestTone(400, 440);
      sendVoiceLinkStatus();
    }
  }
}

void BleCompanionV3::poll(CompanionRuntimeState& state, NavVectorFrame& navVec, uint32_t nowMs) {
  bool wasConnected = state.bleConnected;
  state.bleConnected = sBleConnected;

  if (!wasConnected && state.bleConnected) {
    state.bleConnectedMs = nowMs;
    sBleSessionAuth = false;
    sPendingCap = true;
    int8_t sid = findSequenceIndex("connection_ritual");
    if (sid >= 0) { state.sequenceIdx = sid; state.sequenceStartMs = nowMs; state.sequenceLoop = false; }
  } else if (wasConnected && !state.bleConnected) {
    sBleSessionAuth = false;
    state.phoneBatteryPct = -1;
    state.phoneCharging = false;
    state.mediaStatus = MediaStatus::STOPPED;
    state.mediaTitle[0] = '\0';
    state.mediaArtist[0] = '\0';
    clearActiveNavigation(navVec);
    if (_audio && _voiceLink) {
      _voiceLink->cancelAll(*_audio, state);
    }
  }

  if (sNeedRestartAdv && nowMs >= sAdvRestartAtMs) {
    sNeedRestartAdv = false;
    BLEDevice::startAdvertising();
  }

  if (sHasPendingCmd) {
    char localCmd[256];
    portENTER_CRITICAL(&sRxMux);
    memcpy(localCmd, sPendingCmd, sizeof(localCmd));
    sHasPendingCmd = false;
    portEXIT_CRITICAL(&sRxMux);
    applyTextCommand(localCmd, state, navVec, nowMs);
  }

  if (sHasPendingVec) {
    portENTER_CRITICAL(&sNavMux);
    navVec = sPendingVec;
    _lastValidNavMs = sLastNavValidMs;
    sHasPendingVec = false;
    portEXIT_CRITICAL(&sNavMux);
  }

  if (sV2Committed) {
    portENTER_CRITICAL(&sNavMux);
    memcpy(_navV2ActiveBuf, sV2ActiveCopy, 1024);
    _navV2Valid = true;
    _lastValidNavMs = sLastNavValidMs;
    sV2Committed = false;
    portEXIT_CRITICAL(&sNavMux);
  }

  if (sV2StopReq) {
    portENTER_CRITICAL(&sNavMux);
    sV2StopReq = false;
    portEXIT_CRITICAL(&sNavMux);
    clearActiveNavigation(navVec);
  }

  if (sV2InProg && (nowMs - sV2StartMs > kNavRxTimeoutMs)) {
    portENTER_CRITICAL(&sNavMux);
    sV2InProg = false;
    sAckFrameId = sV2FrameId; sAckStatus = ACK_TIMEOUT; sPendingAck = true;
    portEXIT_CRITICAL(&sNavMux);
  }

  if (sPendingCap) {
    sPendingCap = false;
    sendCapabilityResponse();
  }
  if (sPendingAck) {
    sPendingAck = false;
    sendAckResponse(sAckFrameId, sAckStatus);
  }
  if (sBleConnected && _voiceLink && _voiceLink->consumeNetStatusChanged()) {
    sendVoiceLinkStatus();
  }

  expireStale(state, navVec, nowMs);
}

} // namespace aria
