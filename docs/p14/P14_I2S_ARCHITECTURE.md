# P14 I2S Half-Duplex Audio Architecture (`P14_I2S_ARCHITECTURE.md`)

## 1. Single-Peripheral Half-Duplex Design
ESP32-C3 contains one I2S peripheral (`I2S_NUM_0`). `I2sAudioEngine` (`src/audio/I2sAudioEngine.h/.cpp`) coordinates `RX` (INMP441) and `TX` (MAX98357A) over shared `BCLK=GPIO 0` and `WS=GPIO 1`:

1. **MIC_RX Mode (`startMicCapture`)**:
   - Stops any active speaker playback first.
   - Installs `I2S_NUM_0` as `I2S_MODE_MASTER | I2S_MODE_RX`, `16,000 Hz`, `I2S_BITS_PER_SAMPLE_32BIT`, `I2S_CHANNEL_FMT_ONLY_LEFT`.
   - Reads 32-bit slots into fixed `_rxRaw32[320]` buffer (`20 ms`).
   - Shifts `raw32 >> 14`, applies configurable mic gain (`1.5x` default) + DC-blocking high-pass filter (`alpha = 0.995`), detects clipping, clamps to `int16_t`, and tracks RMS, peak, noise floor, and measured sample rate.
2. **SPK_TX Mode (`startSpeakerPlayback`)**:
   - Stops any active mic capture first (prevents acoustic feedback).
   - Installs `I2S_NUM_0` as `I2S_MODE_MASTER | I2S_MODE_TX`, `16,000 Hz`, `I2S_BITS_PER_SAMPLE_16BIT`, `I2S_CHANNEL_FMT_ONLY_LEFT`.
   - Pulls 320-sample chunks from a fixed 16-chunk (`320 ms` / `10,240 B`) ring buffer `_spkRing`, applies anti-pop `10 ms` linear fade-in/out ramps, enforces the `0.5W` speaker ceiling (`hardCeilingGain = 0.35f`), inserts silence on underrun, and drives `i2s_write` with a bounded `10 ms` timeout.

## 2. Independence from TFT Display
`I2sAudioEngine` has zero dependency on `DisplayDriver` or `LovyanGFX`. All Serial audio diagnostics (`mic_test`, `mic_level`, `speaker_test`, `audio_status`, `audio_stop`, `audio_perf`) operate even if the TFT fails to initialize.
