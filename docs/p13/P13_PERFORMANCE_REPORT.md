# ARIA P13 — Performance & Resource Report (`P13_PERFORMANCE_REPORT.md`)

## 1. ESP32-C3 Flash & Static RAM Comparison (`arduino-cli 1.5.0`, Core `2.0.14`)

| Metric | V2 Baseline (`SSD1306`) | P13 (`GC9A01 + 76 Expr + 13 Seq + 10 Themes + Nav V3`) | Delta |
|---|---|---|---|
| **Flash (Program Storage)** | `1,017,292` B (`77%` of `1,310,720` B) | `1,164,832` B (`59%` of `1,966,080` B `min_spiffs` OTA; `88%` of `1.31 MB` default) | `+147,540` B |
| **Static RAM (Globals)** | `41,556` B (`12%` of `327,680` B) | `56,068` B (`17%` of `327,680` B) | `+14,512` B |
| **Remaining Heap/Stack Space** | `286,124` B | `271,612` B | `-14,512` B |

## 2. Embedded Memory & Frame Pacing Strategy
- **Stripe Sprite Buffer**: `240 × 12 × 2 = 5,760` bytes instead of `115,200` / `230,400` bytes full framebuffer.
- **BLE V3 Vector Navigation**: Compact `0x10 PKT_NAV_VECTOR` payload (~40–320 bytes) replaces `115,200`-byte color bitmaps.
- **Runtime Hardware Timing**: Pending physical ESP32-C3 + GC9A01 measurement (`perf` Serial command reports `HeapFree`, `LargestBlock`, `FrameMs`, and `SpiUs`).
