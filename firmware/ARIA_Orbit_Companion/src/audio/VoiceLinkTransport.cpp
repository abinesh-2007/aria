#include "VoiceLinkTransport.h"
#include "../expressions/ExpressionCatalog.h"
#include <Preferences.h>
#include <esp_system.h>
#include <mbedtls/md.h>
#include <mbedtls/sha256.h>
#include <string.h>

namespace aria {

namespace {
constexpr char kPrefsNs[] = "aria_vl";
constexpr uint32_t kAuthTimeoutMs = 4000;
constexpr uint32_t kSessionIdleTimeoutMs = 15000;
constexpr uint32_t kMaxMicDurationMs = 65000;      // Hard mic capture ceiling
constexpr uint32_t kMaxConnectionAgeMs = 1800000;  // 30 min session key expiry

void writeU16LE(uint8_t* p, uint16_t v) {
  p[0] = static_cast<uint8_t>(v & 0xFF);
  p[1] = static_cast<uint8_t>((v >> 8) & 0xFF);
}
void writeU32LE(uint8_t* p, uint32_t v) {
  p[0] = static_cast<uint8_t>(v & 0xFF);
  p[1] = static_cast<uint8_t>((v >> 8) & 0xFF);
  p[2] = static_cast<uint8_t>((v >> 16) & 0xFF);
  p[3] = static_cast<uint8_t>((v >> 24) & 0xFF);
}
void writeU48LE(uint8_t* p, uint64_t v) {
  for (int i = 0; i < 6; ++i) {
    p[i] = static_cast<uint8_t>((v >> (i * 8)) & 0xFF);
  }
}
void buildGcmNonce12(uint8_t out12[12], const uint8_t salt4[4], uint64_t counter) {
  memcpy(out12, salt4, 4);
  for (int i = 0; i < 8; ++i) {
    out12[4 + i] = static_cast<uint8_t>((counter >> (i * 8)) & 0xFF);
  }
}
uint16_t readU16LE(const uint8_t* p) {
  return static_cast<uint16_t>(p[0]) | (static_cast<uint16_t>(p[1]) << 8);
}
uint32_t readU32LE(const uint8_t* p) {
  return static_cast<uint32_t>(p[0]) | (static_cast<uint32_t>(p[1]) << 8) |
         (static_cast<uint32_t>(p[2]) << 16) | (static_cast<uint32_t>(p[3]) << 24);
}
uint64_t readU48LE(const uint8_t* p) {
  uint64_t v = 0;
  for (int i = 0; i < 6; ++i) {
    v |= (static_cast<uint64_t>(p[i]) << (i * 8));
  }
  return v;
}
int hexVal(char c) {
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'a' && c <= 'f') return c - 'a' + 10;
  if (c >= 'A' && c <= 'F') return c - 'A' + 10;
  return -1;
}
} // namespace

void VoiceLinkTransport::begin() {
  mbedtls_gcm_init(&_gcmRx);
  mbedtls_gcm_init(&_gcmTx);
  _gcmInitialized = true;
  _bootAtMs = millis();

  esp_reset_reason_t reason = esp_reset_reason();
  bool unsafeBoot = (reason == ESP_RST_BROWNOUT ||
                     reason == ESP_RST_PANIC ||
                     reason == ESP_RST_INT_WDT ||
                     reason == ESP_RST_TASK_WDT ||
                     reason == ESP_RST_WDT);

  Preferences prefs;
  if (prefs.begin(kPrefsNs, true)) {
    size_t keyLen = prefs.getBytesLength("key");
    if (keyLen == 32) {
      prefs.getBytes("key", _linkKey, 32);
      _hasKey = true;
    }
    String savedSsid = prefs.getString("ssid", "");
    String savedPass = prefs.getString("pass", "");
    prefs.end();
    if (savedSsid.length() > 0 && savedSsid.length() < sizeof(_ssid)) {
      strncpy(_ssid, savedSsid.c_str(), sizeof(_ssid) - 1);
      strncpy(_pass, savedPass.c_str(), sizeof(_pass) - 1);
      if (unsafeBoot) {
        Serial.println(F("[VoiceLink] Safe boot after crash/brownout: skipping auto-WiFi"));
        _pendingBootAutoWifi = false;
      } else {
        // Defer Wi-Fi radio startup until TFT + BLE are up and stable in loop()
        _pendingBootAutoWifi = true;
      }
    }
  }
}

