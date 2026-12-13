# ARIA — PHASE 2: COMPANION PERSONALITY COMPLETION REPORT

**Date:** November 19, 2026  
**Project Location:** `A:\app`  
**Status:** Code-Complete, Automated-Test Verified, Flutter Debug APK Built (Physical-Device & Real-Model Evaluation Pending)

---

## A. Existing Architecture (Before Modifications)

Before Phase 2, Companion Mode operated through the following pipeline:

1. **System Prompt Generation (`lib/core/ai/companion_system_prompt.dart`, `ai_prompt_manager.dart`, `memory_context_builder.dart`)**:
   - `MemoryContextBuilder.buildPrompt()` called `AiPromptManager.getSystemPrompt()` with `AiMode.companion`, user profile config (`companionName`, `CompanionPersonality`, `userName`, `preferredLanguage`), and `detectedStyle` from `LanguageStyleDetector`.
   - `CompanionSystemPrompt.build()` prepended an `Active Turn Language Directive` from `LanguageStyleDetector.getGuidance()`, followed by persona rules, Tanglish examples, and active language configuration.
2. **Emotion & Intent Steering (`lib/core/ai/conversational_emotion_detector.dart`)**:
   - `ConversationalEmotionDetector` classified user queries into `ConversationalEmotion`, `ConversationalIntent`, `ConversationalTone`, `ResponseStyle`, and `ExpressiveSpeechMetadata`.
   - Turn-specific directives (`languageDirectiveLine`, `emotionDirectiveLine`, `repetitionGuard`, optional `continuationDirective` and `contextualFollowUpDirective`) were injected into `modeGuidance` inside `BaseModeChatNotifier.sendMessage()` (`lib/core/ai/mode_chat_state.dart`).
3. **Native Session & Token Budgeting (`mode_chat_state.dart`, `native_session_tracker.dart`, `context_budget_manager.dart`, `GemmaLocalAiEngine.kt`)**:
   - `ContextBudgetManager` enforced Gemma 4 E2B's 4,096-token limit (`3,384` effective input tokens after reserving `512` output tokens and `200` safety margin tokens).
   - `NativeSessionTracker` coordinated warm KV-cache reuse across Companion Mode (`companion:<id>`) and AI Chat Mode (`ai_chat:<id>`).
4. **Display vs. Speech Text Pipeline (`speech_formatter.dart`, `tts_text_preprocessor.dart`, `voice_state_manager.dart`, `companion_screen.dart`)**:
   - After streaming completed in `onDone`, `MultilingualSpeechFormatter.formatResponse()` generated `displayText` and `speechText` (transliterating Romanized Tamil to Tamil script for TTS while cleaning Markdown tables/headings).
   - `VoiceStateManager.speakMessage()` forwarded text to `TtsService`, which ran `TtsTextPreprocessor` and sentence splitting before dispatching to Sherpa-ONNX VITS or Android Native TTS.

---

## B. Problems Discovered During Repository Audit

Inspection of the live codebase revealed six concrete gaps:

1. **Missing Spoken-Friendly Style & Language-Biased Examples in `CompanionSystemPrompt`**:
   - `CompanionSystemPrompt.build()` had no explicit spoken-friendly style rule for future TTS output.
   - English turns received Tanglish examples (`"Enna panra?"`, `"Romba bore adikudhu da"`) at the end of the system prompt, adding unnecessary token overhead and risking language bleed on English turns.
   - Prompt token count was unmeasured during edits; adding verbose rules could easily push Tamil/Hindi prompts past the existing `< 1,700` token ceiling in `ContextBudgetManager.estimateTokens()`.
2. **Emotion Detection Gaps (`conversational_emotion_detector.dart`)**:
   - `_isSadDisappointed()` did not detect everyday low-energy/rough-day expressions such as `"I'm really tired."`, `"I don't feel good today."`, `"rough day"`, or `"feeling low"`.
   - `_isFrustratedAngry()` did not match explicit anger terms (`"angry"`, `"so mad"`, `"furious"`, `"pissed"`).
