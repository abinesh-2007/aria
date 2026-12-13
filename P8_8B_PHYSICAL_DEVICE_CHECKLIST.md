# ARIA P8.8B — Physical Device Acceptance Checklist (OnePlus ARM64)

Target device: Physical OnePlus ARM64 Android phone  
APK under test: `build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk`  
Precondition: Do **not** begin until P8.8A engineering acceptance sign-off is complete.

---

## Pre-Test Setup
- [ ] Install `app-arm64-v8a-debug.apk` on the physical OnePlus ARM64 device via USB (`adb install -r ...`).
- [ ] Verify available internal storage (>= 8 GB free recommended for Gemma 4 E2B + Whisper Small Q5 + Indic Tiny Tamil & Hindi).
- [ ] Verify offline English TTS voice data is installed in Android System Settings (`Text-to-speech output` -> `Google Speech Services` -> English offline voice pack).
- [ ] Open ARIA -> Voice Settings / Model Pack Manager and download/verify:
  - [ ] Gemma 4 E2B (`gemma-4-E2B-it.litertlm`)
  - [ ] Whisper Small Q5 (`ggml-small-q5_1.bin`)
  - [ ] Indic Tiny Tamil (`indic_tiny_ta`)
  - [ ] Indic Tiny Hindi (`indic_tiny_hi`)
- [ ] Enable Airplane Mode (Wi-Fi OFF, Mobile Data OFF, Bluetooth OFF unless testing BT headset).

---

## Physical Device Acceptance Checks (16 Items)

1. **Real Microphone Capture in Quiet Room**
   - [ ] Tap mic in Companion -> speak clearly in quiet room -> speech is captured, VAD/stop works cleanly, no clipped input or empty transcript.
2. **Real Microphone Capture with Mild Background Noise**
   - [ ] Speak with fan/TV/street noise in background -> Whisper Small Q5 still produces usable transcript without hallucinating long filler text.
3. **Real Speaker Output + Acoustic Echo / Mic-Interrupts-TTS**
   - [ ] While ARIA is speaking through the phone speaker, tap mic to interrupt -> TTS playback stops immediately, mic capture starts cleanly without capturing ARIA's own trailing audio.
4. **Bluetooth / Wired Earphone Routing**
   - [ ] Connect wired or Bluetooth headset -> record via headset mic and confirm TTS plays through headset; disconnect headset mid-session and verify clean fallback to phone speaker.
5. **Offline Airplane Mode Voice Conversations**
   - [ ] With Airplane Mode ON, complete full voice turns in:
     - [ ] English
     - [ ] Tamil
     - [ ] Tanglish
     - [ ] Hindi
     - [ ] Hinglish
   - [ ] Verify current-info questions (e.g., weather/news/prices) refuse honestly instead of hallucinating live data.
6. **Gemma 4 E2B Automatic Loading & Memory Behavior on Real RAM**
   - [ ] Cold-launch ARIA -> confirm Gemma 4 E2B auto-loads via P7 lifecycle without manual model-load taps; monitor for OOM or sluggish UI.
7. **Whisper Small Q5 ARM64 Inference Latency**
   - [ ] Record 4–6 second utterances across EN/TA/HI -> measure actual ARM64 STT latency (expect substantially faster than x86_64 emulator).
8. **Indic Tiny Tamil & Hindi Audio Quality on Phone Speaker**
   - [ ] Listen to Tamil, Tanglish, Hindi, and Hinglish replies on the phone speaker -> confirm natural prosody, clear pronunciation, and zero clipping/crackle.
9. **Android Offline English System TTS Quality**
   - [ ] Listen to English replies -> confirm offline Android system TTS speaks clearly with no network dependency.
10. **Voice Pack Download Over Real Network (Wi-Fi / 4G / 5G)**
    - [ ] Turn Wi-Fi ON briefly -> test downloading/canceling/resuming a voice pack in Voice Pack Manager -> confirm progress UI, SHA-256 verification, and storage update.
11. **Voice Pack Deletion & Re-Download**
    - [ ] Delete a downloaded TTS/STT pack -> confirm graceful fallback/error message when speaking in that language -> re-download and confirm recovery.
12. **Battery & Thermal Stability Across 10–15 Consecutive Turns**
    - [ ] Run 10–15 consecutive voice turns -> note device temperature, battery drain, and whether latency degrades due to thermal throttling.
13. **Companion vs AI Chat Isolation**
    - [ ] Run voice turns in Companion, switch to AI Chat and run voice turns -> confirm separate histories, separate persona/voice behavior, and clean cancellation when switching screens mid-turn.
14. **Backgrounding / Screen Lock / Incoming Call Interruption**
    - [ ] Press home/lock screen or simulate incoming call during STT/Gemma/TTS -> confirm clean pause/cancellation and no stuck `listening`/`speaking` state on resume.
15. **App Restart Persistence**
    - [ ] Force-close and reopen ARIA -> verify installed voice packs, selected voice/speaker/speed settings, and conversation history persist.
16. **Final Human Sign-Off**
    - [ ] Record measured ARM64 cold/warm latencies (STT, Gemma TTFT, Gemma total, TTS, audio playback), any defects found, and Go/No-Go decision for user beta.
