# P14 Speaker Safety (`P14_SPEAKER_SAFETY.md`)

## 1. 0.5W 8-Ohm Speaker Protection
- **Electrical Limit**: $P = 0.5\text{ W}$, $R = 8\ \Omega \implies V_{rms,\max} = \sqrt{0.5 \times 8} = 2.0\text{ V}_{rms}$ ($2.83\text{ V}_{peak}$).
- **Firmware Protections (`I2sAudioEngine.cpp`)**:
  - Default `volumePct = 25%`.
  - Firmware-enforced ceiling `hardCeilingGain = 0.35f` applied after user volume scaling (`effectiveGain = (volumePct / 100.0f) * 0.35f`).
  - `10 ms` (`160` sample) linear fade-in/fade-out ramps to eliminate start/stop pops.
  - Hard sample clamping to `[-32768, 32767]`.
  - `i2s_zero_dma_buffer` + I2S TX uninstall when idle; no full-scale startup tone.
  - Standalone `speaker_test` uses a brief `400 ms`, `440 Hz` sine wave at `0.35` pre-ceiling amplitude.
- **Hardware Validation Required**: Before raising `hardCeilingGain` above `0.35f`, measure true RMS voltage across `SPK+`/`SPK-` with an 8-ohm dummy load and oscilloscope/true-RMS meter under your actual MAX98357A `VDD` and `GAIN` pin configuration.