bool VoiceLinkTransport::setLinkKeyHex(const char* hex64) {
  if (!hex64 || strlen(hex64) != 64) return false;
  uint8_t tmp[32];
  for (size_t i = 0; i < 32; ++i) {
    int hi = hexVal(hex64[i * 2]);
    int lo = hexVal(hex64[i * 2 + 1]);
    if (hi < 0 || lo < 0) return false;
    tmp[i] = static_cast<uint8_t>((hi << 4) | lo);
  }
  // Security lock: once provisioned, reject silent overwrites with a different key.
  // Re-provisioning requires explicit Serial 'audio_reset_key'.
  if (_hasKey) {
    uint8_t diff = 0;
    for (size_t i = 0; i < 32; ++i) diff |= (_linkKey[i] ^ tmp[i]);
    if (diff != 0) {
      ++_authFailures;
      return false;
    }
    return true;
  }

  memcpy(_linkKey, tmp, 32);
  _hasKey = true;

  Preferences prefs;
  if (prefs.begin(kPrefsNs, false)) {
    prefs.putBytes("key", _linkKey, 32);
    prefs.end();
  }
  return true;
}

void VoiceLinkTransport::clearLinkKey() {
  memset(_linkKey, 0, sizeof(_linkKey));
  _hasKey = false;
  Preferences prefs;
  if (prefs.begin(kPrefsNs, false)) {
    prefs.remove("key");
    prefs.end();
  }
}

bool VoiceLinkTransport::verifyBleAuthHex(const char* hex64, const uint8_t* nonce, size_t nonceLen) {
  if (!_hasKey || !hex64 || strlen(hex64) != 64 || !nonce || nonceLen == 0) {
    ++_authFailures;
    return false;
  }
  uint8_t provided[32];
  for (size_t i = 0; i < 32; ++i) {
    int hi = hexVal(hex64[i * 2]);
    int lo = hexVal(hex64[i * 2 + 1]);
    if (hi < 0 || lo < 0) {
      ++_authFailures;
      return false;
    }
    provided[i] = static_cast<uint8_t>((hi << 4) | lo);
  }
  uint8_t expected[32];
  const mbedtls_md_info_t* md = mbedtls_md_info_from_type(MBEDTLS_MD_SHA256);
  mbedtls_md_hmac(md, _linkKey, 32, nonce, nonceLen, expected);
  uint8_t diff = 0;
  for (size_t i = 0; i < 32; ++i) diff |= (provided[i] ^ expected[i]);
  if (diff != 0) {
    ++_authFailures;
    return false;
  }
  return true;
}

void VoiceLinkTransport::startStaConnection(uint32_t nowMs) {
  if (strlen(_ssid) == 0) return;
  if (_serverStarted) {
    _server.end();
    _serverStarted = false;
  }
  WiFi.persistent(false);
  if (WiFi.getMode() != WIFI_OFF) {
    WiFi.disconnect(false);
  }
  WiFi.mode(WIFI_STA);
  // Required for ESP32-C3 single-radio BLE + Wi-Fi coexistence
  WiFi.setSleep(true);
  // Cap TX power to prevent 3.3V brownout spikes when TFT + BLE + Wi-Fi run together
  WiFi.setTxPower(WIFI_POWER_13dBm);
  WiFi.begin(_ssid, _pass);
  _netState = VoiceLinkNetState::CONNECTING;
  _wifiConnectStartMs = nowMs;
  _netStatusChanged = true;
}

