#pragma once
#include <Arduino.h>
#include <WiFi.h>
#include <mbedtls/gcm.h>
#include "I2sAudioEngine.h"
#include "../character/CharacterState.h"

namespace aria {

constexpr uint16_t kVoiceLinkTcpPort = 8765;
constexpr uint16_t kVoiceLinkMaxPayload = 1280;
// Packet wire format:
//   Plaintext AAD header (16 bytes):
//     [0..1]   magic 'V','L'
//     [2]      version 0x02 (AEAD AES-256-GCM)
//     [3]      packetType
//     [4..7]   sessionId (uint32 LE)
//     [8..13]  seqCounter (48-bit LE monotonic replay counter)
//     [14..15] payloadLen (uint16 LE <= 1280)
//   Ciphertext (payloadLen bytes): AES-256-GCM encrypted payload
//   Auth Tag (16 bytes): AES-256-GCM tag over AAD header + payload
constexpr size_t kVlHeaderBytes = 16;
constexpr size_t kVlTagBytes = 16;
constexpr size_t kVlMaxPacketBytes = kVlHeaderBytes + kVoiceLinkMaxPayload + kVlTagBytes;

enum class VoiceLinkNetState : uint8_t {
  OFFLINE = 0,
  CONNECTING = 1,
  CONNECTED_STA = 2,
  SOFTAP_ACTIVE = 3,
  AUTH_ERROR = 4,
};

enum class VoiceLinkPktType : uint8_t {
  MIC_PCM       = 0x11,
  SPK_PCM       = 0x12,
  SPK_END       = 0x13,
  SPK_ACK_START = 0x14,
  SPK_ACK_DONE  = 0x15,
  CANCEL        = 0x16,
  PING          = 0x17,
  PONG          = 0x18,
};

class VoiceLinkTransport {
public:
  void begin();
  void poll(I2sAudioEngine& audio, CompanionRuntimeState& state, uint32_t nowMs);

  // Provisioning (never logged to Serial).
  // Once a key is stored, setLinkKeyHex rejects unauthenticated overwrites;
  // use clearLinkKey() via Serial or rotateKeyWithProof() over BLE.
  bool setLinkKeyHex(const char* hex64);
  void clearLinkKey();
  bool hasLinkKey() const { return _hasKey; }
  bool verifyBleAuthHex(const char* hex64, const uint8_t* nonce, size_t nonceLen);
  void recordAuthFailure() { ++_authFailures; }
  void setWifiCredentials(const char* ssid, const char* pass);
  void startSoftAp();
  void disconnectWifi();

  // Session control (from BLE or Serial)
  bool startMicSession(uint32_t sessionId, I2sAudioEngine& audio, CompanionRuntimeState& state, uint32_t nowMs);
  void stopMicSession(uint32_t sessionId, I2sAudioEngine& audio, CompanionRuntimeState& state);
  bool startSpkSession(uint32_t sessionId, I2sAudioEngine& audio, CompanionRuntimeState& state, uint32_t nowMs);
  void stopSpkSession(uint32_t sessionId, I2sAudioEngine& audio, CompanionRuntimeState& state, bool immediate = true);
  void cancelAll(I2sAudioEngine& audio, CompanionRuntimeState& state);

  VoiceLinkNetState netState() const { return _netState; }
  bool isClientAuthenticated() const { return _clientAuthDone && _clientConnected; }
  uint32_t localIpU32() const;
  void formatIpString(char* buf, size_t len) const;

  uint32_t activeSessionId() const { return _activeSessionId; }
  bool isRecording() const { return _micSessionActive; }
  bool isPlaying() const { return _spkSessionActive; }
  uint32_t bytesSent() const { return _bytesSent; }
  uint32_t bytesReceived() const { return _bytesReceived; }
  uint32_t droppedPackets() const { return _droppedPackets; }
  uint32_t authFailures() const { return _authFailures; }
  bool consumeNetStatusChanged();
  const char* softApSsid() const { return "ARIA-Orbit-Audio"; }
  void getSoftApPass(char* out, size_t len) const;
  bool encryptSoftApPassAead(const char* pass,
                             size_t passLen,
                             const uint8_t* aad,
                             size_t aadLen,
                             uint8_t outNonce12[12],
                             uint8_t* outCiphertext,
                             uint8_t outTag16[16]) const;

private:
  void startStaConnection(uint32_t nowMs);
  void pollWifi(uint32_t nowMs);
  void pollTcpServer(I2sAudioEngine& audio, CompanionRuntimeState& state, uint32_t nowMs);
  void closeClient(I2sAudioEngine& audio, CompanionRuntimeState& state);
  bool handleHandshake(uint32_t nowMs);
  bool sendEncryptedPacket(VoiceLinkPktType type, uint32_t sessionId, const uint8_t* payload, uint16_t len);
  void processRxBytes(I2sAudioEngine& audio, CompanionRuntimeState& state, uint32_t nowMs);
  void handleAuthenticatedPacket(uint8_t type, uint32_t sessionId, uint64_t seq, const uint8_t* payload, uint16_t len,
                                 I2sAudioEngine& audio, CompanionRuntimeState& state, uint32_t nowMs);

  WiFiServer _server{kVoiceLinkTcpPort};
  WiFiClient _client;
  bool _serverStarted = false;

  VoiceLinkNetState _netState = VoiceLinkNetState::OFFLINE;
  char _ssid[64] = {0};
  char _pass[64] = {0};
  uint32_t _wifiConnectStartMs = 0;
  bool _pendingBootAutoWifi = false;
  uint32_t _bootAtMs = 0;
  bool _netStatusChanged = false;
  uint32_t _lastReportedIp = 0;
  VoiceLinkNetState _lastReportedNetState = VoiceLinkNetState::OFFLINE;

  uint8_t _linkKey[32] = {0};
  bool _hasKey = false;

  // Per-connection handshake & AES-256-GCM AEAD state
  bool _clientConnected = false;
  bool _challengeSent = false;
  bool _clientAuthDone = false;
  uint32_t _clientConnectMs = 0;
  uint32_t _sessionAuthMs = 0;
  uint8_t _serverNonce[16] = {0};
  uint8_t _authRxBuf[64] = {0};
  size_t _authRxLen = 0;

  mbedtls_gcm_context _gcmRx;
  mbedtls_gcm_context _gcmTx;
  bool _gcmInitialized = false;
  uint8_t _rxSalt4[4] = {0};
  uint8_t _txSalt4[4] = {0};
  uint64_t _txCounter = 0;
  uint64_t _rxExpectedCounter = 0;

  // Packet framing buffer (header AAD + ciphertext + GCM tag)
  uint8_t _pktBuf[kVlMaxPacketBytes] = {0};
  size_t _pktLen = 0;

  // Session state
  uint32_t _activeSessionId = 0;
  bool _micSessionActive = false;
  bool _spkSessionActive = false;
  bool _spkEndPending = false;
  bool _spkAckStartSent = false;
  uint32_t _sessionStartMs = 0;
  uint32_t _lastActivityMs = 0;

  uint32_t _bytesSent = 0;
  uint32_t _bytesReceived = 0;
  uint32_t _droppedPackets = 0;
  uint32_t _authFailures = 0;

  int16_t _micScratch[kAudioChunkSamples] = {0};
  uint8_t _txPacketScratch[kVlMaxPacketBytes] = {0};
  uint8_t _rxPlainScratch[kVoiceLinkMaxPayload] = {0};
};

} // namespace aria
