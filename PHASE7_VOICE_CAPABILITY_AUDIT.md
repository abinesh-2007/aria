# Phase 7 — Voice Capability Audit

**Audit Date**: 2026-11-17  
**Project**: AI Companion Application  
**Target Platform**: Android (`minSdk = 26`, `compileSdk` / `targetSdk` per Flutter toolchain, target device 8 GB RAM)  
**Active LLM**: Gemma 4 E2B Int4 (`.litertlm`, ~2.4 GB) via Google LiteRT-LM Android SDK `0.19.0`  
**Status**: Audit Only (No voice features implemented yet)

---

## 1. Existing Project Audit Findings

Direct inspection of the repository confirms the following factual baseline:

| Area | Current State in Repository |
| :--- | :--- |
| **Flutter Audio / Voice Dependencies (`pubspec.yaml`)** | **None.** Installed packages are `flutter_riverpod: ^3.3.2`, `go_router: ^17.5.0`, `image_picker: ^1.2.3`, `image: ^4.13.1`, `path_provider: ^2.1.6`, `syncfusion_flutter_pdf: ^33.2.13`, and `cupertino_icons: ^1.0.8`. |
| **Sherpa-ONNX / Piper TTS Integration** | **None.** Neither `sherpa_onnx`, `onnxruntime`, nor `piper` exists in `pubspec.yaml` or `android/app/build.gradle.kts`. |
| **Microphone & Audio Permissions (`AndroidManifest.xml`)** | **None.** Currently declares only `INTERNET`, `ACCESS_NETWORK_STATE`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_DATA_SYNC`, and `POST_NOTIFICATIONS`. `RECORD_AUDIO` is **not** declared. |
| **Android Native Audio / Build (`android/app/build.gradle.kts`)** | `minSdk = 26` (Android 8.0+), Java/Kotlin JVM 17. Dependencies: `androidx.core:core-ktx:1.13.1`, `litertlm-android:0.19.0`, `kotlinx-coroutines-android:1.8.1`. No `abiFilters` restriction currently set (Flutter defaults to `arm64-v8a`, `armeabi-v7a`, `x86_64` depending on build). |
| **Existing Voice UI Placeholders** | - [`companion_screen.dart`](file:///a:/app/lib/features/companion/presentation/screens/companion_screen.dart#L780-L795): Microphone icon (`Icons.mic_none_rounded`) shows a SnackBar: *"Voice STT & TTS speech engine will be activated in Phase 7."*<br/>- [`settings_screen.dart`](file:///a:/app/lib/features/settings/presentation/screens/settings_screen.dart#L23-L285): UI-only `_voicePitch` and `_voiceSpeed` sliders under *"Voice Characteristics (Phase 6 Preview)"* (local widget state, not persisted). |
| **AI Streaming & Mode Isolation** | [`GemmaLocalAiEngine.kt`](file:///a:/app/android/app/src/main/kotlin/com/aicompanion/app/ai_companion/GemmaLocalAiEngine.kt) streams tokens via Kotlin `Flow` over `EventChannel` (`com.aicompanion.app/gemma_stream`), serialized with `inferenceMutex`. [`BaseModeChatNotifier`](file:///a:/app/lib/core/ai/mode_chat_state.dart) keeps `AiMode.companion` and `AiMode.aiChat` histories, prompts, and memories strictly isolated. |
| **Language & Personality Configuration** | [`PromptConfiguration`](file:///a:/app/lib/core/ai/ai_prompt_manager.dart) stores `companionName`, `companionPersonality` (`cheerful`, `calm`, `witty`, `empathetic`, `energetic`), `userName`, and `preferredLanguage` (including Tamil, Tanglish, Hindi, English). |

---

## 2. Candidate Libraries & Models Evaluation

### A. Offline Speech-to-Text (STT)

| Component | Version / Variant | Purpose | Android Compat | Supported Languages | Size | License & Commercial Notes | Known Limitations |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **`sherpa_onnx` (Flutter + Native ONNX)** | `^1.13.2` (`sherpa_onnx_android`) | Unified offline STT + TTS C++/ONNX runtime | API 26+, `arm64-v8a`, `armeabi-v7a`, `x86_64` | Model-dependent | ~15–25 MB native `.so` overhead | **Apache 2.0** (permissive commercial use) | Must run inference off the UI thread (Dart Isolate or Kotlin `Dispatchers.IO`) to prevent frame drops. |
| **Whisper Tiny Multilingual (Int8 ONNX)** | `sherpa-onnx-whisper-tiny` (Int8) | Fast edge multilingual STT | Android CPU (`arm64-v8a`) | Tamil (`ta`), Hindi (`hi`), English (`en`), 90+ languages | **~98 MB** (~12 MB encoder + ~86 MB decoder) | **MIT** (OpenAI Whisper weights) | Lower accuracy on heavy regional accents and noisy environments. |
| **Whisper Base Multilingual (Int8 ONNX)** | `sherpa-onnx-whisper-base` (Int8) | Balanced accuracy/speed multilingual STT | Android CPU (`arm64-v8a`) | Tamil (`ta`), Hindi (`hi`), English (`en`) | **~150–290 MB** | **MIT** (OpenAI Whisper weights) | Higher latency than Tiny (~1–2.5s estimated per utterance on mobile CPU; unverified on device). |
| **Audio Capture (`record` / Native `AudioRecord`)** | `android.media.AudioRecord` (Android SDK) or `record` (`^5.x`/`^6.x`) | 16 kHz mono 16-bit PCM capture | API 26+ built-in | Language-agnostic | 0 KB (built-in) / < 1 MB | Android SDK (Apache 2.0) / `record` (MIT/Apache) | Requires runtime `RECORD_AUDIO` permission and explicit `AudioRecord.release()`. |

**Tanglish Evaluation (Critical Finding)**:
- Offline ASR models (including Whisper) do **not** have a dedicated "Tanglish" language token.
- When a user speaks code-switched Tamil + English, Whisper outputs either Tamil script (`தமிழ்`) + English words, or phonetic Latin approximations depending on the active language hint.
- **Architectural Mitigation**: Gemma 4 E2B understands both Tamil script and Tanglish seamlessly. Passing STT output directly into Gemma 4 E2B while preserving `PromptConfiguration.preferredLanguage = 'Tanglish'` allows Gemma to reply naturally in Tanglish even if STT transcribes Tamil words in Tamil script. Physical-device testing is required to measure real-world Tanglish WER.

---

### B. Offline Text-to-Speech (TTS)

| Component | Version / Variant | Purpose | Android Compat | Supported Languages | Size | License & Commercial Notes | Known Limitations |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Sherpa-ONNX VITS-Piper Integration** | Built into `sherpa_onnx` `^1.13.2` (`OfflineTtsPiperModelConfig`) | Run `.onnx` Piper VITS voices without GPL `piper1-gpl` binary | API 26+, `arm64-v8a` | Voice-dependent | Shared with `sherpa_onnx` runtime | Engine: **Apache 2.0**. *Note: check `espeak-ng-data` GPL-3.0 packaging requirements before commercial release.* | Requires `espeak-ng-data` phonemizer bundle (~10–15 MB) for English/multi-locale phonemization. |
| **Piper `en_US-lessac-medium`** | `rhasspy/piper-voices` | Natural English voice | Android CPU via `sherpa_onnx` | English (`en_US`) | **~63.2 MB** | **MIT** | Speaks only English/Latinized text; mispronounces native Tamil/Devanagari Unicode characters. |
| **Piper `hi_IN-rohan-medium` / `priyamvada`** | `rhasspy/piper-voices` | Hindi neural voice | Android CPU via `sherpa_onnx` | Hindi (`hi_IN`) | **~63–81 MB** | **MIT** | Requires Devanagari input for Hindi words. |
| **Tamil Piper VITS Voices (`ta_IN`)** | Community / AI4Bharat *Rasa*-derived (e.g., `ta_IN-rasa` / *ValluvarNeural*) | Tamil neural voice | Android CPU via `sherpa_onnx` | Tamil (`ta_IN`) | **~63.5 MB** | **Varies (CC-BY-4.0 or CC-BY-NC-SA-4.0)** — *Non-commercial (`NC`) variants cannot be used commercially!* | Fewer official `rhasspy/piper-voices` options; Tanglish (Latin-script Tamil) needs either a dedicated pronunciation/transliteration bridge or `en_US` fallback. |
| **Android `TextToSpeech` (Fallback)** | `android.speech.tts.TextToSpeech` (System API) | Zero-download fallback offline TTS when device has Google/OEM offline voice packs installed | API 26+ built-in | `en-US`, `en-IN`, `hi-IN`, `ta-IN` (if offline pack installed on phone) | **0 MB** in APK | Android SDK (Apache 2.0) | Voice quality and offline availability vary by OEM/user settings; not guaranteed if user has not downloaded system voice packs. |
| **Audio Playback (`AudioTrack`)** | `android.media.AudioTrack` (Android SDK) | Low-latency PCM audio playback & instant barge-in stop | API 26+ built-in | N/A | 0 KB | Android SDK (Apache 2.0) | Must manage audio focus (`AudioManager`) and release `AudioTrack` on stop/dispose. |

---

## 3. Target Device Performance & Memory Assessment (8 GB RAM)

*Note: Exact runtime latencies and RAM figures below are **estimates** based on model sizes and Gemma 4 E2B's observed baseline; they have **not** yet been measured on physical hardware.*

| Resource / Metric | Estimated Impact | Risk Level | Mitigation Strategy |
| :--- | :--- | :--- | :--- |
| **Gemma 4 E2B (Active in RAM)** | ~2.5 – 3.2 GB RAM | Baseline | Keep existing `GemmaLocalAiEngine` loaded; do not duplicate model instances. |
| **Whisper Base Int8 (STT)** | ~250 – 450 MB RAM during active transcription | Medium | Load on-demand or keep Whisper Tiny/Base Int8; **do not** run STT and TTS synthesis concurrently with Gemma inference. |
| **Piper VITS Voice (TTS)** | ~120 – 220 MB RAM per loaded voice | Low–Medium | Load only the **active language's** voice (`en`, `hi`, or `ta`), never all 3 in RAM simultaneously. Unload unused voice on language switch. |
| **Peak Combined RAM (8 GB Device)** | ~3.0 – 3.9 GB (sequential) vs ~4.5+ GB (concurrent) | Medium | Enforce **sequential pipeline execution** (STT completes $\rightarrow$ Gemma streams $\rightarrow$ TTS synthesizes sentence-by-sentence). |
| **Storage Footprint** | ~100–250 MB (STT) + ~64 MB per TTS voice | Low | Reuse Phase 5's `ModelDownloadService` foreground downloader so voice packs download reliably on-demand rather than bloating the APK. |
| **Cold-Start & Latency** | STT: ~0.8–2.5s (estimated); TTS first chunk: ~0.3–0.8s (estimated) | Medium | Sentence-chunked streaming TTS: begin synthesizing sentence 1 as soon as Gemma emits a sentence boundary (`[.!?\n]`) instead of waiting for full LLM completion. |
| **Thermal / Battery** | Sustained CPU inference across STT + LLM + TTS | Medium | Release `AudioRecord` immediately on speech end; use Int8 quantized ONNX models; cap response length in Companion voice mode. |

---

## 4. Key Unresolved Decisions (For Review Before Prompt 2)

1. **Tamil TTS Licensing & Source**: Official `rhasspy/piper-voices` has MIT-licensed `en_US` and `hi_IN` models, whereas some `ta_IN` Piper checkpoints derive from CC-BY-NC-SA-4.0 datasets. Should Phase 7 use **Android offline `TextToSpeech` as the initial `ta_IN` / `hi_IN` / `en_IN` fallback** alongside **MIT-licensed Piper `en_US` / `hi_IN` via `sherpa_onnx`**, or source a verified commercial-safe `CC-BY-4.0` / `MIT` Tamil Piper voice?
2. **Whisper Tiny vs. Whisper Base Int8**: Tiny (~98 MB) offers faster mobile latency and lower RAM; Base (~150–290 MB) offers better Indian-accent and Tamil/Hindi accuracy. Recommend starting with **Whisper Base Int8** (downloadable on-demand via `ModelDownloadService`) with Tiny Int8 as a low-RAM fallback.
3. **Tanglish TTS Pronunciation**: When `preferredLanguage == 'Tanglish'`, Gemma outputs Latin-script Tamil + English words (e.g., *"Nalla irukken da!"*). English `en_US` Piper voices read Latin text naturally with an English accent, whereas a `ta_IN` voice expects Tamil Unicode script (`தமிழ்`). A lightweight Tanglish-to-Tamil or dual-script prompt/TTS strategy should be confirmed.