void VoiceLinkTransport::setWifiCredentials(const char* ssid, const char* pass) {
  if (!ssid || strlen(ssid) == 0) return;
  _pendingBootAutoWifi = false;
  memset(_ssid, 0, sizeof(_ssid));
  memset(_pass, 0, sizeof(_pass));
  strncpy(_ssid, ssid, sizeof(_ssid) - 1);
  if (pass) strncpy(_pass, pass, sizeof(_pass) - 1);

  Preferences prefs;
  if (prefs.begin(kPrefsNs, false)) {
    prefs.putString("ssid", _ssid);
    prefs.putString("pass", _pass);
    prefs.end();
  }

  startStaConnection(millis());
}

void VoiceLinkTransport::getSoftApPass(char* out, size_t len) const {
  if (!out || len == 0) return;
  uint64_t mac = ESP.getEfuseMac();
  snprintf(out, len, "ARIA%04X%04X",
           static_cast<uint16_t>((mac >> 16) & 0xFFFF),
           static_cast<uint16_t>(mac & 0xFFFF));
}

bool VoiceLinkTransport::encryptSoftApPassAead(const char* pass,
                                               size_t passLen,
                                               const uint8_t* aad,
                                               size_t aadLen,
                                               uint8_t outNonce12[12],
                                               uint8_t* outCiphertext,
                                               uint8_t outTag16[16]) const {
  if (!_hasKey || !pass || passLen == 0 || !outNonce12 || !outCiphertext || !outTag16) {
    return false;
  }
  uint8_t softApKey[32];
  mbedtls_sha256_context sha;
  mbedtls_sha256_init(&sha);
  mbedtls_sha256_starts(&sha, 0);
  mbedtls_sha256_update(&sha, _linkKey, 32);
  static const char kLabel[] = "ARIA-SOFTAP-AEAD-V1";
  mbedtls_sha256_update(&sha, reinterpret_cast<const uint8_t*>(kLabel), sizeof(kLabel) - 1);
  mbedtls_sha256_finish(&sha, softApKey);
  mbedtls_sha256_free(&sha);

  esp_fill_random(outNonce12, 12);

  mbedtls_gcm_context gcm;
  mbedtls_gcm_init(&gcm);
  int rc = mbedtls_gcm_setkey(&gcm, MBEDTLS_CIPHER_ID_AES, softApKey, 256);
  if (rc == 0) {
    rc = mbedtls_gcm_crypt_and_tag(
        &gcm,
        MBEDTLS_GCM_ENCRYPT,
        passLen,
        outNonce12,
        12,
        aad,
        aadLen,
        reinterpret_cast<const uint8_t*>(pass),
        outCiphertext,
        16,
        outTag16);
  }
  mbedtls_gcm_free(&gcm);
  memset(softApKey, 0, sizeof(softApKey));
  return rc == 0;
}

void VoiceLinkTransport::startSoftAp() {
  _pendingBootAutoWifi = false;
  if (_serverStarted) {
    _server.end();
    _serverStarted = false;
  }
  WiFi.persistent(false);
  if (WiFi.getMode() != WIFI_OFF) {
    WiFi.disconnect(false);
  }
  WiFi.mode(WIFI_AP);
  WiFi.setTxPower(WIFI_POWER_13dBm);
  char apPass[17];
  getSoftApPass(apPass, sizeof(apPass));
  if (WiFi.softAP(softApSsid(), apPass)) {
    _netState = VoiceLinkNetState::SOFTAP_ACTIVE;
    if (!_serverStarted) {
      _server.begin();
      _server.setNoDelay(true);
      _serverStarted = true;
    }
    _netStatusChanged = true;
  }
}

void VoiceLinkTransport::disconnectWifi() {
  _pendingBootAutoWifi = false;
  if (_serverStarted) {
    _server.end();
    _serverStarted = false;
  }
  if (WiFi.getMode() != WIFI_OFF) {
    WiFi.disconnect(true);
    WiFi.mode(WIFI_OFF);
  }
  _netState = VoiceLinkNetState::OFFLINE;
  _netStatusChanged = true;
}

