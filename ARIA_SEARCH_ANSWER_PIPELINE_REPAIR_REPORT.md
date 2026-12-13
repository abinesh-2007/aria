# ARIA — Critical Search Architecture Repair Report (SearchMob + Gemma Grounded Answers)

**Project:** `A:\app`  
**Application:** ARIA — Offline-First AI Companion  
**Date:** 2026-11-20  
**ADB Physical Device Attached:** None (`adb devices -l` empty)  
**Desktop Real Gemma Harness:** Not available (LiteRT-LM Gemma 4 E2B runs on-device on Android)

---

## 1. Original Physical-Device Failures & Per-Failure Verification Matrix

| Failure | User Input & Observed Phone Output | Reproduced in Test | Fixed in Code | Verified with Real Gemma | Verified on Physical Phone | Current Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **Failure A** (Unsupported Officeholder Claim) | `"Tell me the full name of Tamil Nadu CM."` → `"The current Chief Minister of Tamil Nadu is C. Joseph Vijay [3]."` | **Yes** (`aria_search_answer_pipeline_repair_test.dart`) | **Yes** (`SearchAnswerGuard._verifyOfficeholderClaimSupport` + novel-token corroboration excluding query words) | **Pending** | **Pending** | **Fixed in code; real-device retest pending** |
| **Failure B** (Historical Officeholder Promise) | `"Who was Tamil Nadu CM in 1995?"` → `"I don't have that exact historical data right in front of me, but I can try to look that up..."` | **Yes** (`aria_search_answer_pipeline_repair_test.dart`) | **Yes** (`SearchIntentRouter` routes verifiable historical officeholder-by-year queries to SearchMob while `SearchQueryPlanner` preserves `1995`) | **Pending** | **Pending** | **Fixed in code; real-device retest pending** |
| **Failure C** (India News Promise + `[1]`) | `"Aria, what are the latest important news headlines in India today?"` → `"Hey! I can definitely look that up for you. I'll check the latest headlines from the sources I have [1]."` | **Yes** (`aria_search_answer_pipeline_repair_test.dart`) | **Yes** (`SearchAnswerGuard.isSearchPromiseOnly` rejects promises even with `[1]` + `synthesizeFromSources` delivers verified headlines) | **Pending** | **Pending** | **Fixed in code; real-device retest pending** |
| **Failure D** (ISRO News Promise + `[1]`) | `"What is the latest news about ISRO this week?"` → `"Hey! I can check that for you. I'll look up the latest news about ISRO this week right now [1]."` | **Yes** (`aria_search_answer_pipeline_repair_test.dart`) | **Yes** (Anti-promise evidence prompt directive + `isSearchPromiseOnly` rejection + deterministic source synthesis) | **Pending** | **Pending** | **Fixed in code; real-device retest pending** |
| **Failure E** (`"ok tell"` Context Loss) | `"ok tell"` → `"What do you want me to tell you about? I'm ready when you are!"` | **Yes** (`aria_search_answer_pipeline_repair_test.dart`) | **Yes** (`ConversationContextResolver.isPendingTaskContinuation` detects unfulfilled promise/failed search and resumes the pending ISRO search) | **Pending** | **Pending** | **Fixed in code; real-device retest pending** |

---

## 2. Exact Confirmed Root Causes

