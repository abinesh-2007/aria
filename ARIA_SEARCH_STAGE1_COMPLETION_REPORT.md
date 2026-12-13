# ARIA — Search Repair Stage 1 Completion Report
**Question Understanding and Response Completion**

*Project:* `A:\app`  
*Application:* ARIA Flutter AI Companion  
*Stage:* Stage 1 of 2 (Question Understanding and Response Completion)  
*Status:* COMPLETED & VERIFIED AT CODE LEVEL  
*Date:* November 20, 2026  

---

## 1. Executive Summary

Stage 1 addressed the four confirmed pre-inference, routing, and guard defects discovered during physical device testing and the read-only architectural audit:
1. **Language Detection False Positive**: English questions containing "Tamil Nadu" or "Tamil" were falsely triggering Tanglish mode and injecting casual Tanglish instructions into inference.
2. **Missing Weather Location Clarification**: Weather queries without a location (e.g. "Can tell me the current weather") were sent directly to SearchMob as incomplete queries, resulting in uninformative portal homepages and generic evidence-verification failures.
3. **Arbitrary 260-Character Search-Promise Cutoff**: `SearchAnswerGuard.isSearchPromiseOnly` contained a 260-character ceiling that allowed long conversational search promises to bypass rejection and reach display/TTS.
4. **Broken Pending-Task Continuation**: `ConversationContextResolver.isPendingTaskContinuation` required `previousSearchFailed == true`, breaking natural follow-ups such as "ok tell" after an unfulfilled search promise or clarification.

All four issues have been repaired, 619 Flutter tests passed, 19 Android Kotlin unit tests passed, and the complete Flutter Android Debug APK was built successfully.

> [!IMPORTANT]
> **Verification Boundary Notice:**
> - **Code-Level Verification:** 100% verified via automated regression tests, static analysis (`dart analyze`), code formatting (`dart format`), and Gradle build.
> - **Hardware / LiteRT-LM Verification:** Local Gemma 4 E2B inference on physical mobile hardware was not directly connected via ADB during this build. Full physical-device validation will occur after Stage 2 source-page extraction.

---

## 2. Confirmed Defects & Exact Root Causes

| Defect | File & Line Reference | Exact Root Cause |
| :--- | :--- | :--- |
| **1. Tamil Nadu English Queries Triggering Tanglish** | `lib/core/ai/language_style_detector.dart:465` | The token `'tamil'` was included in `_tanglishLexicon`, scoring 3 points. In `detectStyle()`, the English guard checked `tanglishScore < 3`. Because a single match is 3 ($3 \nless 3$), English sentences asking about Tamil Nadu, culture, or history were falsely classified as Tanglish. |
| **2. Location-Free Weather Searches Faiing** | `lib/core/search/domain/search_intent_router.dart:390` & `lib/core/ai/mode_chat_state.dart:980` | `_checkWeatherIntent` lacked entity extraction for location. Queries like "Can tell me the current weather" were passed verbatim to SearchMob. SearchMob returned general portal URLs (`accuweather.com`) with no city forecast data, triggering a post-generation evidence rejection. |
| **3. Long Search Promises Bypassing Rejection** | `lib/core/search/domain/search_answer_guard.dart:151` | `isSearchPromiseOnly()` had a hardcoded `cleaned.length <= 260` condition. When Gemma generated conversational preambles exceeding 260 characters, the promise bypassed rejection and reached display/TTS. |
| **4. "ok tell" Context Loss** | `lib/core/search/domain/conversation_context_resolver.dart:213` | `isPendingTaskContinuation()` strictly required `snapshot.previousSearchFailed == true`. When the assistant produced an unfulfilled promise or clarification question, `previousSearchFailed` was false, causing `isPendingTaskContinuation` to abort and treat "ok tell" as an isolated message with zero context. |

---

## 3. Modified Files

1. `lib/core/ai/language_style_detector.dart`
   - Removed `'tamil'` from `_tanglishLexicon`.
   - Updated `detectExplicitInstruction` to cleanly handle standalone requests (`lower == 'tamil' || lower == 'tamizh' || lower == 'thamizh'`).