uint32_t VoiceLinkTransport::localIpU32() const {
  if (_netState == VoiceLinkNetState::SOFTAP_ACTIVE) {
    return static_cast<uint32_t>(WiFi.softAPIP());
  }
  if (_netState == VoiceLinkNetState::CONNECTED_STA) {
    return static_cast<uint32_t>(WiFi.localIP());
  }
  return 0;
}

void VoiceLinkTransport::formatIpString(char* buf, size_t len) const {
  if (!buf || len == 0) return;
  IPAddress ip(localIpU32());
  snprintf(buf, len, "%u.%u.%u.%u", ip[0], ip[1], ip[2], ip[3]);
}

bool VoiceLinkTransport::consumeNetStatusChanged() {
  uint32_t ip = localIpU32();
  if (_netStatusChanged || _netState != _lastReportedNetState || ip != _lastReportedIp) {
    _netStatusChanged = false;
    _lastReportedNetState = _netState;
    _lastReportedIp = ip;
    return true;
  }
  return false;
}

void VoiceLinkTransport::pollWifi(uint32_t nowMs) {
  if (_pendingBootAutoWifi && (nowMs - _bootAtMs >= 2500)) {
    _pendingBootAutoWifi = false;
    startStaConnection(nowMs);
    return;
  }
  if (_netState == VoiceLinkNetState::SOFTAP_ACTIVE) return;
  if (_netState == VoiceLinkNetState::CONNECTING) {
    if (WiFi.status() == WL_CONNECTED) {
      _netState = VoiceLinkNetState::CONNECTED_STA;
      if (!_serverStarted) {
        _server.begin();
        _server.setNoDelay(true);
        _serverStarted = true;
      }
      _netStatusChanged = true;
    } else if (nowMs - _wifiConnectStartMs > 20000) {
      _wifiConnectStartMs = nowMs;
      WiFi.reconnect();
    }
  } else if (_netState == VoiceLinkNetState::CONNECTED_STA) {
    if (WiFi.status() != WL_CONNECTED) {
      _netState = VoiceLinkNetState::CONNECTING;
      _wifiConnectStartMs = nowMs;
      _netStatusChanged = true;
    }
  }
}

void VoiceLinkTransport::closeClient(I2sAudioEngine& audio, CompanionRuntimeState& state) {
  if (_client) {
    _client.stop();
  }
  _clientConnected = false;
  _challengeSent = false;
  _clientAuthDone = false;
  _authRxLen = 0;
  _pktLen = 0;
  _txCounter = 0;
  _rxExpectedCounter = 0;
  if (_gcmInitialized) {
    mbedtls_gcm_free(&_gcmRx);
    mbedtls_gcm_free(&_gcmTx);
    mbedtls_gcm_init(&_gcmRx);
    mbedtls_gcm_init(&_gcmTx);
  }
  cancelAll(audio, state);
}

