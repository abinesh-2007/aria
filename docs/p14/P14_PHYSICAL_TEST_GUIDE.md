# P14 Physical Device Test Guide (`P14_PHYSICAL_TEST_GUIDE.md`)

## 1. Pre-Flight Wiring & Safety Check
1. Verify `SPK+` and `SPK-` connect **only** to the 8-ohm 0.5W speaker (neither tied to `GND`).
2. Verify INMP441 (`SCK=0, WS=1, SD=5, L/R=GND, VDD=3.3V`) and MAX98357A (`BCLK=0, LRCLK=1, DIN=10`).
3. Flash `a:\app\firmware\ARIA_Orbit_Companion\ARIA_Orbit_Companion.ino` using `PartitionScheme=min_spiffs`.

## 2. Standalone Serial Audio Diagnostics (Independent of TFT/Android)
Open Serial Monitor at `115200` baud:
1. Run `audio_help` -> verify command list prints.
2. Run `mic_test`, speak near INMP441, then run `mic_level` -> verify `Samples > 0`, `Rate ~ 16000Hz`, `RMS` rises when speaking vs silence, `Clip < 1%`.
3. Run `audio_stop`.
4. Run `speaker_test` -> verify clean, low-volume 440 Hz tone for 400 ms without distortion or pops.
5. Run `audio_perf` -> record `HeapFree` and `LargestBlock`.

## 3. End-to-End VoiceLink Checklist (Phone + Robot)
1. Install `a:\app\build\app\outputs\flutter-apk\app-arm64-v8a-debug.apk`.
2. Open **Settings -> Bluetooth Companion**, scan & connect to **ARIA-Orbit**.
3. Under **VoiceLink Hardware Audio**, tap **Setup Wi-Fi** (or **Robot SoftAP**) and verify **Audio Linked** badge.
4. Tap **Mic Test**, **Speaker Test**, and **Ping RTT**.
5. Set Mic Source = **Robot** and Speaker Source = **Robot**.
6. Open **Voice Studio** -> Tap **Speak**, speak in English/Tamil/Hindi into the robot mic -> Tap **Stop**.
7. Verify Whisper transcribes the speech, Gemma generates a response, and the robot's MAX98357A plays the voice while the circular TFT animates `talking` in sync with actual playback.
8. Verify **Stop Speaking** immediately halts robot speaker output, and BLE/music/navigation remain functional.