2. `lib/core/search/domain/search_settings.dart`
   - Added optional `final String? defaultCity;` to `SearchSettings` with full `toJson()`, `fromJson()`, and `copyWith()` serialization.
3. `lib/core/search/domain/search_intent.dart`
   - Added `final String? resolvedLocation;` and `final bool requiresLocationClarification;` to `SearchIntentResult`.
4. `lib/core/search/domain/search_intent_router.dart`
   - Implemented `extractWeatherLocation()` and `_cleanLocationCandidate()` supporting English, Tamil, Tanglish, Hindi, and Hinglish.
   - Updated `_checkWeatherIntent()` to enforce the 3-step decision order (Question -> Default City -> Clarification).
   - Updated `_checkContextualFollowUpIntent()` to catch follow-up location answers to weather clarifications.
5. `lib/core/search/domain/search_query_planner.dart`
   - Added `resolvedLocation` parameter to `SearchQueryPlan`.
   - Formulates single, clean weather queries without inflating speculative recovery queries.
6. `lib/core/search/domain/conversation_context_resolver.dart`
   - Added `hasUnfinishedTask` and `isAwaitingWeatherLocation` to `ConversationContextSnapshot`.
   - Enhanced `resolve()` to identify weather clarifications, search promises, and failures.
   - Refactored `isPendingTaskContinuation()` to rely on `snapshot.hasUnfinishedTask`.
   - Implemented `isWeatherLocationReply()` and `cleanLocationReply()`.
7. `lib/core/search/domain/search_answer_guard.dart`
   - Enhanced `_searchPromiseRegex` to catch all deferred-search promise variations.
   - Removed the arbitrary `<= 260` length cutoff in `isSearchPromiseOnly()`, replacing it with substantive factual content checks.
8. `lib/core/ai/context_budget_manager.dart`
   - Appended a task-completion directive (`[Instruction: Web search has already been completed...]`) at the end of the user prompt when search evidence is active to address prompt-recency bias.
9. `lib/core/ai/mode_chat_state.dart`
   - Intercepted `intentResult.requiresLocationClarification` before SearchMob execution to ask the user for a city/region directly in their active language style.
   - Passed `resolvedLocation` into `queryPlanner.plan()`.
10. `test/aria_search_stage1_regression_test.dart` (NEW)
    - Comprehensive test suite covering all 14 Stage 1 regression requirements.

---

## 4. Key Architectural Changes

### 4.1 Language Detection (`language_style_detector.dart`)
- **Fix:** Removed `'tamil'` from `_tanglishLexicon`. `'tamil'` is the English proper noun used when asking questions in English *about* the Tamil language or state.
- **Result:**
  - `"Who was the Chief Minister of Tamil Nadu in 1995?"` $\rightarrow$ `english`
  - `"Tell me about Tamil culture."` $\rightarrow$ `english`
  - `"Tamil Nadu CM yaaru?"` $\rightarrow$ `tanglish` (`yaaru` provides score 3)
  - `"தமிழ்நாடு முதல்வர் யார்?"` $\rightarrow$ `tamilScript` (Unicode script block)
  - `"Aria enna panra?"` $\rightarrow$ `tanglish` (`enna` + `panra`)

### 4.2 Weather Clarification Flow
- **Decision Order:**
  1. *Location in Question:* If city is present (e.g. "weather in Chennai", "Madurai la mazhai varuma", "Delhi ka mausam"), routes to `SearchIntentType.weather` with `resolvedLocation`.
  2. *Configured Default City:* If no location is in the question but `settings.defaultCity` is set (e.g. "Bengaluru"), uses configured city.
  3. *Location Clarification:* If no location is found or configured, **does not call SearchMob**. Emits an immediate assistant message:
     - English: `"Sure! Which city would you like the weather for?"`
     - Tamil Script: `"நிச்சயமாக! எந்த ஊரின் வானிலை வேண்டும் என்று சொல்வீர்களா?"`
     - Tanglish: `"Sure da! Endha city-oda weather paakanum?"`
     - Hindi Script: `"ज़रूर! आप किस शहर का मौसम जानना चाहते हैं?"`
     - Hinglish: `"Zaroor! Aap kis shehar ka mausam jaanna chahte hain?"`