3. **Short Acceptance & Follow-Up Blind Spot (`conversational_emotion_detector.dart`, `mode_chat_state.dart`)**:
   - `_followUpRegex` did not match `"Okay."`, `"Sure."`, `"Tell me more."`, `"What happened next?"`, `"What about tomorrow?"`, or `"What do you think?"`.
   - `continuationDirective` in `mode_chat_state.dart` only inspected prior *user* messages, not ARIA's immediately preceding *assistant* message—meaning a user replying `"Okay."` to ARIA's suggestion (*"We could play a guessing game!"*) lacked direct grounding in ARIA's suggestion.
4. **Citations, Raw URLs, and Internal Control Labels Leaking into Spoken Text (`speech_formatter.dart`, `tts_text_preprocessor.dart`)**:
   - `MultilingualSpeechFormatter.cleanMarkdownForSpeech()` did not strip inline citation identifiers (`[1]`, `[2]`, `[1, 2]`), page citations (`[Page 3]`), raw URLs (`https://...`), markdown link URLs (`[Title](https://...)`), or internal status/debug brackets (`[Inference interrupted: ...]`, `[SEARCH EVIDENCE...]`).
   - `TtsTextPreprocessor` did not strip inline citation brackets (`[1]`, `[1, 2]`) or internal bracketed labels, causing future TTS engines to read citation numbers aloud.
5. **Unwired `ExpressiveSpeechMetadata` & Missing Speech Lifecycle Guards (`voice_state_models.dart`, `voice_state_manager.dart`, `companion_screen.dart`)**:
   - `ChatMessage.speechMetadata` was persisted on every Companion message, but `VoiceStateManager.speakMessage()` neither accepted nor forwarded `speechMetadata` to `TtsService.speakText()`.
   - `VoiceState` tracked only `currentSpokenText` (not `currentSpokenMessageId`) and lacked an epoch guard against stale `onDone` callbacks or duplicate playback of the same message.

---

## C. Changes Implemented

1. **Refined Companion Personality Prompt (`lib/core/ai/companion_system_prompt.dart`)**:
   - Updated identity to a warm, playful, curious, gently humorous AI buddy (cute without being childish, friendly without forced sweetness, pet names, or artificial cheerfulness).
   - Strengthened `HEALTHY BOUNDARIES & HONESTY` (no fake human feelings, no invented personal memories, no emotional dependency, transparent about being an AI when it matters).
   - Added explicit `SPOKEN-FRIENDLY STYLE` guidance exclusively for Companion Mode.
   - Added language-aware `_buildExamplesBlock(detectedStyle)` so English turns receive concise English buddy tone examples, Tanglish/default turns retain Tanglish examples, and Tamil/Hindi/Hinglish avoid duplicating examples already present in `LanguageStyleDetector.getGuidance()`.
   - Verified all 5 language prompts remain under the `< 1,700` estimated token budget ceiling.
2. **Improved Emotion & Follow-Up Detection (`lib/core/ai/conversational_emotion_detector.dart`)**:
   - Expanded `_isSadDisappointed()` to recognize tiredness, rough/bad days, and `"don't feel good/well"`.
   - Expanded `_isFrustratedAngry()` to recognize explicit anger expressions (`angry`, `so mad`, `furious`, `pissed`).
   - Expanded `_followUpRegex` to recognize `"Okay."`, `"Sure."`, `"Sounds good."`, `"Tell me more."`, `"What happened next?"`, `"What about tomorrow?"`, and `"What do you think?"`, and updated the follow-up directive to handle accepting ARIA's immediately preceding suggestion.
3. **Companion Suggestion Continuation Grounding (`lib/core/ai/mode_chat_state.dart`)**:
   - Added a Companion-only `else if` branch in continuation resolution: when the user sends a short follow-up/acceptance (e.g. `"Okay."`), `continuationDirective` references a bounded snippet (max 120 chars) of ARIA's immediately preceding message. AI Chat Mode is untouched.