1. **Failure A Root Cause (`lib/core/search/domain/search_answer_guard.dart`):**
   - `SearchAnswerGuard` previously validated only that `[3]` was an integer in `{1, 2, 3}` (or that >= 2 words overlapped between answer and source, counting words echoed from the user's question like `"chief"`, `"minister"`, `"tamil"`, `"nadu"`!).
   - It never verified whether the claimed proper-noun person name in an officeholder answer actually appeared in the cited source alongside an incumbent/officeholder predicate rather than a campaign/rally/former-official mention.
2. **Failure B Root Cause (`lib/core/search/domain/search_intent_router.dart:351`):**
   - `_isHistoricalOrHypotheticalContext` blocked all queries containing `'in 19'`, forcing `"Who was Tamil Nadu CM in 1995?"` offline (`shouldSearch: false`), where the 2B model lacked confidence and emitted a deferred promise (`"I can try to look that up..."`).
3. **Failure C & D Root Cause (`lib/core/search/domain/search_evidence_builder.dart` & `search_answer_guard.dart`):**
   - Gemma 4 E2B treated user requests like `"What are the latest headlines..."` as a conversational request to initiate a search (`"Hey! I can check that for you. I'll look up the latest news about ISRO this week right now"`), and `SearchAnswerGuard` accepted promise-to-search sentences as valid answers (or even auto-attached `[1]` because the promise echoed 4 words from the query/source!).
4. **Failure E Root Cause (`lib/core/search/domain/conversation_context_resolver.dart` & `mode_chat_state.dart`):**
   - After Failure D's search turn completed, `mode_chat_state.dart` reset the native LiteRT-LM session (to avoid KV-cache contamination). When the user replied `"ok tell"`, `ConversationContextResolver` did not recognize an unfulfilled promise-to-search turn as a `pendingSearchSubject`, nor did it recognize `"ok tell"` as a pending-task continuation—so `"ok tell"` ran offline against a history whose previous assistant message contained zero ISRO facts.

---

## 3. Search Routing Corrections

- Updated `SearchIntentRouter._isHistoricalOrHypotheticalContext` and `_checkPoliticalIntent` (`lib/core/search/domain/search_intent_router.dart`) so specific verifiable historical officeholder-by-year questions (`"Who was Tamil Nadu CM in 1995?"`, `"Who was the Chief Minister of ... in 1995?"`) route to SearchMob when search is enabled, while hypothetical/dynastic/conceptual queries (`"Suppose in a hypothetical scenario..."`, `"latest king of chola"`, `"What is gravity?"`, `"I'm bored"`) remain offline.

---

## 4. Query Planning

- `SearchQueryPlanner` (`lib/core/search/domain/search_query_planner.dart`) preserves `isHistorical: true, isCurrentOfficeholder: false` on historical year queries (keeping `1995` intact and never injecting `"current"` or `2026`), while expanding abbreviated/multilingual current-officeholder and news queries into concise primary and bounded recovery queries.

---

## 5. Parallel Retrieval Design

- Added `SearchMobClient.searchParallel(...)` (`lib/core/search/data/search_mob_client.dart`) supporting bounded concurrency (`maxConcurrency = 2`, clamped `1..3`), query normalization & deduplication, URL deduplication across merged results, and shared `SearchCancellation`.
- Preserves the single-query fast path when primary results are already `EvidenceSufficiency.sufficient`.

---

## 6. Source-Reading Implementation & Security Controls

- Created `SourcePageReader` (`lib/core/search/data/source_page_reader.dart`) for selective enrichment of thin-snippet top results (`< 90 chars`, max 2 pages):
  - Enforces `strictOnDeviceOnly` privacy block.
  - Enforces HTTPS-only public URLs via `SearchResult.isValidSourceUrl`.
  - Resolves DNS via injectable `dnsLookup` (`InternetAddress.lookup`) before connecting and on every redirect (`maxRedirects = 2`), rejecting loopback (`127.0.0.0/8`, `::1`), RFC 1918 private networks, link-local / cloud metadata (`169.254.0.0/16`), and CGN (`100.64.0.0/10`).
  - Enforces connect timeout `2,000 ms`, read timeout `3,000 ms`, max payload `96 KB`, and `text/html` / `text/plain` content-type validation.
  - Strips `<script>`, `<style>`, `<nav>`, `<header>`, `<footer>`, `<aside>`, comments, and HTML tags, extracting bounded (`<= 360 chars`) query-relevant visible sentences.

---

## 7. Fact Extraction & Relevance

- `SearchRelevance` ranks sources by query entity/role match (with acronym expansion `cm`/`pm`/`tn`), present-vs-historical incumbent signals (`+5.0` incumbent vs `-6.0` former-official biography and `-3.0` undated list page), official/reference domain authority (only when content matches), publication-date freshness, and snippet informativeness.

---

## 8. Final-Answer Validator Fixes (`SearchAnswerGuard`)

- **Query-Echo Exclusion:** `_findCorroboratingSourceId` now excludes all tokens present in `userQuery` when computing novel factual overlap. Repeating question words (`"The current Chief Minister of Valoria is Random Person."`) yields zero novel overlap and is rejected.
- **Officeholder Claim Verification (`_verifyOfficeholderClaimSupport`):** When an answer asserts an officeholder identity (`"Chief Minister of X is <Name>"` or `"<Name> is the Chief Minister"`), verifies that every distinctive token of `<Name>` appears in the cited source alongside the office role and is not drawn from a speculative/campaign/former-only snippet on a current-officeholder query (`rejectedUnsupportedOfficeholderClaim`).

---

## 9. Search-Promise Prevention & Task-Completion Validation

- Added `SearchAnswerGuard.isSearchPromiseOnly(text)` detecting deferred search promises (`"I'll look that up"`, `"I can check that for you"`, `"I'll check the latest headlines"`, `"Give me just a moment"`, `"Let me check"`) even when they carry `[1]`.
- When `allowGroundedSynthesisOnPromise == true` and valid informative sources exist, `SearchAnswerGuard.synthesizeFromSources(...)` deterministically constructs a direct, citation-backed summary from the retrieved source snippets (`synthesizedFromSourcesAfterPromise`); otherwise rejects with `rejectedSearchPromise`.

---

## 10. Follow-Up Continuation Fixes (`"ok tell"`)

- `ConversationContextResolver.resolve(...)` now marks a preceding assistant turn as unfinished (`previousSearchFailed = true`, `pendingSearchSubject = lastUserQuery`) if it contained either a search failure notice or an unfulfilled search promise (`SearchAnswerGuard.isSearchPromiseOnly`).
- Added `ConversationContextResolver.isPendingTaskContinuation(query, snapshot)` recognizing `"ok tell"`, `"okay tell"`, `"tell me"`, `"yes tell"`, `"go ahead"`, `"sollu"`, `"batao"` and routing them to SearchMob with `snapshot.pendingSearchSubject`. Once a task completes normally with real facts, `"ok"` does not re-trigger search.

---

## 11. Gemma Prompt Changes

- Added an explicit `TASK COMPLETION (NO PROMISES TO SEARCH)` instruction inside `SearchEvidenceBuilder.buildEvidencePrompt` (`lib/core/search/domain/search_evidence_builder.dart`) instructing Gemma that web search has already been completed and prohibiting `"I will look that up"` / `"I can check that for you"` / `"Give me a moment"`.

---

## 12. Exact Created and Modified Files

### Created
- `lib/core/search/data/source_page_reader.dart`
- `test/aria_search_answer_pipeline_repair_test.dart`
- `ARIA_SEARCH_ANSWER_PIPELINE_REPAIR_REPORT.md`

### Modified
- `lib/core/search/domain/search_answer_guard.dart`
- `lib/core/search/domain/conversation_context_resolver.dart`
- `lib/core/search/domain/search_intent_router.dart`
- `lib/core/search/domain/search_evidence_builder.dart`
- `lib/core/search/data/search_mob_client.dart`
- `lib/core/ai/mode_chat_state.dart`
- `test/aria_intelligent_search_grounding_test.dart`

---

## 13. Automated Test Results

| Check | Command | Result |
| :--- | :--- | :--- |
| **Dart Formatting** | `dart format --output=none --set-exit-if-changed lib test` | **PASS** (156 files, 0 changed) |
| **Dart Static Analysis** | `dart analyze lib test` | **PASS** (0 issues) |
| **New Failure A–E & Security Suite** | `flutter test --no-pub test/aria_search_answer_pipeline_repair_test.dart` | **PASS** (6 / 6 passed) |
| **Full Flutter Test Suite** | `flutter test --no-pub` | **PASS** (**603 / 603** passed, 0 failed, 0 skipped; +6 over previous 597) |
| **Android Kotlin Unit Tests** | `.\gradlew.bat :app:testDebugUnitTest` | **PASS** (**19 / 19** `UP-TO-DATE`) |

---

## 14. Real Gemma Validation Evidence

- **Not available in this environment:** No Android phone was connected via ADB (`adb devices -l` empty), and LiteRT-LM Gemma 4 E2B runs only on Android hardware. Real-model acceptance remains pending physical-device testing.

---

## 15. Flutter Debug APK Build Result

- **Command:** `flutter build apk --debug`
- **Build Status:** **PASS** (`BUILD SUCCESSFUL` in 24.3s)
- **Verified Path:** `A:\app\build\app\outputs\flutter-apk\app-debug.apk`
- **Build Timestamp:** `2026-11-20 10:56:17`
- **Exact APK Size:** `317,093,464` bytes (~302.40 MB)
- **Previous APK Size:** `317,077,923` bytes
- **Size Delta:** `+15,541` bytes (+15.2 KB)

---

## 16. Remaining Limitations

1. **Real Gemma 4 E2B Behavior:** Until tested on the physical Android device with live SearchMob results and real Gemma 4 E2B inference, real-model semantic grounding cannot be declared proven.
2. **Snippet / Excerpt Availability:** When SearchMob's snippets do not contain the requested fact and source pages block automated readers or lack the fact, ARIA will still return an honest unverified limitation rather than guessing.

---

## 17. Physical-Device Acceptance Checklist

Install `A:\app\build\app\outputs\flutter-apk\app-debug.apk` with `adb install -r` (preserving models and conversations) and verify with SearchMob running on port `8787`:

1. `"Tell me the full name of Tamil Nadu CM."` → Returns verified incumbent full name with valid citation; rejects unsupported third-party names.
2. `"Who was Tamil Nadu CM in 1995?"` → Searches with `1995` preserved and answers directly (no `"Give me just a moment..."` promise).
3. `"Aria, what are the latest important news headlines in India today?"` → Delivers actual headlines with `[1]`/`[2]` citations (no `"I can definitely look that up"` promise).
4. `"What is the latest news about ISRO this week?"` → Delivers actual ISRO developments with citations.
5. `"ok tell"` (after any pending/failed search) → Resumes the pending topic instead of asking `"What do you want me to tell you about?"`.
6. `"What is gravity?"` and `"I'm bored"` → Remain fast, offline responses with zero web search.