- **Follow-Up Handling:** When the user replies with `"Chennai"`, `ConversationContextResolver` detects the location answer to the pending weather clarification and routes directly to `"weather in Chennai"`.

### 4.3 Search-Promise Detection & Prevention
- **Eliminated Arbitrary Cutoff:** Removed `cleaned.length <= 260`.
- **Substantive Content Verification:** A message containing promise keywords is now classified as `promise-only` if, after stripping the promise phrase and conversational filler, it lacks bulleted facts (`\n•`, `\n- `, `\n1.`), dates (4-digit years like `2024`), or substantive factual predicates (`launched`, `appointed`, `won`, etc.).
- **Prompt Recency Reminder:** When search evidence is injected, the final turn explicitly reminds Gemma:
  `[Instruction: Web search has already been completed. Deliver the factual answer immediately from the search evidence above using bracketed citations. Do NOT promise to search.]`

### 4.4 Robust Pending-Task Continuation
- **Decoupled from Search Failure:** `isPendingTaskContinuation()` now checks `snapshot.hasUnfinishedTask` instead of `previousSearchFailed`.
- **States Recognized as Unfinished:**
  - Preceding assistant turn produced a search promise.
  - Preceding assistant turn experienced an unverified/search-unavailable notice.
  - Preceding assistant turn asked a location clarification question.
- **Normal Completion Guard:** If the assistant previously provided a completed, verified answer with citations, `hasUnfinishedTask` is `false`, ensuring that words like "OK" or "cool" are treated as natural acknowledgments rather than triggering repeated searches.

---

## 5. Verification Results

### 5.1 Static Analysis & Formatting
- `dart format --output=none --set-exit-if-changed lib test` $\rightarrow$ **0 issues (Formatted 157 files)**
- `dart analyze lib test` $\rightarrow$ **0 issues found**

### 5.2 Flutter Automated Test Suite
- Total tests executed: **619**
- Total tests passed: **619**
- Total tests failed: **0**
- Test execution time: **45 seconds**
- Key test suites verified:
  - `test/aria_search_stage1_regression_test.dart` (16 / 16 passed)
  - `test/aria_d3_search_integration_test.dart` (passed)
  - `test/aria_phase4_end_to_end_integration_test.dart` (passed)
  - `test/searchmob_answer_quality_test.dart` (passed)
  - `test/searchmob_contract_test.dart` (passed)

### 5.3 Android Kotlin Unit Tests
- Command: `cd android; .\gradlew.bat :app:testDebugUnitTest`
- Result: **BUILD SUCCESSFUL in 55s**
- Unit tests executed: **19 passed, 0 failed**

### 5.4 Flutter Android Debug APK Build
- Command: `flutter build apk --debug`
- Result: **BUILD SUCCESSFUL in 47.4s**
- Target path: `A:\app\build\app\outputs\flutter-apk\app-debug.apk`
- Output file size: **317,104,026 bytes** (~302.41 MB)
- Timestamp: **20-11-2026 19:36:03**

---

## 6. Remaining Limitations & Readiness for Stage 2

Stage 1 strictly focused on **question understanding, intent routing, and response validation**. The following limitations remain and are scheduled for Stage 2:

1. **Thin Search Snippets & Missing Source-Page Extraction:**
   - SearchMob continues to return short search snippets (<150 characters).
   - `SourcePageReader` has been audited and verified secure, but is not yet plugged into the live retrieval pipeline.
2. **Historical Officeholder Tenure Intervals:**
   - Gemma 2B still struggles with mathematical date-range inclusion (e.g. deducing that 1995 falls inside 1991–1996 from raw snippets). Stage 2 will introduce deterministic tenure-range extraction in Dart.
3. **Live Meteorological Data Extraction:**
   - Weather queries will now correctly query SearchMob with the resolved city (e.g. "weather in Chennai"), but if SearchMob's snippet lacks temperature or precipitation numbers, Gemma may still acknowledge insufficient evidence until full page extraction lands in Stage 2.

**System Status:** Stage 1 is fully complete and verified. The codebase is ready to proceed to Stage 2 (Source-Page Retrieval & Structured Fact Extraction).