4. **Display vs. Spoken Text Hardening (`lib/core/ai/speech_formatter.dart`, `lib/core/voice/tts_text_preprocessor.dart`)**:
   - Updated `MultilingualSpeechFormatter.cleanMarkdownForSpeech()` and `_cleanInlineMarkdown()` to strip markdown link URLs (preserving anchor text), raw URLs, inline citation markers (`[1]`, `[1, 2]`, `[Page N]`), and internal debug/control labels while preserving meaningful numbers, dates, currency, and facts.
   - Updated `TtsTextPreprocessor.preprocessForCompanion()` and `preprocessForAiChat()` to strip citation markers, internal bracketed labels, and stray spaces before punctuation.
5. **Speech Lifecycle Safety & Metadata Wiring (`lib/core/voice/voice_state_models.dart`, `lib/core/voice/voice_state_manager.dart`, `lib/features/companion/presentation/screens/companion_screen.dart`)**:
   - Added `currentSpokenMessageId` to `VoiceState`.
   - Updated `VoiceStateManager.speakMessage()` to accept and forward `ExpressiveSpeechMetadata? speechMetadata` and `String? messageId`, ignore empty text, deduplicate active `messageId` playback, and guard `onDone` with a monotonic `_speechEpoch` counter against stale callbacks after interruption.
   - Updated `companion_screen.dart` to pass `msg.speechMetadata` and `msg.id`, match speaking state by `messageId`, and prevent speaking an incomplete actively streaming message.
6. **Added Comprehensive Regression Tests (`test/aria_phase2_companion_personality_test.dart`)**:
   - 9 new tests covering Companion prompt design, token budget compliance, AI Chat isolation, multilingual adaptation, emotion detection, follow-up/acceptance continuation, display-vs-spoken text separation, speech lifecycle safety, SearchMob citation preservation, and cancellation safety.

---

## D. Modified Files

| File | Description of Changes |
|---|---|
| `lib/core/ai/companion_system_prompt.dart` | Refined buddy persona, AI honesty/boundaries, `SPOKEN-FRIENDLY STYLE`, language-aware example selection, and compact token sizing (`< 1,700` tokens across all 5 languages). |
| `lib/core/ai/conversational_emotion_detector.dart` | Added tiredness/rough-day and explicit anger recognition; expanded `_followUpRegex` and follow-up guidance for short acceptances (`Okay.`, `Tell me more.`, `What happened next?`, etc.). |
| `lib/core/ai/mode_chat_state.dart` | Grounded Companion-only short follow-up/acceptance continuations against ARIA's preceding message without affecting AI Chat Mode or native session lifecycle. |
| `lib/core/ai/speech_formatter.dart` | Stripped inline citations, raw URLs, markdown link URLs, and internal control brackets from `speechText` while keeping `displayText` exact. |
| `lib/core/voice/tts_text_preprocessor.dart` | Added citation and internal-bracket stripping plus punctuation spacing normalization for both Companion and AI Chat preprocessing. |
| `lib/core/voice/voice_state_models.dart` | Added `currentSpokenMessageId` and `clearCurrentSpokenMessageId` to `VoiceState`. |
| `lib/core/voice/voice_state_manager.dart` | Forwarded `ExpressiveSpeechMetadata` to `TtsService`, added `messageId` deduplication, empty-text guard, and `_speechEpoch` stale-callback protection. |
| `lib/features/companion/presentation/screens/companion_screen.dart` | Wired `msg.speechMetadata` and `msg.id` into `speakMessage()`, matched active bubble by `messageId`, and blocked speaking incomplete streaming turns. |
| `test/aria_phase2_companion_personality_test.dart` | Created new Phase 2 test suite (9 tests). |

---

## E. New Personality Behavior

