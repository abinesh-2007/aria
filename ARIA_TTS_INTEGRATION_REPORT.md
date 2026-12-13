# ARIA — Phase 3: Natural, Cute & Emotionally Expressive Offline TTS Integration Report

**Project:** `A:\app`  
**Application:** ARIA — Offline-First Living AI Companion (Flutter + Android Kotlin + LiteRT-LM Gemma 4 + SearchMob)  
**Phase:** Phase 3 — Natural Expressive Offline TTS  
**Date:** 2026-11-19  
**Physical Android Device Testing:** Not performed in this phase (deferred per project plan)

---

## A. Existing TTS & Audio Architecture (Audit Summary)

ARIA already contained a modular Phase 7 voice foundation across Flutter (`lib/core/voice/`) and native Android Kotlin (`android/app/src/main/kotlin/com/aicompanion/app/ai_companion/voice/`):

- **Dart Coordinator & Interfaces:**
  - `TtsService` (`lib/core/voice/tts_service.dart`): Orchestrates text preprocessing, sentence splitting, provider selection, and sequential playback.
  - `ExpressiveTtsProvider` & `TtsSynthesisRequest` (`lib/core/voice/tts_interface.dart`): Provider-agnostic contract supporting streaming PCM chunks (`TtsAudioChunk`) and file synthesis.
  - `SherpaTtsProvider` (`lib/core/voice/sherpa_tts_provider.dart`): On-device Sherpa-ONNX Piper VITS neural TTS via `sherpa_onnx: ^2.0.1` running inside a background Dart isolate.
  - `AndroidNativeTtsProvider` (`lib/core/voice/android_native_tts_provider.dart`): Offline Android `TextToSpeech` bridge over MethodChannel `com.aicompanion.app/audio_foundation` and EventChannel `com.aicompanion.app/audio_events`.
  - `TtsModelManager` & `TtsVoiceCatalog` (`lib/core/voice/tts_model_manager.dart`): On-demand download and local storage of Piper VITS voice packs (`aria_warm`, `assistant_clear`, `priyamvada_hi`).
  - `TtsTextPreprocessor` (`lib/core/voice/tts_text_preprocessor.dart`) & `MultilingualSpeechFormatter` (`lib/core/ai/speech_formatter.dart`): Strips markdown, citations, emojis, and URLs for clean spoken output without mutating displayed chat text.
  - `VoiceStateManager` (`lib/core/voice/voice_state_manager.dart`): Riverpod notifier isolated per mode (`companionVoiceProvider` vs `aiChatVoiceProvider`).
- **Native Android Kotlin Audio Layer:**
  - `NativeAndroidTts.kt`: Wraps `android.speech.tts.TextToSpeech` with `KEY_FEATURE_NETWORK_SYNTHESIS = "false"`.
  - `NativeAudioPlayer.kt`: Streams raw 16-bit PCM chunks via Android `AudioTrack` with `AudioManager` focus handling.
  - `AudioPlatformChannel.kt`: Exposes `initNativeTts`, `speakNativeTts`, `stopNativeTts`, `isLanguageAvailableNativeTts`, `getAvailableNativeTtsVoices`, and `prepareStream`/`writeChunk`.

---

## B. Critical Bugs & Gaps Discovered During Audit

The repository audit uncovered **five real production bugs** in the existing offline TTS pipeline, all of which were fixed in Phase 3:

1. **Piper VITS 22,050 Hz vs Hardcoded 16,000 Hz Playback Bug (`tts_service.dart`):**
   - `TtsService` previously called `_playbackService.prepareStream(sampleRate: 16000)` unconditionally before streaming Piper VITS audio, even though `en_US-amy-medium.onnx`, `en_US-lessac-medium.onnx`, and `hi_IN-priyamvada-medium.onnx` output **22,050 Hz** PCM. On a physical device this would play ARIA's voice ~27% too slow and artificially deep.
   - **Fix:** `TtsService` now lazily prepares `AudioTrack` using each emitted chunk's actual `chunk.sampleRate` (`preparedSampleRate != chunkRate`).
