#pragma once
#include <Arduino.h>
#include "AudioCapability.h"

namespace aria {

constexpr uint16_t kAudioSampleRate = 16000;
constexpr uint16_t kAudioChunkSamples = 320;   // 20 ms at 16 kHz
constexpr uint16_t kAudioChunkBytes = 640;     // 320 * 2 bytes (int16 LE)

// Fixed-size speaker ring buffer: 32 chunks = 640 ms (20,480 bytes)
constexpr uint16_t kSpkRingSamples = kAudioChunkSamples * 32;

class I2sAudioEngine {
public:
  bool begin();
  void end();

  bool startMicCapture();
  void stopMicCapture();

  bool startSpeakerPlayback();
  void stopSpeakerPlayback(bool immediate = true);

  // Non-blocking poll: reads up to one 20ms mic chunk or feeds speaker DMA
  // Returns true if a 320-sample mic chunk was produced in outChunk.
  bool pollMicChunk(int16_t* outChunk, float* outRms = nullptr);

  // Enqueue 16-bit mono PCM samples into speaker ring buffer.
  // Returns number of samples accepted (bounded by ring capacity).
  size_t writeSpeakerSamples(const int16_t* samples, size_t count);

  // Pump speaker ring buffer to I2S TX DMA. Returns true while active/playing.
  bool pollSpeakerTx(float* outRms = nullptr);

  // Standalone low-amplitude 440 Hz test tone (safe for 0.5W 8-ohm speaker)
  bool startSafeTestTone(uint16_t durationMs = 400, uint16_t freqHz = 440);

  void setVolumePct(uint8_t pct);
  uint8_t volumePct() const { return _status.volumePct; }
  void setMicGain(float gain);
  void setMicMuted(bool muted);
  void setSpkMuted(bool muted);

  size_t speakerBufferedSamples() const;
  size_t speakerFreeSamples() const;
  bool isSpeakerPlaying() const { return _spkDiag.isPlaying; }
  bool isMicActive() const { return _status.activeMode == AudioMode::MIC_RX; }

  const AudioCapabilityStatus& status() const { return _status; }
  const MicDiagnostics& micDiag() const { return _micDiag; }
  const SpkDiagnostics& spkDiag() const { return _spkDiag; }

  void resetMicDiag();
  void resetSpkDiag();

private:
  bool installI2sMode(AudioMode targetMode);
  void uninstallI2s();

  AudioCapabilityStatus _status;
  MicDiagnostics _micDiag;
  SpkDiagnostics _spkDiag;

  bool _driverInstalled = false;
  float _micGain = 0.9f;
  float _dcPrevX = 0.0f;
  float _dcPrevY = 0.0f;
  uint32_t _micStartMs = 0;

  // Fixed-size speaker ring buffer
  int16_t _spkRing[kSpkRingSamples] = {0};
  volatile size_t _spkHead = 0;
  volatile size_t _spkTail = 0;

  // Scratch DMA buffers (no dynamic allocation in audio loop)
  int32_t _rxRaw32[kAudioChunkSamples] = {0};
  int16_t _txChunk[kAudioChunkSamples * 2] = {0}; // Stereo L=R for MAX98357A
  size_t _txChunkOffset = 0;
  size_t _txChunkLen = 0;

  // Safe test tone generator state
  bool _toneActive = false;
  uint32_t _toneSamplesRemaining = 0;
  float _tonePhase = 0.0f;
  float _tonePhaseInc = 0.0f;

  // Smooth fade-in/out ramp state (anti-pop)
  float _fadeEnvelope = 0.0f;
  bool _fadingOut = false;
};

} // namespace aria