Companion Mode now steers Gemma 4 E2B toward a warm, curious, playful, gently humorous buddy persona:
- **Casual & Playful**: Short, natural replies (1–2 sentences by default) with varied openings and zero robotic customer-support boilerplate (`"As an artificial intelligence..."`, `"How may I help you today?"`, `"I understand your query"`).
- **Emotionally Attentive & Honest**: Celebrates wins warmly, comforts gently without lecturing or toxic positivity, respects boundaries, never invents personal memories, never encourages emotional dependency, and remains transparent about being an AI when relevant.
- **No Prefix Clutter**: Strictly forbids `"Aria:"` / `"Assistant:"` prefixes in both prompt rules and display cleaning.
- **Mode Isolation Preserved**: `AiChatSystemPrompt` remains strictly objective, analytical, and free of Companion buddy tone or slang.

---

## F. Language Handling

- Existing 4-level priority architecture in `LanguageStyleDetector` is preserved:
  1. Explicit user language request.
  2. Script/lexical detection (Tamil Unicode, Devanagari Unicode, Tanglish/Hinglish lexicons).
  3. Preceding conversation language continuity for short replies.
  4. Default user preference.
- `CompanionSystemPrompt` adapts examples cleanly per detected language style (English buddy examples for English, Tanglish examples for Tanglish/default, directive-embedded examples for Tamil/Hindi/Hinglish) while keeping English technical terminology intact and preserving native session invalidation whenever `baseSystemPrompt` changes.

---

## G. Emotion Adaptation

Deterministic routing in `ConversationalEmotionDetector` supports:
- **Happy / Excited** $\rightarrow$ `cheerful` tone, `warmCelebration` style, `VoiceEmotion.happy` (pace `1.05`, pitch `1.04`).
- **Sad / Disappointed / Tired / Rough Day** $\rightarrow$ `caring` tone, `gentleEmpathy` style, `VoiceEmotion.sad` (pace `0.94`, pitch `0.96`).
- **Frustrated / Angry** $\rightarrow$ `calm` tone, `calmTroubleshooting` style, `VoiceEmotion.calm` (pace `0.98`, pitch `0.98`).
- **Stressed / Worried** $\rightarrow$ `calm` tone, `VoiceEmotion.calm` (pace `0.94`, pitch `0.97`).
- **Bored** $\rightarrow$ `playful` tone, `VoiceEmotion.playful` (pace `1.03`, pitch `1.02`).
- **Sarcasm / Irony** $\rightarrow$ `caring` tone, `gentleEmpathy` style (addresses underlying frustration rather than taking sarcastic praise literally).
- **Neutral / Uncertain** $\rightarrow$ receptive, natural Companion tone without assuming rigid emotional states.

---

## H. Context and Memory

- Conversation persistence (`companion_conversations.json` vs. `ai_chat_conversations.json`), `MemoryContextBuilder`, `NativeSessionTracker`, and `ContextBudgetManager` remain intact.
- Short follow-ups (`"Okay."`, `"Why?"`, `"Really?"`, `"Tell me more."`, `"What happened next?"`, `"What about tomorrow?"`, `"What do you think?"`) are recognized deterministically, and Companion Mode grounds short acceptances in ARIA's preceding suggestion without altering AI Chat Mode or overflowing the 4,096-token budget.
- Long-term memory continues to use only explicitly stored/approved records.

---

## I. TTS Preparation (Display vs. Spoken Text & Lifecycle Safety)

- **Display Text (`ChatMessage.displayText`)**: Retains exact Markdown formatting, clickable source links, and `[1]`, `[2]` citations for visual verification.
- **Spoken Text (`ChatMessage.effectiveSpeechText` + `TtsTextPreprocessor`)**: Strips `[1]`, `[1, 2]`, `[Page N]`, raw URLs, markdown link URLs (keeping anchor text), markdown headings/bold/tables, and internal debug/control tokens while preserving meaningful numbers, dates, currency, and warnings.
- **Lifecycle Safety**: `VoiceStateManager` now forwards `ExpressiveSpeechMetadata`, tracks `currentSpokenMessageId`, blocks duplicate utterances for the same message, prevents speaking empty or actively streaming incomplete messages, and ignores stale `onDone` callbacks after interruption via `_speechEpoch`.
- **TTS Engine Scope**: No new TTS engine was added or replaced in this phase.