bool VoiceLinkTransport::handleHandshake(uint32_t nowMs) {
  if (!_hasKey) {
    return false;
  }
  if (!_challengeSent) {
    esp_fill_random(_serverNonce, sizeof(_serverNonce));
    uint8_t msg[21];
    msg[0] = 'V'; msg[1] = 'L'; msg[2] = '0'; msg[3] = '2'; // Protocol v2 AEAD
    msg[4] = 0x01; // AUTH_CHALLENGE
    memcpy(msg + 5, _serverNonce, 16);
    if (_client.write(msg, sizeof(msg)) != sizeof(msg)) {
      return false;
    }
    _challengeSent = true;
    _authRxLen = 0;
    return true;
  }

  while (_client.available() > 0 && _authRxLen < 53) {
    int b = _client.read();
    if (b < 0) break;
    _authRxBuf[_authRxLen++] = static_cast<uint8_t>(b);
  }

  if (_authRxLen < 53) {
    if (nowMs - _clientConnectMs > kAuthTimeoutMs) {
      ++_authFailures;
      return false;
    }
    return true;
  }

  if (_authRxBuf[0] != 'V' || _authRxBuf[1] != 'L' || _authRxBuf[2] != '0' ||
      _authRxBuf[3] != '2' || _authRxBuf[4] != 0x02) {
    ++_authFailures;
    return false;
  }

  uint8_t expectedHmac[32];
  const mbedtls_md_info_t* md = mbedtls_md_info_from_type(MBEDTLS_MD_SHA256);
  mbedtls_md_hmac(md, _linkKey, 32, _serverNonce, 16, expectedHmac);

  uint8_t diff = 0;
  for (size_t i = 0; i < 32; ++i) {
    diff |= expectedHmac[i] ^ _authRxBuf[5 + i];
  }
  if (diff != 0) {
    _netState = VoiceLinkNetState::AUTH_ERROR;
    ++_authFailures;
    return false;
  }

  const uint8_t* clientNonce = _authRxBuf + 37;

  // Derive separate directional AES-256-GCM keys and 4-byte nonce salts
  auto deriveDirKey = [&](const char* label, uint8_t outKey[32], uint8_t outSalt[4]) {
    uint8_t digest[32];
    mbedtls_sha256_context sha;
    mbedtls_sha256_init(&sha);
    mbedtls_sha256_starts(&sha, 0);
    mbedtls_sha256_update(&sha, reinterpret_cast<const uint8_t*>(label), strlen(label));
    mbedtls_sha256_update(&sha, _linkKey, 32);
    mbedtls_sha256_update(&sha, _serverNonce, 16);
    mbedtls_sha256_update(&sha, clientNonce, 16);
    mbedtls_sha256_finish(&sha, outKey);
    mbedtls_sha256_free(&sha);

    mbedtls_sha256_init(&sha);
    mbedtls_sha256_starts(&sha, 0);
    mbedtls_sha256_update(&sha, reinterpret_cast<const uint8_t*>(label), strlen(label));
    mbedtls_sha256_update(&sha, _serverNonce, 16);
    mbedtls_sha256_update(&sha, clientNonce, 16);
    mbedtls_sha256_finish(&sha, digest);
    memcpy(outSalt, digest, 4);
    mbedtls_sha256_free(&sha);
  };

  uint8_t rxKey[32], txKey[32];
  deriveDirKey("VL02-C2S", rxKey, _rxSalt4);
  deriveDirKey("VL02-S2C", txKey, _txSalt4);

  mbedtls_gcm_setkey(&_gcmRx, MBEDTLS_CIPHER_ID_AES, rxKey, 256);
  mbedtls_gcm_setkey(&_gcmTx, MBEDTLS_CIPHER_ID_AES, txKey, 256);
  memset(rxKey, 0, sizeof(rxKey));
  memset(txKey, 0, sizeof(txKey));

  _txCounter = 0;
  _rxExpectedCounter = 0;

  uint8_t okMsg[6] = {'V', 'L', '0', '2', 0x03, 0x03 /* mic+spk AEAD */};
  _client.write(okMsg, sizeof(okMsg));
  _clientAuthDone = true;
  _sessionAuthMs = nowMs;
  _pktLen = 0;
  _lastActivityMs = nowMs;
  return true;
}

bool VoiceLinkTransport::sendEncryptedPacket(VoiceLinkPktType type,
                                             uint32_t sessionId,
                                             const uint8_t* payload,
                                             uint16_t len) {
  if (!_clientAuthDone || !_client.connected() || len > kVoiceLinkMaxPayload) {
    return false;
  }

  uint64_t seq = _txCounter++;
  uint8_t* pkt = _txPacketScratch;
  pkt[0] = 'V';
  pkt[1] = 'L';
  pkt[2] = 0x02;
  pkt[3] = static_cast<uint8_t>(type);
  writeU32LE(pkt + 4, sessionId);
  writeU48LE(pkt + 8, seq);
  writeU16LE(pkt + 14, len);

  uint8_t nonce12[12];
  buildGcmNonce12(nonce12, _txSalt4, seq);

  int rc = mbedtls_gcm_crypt_and_tag(
      &_gcmTx,
      MBEDTLS_GCM_ENCRYPT,
      len,
      nonce12,
      sizeof(nonce12),
      pkt,
      kVlHeaderBytes,
      (len > 0 && payload) ? payload : pkt,
      pkt + kVlHeaderBytes,
      kVlTagBytes,
      pkt + kVlHeaderBytes + len);
  if (rc != 0) {
    ++_droppedPackets;
    return false;
  }

  size_t total = kVlHeaderBytes + len + kVlTagBytes;
  size_t written = _client.write(pkt, total);
  if (written != total) {
    ++_droppedPackets;
    return false;
  }
  _bytesSent += written;
  return true;
}

