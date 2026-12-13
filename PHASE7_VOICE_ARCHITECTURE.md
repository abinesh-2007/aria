# Phase 7 — Offline Voice Architecture

**Date**: 2026-11-17  
**Target Platform**: Android (API 26–36, `arm64-v8a`, 8 GB RAM)  
**Shared LLM**: Gemma 4 E2B Int4 (`GemmaLocalAiEngine.kt` / LiteRT-LM `0.19.0`)

---

## 1. End-to-End Voice Conversation Pipeline

```text
[User Speaks]
     │
     ▼
1. Microphone Capture (Native Android AudioRecord, 16 kHz, 16-bit mono PCM)
     │  • Requires runtime RECORD_AUDIO permission
     │  • Streams PCM frames in app-private memory (no permanent raw audio saved)
     ▼
2. Offline Speech-to-Text (Sherpa-ONNX Whisper Base/Tiny Int8)
     │  • Runs off UI thread (Kotlin Dispatchers.IO / Dart Isolate)
     │  • Emits partial status / final transcript
     │  • Language hint from PromptConfiguration.preferredLanguage (ta / hi / en / auto)
     ▼
3. Mode-Isolated Dispatch (ModeChatState)
     │  • Companion Mode: companionChatProvider (warm, concise, personality + visual/text memories)
     │  • AI Chat Mode: aiChatProvider (clear, objective, study/coding assistant)
     ▼
4. Gemma 4 E2B Streaming Inference (GemmaLocalAiEngine.kt)
     │  • Existing inferenceMutex & ContextBudgetManager (4,096-token guard)
     │  • Streams text tokens back to UI chat bubble in real time
     ▼
5. Sentence-Chunked Offline TTS (Sherpa-ONNX VITS-Piper + Android Offline TTS fallback)
     │  • Buffers streamed tokens until sentence boundary ([.!?\n])
     │  • Applies voice speed / pitch from VoiceSettings
     │  • Synthesizes PCM audio chunks sequentially (only 1 voice loaded in RAM)
     ▼
6. Low-Latency Audio Playback (Android AudioTrack + AudioManager Focus)
     │  • Plays audio without blocking Flutter UI
     │  • Supports immediate stop / cancellation / interruption
```

---

## 2. Core Abstractions & Component Boundaries

### A. Dart / Flutter Layer (`lib/core/voice/`)
- **`VoiceSettings`** (persisted via `SharedPreferences`):
  - `voiceInputEnabled` (bool)
  - `autoSpeakResponses` (bool — separate per mode or user-configurable)
  - `speechSpeed` (double, `0.75` – `1.5`, wiring existing UI slider in `SettingsScreen`)
  - `speechPitch` (double, `0.75` – `1.25`)
  - `activeSttModelId` & `activeTtsVoiceId`
- **`VoiceSessionState`**:
  - `idle`, `requestingPermission`, `listening`, `transcribing`, `thinking`, `speaking`, `error`
  - `partialTranscript`, `errorMessage`, `activeTurnId`
- **`SttService` (Abstract Interface)**:
  - `Future<bool> initialize(String modelDir, {String languageHint})`
  - `Future<void> startListening({void Function(String partial)? onPartial})`
  - `Future<String> stopListeningAndTranscribe()`
  - `Future<void> cancelListening()`
  - `Future<void> dispose()`
- **`TtsService` (Abstract Interface)**:
  - `Future<bool> initialize(String voiceModelPath, {String? fallbackLocale})`
  - `Future<void> speak(String text, {double speed, double pitch})`
  - `Future<void> stop()`
  - `Stream<TtsPlaybackState> get stateStream`
  - `Future<void> dispose()`
- **`VoiceConversationCoordinator`**:
  - Orchestrates `SttService` $\rightarrow$ `BaseModeChatNotifier.sendMessage(transcript)` $\rightarrow$ sentence-buffered `TtsService.speak(...)`.
  - Guarantees **sequential resource execution** and deterministic cancellation if the user taps Stop, switches modes, or leaves the screen.

