# P15.1 ARIA Link — Hardware Test Guide

1. **Flash Firmware**: Open `firmware/ARIA_Orbit_Companion/ARIA_Orbit_Companion.ino` in Arduino IDE (`ESP32C3 Dev Module`, `USB CDC On Boot: Enabled`, `Partition Scheme: Minimal SPIFFS`, `Upload Speed: 115200`, `Flash Mode: DIO`). Hold `BOOT`, tap `RST`, release `BOOT`, then Upload.
2. **Install APK**: Install `build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk`.
3. **Connect in ARIA Link**: Settings -> **ARIA Link** -> **Connect Robot** -> **Connect Wi-Fi** (approve the Android `ARIA-Orbit-Audio` prompt for Robot Direct Wi-Fi, or enter 2.4 GHz Hotspot/Wi-Fi). Wait for **Voice Ready**.
4. **Verify All 4 Combinations**:
   - Test A: Phone Mic -> Phone Speaker
   - Test B: Robot Mic -> Phone Speaker
   - Test C: Phone Mic -> Robot Speaker
   - Test D: Robot Mic -> Robot Speaker
5. **Independent Test Lab**: Open **Hardware Test Lab & Diagnostics** to test TFT colors/eyes/expressions, Phone/Robot Mic capture & replay, Robot local 440 Hz tone, TTS sample playback, STT-only, and AI+TTS text tests.
