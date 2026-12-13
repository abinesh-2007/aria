# P15 Complete Physical Acceptance Test Guide (`P15_COMPLETE_PHYSICAL_TEST_GUIDE.md`)

Perform these 8 stages sequentially on physical hardware:

1. **Stage 1 — Firmware & Standalone TFT**: Flash `a:\app\firmware\ARIA_Orbit_Companion\ARIA_Orbit_Companion.ino` (`min_spiffs`). Open Serial `115200`: run `caps`, `selftest`, `tft_test red`, `tft_test green`, `tft_test blue`, `tft_test eyes`, `tft_test stripe`. If artifacts/blank occur, test `tft_spi 20` then `tft_test eyes`.
2. **Stage 2 — Standalone Microphone (INMP441)**: Run `mic_test`, speak near mic, run `mic_level` -> verify `Rate ~ 16000Hz`, `RMS` rises when speaking vs silence, `Clip < 1%`. Run `audio_stop`.
3. **Stage 3 — Speaker Safety & Tone (MAX98357A + 0.5W 8-ohm)**: Confirm `SPK+`/`SPK-` are NOT tied to GND. Run `speaker_test` -> verify clean 440 Hz tone without distortion. Measure `Vrms` across an 8-ohm load (`<= 2.0 Vrms`) before raising volume.
4. **Stage 4 — Android APK & Secure Association**: Install `a:\app\build\app\outputs\flutter-apk\app-arm64-v8a-debug.apk`. Open **Settings -> Bluetooth Companion**, pair **ARIA-Orbit**, set up Wi-Fi or SoftAP, confirm **Voice Ready** badge (`VL02` AEAD + BLE `VL|AUTH`).
5. **Stage 5 — End-to-End Voice Conversation**: Set Mic/Speaker to **Robot**. Test English, Tamil, Hindi, mixed-language, local offline Gemma, SearchMob, and long streaming replies.
6. **Stage 6 — Expression & Audio Sync**: Verify `listening`, `attentive_listening`, `thinking`, `searching`, `talking` mouth RMS sync, and immediate `interrupted` + mouth closure on **Stop**.
7. **Stage 7 — Coexistence & Recovery**: Test Music Dashboard + Voice turn restoration, Google Maps navigation priority, battery/charging sync, BLE/Wi-Fi drop recovery, and robot reboot.
8. **Stage 8 — Sustained Endurance**: Run 10+ consecutive voice turns; inspect Serial `audio_perf` for `MinFree`, `LargestBlock`, `MicOver`, `SpkUnder`, `AuthFail`, and `FrameMs`.