2. **Android Native Multi-Sentence Cutoff Bug (`android_native_tts_provider.dart`):**
   - `AndroidNativeTtsProvider.speak()` created `_activeUtteranceCompleter` but never awaited it. As a result, `TtsService`'s sentence loop immediately moved to sentence 2 after ~250 ms and invoked `TextToSpeech.QUEUE_FLUSH`, cutting off sentence 1 mid-word and firing `onDone` prematurely.
   - **Fix:** `speak()` now awaits `_activeUtteranceCompleter.future` (with a 30-second safety timeout and `FLUTTER_TEST` guard) and filters events by `_activeUtteranceId` so stale callbacks from interrupted utterances are ignored.
3. **Missing Audio Focus & Offline Voice Selection in `NativeAndroidTts.kt`:**
   - Unlike `NativeAudioPlayer.kt`, `NativeAndroidTts.kt` did not request or abandon Android `AudioManager` focus and did not filter for offline voices (`!v.isNetworkConnectionRequired`).
   - **Fix:** Implemented `AudioManager.OnAudioFocusChangeListener` (`AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK`, stop on `AUDIOFOCUS_LOSS` / `AUDIOFOCUS_LOSS_TRANSIENT`, abandon on done/error/stop/release), added `selectBestOfflineVoice(locale)`, and added `@Volatile activeUtteranceId` filtering.
4. **Missing Automatic Script-Based Multilingual Routing (`tts_service.dart`):**
   - `TtsService` previously routed purely by `voiceConfig.language` (default `'en'`), meaning Tamil or Hindi responses in Companion Mode were sent to the English Piper model.
   - **Fix:** Added `TtsService.resolveEffectiveLanguage()` inspecting Unicode Tamil (`\u0B80-\u0BFF`), Devanagari (`\u0900-\u097F`), `detectedLanguage` hints (including `Tanglish`), and fallback language. Tamil routes automatically to offline `AndroidNativeTtsProvider` (`ta`); Hindi routes to `priyamvada_hi` if downloaded or offline Android Native (`hi`) otherwise.
5. **Silent Failure When Piper Synthesis Throws (`tts_service.dart`) & Missing Companion Auto-Speak/Lifecycle Interruption (`companion_screen.dart`):**
   - If Piper VITS threw during synthesis, `TtsService` caught the exception and went silent instead of falling back to offline Android Native TTS.
   - `CompanionScreen` had no `WidgetsBindingObserver` to stop TTS on backgrounding/disposal, did not interrupt TTS on new message send or conversation switch, and did not wire `autoSpeakResponses`.
   - **Fix:** Added per-sentence runtime fallback to `_nativeFallbackProvider` on Piper synthesis error, added `_activeSessionId` epoch cancellation in `TtsService`, and wired lifecycle/interruption/guarded auto-speak in `CompanionScreen`.

---

## C. Offline TTS Engine Comparison

| Criterion | Sherpa-ONNX Piper VITS (Selected Primary) | Android Native Offline `TextToSpeech` (Selected Fallback & Tamil) | Kokoro-82M ONNX | Coqui XTTS / Parler-TTS |
| :--- | :--- | :--- | :--- | :--- |
| **Offline Execution** | 100% on-device ONNX | 100% on-device (`KEY_FEATURE_NETWORK_SYNTHESIS = "false"`) | 100% on-device | 100% on-device |
| **Voice Naturalness** | High (warm conversational neural voice: `en_US-amy-medium`) | Moderate (varies by OEM/Google TTS voice pack) | Very High | Very High |
| **APK Size Impact** | **0 MB added** (`sherpa_onnx` `.so` already bundled; models downloaded on-demand) | **0 MB** | +85–320 MB if bundled | +500 MB–2 GB |
| **Runtime RAM** | ~120 MB (safe alongside Gemma 4 E2B ~3.6 GB) | ~15 MB | ~400–600 MB | >1.5 GB (OOM risk with Gemma) |
| **Multilingual Coverage** | English (`amy`, `lessac`), Hindi (`priyamvada`) | English (`en`), Tamil (`ta-IN`), Hindi (`hi-IN`) offline packs | English-focused (no Tamil) | Heavy; weak Tamil |
| **License** | MIT / Apache 2.0 | Android Platform API | Apache 2.0 | CPML (non-commercial) |
| **Integration Risk** | Low (already integrated in repo) | Low (already integrated in repo) | Medium–High (new pipeline + espeak/phonemizer) | High (unsuitable for mobile RAM) |

