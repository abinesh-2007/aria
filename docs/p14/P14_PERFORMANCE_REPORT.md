# P14 Performance & Resource Report (`P14_PERFORMANCE_REPORT.md`)

## 1. ESP32-C3 Compiled Memory Footprint (`esp32:esp32:esp32c3:PartitionScheme=min_spiffs`)

| Build | Flash Used | Max Flash | Static RAM Used | Free Local/Heap |
| :--- | :--- | :--- | :--- | :--- |
| P13 GC9A01 (BLE + TFT, no Wi-Fi/I2S) | 1,164,832 B (59%) | 1,966,080 B | 56,068 B (17%) | 271,612 B |
| **P14 GC9A01 + VoiceLink (Wi-Fi + mbedTLS + I2S)** | **1,615,262 B (82%)** | **1,966,080 B** | **93,236 B (28%)** | **234,444 B** |

## 2. Fixed-Buffer Audio Allocations
- `_spkRing`: `320 * 16` `int16_t` = `10,240` B (`320 ms` jitter buffer)
- `_rxRaw32`: `320` `int32_t` = `1,280` B
- `_txChunk` / `_micScratch`: `640` B each
- `_pktBuf` / `_txEncryptScratch`: `1,298` B each
- I2S DMA: `6` buffers × `320` samples
- **Bandwidth**: `16,000 Hz × 2 B = 32,000 B/s` (`256 kbps`) raw PCM + `18 B` header/CRC per `640 B` packet (~2.8% framing overhead).

## 3. Runtime Measurements Requiring Physical Hardware
Runtime `ESP.getFreeHeap()`, `ESP.getMaxAllocHeap()`, Wi-Fi+BLE coexistence jitter, and end-to-end RTT latency require flashing to a physical ESP32-C3 (`audio_perf` / `perf` Serial commands).