void VoiceLinkTransport::handleAuthenticatedPacket(uint8_t type,
                                                   uint32_t sessionId,
                                                   uint64_t seq,
                                                   const uint8_t* payload,
                                                   uint16_t len,
                                                   I2sAudioEngine& audio,
                                                   CompanionRuntimeState& state,
                                                   uint32_t nowMs) {
  (void)seq;
  _lastActivityMs = nowMs;

  if (type == static_cast<uint8_t>(VoiceLinkPktType::PING)) {
    sendEncryptedPacket(VoiceLinkPktType::PONG, sessionId, payload, len);
    return;
  }

  if (type == static_cast<uint8_t>(VoiceLinkPktType::CANCEL)) {
    if (sessionId == 0 || sessionId == _activeSessionId) {
      cancelAll(audio, state);
    }
    return;
  }

  if (type == static_cast<uint8_t>(VoiceLinkPktType::SPK_PCM)) {
    if (!_spkSessionActive) {
      if (!startSpkSession(sessionId, audio, state, nowMs)) {
        return;
      }
    }
    if (sessionId != _activeSessionId) {
      ++_droppedPackets;
      return;
    }
    size_t sampleCount = len / 2;
    if (sampleCount > 0) {
      size_t accepted = audio.writeSpeakerSamples(reinterpret_cast<const int16_t*>(payload), sampleCount);
      if (accepted < sampleCount) {
        ++_droppedPackets;
      }
    }
    if (!_spkAckStartSent && audio.speakerBufferedSamples() > 0) {
      uint8_t sidBuf[4];
      writeU32LE(sidBuf, _activeSessionId);
      sendEncryptedPacket(VoiceLinkPktType::SPK_ACK_START, _activeSessionId, sidBuf, 4);
      _spkAckStartSent = true;
    }
    return;
  }

  if (type == static_cast<uint8_t>(VoiceLinkPktType::SPK_END)) {
    if (_spkSessionActive && sessionId == _activeSessionId) {
      _spkEndPending = true;
    }
    return;
  }
}

