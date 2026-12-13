# P14 VoiceLink Test & Verification Report (`P14_TEST_REPORT.md`)

## 1. ESP32-C3 Firmware Compilation (`arduino-cli 1.5.0`, ESP32 Core `2.0.14`, `PartitionScheme=min_spiffs`)

| Profile | Outcome | Flash Used | Max Flash | Static RAM Used | Free Local/Heap |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **P14 GC9A01 + VoiceLink (default)** | **Pass (`exit 0`)** | **1,615,262 B (82%)** | **1,966,080 B** | **93,236 B (28%)** | **234,444 B** |
| **P14 Legacy SSD1306 (`-DARIA_HW_PROFILE_SSD1306`)** | **Pass (`exit 0`)** | **1,510,282 B (76%)** | **1,966,080 B** | **92,284 B (28%)** | **235,396 B** |

## 2. Flutter Static Analysis
- `flutter analyze --no-pub lib test` -> `No issues found! (ran in 7.5s)` (`exit 0`).

## 3. Flutter Unit & Widget Tests
Command: `flutter test --no-pub test/p14_voicelink_test.dart test/p13_sentient_companion_test.dart test/companion_ble_test.dart test/navigation_map_test.dart test/aria_phase2_companion_personality_test.dart test/aria_p8_8a_lifecycle_stress_test.dart test/aria_speech_formatter_test.dart test/widget_test.dart`
- **Result**: `69` tests passed, `0` failed, `0` skipped (`exit 0`).
- **VoiceLink Coverage (`test/p14_voicelink_test.dart`)**:
  - `VoiceLinkInfo.fromMap` native status parsing.
  - `VoiceLinkAudioRouter` explicit Robot Mic / Robot Speaker failure without silent fallback.
  - `VoiceLinkAudioRouter` automatic robot routing when BLE + VoiceLink Wi-Fi are connected.
  - `VoiceLinkCard` widget rendering (status badge, RTT chip, input/output segmented buttons).

## 4. Android Kotlin JVM Unit Tests
Command: `.\gradlew.bat :app:testDebugUnitTest --console=plain`
- **Result**: `BUILD SUCCESSFUL` (`exit 0`), `77` tests passed across `14` suites, `0` failures, `0` skipped.
- Includes `VoiceLinkProtocolTest` (3/3): BLE `VL|` command encoding/sanitization, `0x83` status packet decoding, 22,050 Hz -> 16,000 Hz PCM resampling, RMS calculation, and 256-bit key generation.

## 5. ARM64 Debug APK Build
- `flutter build apk --debug --target-platform android-arm64 --split-per-abi` -> `exit 0` (`67.0s`).
- Output: `A:\app\build\app\outputs\flutter-apk\app-arm64-v8a-debug.apk`.

## 6. Unverified Hardware Items
Physical ESP32-C3 + INMP441 + MAX98357A + GC9A01 TFT and physical Android phone testing were **not** executed in this session (no physical hardware or `adb` attached). Follow `P14_PHYSICAL_TEST_GUIDE.md` for on-device verification.