---

## D. Selected Offline TTS Architecture

- **Primary Neural Engine:** **Sherpa-ONNX Piper VITS** (`sherpa_onnx: ^2.0.1`)
  - Companion English: `aria_warm` (`en_US-amy-medium.onnx`, ~60 MB, MIT, 22,050 Hz, downloaded on-demand via `TtsModelManager`).
  - AI Chat English: `assistant_clear` (`en_US-lessac-medium.onnx`, ~62 MB, MIT, 22,050 Hz, downloaded on-demand).
  - Hindi Devanagari: `priyamvada_hi` (`hi_IN-priyamvada-medium.onnx`, ~62 MB, MIT/Apache 2.0, 22,050 Hz, downloaded on-demand).
- **Zero-Download Fallback & Tamil Engine:** **Android Native Offline `TextToSpeech`** (`NativeAndroidTts.kt`)
  - Automatically used when a neural voice pack is not yet downloaded, when neural synthesis throws an error, or whenever Tamil/Tanglish-script (`ta`) is detected.
  - Strictly enforces offline-only synthesis (`KEY_FEATURE_NETWORK_SYNTHESIS = "false"`) and prefers installed offline voices matching the target locale.

---

## E. Companion Voice Characteristics

- **Companion Mode (`aria_warm` / `friendly` default):** Warm, gentle, approachable cadence with conservative prosody adjustments (`speed: 0.85–1.15`, `pitch: 0.92–1.08`, inter-sentence breathing pauses `180–310 ms`), keeping ARIA sounding natural rather than exaggerated or squeaky.
- **AI Chat Mode (`assistant_clear` / `neutral` isolation):** Strictly isolated as clean, neutral, articulate delivery (`VoiceEmotion.neutral`, `pitch: 1.0`) regardless of emotional lexical cues, preserving professional assistant clarity.

---

## F. Emotional Expression System (`SpeechExpressionController`)

Implemented in `lib/core/voice/speech_expression_controller.dart` and integrated into `TtsService` and `SherpaTtsProvider`.

### Supported Expression Profiles
Extended `VoiceEmotion` (`lib/core/voice/tts_interface.dart`) with `friendly`, `surprised`, `curious`, and `reassuring` alongside existing `neutral`, `happy`, `excited`, `sad`, `calm`, `playful`, and `empathetic`.

### Deterministic Priority Order
1. **Safety & Factual Clarity First:**
   - Non-Companion (AI Chat) mode → `VoiceEmotion.neutral`.
   - `SpeakingStyle.formal` → `VoiceEmotion.neutral`.
   - Grounded SearchMob responses (`hasFactualSearchSources == true`) → warm `VoiceEmotion.friendly` with `SpeakingStyle.informative` (never distorted or overly excited).
2. **Existing Emotion Metadata:** Respects `ExpressiveSpeechMetadata` emitted by `ConversationalEmotionDetector` without duplicating emotion detection or breaking existing C1/Phase 2 contracts.
3. **Careful Lexical Refinement (Never Punctuation Alone):**
   - Refines `friendly`/`neutral`/`happy`/`calm` into `surprised`, `curious`, or `reassuring` only on explicit lexical phrases (e.g., `"wait... what"`, `"interesting question"`, `"take your time"`). Exclamation marks alone never trigger surprise.
4. **Companion Warm Default:** Defaults to `VoiceEmotion.friendly` in Companion Mode.

### Honest Engine Capability Disclosure
- `SpeechExpressionProfile.usesProsodyApproximationOnly` is explicitly set to `true`.
- Neither Piper VITS nor Android Native `TextToSpeech` supports neural emotion-acting embeddings (e.g., genuine laughter, crying, or theatrical gasps). Emotional delivery is achieved via **conservative prosodic modulation** (speaking rate, pitch on Android Native, inter-sentence pauses, and VITS `noiseScale`/`noiseScaleW`/`silenceScale`).

---

## G. Multilingual Speech Support

