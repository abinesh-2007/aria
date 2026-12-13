# ARIA — Phase 4: Complete End-to-End Integration, Stability & Final Debug APK Report

**Project:** `A:\app`  
**Application:** ARIA — Offline-First AI Companion (Flutter + Android Kotlin + LiteRT-LM Gemma 4 + SearchMob + Offline Expressive TTS)  
**Phase:** Phase 4 — End-to-End Integration, Stability & Pre-Device Readiness  
**Date:** 2026-11-19  
**Physical Android Device Testing:** Not performed yet (ready for physical-device installation and acceptance testing)

---

## 1. Complete ARIA Architecture

```
User Input (Text / Voice STT / Image / PDF / Video)
  │
  ▼
ModeChatNotifier (lib/core/ai/mode_chat_state.dart)
  ├─ Mode Isolation: companionChatProvider (Companion) vs aiChatProvider (AI Chat)
  ├─ NativeSessionTracker (KV-cache warmth + system prompt sync + mutex-protected Kotlin sessions)
  ├─ SearchIntentRouter → SearchMobClient (localhost HTTP, Strict Privacy gate, SearchCancellation)
  ├─ SearchEvidenceFormatter + SearchAnswerGuard (citation/grounding validation BEFORE display & speech)
  ├─ LanguageStyleDetector + ConversationalEmotionDetector → Companion / AI Chat System Prompt
  └─ GemmaEngine → GemmaPlatformChannel.kt → GemmaLocalAiEngine.kt (LiteRT-LM on-device Gemma 4 E2B)
  │
  ▼
Validated ChatMessage (displayText intact, searchSources attached, speechText stripped of citations/markdown)
  │
  ▼
VoiceStateManager (companionVoiceProvider / aiChatVoiceProvider, synced with persisted VoiceSettingsRepository)
  ├─ TtsService (session epoch counter _activeSessionId, script-based multilingual routing)
  ├─ SpeechExpressionController (conservative prosody/VITS profile; AI Chat locked to neutral)
  ├─ Primary: SherpaTtsProvider (Sherpa-ONNX Piper VITS 22,050 Hz) → NativeAudioPlayer.kt (AudioTrack + AudioFocus)
  └─ Fallback & Tamil: AndroidNativeTtsProvider → NativeAndroidTts.kt (offline-only TextToSpeech + AudioFocus)
```

---

## 2. Integration Findings Across All Systems

- **SearchMob ↔ Gemma ↔ Speech Pipeline:** Verified that `SearchAnswerGuard().validate(...)` executes in `mode_chat_state.dart` **before** final message text is committed and **before** `MultilingualSpeechFormatter` prepares `speechText`. Rejected or invalid-citation answers are replaced with the safe unverified fallback so ungrounded model output cannot reach TTS.
- **Companion ↔ AI Chat Mode Isolation:** Separate chat controllers, separate voice controllers, separate persisted voice settings (`voice_settings_companion.json` vs `voice_settings_ai_chat.json`), separate native session keys (`companion:<id>` vs `ai_chat:<id>`), and `SpeechExpressionController` locks AI Chat strictly to `VoiceEmotion.neutral`.
- **Offline Voice Availability:** Piper VITS ONNX models (`aria_warm`, `assistant_clear`, `priyamvada_hi`) are **not bundled** inside the APK (to avoid ~185 MB APK bloat). Immediately after APK installation, ARIA works out-of-the-box via **offline Android Native `TextToSpeech`**, and automatically upgrades to Piper VITS once a voice pack is installed locally in `tts_models/<voiceId>/` (including `espeak-ng-data`).
- **Other App Subsystems Audited (Task 8):**
  - Conversation persistence (`ChatMessage.toJson/fromJson`, `ConversationSession`) preserves `speechText`, `detectedLanguage`, `speechMetadata`, `searchSources`, and `searchNotice`.
  - PDF, Image, Video, STT, Memory, and Model Manager pipelines remain intact and pass all 574 Flutter + 19 Android JVM tests.
  - **Known Non-Blocking Gap Documented:** `TtsModelManager` validates local Piper files and cleans up incomplete `.part`/`.tmp` artifacts, but there is no built-in in-app Piper voice downloader UI button yet in `AppVoiceSettingsSheet` (only offline status indication and fallback). Users without manually/externally placed Piper voice files automatically use offline Android Native TTS.

---

## 3. Confirmed Integration Defects Found in Phase 4