void VoiceLinkTransport::processRxBytes(I2sAudioEngine& audio,
                                          CompanionRuntimeState& state,
                                          uint32_t nowMs) {
  while (_client.available() > 0) {
    // Apply TCP receive-window backpressure when the speaker ring buffer is nearly full
    // so long TTS utterances are never truncated/dropped.
    if (_pktLen == 0 && _spkSessionActive && audio.speakerFreeSamples() < kAudioChunkSamples) {
      break;
    }
    int b = _client.read();
    if (b < 0) break;
    ++_bytesReceived;

    if (_pktLen < sizeof(_pktBuf)) {
      _pktBuf[_pktLen++] = static_cast<uint8_t>(b);
    } else {
      _pktLen = 0;
      ++_droppedPackets;
      continue;
    }

    if (_pktLen == 1 && _pktBuf[0] != 'V') { _pktLen = 0; continue; }
    if (_pktLen == 2 && _pktBuf[1] != 'L') { _pktLen = 0; continue; }
    if (_pktLen == 3 && _pktBuf[2] != 0x02) { _pktLen = 0; ++_authFailures; continue; }

    if (_pktLen >= kVlHeaderBytes) {
      uint16_t payloadLen = readU16LE(_pktBuf + 14);
      if (payloadLen > kVoiceLinkMaxPayload) {
        _pktLen = 0;
        ++_droppedPackets;
        closeClient(audio, state);
        return;
      }
      size_t fullLen = kVlHeaderBytes + payloadLen + kVlTagBytes;
      if (_pktLen == fullLen) {
        uint64_t seq = readU48LE(_pktBuf + 8);
        if (seq < _rxExpectedCounter) {
          ++_authFailures;
          _pktLen = 0;
          closeClient(audio, state);
          return;
        }
        uint8_t nonce12[12];
        buildGcmNonce12(nonce12, _rxSalt4, seq);

        int rc = mbedtls_gcm_auth_decrypt(
            &_gcmRx,
            payloadLen,
            nonce12,
            sizeof(nonce12),
            _pktBuf,
            kVlHeaderBytes,
            _pktBuf + kVlHeaderBytes + payloadLen,
            kVlTagBytes,
            _pktBuf + kVlHeaderBytes,
            _rxPlainScratch);
        if (rc != 0) {
          ++_authFailures;
          _pktLen = 0;
          closeClient(audio, state);
          return;
        }

        _rxExpectedCounter = seq + 1;
        uint8_t type = _pktBuf[3];
        uint32_t sessionId = readU32LE(_pktBuf + 4);
        _pktLen = 0;
        handleAuthenticatedPacket(type, sessionId, seq, _rxPlainScratch, payloadLen, audio, state, nowMs);
      }
    }
  }
}

void VoiceLinkTransport::pollTcpServer(I2sAudioEngine& audio,
                                         CompanionRuntimeState& state,
                                         uint32_t nowMs) {
  if (!_serverStarted) return;

  if (_server.hasClient()) {
    WiFiClient incoming = _server.available();
    if (incoming) {
      closeClient(audio, state);
      _client = incoming;
      _client.setNoDelay(true);
      _clientConnected = true;
      _clientConnectMs = nowMs;
    }
  }

  if (_clientConnected && !_client.connected()) {
    closeClient(audio, state);
    return;
  }

  if (!_clientConnected) return;

  if (!_clientAuthDone) {
    if (!handleHandshake(nowMs)) {
      closeClient(audio, state);
    }
    return;
  }

  if (nowMs - _sessionAuthMs > kMaxConnectionAgeMs) {
    closeClient(audio, state);
    return;
  }

  processRxBytes(audio, state, nowMs);
}

bool VoiceLinkTransport::startMicSession(uint32_t sessionId,
                                         I2sAudioEngine& audio,
                                         CompanionRuntimeState& state,
                                         uint32_t nowMs) {
  if (!_clientAuthDone || !_clientConnected) {
    // Do not stream private mic audio without an authenticated encrypted session
    return false;
  }
  if (_spkSessionActive) {
    stopSpkSession(_activeSessionId, audio, state, true);
  }
  if (!audio.startMicCapture()) return false;
  _activeSessionId = sessionId;
  _micSessionActive = true;
  _sessionStartMs = nowMs;
  _lastActivityMs = nowMs;
  int8_t idx = findExpressionIndex("listening");
  if (idx >= 0) state.activityIdx = static_cast<uint8_t>(idx);
  return true;
}

void VoiceLinkTransport::stopMicSession(uint32_t sessionId,
                                        I2sAudioEngine& audio,
                                        CompanionRuntimeState& state) {
  if (!_micSessionActive) return;
  if (sessionId != 0 && sessionId != _activeSessionId) return;
  _micSessionActive = false;
  audio.stopMicCapture();
  state.activityIdx = 0;
  state.speechAmplitude = -1;
}

bool VoiceLinkTransport::startSpkSession(uint32_t sessionId,
                                         I2sAudioEngine& audio,
                                         CompanionRuntimeState& state,
                                         uint32_t nowMs) {
  if (_micSessionActive) {
    stopMicSession(_activeSessionId, audio, state);
  }
  if (!audio.startSpeakerPlayback()) return false;
  _activeSessionId = sessionId;
  _spkSessionActive = true;
  _spkEndPending = false;
  _spkAckStartSent = false;
  _sessionStartMs = nowMs;
  _lastActivityMs = nowMs;
  int8_t idx = findExpressionIndex("talking");
  if (idx >= 0) state.activityIdx = static_cast<uint8_t>(idx);
  return true;
}