---

## J. SearchMob Compatibility

All SearchMob protections remain intact and verified:
- Verified search evidence, source URLs, citations, citation validation, corrected-query handling, distractor filtering, publication-date handling, strict on-device privacy (`strictOnDeviceOnly`), and stale-search-state cleanup are unchanged.
- Search responses display exact citations (`[1]`) and clickable source cards in UI while stripping citation brackets from `speechText`.

---

## K. Automated Testing & Static Verification

*Environment Note:* The host `C:` drive had only 0.02 GB free during test compilation, so Flutter test compilation temp files were directed to `A:\temp` (`$env:TEMP = 'A:\temp'; $env:TMP = 'A:\temp'`). No project configuration was altered.

| Check | Command | Result |
|---|---|---|
| **Dart Formatting** | `dart format --output=none --set-exit-if-changed lib test` | **PASS** — 147 files checked, 0 changed. |
| **Static Analysis** | `dart analyze lib test` | **PASS** — 0 issues found. |
| **Focused Phase 2 Suite** | `flutter test --no-pub test/aria_phase2_companion_personality_test.dart` | **PASS** — 9 / 9 passed. |
| **Full Flutter Suite** | `flutter test --no-pub` | **PASS** — **541 / 541 passed** (0 failed, 0 skipped). |
| **Android Kotlin Unit Tests** | `.\gradlew.bat :app:testDebugUnitTest` | **PASS** — `BUILD SUCCESSFUL in 26s` (`:app:testDebugUnitTest UP-TO-DATE`, loaded from Gradle cache because no Kotlin files were modified in this phase). |

---

## L. Flutter Android Debug APK Build

- **Command**: `flutter build apk --debug` (executed from `A:\app` with `JAVA_HOME` set to Android Studio JBR and `TEMP`/`TMP` on `A:\temp`).
- **Build Status**: **SUCCESS** (`27.8s`, exit code `0`).
- **Verified Output Path**: `A:\app\build\app\outputs\flutter-apk\app-debug.apk`
- **File Size**: `317,020,830 bytes` (~302.33 MB).
- **Timestamp**: `2026-11-19 21:34:23` (includes all updated Phase 2 Companion Personality Dart changes).
- **Warnings**: Standard Gradle deprecation advisory regarding Gradle 9.0 compatibility; no Kotlin or Dart compiler errors.

---

## M. Remaining Limitations (Not Proven by Automated Tests)

The following remain **unverified** until real-model and physical Android device evaluation:
1. **Real Gemma 4 E2B Personality Quality**: Automated tests verify deterministic prompt generation, directives, and state routing—not live Gemma 4 E2B output naturalness, humor timing, or conversational variety.
2. **Real-Model Multilingual Fluency**: Live Tanglish, Tamil script, Hindi, and Hinglish fluency from Gemma 4 E2B weights is unverified without a real-model execution harness.
3. **Real Gemma SearchMob Grounding & Prompt-Injection Resistance**: Remains unverified (no live Gemma execution harness available) and must remain a mandatory final acceptance test.
4. **Physical-Device Audio, Thermal, & Latency Behavior**: Physical Android device testing has intentionally not been performed yet.

---

## N. Readiness for Next Phase (Expressive Offline TTS Integration)

**Assessment: READY.**
- Companion Mode now generates compact, spoken-friendly guidance alongside `ExpressiveSpeechMetadata` (emotion, style, pace, pitch) on every completed message.
- `ChatMessage.displayText` and `ChatMessage.effectiveSpeechText` are cleanly separated, with citations, raw URLs, markdown syntax, and internal control tokens stripped from spoken text.
- `VoiceStateManager` forwards `ExpressiveSpeechMetadata`, synchronizes playback by `messageId`, and guards against duplicate or stale callbacks—providing a clean, safe integration surface for the upcoming Expressive Offline TTS Integration phase.