1. **CRITICAL — Android 11+ TTS Package Visibility Missing (`AndroidManifest.xml`):**
   - `<queries>` only declared `ACTION_PROCESS_TEXT` and omitted `android.intent.action.TTS_SERVICE`. On Android 11–16 (API 30+), `android.speech.tts.TextToSpeech` can fail initialization or see zero offline voices without this `<queries>` intent.
2. **HIGH — Streaming `AudioTrack` & `AudioFocus` Leak After Piper Playback (`NativeAudioPlayer.kt`, `AudioPlatformChannel.kt`, `audio_playback_service.dart`, `tts_service.dart`):**
   - `TtsService` called `prepareStream()` and `writeChunk()`, but never released the streaming `AudioTrack` or abandoned `AudioFocus` upon normal completion—holding audio focus indefinitely until manual stop.
3. **HIGH — Voice Settings Lost on App Restart & Provider Desync (`tts_service.dart`, `voice_state_manager.dart`):**
   - `CompanionVoiceConfigNotifier` and `AiChatVoiceConfigNotifier` were memory-only (never persisted to disk), and `VoiceStateManager.build()` initialized hardcoded defaults instead of syncing with `companionVoiceConfigProvider`/`aiChatVoiceConfigProvider`.
4. **MEDIUM — Incomplete Piper Model Integrity Check (`tts_model_manager.dart`):**
   - `isVoiceDownloaded()` checked only `.onnx` and `tokens.txt` without verifying `espeak-ng-data` or rejecting leftover `.part` partial downloads.
5. **MEDIUM — AI Chat Screen TTS Lifecycle & Streaming Guard Gap (`ai_chat_screen.dart`):**
   - `AIChatScreen` did not stop TTS on `dispose()`, app backgrounding, message send, or conversation switch, did not pass `messageId`/`detectedLanguage`/`hasFactualSearchSources`, and did not guard against speaking an active streaming turn.
6. **LOW/MEDIUM — Missing Offline Voice Status Clarity (`app_voice_settings_sheet.dart`):**
   - Voice settings listed Piper voices identically to built-in Android voices without indicating whether the Piper pack was installed offline or falling back to Android Offline TTS.

---

## 4. Changes Implemented

1. Added `<intent><action android:name="android.intent.action.TTS_SERVICE"/></intent>` to `<queries>` in `AndroidManifest.xml`.
2. Implemented `NativeAudioPlayer.finishStream()` (graceful `track.stop()` without `flush()`, native `release()`, and `abandonAudioFocus()`), exposed `finishPlaybackStream` in `AudioPlatformChannel.kt` and `AudioPlaybackService.finishStream()`, and invoked it from `TtsService.speakText()` upon clean Piper stream completion.
3. Created `LocalVoiceSettingsRepository` (`lib/core/voice/voice_settings_repository.dart`) with per-mode JSON persistence and corrupted-file tolerance; wired `CompanionVoiceConfigNotifier` and `AiChatVoiceConfigNotifier` to load/save configs; synchronized `VoiceStateManager` via `ref.read` + `ref.listen`.
4. Hardened `TtsModelManager.isVoiceDownloaded()` to verify `espeak-ng-data` and reject `.part` markers, and added `cleanupIncompleteDownloads()` and `deleteVoice()`.
5. Added `WidgetsBindingObserver`, `dispose()` stop, send/conversation-switch interruption, `messageId`/`detectedLanguage`/`hasFactualSearchSources` forwarding, and streaming-turn guard to `AIChatScreen`.
6. Added live offline status subtitles (`Built-in offline`, `Installed offline`, or `Uses Android Offline TTS until voice pack installed`) to `AppVoiceSettingsSheet`.
7. Allowed `VoiceEmotion.playful` (Companion default) to refine cleanly into `VoiceEmotion.surprised` on explicit lexical cues in `SpeechExpressionController` while keeping backward compatibility with Phase 7 regression tests.

---

## 5. Exact Modified & Created Files

### Created
- `lib/core/voice/voice_settings_repository.dart`
- `test/aria_phase4_end_to_end_integration_test.dart`
- `ARIA_PHASE4_FINAL_INTEGRATION_REPORT.md`

### Modified
- `android/app/src/main/AndroidManifest.xml`
- `android/app/src/main/kotlin/com/aicompanion/app/ai_companion/voice/NativeAudioPlayer.kt`
- `android/app/src/main/kotlin/com/aicompanion/app/ai_companion/voice/AudioPlatformChannel.kt`
- `lib/core/voice/audio_playback_service.dart`
- `lib/core/voice/tts_service.dart`
- `lib/core/voice/voice_state_manager.dart`
- `lib/core/voice/tts_model_manager.dart`
- `lib/core/voice/speech_expression_controller.dart`
- `lib/features/ai_chat/presentation/screens/ai_chat_screen.dart`
- `lib/shared/widgets/app_voice_settings_sheet.dart`

