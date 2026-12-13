# P15 Integration & Regression Test Report (`P15_INTEGRATION_TEST_REPORT.md`)

## 1. Automated Verification Summary

| Check | Result | Exact Metrics |
| :--- | :--- | :--- |
| ESP32-C3 GC9A01 Firmware (`min_spiffs`) | **Pass (`exit 0`)** | Flash `1,630,400` B (82%), Static RAM `95,260` B (29%), `232,420` B free |
| ESP32-C3 Legacy SSD1306 Firmware (`-DARIA_HW_PROFILE_SSD1306`) | **Pass (`exit 0`)** | Flash `1,524,738` B (77%), Static RAM `94,300` B (28%), `233,380` B free |
| `flutter analyze --no-pub lib test` | **Pass (`exit 0`)** | `No issues found! (ran in 4.0s)` |
| Flutter Unit & Widget Tests (9 suites) | **Pass (`exit 0`)** | `72` passed, `0` failed, `0` skipped |
| Android Kotlin JVM Tests (`:app:testDebugUnitTest`) | **Pass (`exit 0`)** | `79` passed across `14` suites (`VoiceLinkProtocolTest` 5/5), `0` failed, `0` skipped |
| ARM64 Debug APK (`app-arm64-v8a-debug.apk`) | **Pass (`exit 0`)** | Built + verified via `apksigner` (`CN=Android Debug`) |

## 2. Simulated Integration Harness Coverage (`test/p15_seamless_intelligence_test.dart`)
- **Simulated Scenarios**:
  - Cold/disconnected -> BLE-only (must NOT report `Voice Ready`) -> Wi-Fi + AEAD authenticated (`Voice Ready`).
  - Single-owner activity progression: `listening` -> `attentive_listening` -> `thinking` -> `talking`.
  - Coordinated cancellation (`cancelAllActiveWork`): cancels recording/TTS first, sends `VL|CANCEL`, then emits `interrupted` without `idle` race overwrite.
  - `IncrementalSpeechSegmenter`: English, Tamil, Hindi (`।`) streaming phrase extraction with code-fence & hidden-tag filtering.
  - `ExperienceLatencyTrace`: monotonic relative stage latency computation.
- **Physical Scenarios**: All hardware-dependent workflows (physical GC9A01 TFT, INMP441 mic, MAX98357A speaker power, live BLE/Wi-Fi RF coexistence) remain **unverified on physical hardware** until `P15_COMPLETE_PHYSICAL_TEST_GUIDE.md` is executed.
