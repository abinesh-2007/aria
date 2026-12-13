# P15.1 ARIA Link — Test Report

## 1. Automated Verification (Observed)
- **`flutter analyze`**: `No issues found!`
- **Flutter Tests (`test/p15_1_aria_link_test.dart`, `test/p15_seamless_intelligence_test.dart`, `test/p14_voicelink_test.dart`)**: `11/11 passed` (`All tests passed!`). Covers explicit Robot source rejection without silent fallback, all 4 I/O combinations (simulated), manual Start/Stop/Send/Cancel/StopSpeaking, duplicate Start prevention, empty recording rejection, connection loss during recording, and `AriaLinkScreen` widget rendering (`Simulated Preview`, `Voice Ready`, `Firmware-limited volume`).
- **Android Kotlin Unit Tests (`.\gradlew.bat :app:testDebugUnitTest`)**: `BUILD SUCCESSFUL` (includes `AriaLinkProtocolTest`: `ENETUNREACH` translation, `RESP_SOFTAP_INFO` XOR-masked decryption, and `RESP_DIAG_STATS` decoding).
- **ESP32-C3 Firmware Compile (`arduino-cli`, `esp32:esp32:esp32c3:PartitionScheme=min_spiffs`)**: Exit code `0` (`1,648,948` bytes Flash [83%], `94,796` bytes static RAM [28%], `232,884` bytes free for local variables/heap).
- **ARM64 Debug APK (`flutter build apk --debug --target-platform android-arm64 --split-per-abi`)**: Built `build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk` (`177,888,243` bytes), `apksigner verify` passed (`CN=Android Debug`).

## 2. Physically Unverified (Requires Physical ESP32-C3 + Phone)
- End-to-end physical `WifiNetworkSpecifier` approval dialog & SoftAP TCP socket binding on your OnePlus device.
- Physical GC9A01 TFT expressions (`VL|TFT|*`, SENTIENT faces) and INMP441 -> Whisper -> Gemma -> TTS -> MAX98357A speaker audio loop.