---

## 6. SearchMob Integration Verdict

**PASS (Code & Automated Tests)** — Search intent routing, SearchMob HTTP execution, `SearchCancellation`, Strict On-Device Privacy blocking, `SearchAnswerGuard` citation validation before speech, and native session invalidation on search failure/evidence turns are verified end-to-end. Real-model factual grounding and prompt-injection resistance remain physical-device acceptance items.

---

## 7. Companion Integration Verdict

**PASS (Code & Automated Tests)** — Companion personality, conversational emotion detection, leading `"Aria:"` prefix stripping, `SpeechExpressionController` routing, guarded `autoSpeakResponses`, manual replay, interruption, and strict AI Chat isolation all pass automated end-to-end verification.

---

## 8. TTS Integration Verdict

**PASS (Code & Automated Tests)** — Dynamic 22,050 Hz Piper sample-rate preparation, `finishStream()` native resource/audio-focus release, Android 11+ `TTS_SERVICE` manifest visibility, multi-sentence Android Native utterance awaiting, runtime Piper→Native fallback, voice settings persistence, and session-epoch stale callback rejection are all verified. Real audio quality and prosody warmth remain physical-device acceptance items.

---

## 9. Offline Voice Availability

- **Immediately after APK installation (0 MB extra download):** Works out-of-the-box using **Android Native Offline `TextToSpeech`** (`KEY_FEATURE_NETWORK_SYNTHESIS = "false"`, network voices excluded), provided the Android device has local offline TTS voice data for the target language (`en`, `ta-IN`, `hi-IN`).
- **Piper VITS Neural Voices (`aria_warm`, `assistant_clear`, `priyamvada_hi`):** **NOT bundled in the APK.** Stored under `<appDocs>/tts_models/<voiceId>/` (requires `.onnx`, `tokens.txt`, and non-empty `espeak-ng-data/`). Missing or partial downloads automatically fall back to offline Android Native TTS.

---

## 10. Multilingual Limitations

- **English:** Supported via Piper `aria_warm` / `assistant_clear` (when installed) or offline Android Native `en`.
- **Tamil (`ta`) & Tanglish:** Automatically routed to offline Android Native `ta-IN`. Requires Android offline Tamil voice data installed on the device. Pronunciation quality has **not** been proven by automated tests alone.
- **Hindi (`hi`) & Hinglish:** Devanagari Hindi routes to Piper `priyamvada_hi` (if installed) or offline Android Native `hi-IN`. Romanized Hinglish routes to `en` without cloud synthesis.
- **No Silent Cloud Synthesis:** Enforced at the native layer (`KEY_FEATURE_NETWORK_SYNTHESIS = "false"` and `!v.isNetworkConnectionRequired`).

---

## 11. Cancellation & Lifecycle Correctness

- Generation cancellation (`cancelGeneration()`) cancels SearchMob HTTP via `SearchCancellation`, cancels token stream subscription, invalidates `NativeSessionTracker`, and closes the native LiteRT-LM session.
- Speech cancellation (`stop()`, rapid replacement, send, conversation switch, backgrounding, `dispose()`) increments `_activeSessionId` (in `TtsService`) and `_speechEpoch` (in `VoiceStateManager`), preventing stale `onDone` callbacks or overlapping playback.
- Both `CompanionScreen` and `AIChatScreen` implement `WidgetsBindingObserver` and cleanly release TTS resources on pause/inactive/detached/dispose.

---

## 12. Automated Test Results

| Verification Step | Command | Status | Execution Notes |
| :--- | :--- | :--- | :--- |
| **Dart Formatting** | `dart format --output=none --set-exit-if-changed lib test` | **PASS** | 151 files checked, 0 changed (fresh) |
| **Dart Static Analysis** | `dart analyze lib test` | **PASS** | 0 issues across `lib` and `test` (fresh) |
| **Phase 4 E2E Integration Tests** | `flutter test --no-pub test/aria_phase4_end_to_end_integration_test.dart` | **PASS** | 12 / 12 passed (covers all 14 required scenarios) |
| **Full Flutter Test Suite** | `flutter test --no-pub` | **PASS** | **574 / 574** passed, 0 failed, 0 skipped (+12 over Phase 3 baseline of 562) |
| **Android Kotlin Unit Tests** | `.\gradlew.bat :app:testDebugUnitTest` | **PASS** | **19 / 19** passed (`AudioFoundationApiTest`: 6, `DocumentProcessingApiTest`: 2, `ImageInferenceApiTest`: 8, `VideoProcessingApiTest`: 3). `:app:processDebugMainManifest`, `:app:compileDebugKotlin`, `:app:compileDebugUnitTestKotlin`, and `:app:testDebugUnitTest` **freshly executed** (not cached). |

