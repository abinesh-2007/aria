# ARIA P13 — Security & Reliability Report (`P13_SECURITY_REPORT.md`)

- **Input Validation**: Firmware command parser bounds all text buffers (`bleRxBuf[256]`), clamps battery (`0..100`), intensity (`10..125`), brightness (`5..100`), halo (`0..100`), gaze (`-100..100`), and navigation arrays (`kMaxNavRoads=12`, `kMaxRoadPts=16`, `kMaxRoutePts=24`). Unknown expressions/themes/concepts are safely ignored without crashing.
- **BLE Security Limitation**: Just as in V2, ESP32-C3 GATT characteristics do not yet enforce encrypted bonding (`ESP_BLE_SEC_ENCRYPT`). Pairing/bonding authentication must be completed before transmitting live microphone audio in the future Voice phase.
- **Android Compliance**: Zero new sensitive permissions added (`NotificationListenerService` remains strictly scoped to `com.google.android.apps.maps` + `MediaSessionManager`).
