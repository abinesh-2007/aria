#include "I2sAudioEngine.h"
#include <driver/i2s.h>
#include <math.h>

namespace aria {

namespace {
constexpr i2s_port_t kI2sPort = I2S_NUM_0;
constexpr float kDcFilterAlpha = 0.995f;
constexpr float kFadeStep = 1.0f / 160.0f; // 10 ms ramp at 16 kHz
}

bool I2sAudioEngine::begin() {
  _status = AudioCapabilityStatus{};
  resetMicDiag();
  resetSpkDiag();
  if (!kBoard.micHardwarePresent && !kBoard.spkHardwarePresent) {
    return false;
  }
  return true;
}

void I2sAudioEngine::end() {
  uninstallI2s();
  _status.micInitialized = false;
  _status.spkInitialized = false;
  _status.activeMode = AudioMode::IDLE;
}

void I2sAudioEngine::uninstallI2s() {
  if (_driverInstalled) {
    i2s_zero_dma_buffer(kI2sPort);
    i2s_driver_uninstall(kI2sPort);
    _driverInstalled = false;
  }
  _status.activeMode = AudioMode::IDLE;
}

bool I2sAudioEngine::installI2sMode(AudioMode targetMode) {
  if (_driverInstalled && _status.activeMode == targetMode) {
    return true;
  }
  uninstallI2s();
  if (targetMode == AudioMode::IDLE) {
    return true;
  }

  i2s_config_t cfg = {};
  cfg.sample_rate = kAudioSampleRate;
  cfg.communication_format = I2S_COMM_FORMAT_STAND_I2S;
  cfg.intr_alloc_flags = ESP_INTR_FLAG_LEVEL1;
  cfg.dma_buf_count = 6;
  cfg.dma_buf_len = kAudioChunkSamples;
  cfg.use_apll = false;
  cfg.tx_desc_auto_clear = true;
  cfg.fixed_mclk = 0;

  i2s_pin_config_t pins = {};
  pins.bck_io_num = kBoard.i2sSckBclk;
  pins.ws_io_num = kBoard.i2sWsLrclk;

  if (targetMode == AudioMode::MIC_RX) {
    if (!kBoard.micHardwarePresent || kBoard.i2sMicSd < 0) return false;
    cfg.mode = static_cast<i2s_mode_t>(I2S_MODE_MASTER | I2S_MODE_RX);
    // INMP441 outputs 24-bit signed MSB-first inside a 32-bit I2S frame.
    cfg.bits_per_sample = I2S_BITS_PER_SAMPLE_32BIT;
    cfg.channel_format = I2S_CHANNEL_FMT_ONLY_LEFT;
    pins.data_out_num = I2S_PIN_NO_CHANGE;
    pins.data_in_num = kBoard.i2sMicSd;
  } else {
    if (!kBoard.spkHardwarePresent || kBoard.i2sAmpDin < 0) return false;
    cfg.mode = static_cast<i2s_mode_t>(I2S_MODE_MASTER | I2S_MODE_TX);
    cfg.bits_per_sample = I2S_BITS_PER_SAMPLE_16BIT;
    cfg.channel_format = I2S_CHANNEL_FMT_RIGHT_LEFT; // Stereo L=R works for any MAX98357A SD config
    pins.data_out_num = kBoard.i2sAmpDin;
    pins.data_in_num = I2S_PIN_NO_CHANGE;
  }

  esp_err_t err = i2s_driver_install(kI2sPort, &cfg, 0, nullptr);
  if (err != ESP_OK) {
    return false;
  }
  err = i2s_set_pin(kI2sPort, &pins);
  if (err != ESP_OK) {
    i2s_driver_uninstall(kI2sPort);
    return false;
  }
  i2s_zero_dma_buffer(kI2sPort);

  _driverInstalled = true;
  _status.activeMode = targetMode;
  if (targetMode == AudioMode::MIC_RX) {
    _status.micInitialized = true;
  } else {
    _status.spkInitialized = true;
  }
  return true;
}

bool I2sAudioEngine::startMicCapture() {
  // Half-duplex: stop speaker playback before starting mic capture
  if (_status.activeMode == AudioMode::SPK_TX) {
    stopSpeakerPlayback(true);
  }
  _dcPrevX = 0.0f;
  _dcPrevY = 0.0f;
  _micStartMs = millis();
  if (!installI2sMode(AudioMode::MIC_RX)) {
    return false;
  }
  return true;
}

void I2sAudioEngine::stopMicCapture() {
  if (_status.activeMode == AudioMode::MIC_RX) {
    uninstallI2s();
  }
}

bool I2sAudioEngine::startSpeakerPlayback() {
  if (_status.activeMode == AudioMode::MIC_RX) {
    stopMicCapture();
  }
  _fadeEnvelope = 0.0f;
  _fadingOut = false;
  _txChunkOffset = 0;
  _txChunkLen = 0;
  if (!installI2sMode(AudioMode::SPK_TX)) {
    return false;
  }
  _spkDiag.isPlaying = true;
  return true;
}

void I2sAudioEngine::stopSpeakerPlayback(bool immediate) {
  _toneActive = false;
  _toneSamplesRemaining = 0;
  if (immediate) {
    _spkHead = 0;
    _spkTail = 0;
    _txChunkOffset = 0;
    _txChunkLen = 0;
    _spkDiag.isPlaying = false;
    _fadeEnvelope = 0.0f;
    _fadingOut = false;
    if (_status.activeMode == AudioMode::SPK_TX) {
      uninstallI2s();
    }
  } else {
    _fadingOut = true;
  }
}

bool I2sAudioEngine::pollMicChunk(int16_t* outChunk, float* outRms) {
  if (_status.activeMode != AudioMode::MIC_RX || !_driverInstalled || !outChunk) {
    return false;
  }

  size_t bytesRead = 0;
  esp_err_t err = i2s_read(
      kI2sPort,
      _rxRaw32,
      sizeof(_rxRaw32),
      &bytesRead,
      0 /* non-blocking */);
  if (err != ESP_OK || bytesRead < sizeof(_rxRaw32)) {
    return false;
  }

  double sumSq = 0.0;
  float peak = 0.0f;
  uint32_t clipped = 0;

  for (uint16_t i = 0; i < kAudioChunkSamples; ++i) {
    // INMP441 24-bit signed sample is left-aligned in 32-bit slot; shift >> 14 gives nominal speech range
    float x = static_cast<float>(_rxRaw32[i] >> 14) * _micGain;
    // First-order DC-blocking high-pass filter
    float y = x - _dcPrevX + kDcFilterAlpha * _dcPrevY;
    _dcPrevX = x;
    _dcPrevY = y;

    if (_status.micMuted) {
      y = 0.0f;
    }

    if (y > 32767.0f) {
      y = 32767.0f;
      ++clipped;
    } else if (y < -32768.0f) {
      y = -32768.0f;
      ++clipped;
    }

    int16_t sample16 = static_cast<int16_t>(y);
    outChunk[i] = sample16;

    float norm = static_cast<float>(sample16) / 32768.0f;
    float absNorm = fabsf(norm);
    if (absNorm > peak) peak = absNorm;
    sumSq += static_cast<double>(norm) * static_cast<double>(norm);
  }

  float rms = sqrtf(static_cast<float>(sumSq / kAudioChunkSamples));
  _micDiag.totalSamples += kAudioChunkSamples;
  _micDiag.chunksCaptured += 1;
  _micDiag.clippedSamples += clipped;
  _micDiag.lastRms = rms;
  _micDiag.lastPeak = peak;
  _micDiag.clippingPct = (_micDiag.totalSamples > 0)
      ? (100.0f * static_cast<float>(_micDiag.clippedSamples) / static_cast<float>(_micDiag.totalSamples))
      : 0.0f;
  if (_micDiag.noiseFloorRms <= 0.0f || rms < _micDiag.noiseFloorRms) {
    _micDiag.noiseFloorRms = (_micDiag.noiseFloorRms <= 0.0f)
        ? rms
        : (_micDiag.noiseFloorRms * 0.9f + rms * 0.1f);
  }
  uint32_t elapsedMs = millis() - _micStartMs;
  if (elapsedMs >= 200) {
    _micDiag.actualSampleRateHz = static_cast<uint32_t>(
        (static_cast<uint64_t>(_micDiag.totalSamples) * 1000ULL) / elapsedMs);
  }
  _status.micTested = true;

  if (outRms) *outRms = rms;
  return true;
}

size_t I2sAudioEngine::speakerBufferedSamples() const {
  size_t head = _spkHead;
  size_t tail = _spkTail;
  return (head >= tail) ? (head - tail) : (kSpkRingSamples - tail + head);
}

size_t I2sAudioEngine::speakerFreeSamples() const {
  return (kSpkRingSamples - 1) - speakerBufferedSamples();
}

size_t I2sAudioEngine::writeSpeakerSamples(const int16_t* samples, size_t count) {
  if (!samples || count == 0) return 0;
  size_t freeSpace = speakerFreeSamples();
  size_t toWrite = (count < freeSpace) ? count : freeSpace;
  for (size_t i = 0; i < toWrite; ++i) {
    _spkRing[_spkHead] = samples[i];
    _spkHead = (_spkHead + 1) % kSpkRingSamples;
  }
  return toWrite;
}

bool I2sAudioEngine::startSafeTestTone(uint16_t durationMs, uint16_t freqHz) {
  if (!startSpeakerPlayback()) return false;
  _toneActive = true;
  _toneSamplesRemaining = (static_cast<uint32_t>(kAudioSampleRate) * durationMs) / 1000U;
  _tonePhase = 0.0f;
  _tonePhaseInc = (kTau * static_cast<float>(freqHz)) / static_cast<float>(kAudioSampleRate);
  return true;
}

bool I2sAudioEngine::pollSpeakerTx(float* outRms) {
  if (_status.activeMode != AudioMode::SPK_TX || !_driverInstalled) {
    if (outRms) *outRms = 0.0f;
    return false;
  }

  // Compute safe linear gain strictly capped by firmware 0.5W speaker ceiling
  float userScale = static_cast<float>(_status.volumePct) / 100.0f;
  float effectiveGain = userScale * _status.hardCeilingGain;
  if (effectiveGain > _status.hardCeilingGain) effectiveGain = _status.hardCeilingGain;
  if (_status.spkMuted) effectiveGain = 0.0f;

  // Drain any partially-written DMA chunk first without popping new ring samples
  if (_txChunkOffset < _txChunkLen) {
    size_t bytesWritten = 0;
    i2s_write(kI2sPort,
              reinterpret_cast<const uint8_t*>(_txChunk) + _txChunkOffset,
              _txChunkLen - _txChunkOffset,
              &bytesWritten,
              0);
    _txChunkOffset += bytesWritten;
    if (_txChunkOffset < _txChunkLen) {
      if (outRms) *outRms = _spkDiag.lastRms;
      _spkDiag.isPlaying = true;
      return true;
    }
    _txChunkOffset = 0;
    _txChunkLen = 0;
  }

  bool hasData = _toneActive || (speakerBufferedSamples() > 0);
  if (!hasData && !_fadingOut) {
    _spkDiag.isPlaying = false;
    if (outRms) *outRms = 0.0f;
    return false;
  }

  double sumSq = 0.0;
  float peak = 0.0f;
  size_t underrunSamples = 0;

  for (uint16_t i = 0; i < kAudioChunkSamples; ++i) {
    float rawSample = 0.0f;
    if (_toneActive && _toneSamplesRemaining > 0) {
      // Safe low-amplitude sine tone (0.35 FS before speaker ceiling)
      rawSample = sinf(_tonePhase) * (32767.0f * 0.35f);
      _tonePhase += _tonePhaseInc;
      if (_tonePhase >= kTau) _tonePhase -= kTau;
      --_toneSamplesRemaining;
      if (_toneSamplesRemaining == 0) {
        _toneActive = false;
        _fadingOut = true;
      }
    } else if (_spkHead != _spkTail) {
      rawSample = static_cast<float>(_spkRing[_spkTail]);
      _spkTail = (_spkTail + 1) % kSpkRingSamples;
    } else {
      rawSample = 0.0f;
      ++underrunSamples;
    }

    if (_fadingOut) {
      _fadeEnvelope -= kFadeStep;
      if (_fadeEnvelope < 0.0f) _fadeEnvelope = 0.0f;
    } else {
      _fadeEnvelope += kFadeStep;
      if (_fadeEnvelope > 1.0f) _fadeEnvelope = 1.0f;
    }

    float scaled = rawSample * effectiveGain * _fadeEnvelope;
    if (scaled > 32767.0f) scaled = 32767.0f;
    if (scaled < -32768.0f) scaled = -32768.0f;
    int16_t out16 = static_cast<int16_t>(scaled);
    _txChunk[i * 2]     = out16;
    _txChunk[i * 2 + 1] = out16;

    float norm = static_cast<float>(out16) / 32768.0f;
    float absNorm = fabsf(norm);
    if (absNorm > peak) peak = absNorm;
    sumSq += static_cast<double>(norm) * static_cast<double>(norm);
  }

  size_t bytesWritten = 0;
  i2s_write(kI2sPort, _txChunk, sizeof(_txChunk), &bytesWritten, 0);
  if (bytesWritten < sizeof(_txChunk)) {
    _txChunkOffset = bytesWritten;
    _txChunkLen = sizeof(_txChunk);
  } else {
    _txChunkOffset = 0;
    _txChunkLen = 0;
  }

  float rms = sqrtf(static_cast<float>(sumSq / kAudioChunkSamples));
  _spkDiag.totalSamplesPlayed += kAudioChunkSamples;
  _spkDiag.chunksPlayed += 1;
  if (underrunSamples == kAudioChunkSamples && !_toneActive && !_fadingOut) {
    _spkDiag.underruns += 1;
  }
  _spkDiag.lastRms = rms;
  _spkDiag.lastPeak = peak;
  _spkDiag.isPlaying = (_txChunkOffset < _txChunkLen ||
                        _toneActive ||
                        speakerBufferedSamples() > 0 ||
                        (_fadingOut && _fadeEnvelope > 0.0f));
  _status.spkTested = true;

  if (!_spkDiag.isPlaying && _fadingOut) {
    _fadingOut = false;
    uninstallI2s();
  }

  if (outRms) *outRms = rms;
  return _spkDiag.isPlaying;
}

void I2sAudioEngine::setVolumePct(uint8_t pct) {
  _status.volumePct = (pct > 100) ? 100 : pct;
}

void I2sAudioEngine::setMicGain(float gain) {
  if (gain < 0.25f) gain = 0.25f;
  if (gain > 8.0f) gain = 8.0f;
  _micGain = gain;
}

void I2sAudioEngine::setMicMuted(bool muted) {
  _status.micMuted = muted;
}

void I2sAudioEngine::setSpkMuted(bool muted) {
  _status.spkMuted = muted;
}

void I2sAudioEngine::resetMicDiag() {
  _micDiag = MicDiagnostics{};
}

void I2sAudioEngine::resetSpkDiag() {
  bool playing = _spkDiag.isPlaying;
  _spkDiag = SpkDiagnostics{};
  _spkDiag.isPlaying = playing;
}

} // namespace aria