---

## 13. Flutter Debug APK Build Results

- **Command:** `flutter build apk --debug`
- **Build Status:** **PASS** (`BUILD SUCCESSFUL` in 27.5s)
- **APK Path:** `A:\app\build\app\outputs\flutter-apk\app-debug.apk`
- **Build Timestamp:** `2026-11-19 22:55:42`
- **Exact APK Size:** `317,044,323` bytes (~302.36 MB)
- **Size Delta vs Phase 3 (`317,035,537` bytes):** `+8,786` bytes (+8.6 KB)
- **Included TTS Components:** `sherpa_onnx` native `.so` ABIs (`arm64-v8a`, `armeabi-v7a`, `x86`, `x86_64`), `NativeAndroidTts.kt`, `NativeAudioPlayer.kt`, `AudioPlatformChannel.kt`, `TTS_SERVICE` manifest query.
- **External Voice Installation Required?** No for basic offline speech (Android Native Offline TTS works out-of-the-box if OS voice data is present); **Yes** for Piper VITS neural voices (`aria_warm`, `assistant_clear`, `priyamvada_hi`), which are not bundled in the APK.
- **Build Warnings:** None blocking; temporary `TEMP`/`TMP` redirected to `A:\temp` due to low free disk space on `C:`.

---

## 14. Remaining Critical Bugs & Non-Blocking Items

- **Critical Blocking Bugs:** **0** confirmed in code or automated verification.
- **Non-Blocking Item (Medium):** No in-app one-tap download trigger for Piper VITS `.onnx` + `espeak-ng-data` packs inside `AppVoiceSettingsSheet` yet (app safely falls back to offline Android Native TTS and displays clear status).

---

## 15. Device Testing Prerequisites

1. Physical Android device (Android 11+ recommended, >= 8 GB RAM for Gemma 4 E2B + TTS).
2. Gemma 4 E2B `.litertlm` model loaded in ARIA's AI Model Manager.
3. Optional: SearchMob running locally on the configured port for live web search tests.
4. Android OS Settings → Text-to-Speech → verify offline voice data is installed for English (and Tamil/Hindi if testing multilingual speech).
5. Optional: Install Piper VITS voice pack (`en_US-amy-medium.onnx`, `tokens.txt`, `espeak-ng-data/`) under `<appDocs>/tts_models/aria_warm/` to test neural Piper playback.

---

## 16. Final Physical-Device Acceptance Checklist

The following items **cannot** be proven by automated tests and must be verified on a real Android phone:

- [ ] **Real Gemma Conversational Quality:** Natural tone, context recall, and pronoun resolution across multi-turn Companion & AI Chat conversations.
- [ ] **Real Gemma SearchMob Grounding & Prompt-Injection Resistance:** Accurate citations, refusal of unverified facts, and resistance to adversarial web snippets.
- [ ] **Subjective Voice Quality & Expressiveness:** Listening check for warmth, natural pacing, non-robotic pitch, and subtle emotional variation (noting prosody approximation vs neural acting).
- [ ] **Tamil & Tanglish Pronunciation:** Actual listening verification in Airplane Mode with Android offline `ta-IN` voice data.
- [ ] **Piper 22,050 Hz Audio & Focus Release:** Verify normal human pitch/speed and confirm background music resumes cleanly after ARIA finishes speaking (`finishStream()`).
- [ ] **Hardware Performance & Thermal/RAM Stability:** Concurrent Gemma 4 E2B inference + TTS playback + rapid conversation switching without OOM or UI jank.
- [ ] **Real Audio Focus & Interruption:** Phone call, notification, another media app, app backgrounding, and sending a new message mid-speech.
- [ ] **App Restart Persistence:** Confirm conversations and Voice Settings (`autoSpeakResponses`, selected voice, speed/pitch) survive a cold app restart.

---

## 17. Readiness Verdict

**READY FOR PHYSICAL ANDROID DEVICE INSTALLATION AND ACCEPTANCE TESTING**

All Phase P0, 1, 2, 3, and 4 code integrations are complete, **574 / 574** Flutter tests and **19 / 19** freshly executed Android Kotlin unit tests pass with **0** formatting or static-analysis issues, and `A:\app\build\app\outputs\flutter-apk\app-debug.apk` (`317,044,323` bytes) is built and verified.