### B. Native Android Layer (`android/app/src/main/kotlin/.../voice/`)
- **`VoicePlatformChannel.kt`** (`com.aicompanion.app/voice_engine`):
  - Handles `RECORD_AUDIO` permission checks.
  - Manages `AudioRecord` (16 kHz mono PCM16) and `AudioTrack` playback with `AudioFocusRequest`.
  - Runs `SherpaOnnx` STT & VITS-Piper TTS on `Dispatchers.IO` so the main UI thread stays at 60/120 fps.
  - Provides `AndroidOfflineTtsFallback` wrapping `android.speech.tts.TextToSpeech` (with `KEY_FEATURE_NETWORK_SYNTHESIS = false`) when a Piper voice pack is not downloaded or for `ta-IN` fallback.

---

## 3. Two Independent Voice Experiences

| Dimension | Companion Mode (`AiMode.companion`) | AI Chat Mode (`AiMode.aiChat`) |
| :--- | :--- | :--- |
| **Voice Tone & Pacing** | Warm, expressive, conversational (`speed ~1.0`, friendly cadence) | Clear, articulate, neutral (`speed ~1.0–1.05`, informative) |
| **Response Length for Voice** | Short/medium conversational replies (1–3 sentences preferred when speaking) | Structured spoken explanations; code blocks summarized rather than read character-by-character |
| **Languages** | Tamil, Tanglish, Hindi, English (driven by `PromptConfiguration.preferredLanguage`) | Tamil, Tanglish, Hindi, English (factual/study focus) |
| **Controls** | Push-to-talk / tap-to-speak mic button + auto-speak toggle + Stop Speaking button | Mic-to-text input button + optional per-message "Read Aloud" / auto-speak toggle |
| **Data Isolation** | Uses only `companionChatProvider` history & `shared`/`companionOnly` memories | Uses only `aiChatProvider` history & `shared`/`aiChatOnly` memories |

---

## 4. Interruption, Cancellation, Error Handling & Privacy

- **Interruption & Cancellation**:
  - Tapping **Stop / Cancel** during `listening` aborts `AudioRecord` and discards the audio buffer immediately.
  - Tapping **Stop** during `thinking` invokes `BaseModeChatNotifier.cancelGeneration()` and suppresses pending TTS queue items.
  - Tapping **Stop** during `speaking` immediately halts `AudioTrack.pause()` / `flush()` and clears queued sentences.
- **Error Handling**:
  - Mic permission denied $\rightarrow$ clear prompt with button to open App Settings.
  - Empty / silent recording $\rightarrow$ friendly `"Didn't catch that — please try speaking again."`
  - Voice model not downloaded $\rightarrow$ direct prompt to download STT/TTS pack in **AI Model Manager** (reusing `ModelDownloadService`).
  - Playback / audio focus failure $\rightarrow$ graceful fallback to text display (chat response is always visible on screen).
- **Privacy & Storage**:
  - 100% offline; zero cloud speech APIs.
  - Raw microphone audio is processed in memory or ephemeral app-private cache and deleted immediately after transcription.
  - Synthesized TTS WAV/PCM chunks are streamed directly to `AudioTrack` without retaining permanent audio recordings on disk.

---

## 5. Extensibility Hooks for Future Voice Capabilities (Design Only)

The `SttService`, `TtsService`, and `VoiceConversationCoordinator` interfaces reserve clean extension points for future phases (not implemented in Phase 7 Prompt 1):
1. **Voice Activity Detection (VAD)**: Silero VAD ONNX module (~2 MB) inside `SherpaOnnx` can sit ahead of `SttService` to auto-detect speech start/end.
2. **Continuous Conversation**: `VoiceConversationCoordinator` state machine can transition `speaking` $\rightarrow$ `listening` automatically when a `continuousMode` flag is enabled.
3. **Barge-In**: Running lightweight VAD on `AudioRecord` during `speaking` emits an `onSpeechDetected` event that calls `ttsService.stop()`.
4. **Wake-Word Detection**: `SherpaOnnx` Keyword Spotter (KWS) can listen on a low-power foreground loop for a custom wake phrase (e.g., *"Hey Aria"*).
5. **Emotion-Aware Voice Expression**: `CompanionPersonality` / sentiment tags from Gemma output can modulate `speed`, `pitch`, and pause durations passed to `TtsService.speak(...)`.