| Language / Script | Detection Rule (`TtsService.resolveEffectiveLanguage`) | Engine Routing |
| :--- | :--- | :--- |
| **English** | Default / Latin script without Tamil/Hindi hint | Piper `aria_warm` (Companion) or `assistant_clear` (AI Chat) if downloaded → fallback offline Android Native `en` |
| **Tamil (`ta`)** | Unicode Tamil `\u0B80-\u0BFF` or `detectedLanguage` contains `tamil`/`ta` | Offline Android Native `TextToSpeech` (`ta-IN`) — never sent to English Piper |
| **Tanglish** | `MultilingualSpeechFormatter` converts Tanglish for speech and/or `detectedLanguage == 'Tanglish'` | Routes to offline Android Native (`ta`) so Tamil words are pronounced naturally |
| **Hindi (`hi`)** | Unicode Devanagari `\u0900-\u097F` or `detectedLanguage == 'hindi'`/`'hi'` | Piper `priyamvada_hi` if downloaded → fallback offline Android Native `hi` |
| **Other / Fallback** | `voiceConfig.language` fallback (`ta*`, `hi*`, else `en`) | Safe offline fallback without crashing |

---

## H. Flutter Integration Summary

- `VoiceStateManager.speakMessage()` now forwards `detectedLanguage` and `hasFactualSearchSources` to `TtsService.speakText()`.
- `CompanionScreen` (`lib/features/companion/presentation/screens/companion_screen.dart`):
  - Implements `WidgetsBindingObserver` to stop active TTS on `paused`, `inactive`, `detached`, and widget `dispose()` (storing `_ttsService` reference safely without `ref.read` in `dispose`).
  - Interrupts active TTS immediately when the user sends a new message, switches conversations, or clears the active conversation.
  - Passes `msg.detectedLanguage` and `hasFactualSearchSources` when manually tapping Listen on any chat bubble.
  - Supports guarded automatic Companion speech when `voiceState.ttsVoiceConfig.autoSpeakResponses == true`: only speaks newly completed `ChatSender.companion` messages with non-empty `speechText`, skipping error messages (`_err_`), active voice recording, and already-spoken message IDs (`_lastAutoSpokenMessageId`).
- `AIChatScreen` remains completely isolated and unaffected.

---

## I. Native Android Kotlin Integration Summary

- `NativeAndroidTts.kt`:
  - Added `AudioManager.OnAudioFocusChangeListener` (`AudioFocusRequest` on API 26+, legacy `requestAudioFocus` on <26) with `AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK`.
  - Automatically stops speech on `AUDIOFOCUS_LOSS` / `AUDIOFOCUS_LOSS_TRANSIENT` and abandons audio focus on utterance completion, error, `stop()`, and `release()`.
  - Added `selectBestOfflineVoice(locale)` filtering `!v.isNetworkConnectionRequired`, preferring exact country match, higher `quality`, and lower `latency`.
  - Added `@Volatile activeUtteranceId` to drop stale `onStart`/`onDone`/`onError` callbacks after rapid interruption.

---

## J. Playback Lifecycle & Interruption Safety

- **Session Epoch Counter (`_activeSessionId`):** Every `speakText()` and `stop()` increments `_activeSessionId`. Stale async tasks from interrupted sessions exit immediately and never fire `onDone` or clobber the active session's speaking state.
- **No Overlapping Audio:** Starting a new utterance immediately stops any active Piper stream, Android Native utterance, and `AudioTrack`.
- **Empty/Emoji Guard:** If preprocessing reduces a message to empty text (e.g., emoji-only), `TtsService` returns cleanly and invokes `onDone` without invoking native channels or crashing.
- **Graceful Error Recovery:** Neural synthesis exceptions fall back to offline Android Native TTS per sentence, and `finally` guarantees `_isSpeaking = false` and UI state reset.

---

## K. Spoken Text Cleanup & Grounding Integrity

