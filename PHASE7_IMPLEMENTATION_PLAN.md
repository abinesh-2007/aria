# Phase 7 — Implementation Plan (Voice & Personality)

**Date**: 2026-11-17  
**Prerequisite**: User approval of `PHASE7_VOICE_CAPABILITY_AUDIT.md` and `PHASE7_VOICE_ARCHITECTURE.md`  
**Target Platform**: Android (`minSdk = 26`, `arm64-v8a`, 8 GB RAM)

---

## Implementation Sequence (Small, Testable Prompts)

### Prompt 1 — Voice Capability Audit & Architecture (Current)
- **Scope**: Inspect codebase, verify offline STT/TTS models/licenses/RAM budgets, and produce audit, architecture, and plan documents.
- **Deliverables**: `PHASE7_VOICE_CAPABILITY_AUDIT.md`, `PHASE7_VOICE_ARCHITECTURE.md`, `PHASE7_IMPLEMENTATION_PLAN.md`.
- **Gate**: Zero code/dependency modifications; `flutter analyze`, `flutter test`, and debug APK build pass.

---

### Prompt 2 — Native Audio Capture, `RECORD_AUDIO` Permissions, & Voice Model Downloads
- **Scope**:
  - Add `RECORD_AUDIO` permission and runtime permission check flow.
  - Implement `VoicePlatformChannel.kt` with native `AudioRecord` (16 kHz mono PCM16) and `AudioTrack` playback.
  - Extend `ModelDownloadService` / Model Manager catalog with downloadable offline voice packs (Whisper Base/Tiny Int8 STT + Piper `en_US` / `hi_IN` / `ta_IN` voices).
- **Tests**:
  - Unit tests for `VoiceSettings` persistence, permission-denied handling, audio buffer cleanup, and voice model storage/download state.
  - Verify `flutter analyze`, `flutter test`, and debug APK build.

---

### Prompt 3 — Offline Speech-to-Text (Sherpa-ONNX) & Multilingual Input
- **Scope**:
  - Integrate `sherpa_onnx` (`^1.13.2`) for offline Whisper Tiny/Base Int8 transcription on `Dispatchers.IO` / Isolate.
  - Implement `SherpaSttService` supporting Tamil (`ta`), Hindi (`hi`), English (`en`), and auto-detect/mixed Tanglish input.
  - Wire microphone button in `CompanionScreen` and `AIChatScreen` with live listening/transcribing indicator and cancellation.
- **Tests**:
  - Unit & integration tests for STT lifecycle (`listening` $\rightarrow$ `transcribing` $\rightarrow$ `sendMessage`), empty/silent audio handling, cancellation, and mode isolation.
  - Physical-device verification of English, Tamil, Hindi, and Tanglish speech capture.

---

### Prompt 4 — Offline Text-to-Speech (Piper VITS via Sherpa-ONNX + Offline Android TTS Fallback)
- **Scope**:
  - Implement `PiperTtsService` using `sherpa_onnx` `OfflineTtsPiperModelConfig` (with `AndroidOfflineTtsFallback` for `ta_IN` or when a voice pack is not downloaded).
  - Implement sentence-chunked streaming synthesis (`[.!?\n]`) so Gemma's streamed tokens speak naturally with low first-word latency.
  - Wire `VoiceSettings` (`speechSpeed`, `speechPitch`) in `SettingsScreen` (persisting the existing UI preview sliders) and add "Read Aloud" / "Stop Speaking" controls in both modes.
- **Tests**:
  - Unit tests for sentence chunker, TTS queue cancellation/interruption, single-voice RAM lifecycle, and error fallback to text.

---

### Prompt 5 — Dual-Mode Voice Experience Tuning & End-to-End Verification
- **Scope**:
  - Tune Companion Mode voice responses (warm, concise, Tamil/Tanglish/Hindi/English natural cadence, personality-aware speed/pitch).
  - Tune AI Chat Mode voice responses (clear spoken summaries, skipping verbose markdown/code symbol reading).
  - Full 8 GB RAM physical-device profiling (RAM usage, latency, thermal behavior, interruption, and Airplane Mode verification).
- **Tests**:
  - End-to-end voice pipeline tests across both modes, memory/mode isolation checks, and physical-device test report.