void VoiceLinkTransport::stopSpkSession(uint32_t sessionId,
                                        I2sAudioEngine& audio,
                                        CompanionRuntimeState& state,
                                        bool immediate) {
  if (!_spkSessionActive) return;
  if (sessionId != 0 && sessionId != _activeSessionId) return;
  _spkSessionActive = false;
  _spkEndPending = false;
  audio.stopSpeakerPlayback(immediate);
  state.activityIdx = 0;
  state.speechAmplitude = -1;
}

void VoiceLinkTransport::cancelAll(I2sAudioEngine& audio, CompanionRuntimeState& state) {
  _micSessionActive = false;
  _spkSessionActive = false;
  _spkEndPending = false;
  _spkAckStartSent = false;
  audio.stopMicCapture();
  audio.stopSpeakerPlayback(true);
  state.activityIdx = 0;
  state.speechAmplitude = -1;
}

void VoiceLinkTransport::poll(I2sAudioEngine& audio,
                              CompanionRuntimeState& state,
                              uint32_t nowMs) {
  pollWifi(nowMs);
  pollTcpServer(audio, state, nowMs);

  // Pump active mic capture -> AES-256-GCM authenticated packets
  if (_micSessionActive) {
    if (!_clientAuthDone || !_clientConnected || (nowMs - _sessionStartMs > kMaxMicDurationMs)) {
      stopMicSession(_activeSessionId, audio, state);
      return;
    }
    float rms = 0.0f;
    while (audio.pollMicChunk(_micScratch, &rms)) {
      int8_t amp = static_cast<int8_t>(min(100.0f, rms * 350.0f));
      state.speechAmplitude = amp;
      state.speechAmplitudeMs = nowMs;
      int8_t idx = findExpressionIndex(amp > 12 ? "attentive_listening" : "listening");
      if (idx >= 0) state.activityIdx = static_cast<uint8_t>(idx);
      sendEncryptedPacket(VoiceLinkPktType::MIC_PCM,
                          _activeSessionId,
                          reinterpret_cast<const uint8_t*>(_micScratch),
                          kAudioChunkBytes);
      _lastActivityMs = nowMs;
    }
    if (nowMs - _lastActivityMs > kSessionIdleTimeoutMs) {
      stopMicSession(_activeSessionId, audio, state);
    }
  }

  // Pump active speaker playback -> MAX98357A + local reactive mouth amplitude
  if (_spkSessionActive || audio.isSpeakerPlaying()) {
    float rms = 0.0f;
    bool stillPlaying = audio.pollSpeakerTx(&rms);
    if (stillPlaying) {
      int8_t amp = static_cast<int8_t>(min(100.0f, rms * 450.0f));
      state.speechAmplitude = amp;
      state.speechAmplitudeMs = nowMs;
      if (_spkSessionActive) {
        int8_t idx = findExpressionIndex("talking");
        if (idx >= 0) state.activityIdx = static_cast<uint8_t>(idx);
      }
      _lastActivityMs = nowMs;
    } else if (_spkSessionActive && _spkEndPending && audio.speakerBufferedSamples() == 0) {
      uint32_t doneId = _activeSessionId;
      stopSpkSession(doneId, audio, state, false);
      if (_clientAuthDone) {
        uint8_t sidBuf[4];
        writeU32LE(sidBuf, doneId);
        sendEncryptedPacket(VoiceLinkPktType::SPK_ACK_DONE, doneId, sidBuf, 4);
      }
    } else if (_spkSessionActive && (nowMs - _lastActivityMs > kSessionIdleTimeoutMs)) {
      stopSpkSession(_activeSessionId, audio, state, true);
    }
  }
}

} // namespace aria