- `TtsTextPreprocessor` and `MultilingualSpeechFormatter` strip markdown (`**`, `` ` ``, headers), emojis, URLs, and SearchMob citation markers (`[1]`, `[2]`) from spoken text while preserving factual dates, numbers, and currency values.
- Displayed chat text (`ChatMessage.text`) is never mutated; chat UI continues to show full formatted markdown and clickable SearchMob source cards.

---

## L. Privacy & Offline Compliance

- **100% Offline Synthesis:** Zero cloud TTS APIs, zero third-party voice servers, zero telemetry.
- **Native Offline Flag:** `NativeAndroidTts.kt` enforces `TextToSpeech.Engine.KEY_FEATURE_NETWORK_SYNTHESIS = "false"` and filters out voices where `isNetworkConnectionRequired == true`.
- **No Unwanted Data Sharing:** Only the active message's preprocessed speech text is synthesized locally in memory.

---

## M. Performance & Memory Footprint

- **APK Size Impact:** **+14,707 bytes (+14.4 KB)** over Phase 2 baseline (`317,035,537` bytes vs `317,020,830` bytes).
- **Voice Models:** Piper VITS ONNX models (~60–62 MB each) are downloaded on-demand via `TtsModelManager` and are **not** bundled into the APK.
- **Runtime RAM:** ~120 MB for Piper VITS (isolated background worker) or ~15 MB for Android Native fallback — safe alongside Gemma 4 E2B (~3.6 GB).
- **Streaming Latency:** Sentence-chunked synthesis with progressive PCM streaming to `AudioTrack` minimizes time-to-first-audio.

---

## N. Files Created & Modified

### Created
- `lib/core/voice/speech_expression_controller.dart` — Deterministic `SpeechExpressionProfile` and `SpeechExpressionController`.
- `test/aria_phase3_expressive_tts_test.dart` — 21 automated Phase 3 TTS tests.
- `ARIA_TTS_INTEGRATION_REPORT.md` — This engineering report.

### Modified
- `lib/core/voice/tts_interface.dart` — Added `friendly`, `surprised`, `curious`, `reassuring` to `VoiceEmotion`.
- `lib/core/voice/sherpa_tts_provider.dart` — Added VITS acoustic parameters for the 4 new `VoiceEmotion` values.
- `lib/core/voice/android_native_tts_provider.dart` — Awaited utterance completion, added `_activeUtteranceId` stale-event filtering, added `isLanguageAvailable()` and `getAvailableVoices()`.
- `lib/core/voice/tts_service.dart` — Integrated `SpeechExpressionController`, script-based `resolveEffectiveLanguage()`, dynamic Piper sample-rate `prepareStream`, `_activeSessionId` epoch isolation, and runtime Piper→Native fallback.
- `lib/core/voice/voice_state_manager.dart` — Forwarded `detectedLanguage` and `hasFactualSearchSources` through `speakMessage()`.
- `lib/features/companion/presentation/screens/companion_screen.dart` — Added `WidgetsBindingObserver` lifecycle stop, send/switch/clear interruption, guarded `autoSpeakResponses`, and manual `onSpeak` metadata forwarding.
- `android/app/src/main/kotlin/com/aicompanion/app/ai_companion/voice/NativeAndroidTts.kt` — Added `AudioManager` audio focus lifecycle, `selectBestOfflineVoice()`, and `@Volatile activeUtteranceId` stale-callback filtering.
- `test/aria_phase2_companion_personality_test.dart` — Updated `_Phase2SpyTtsService.speakText` override signature.
- `test/aria_speech_formatter_test.dart` — Updated `_CapturingTtsService.speakText` override signature.

---

## O. Automated Verification Results

All commands were executed cleanly on `A:\app` (with `TEMP`/`TMP` redirected to `A:\temp` due to low free space on `C:`):

| Check | Command | Result |
| :--- | :--- | :--- |
| **Dart Formatting** | `dart format --output=none --set-exit-if-changed lib test` | **PASS** (149 files, 0 changed) |
| **Dart Static Analysis** | `dart analyze lib test` | **PASS** (0 issues) |
| **Phase 3 TTS Tests** | `flutter test --no-pub test/aria_phase3_expressive_tts_test.dart` | **PASS** (21 / 21 passed) |
| **Full Flutter Test Suite** | `flutter test --no-pub` | **PASS** (**562 / 562** passed, 0 failed, 0 skipped; +21 over Phase 2 baseline of 541) |
| **Android Kotlin Compile & Unit Tests** | `.\gradlew.bat :app:testDebugUnitTest` | **PASS** (**19 / 19** passed: `AudioFoundationApiTest` 6, `DocumentProcessingApiTest` 2, `ImageInferenceApiTest` 8, `VideoProcessingApiTest` 3; `:app:compileDebugKotlin`, `:app:compileDebugUnitTestKotlin`, and `:app:testDebugUnitTest` **freshly executed**) |
| **Flutter Android Debug APK Build** | `flutter build apk --debug` | **PASS** (`BUILD SUCCESSFUL`) |

---

## P. Flutter Android Debug APK Verification

- **Artifact Path:** `A:\app\build\app\outputs\flutter-apk\app-debug.apk`
- **Build Timestamp:** `2026-11-19 22:25:05`
- **Exact File Size:** `317,035,537` bytes (~302.35 MB)
- **Previous Phase 2 Baseline:** `317,020,830` bytes
- **Delta:** `+14,707` bytes (+14.4 KB)
- **Bundled Native Libraries:** Existing `sherpa_onnx` ABIs (`arm64-v8a`, `armeabi-v7a`, `x86`, `x86_64`) and LiteRT-LM native libs remain intact; Piper voice packs are downloaded on-demand.

---

## Q. Remaining Limitations & Honest Caveats

1. **No Physical Audio Listening Performed Yet:** Automated tests verify code paths, sample-rate preparation, expression selection, language routing, platform-channel contracts, and lifecycle state machines — they do **not** verify subjective human listening quality, voice warmth, or hardware speaker audio behavior on a real Android phone.
2. **Prosody Approximation vs Neural Acting:** Piper VITS and Android Native TTS modulate speaking rate, pitch, pauses, and VITS variance; they do not synthesize true neural vocal acting (e.g., sighs, giggles, whispers).
3. **Offline Tamil / Hindi Device Dependency:** Offline Tamil (`ta-IN`) and fallback Hindi (`hi-IN`) via Android Native TTS require the Android device to have Google/OEM offline speech data installed for those locales.
4. **On-Demand Piper Voice Download:** To hear the warm neural `aria_warm` (`en_US-amy-medium`) or `priyamvada_hi` voices instead of Android Native fallback, the user must download the ~60 MB voice pack once in Voice Settings while online; after download it runs 100% offline.
5. **Real Gemma Grounding / Prompt-Injection Resistance:** Still requires physical-device testing with real Gemma 4 E2B weights and live SearchMob traffic.

---

## R. Physical Android Device Testing Checklist (Deferred)

When installing `A:\app\build\app\outputs\flutter-apk\app-debug.apk` on a physical Android phone:

1. **Piper 22,050 Hz Pitch/Speed Check:** Download `Aria (Warm)` in Voice Settings, tap Listen on a multi-sentence Companion reply, and verify natural human pitch and speed (confirming the 22,050 Hz fix).
2. **Android Native Multi-Sentence Continuity:** Without downloading Piper (or with Tamil text), tap Listen on a 3-sentence reply and verify all 3 sentences play to completion without sentence 1 being cut off.
3. **Expression Contrast Check:** Compare Companion replies across friendly greeting, excited news, surprised reaction (`"Wait... what?!"`), gentle empathetic reply, and factual SearchMob answer. Confirm AI Chat Mode remains neutral.
4. **Multilingual Offline Check (Airplane Mode):** Enable Airplane Mode and test English (Piper), Tamil (`வணக்கம்`), Tanglish, and Hindi (`नमस्ते`).
5. **Interruption & Lifecycle Check:** While ARIA is speaking, (a) send a new message, (b) switch conversations, (c) background the app, and (d) play music in another app to confirm clean immediate interruption and audio focus release.
6. **Auto-Speak Toggle Check:** Enable `Auto-Speak Responses` in Companion Voice Settings, send a prompt, and verify the completed reply speaks automatically once (and does not re-speak old messages or errors).

---

## S. Phase 3 Completion Verdict

**STATUS: CODE-COMPLETE, AUTOMATED-TEST VERIFIED, AND DEBUG-APK VERIFIED**

- All Phase 3 code deliverables are implemented cleanly within ARIA's existing architecture without regressing P0 session stability, Phase 1 SearchMob, Phase 2 Companion Personality, or AI Chat isolation.
- **562 / 562** Flutter tests pass, **19 / 19** Android Kotlin unit tests freshly execute and pass, `dart format` and `dart analyze` report **0 issues**, and `A:\app\build\app\outputs\flutter-apk\app-debug.apk` builds cleanly (`317,035,537` bytes).
- Ready for physical Android device verification whenever you choose to begin on-device testing.
