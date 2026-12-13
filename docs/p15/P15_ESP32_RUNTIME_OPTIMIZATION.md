# P15 ESP32 Runtime Optimization (`P15_ESP32_RUNTIME_OPTIMIZATION.md`)

- **Single-Core Scheduling (`ARIA_Orbit_Companion.ino`)**:
  - BLE, `VoiceLinkTransport` (I2S + AES-256-GCM TCP), and Serial CLI are serviced on every `loop()` iteration before display rendering.
  - Adaptive frame pacing: `33 ms` (~30 FPS) idle/normal, `45 ms` (~22 FPS) during live Wi-Fi audio streaming, `120 ms` (~8 FPS) when sleeping.
- **Zero Per-Frame Heap Allocation**:
  - `DisplayDriver` uses a single `240x12` RGB565 stripe sprite (`5,760 B`).
  - `I2sAudioEngine` uses fixed `_spkRing[5120]` (`10,240 B`), `_rxRaw32[320]`, `_txChunk[320]`.
  - `VoiceLinkTransport` uses fixed `_pktBuf`, `_txPacketScratch`, `_rxPlainScratch`.
- **Serial Diagnostics (`SerialShowcase.cpp`)**:
  - `perf`, `audio_perf`, `tft_test <red|green|blue|white|black|eyes|stripe>`, `tft_spi <mhz>`, `audio_reset_key`.
