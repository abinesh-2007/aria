# ARIA — P0 Real-Device SearchMob Fix Report

**Project:** `A:\app`  
**Application:** ARIA — Offline-First AI Companion  
**Date:** 2026-11-19  
**ADB Device Connected During Session:** None (`adb devices -l` returned empty list — physical phone was not attached to this workstation)

---

## A. Actual Root Cause

Investigation of ARIA's SearchMob pipeline against the official upstream `FlintWave/SearchMob` server (`SearchServer.kt`, `SearchResult.kt`, `app/build.gradle.kts`) revealed a **combination of five confirmed defects (Category L)** explaining the real-device failure and the screenshot behavior:

1. **Aggressive 5-Second Read Timeout / 8-Second Overall Deadline on Live Multi-Engine Search (`lib/core/search/data/search_mob_client.dart`):**
   - Upstream SearchMob (`org.searchmob`) performs live multi-engine fan-out across external search engines over mobile data before returning `/api/search` JSON. ARIA previously aborted `/api/search` after `5,000 ms` (`readTimeout`) / `8,000 ms` (`overallDeadline`), causing real mobile-network searches to time out prematurely.
2. **Conflation of Timeout, Connection Refused, and Protocol Errors (`lib/core/ai/mode_chat_state.dart` & `lib/shared/widgets/app_search_status_indicator.dart`):**
   - `mode_chat_state.dart` mapped `SearchMobStatus.unavailable`, `timeout`, and `invalidResponse` identically to a generic `"Live search is unavailable. Please check your SearchMob connection."` banner, discarding `searchMobResult.errorMessage` and providing no **Retry** or **Open SearchMob** recovery action.
3. **Wrong SearchMob Android Package ID & Missing Android 11+ `<queries>` Declaration (`settings_screen.dart` & `AndroidManifest.xml`):**
   - `settings_screen.dart` line 616 attempted to launch `'com.searchmob.app'`, whereas upstream `FlintWave/SearchMob/app/build.gradle.kts` defines `applicationId = "org.searchmob"`.
   - `AndroidManifest.xml` omitted `<package android:name="org.searchmob"/>` in `<queries>`, causing Android 11+ package visibility rules to block `isAppInstalled` / `getLaunchIntentForPackage` even when SearchMob was installed.
4. **Why the Screenshot Showed Both `"Live search is unavailable"` and `"Aria is typing..."`:**
   - When SearchMob failed, `mode_chat_state.dart` set `searchState = SearchExecutionState.searchUnavailable` and **then invoked Gemma 4 E2B** to generate a fallback apology (taking ~10–25 seconds on-device), displaying `"Aria is typing..."` + the Stop button simultaneously with the red banner. Additionally, stream callbacks lacked a per-turn `_generationId` epoch check to guarantee stale callbacks could never interfere with newer turns.
5. **Minor Protocol & Startup Races:**
   - `Uri(..., queryParameters: const {})` emitted `/healthz?` (trailing `?`) instead of `/healthz`.
   - `SearchSettingsNotifier._loadFromRepository()` lacked a `_hasLocalUpdate` / `_disposed` guard and could overwrite a user's port edit on startup.

> **Important Real-Device Caveat:** Because no physical Android phone was connected via ADB during this session, we could **not** directly inspect whether `org.searchmob` was running its foreground service on port `8787` on the user's phone at the time of the screenshot. On the device, SearchMob's foreground service must be started (and exempted from aggressive OEM battery killing) for `http://127.0.0.1:8787/healthz` to respond `ok`.

---

## B. Evidence

- **Upstream SearchMob Contract Verified Directly from `FlintWave/SearchMob` (`main`):**
  - `app/build.gradle.kts`: `applicationId = "org.searchmob"`, `versionName = "26.11.02"`.
  - `SearchServer.kt`: `LOOPBACK_HOST = "127.0.0.1"`, `DEFAULT_PORT = 8787`, `get("/healthz") { call.respondText("ok") }`, `get("/api/search")` returning JSON (note: `get("/search")` returns HTML).
  - `SearchResult.kt`: `SearchResponse(query, results, didYouMean, showingResultsFor)` and `SearchResult(title, url, snippet, engine, publishedMillis)`.
- **ARIA Code Evidence:**
  - `lib/features/settings/presentation/screens/settings_screen.dart:616` previously called `SafeUrlLauncher.launchApp('com.searchmob.app')`.
  - `android/app/src/main/AndroidManifest.xml` previously had no `<package android:name="org.searchmob"/>` inside `<queries>`.
  - `lib/core/search/data/search_mob_client.dart:40-43` previously enforced `readTimeout = 5000ms` and `overallDeadline = 8000ms` on `/api/search`.
  - `lib/core/ai/mode_chat_state.dart:1060-1068` previously discarded `searchMobResult.errorMessage`.
  - **ADB Check:** `C:\Users\abine\AppData\Local\Android\Sdk\platform-tools\adb.exe devices -l` returned `List of devices attached` (empty).
- **Why Previous Automated Tests Missed It:**
  - Unit tests mocked `SearchMobClient` or hit an instant (<5 ms) local `HttpServer`, never exercising a 6–12 s mobile metasearch latency, never testing `org.searchmob` package launch on Android 11+, and never verifying that `AppSearchStatusIndicator` surfaced distinct timeout vs connection-refused diagnostics.

---

## C. Source Modifications

1. `android/app/src/main/AndroidManifest.xml` — Added `<package android:name="org.searchmob"/>` inside `<queries>` (Android 11+ package visibility).
2. `lib/core/search/data/search_mob_client.dart`:
   - Added `SearchMobClient.officialPackageName = 'org.searchmob'`.
   - Added `searchReadTimeout = 12,000 ms` and `searchOverallDeadline = 15,000 ms` for `/api/search` (keeping `readTimeout = 5,000 ms` and `overallDeadline = 8,000 ms` for `/healthz`, plus optional test overrides).
   - Fixed `/healthz` URI construction (`queryParameters.isEmpty ? null : queryParameters`).
   - Added bounded single retry only for transient protocol/socket resets (never retrying `ECONNREFUSED`).
   - Added safe structured diagnostic logging (`req#id`, `127.0.0.1:port`, path, query length, timeouts, status) without logging raw queries or bodies.
   - Produced actionable error messages distinguishing connection refused (`127.0.0.1:<port>`) vs timeout.
3. `lib/core/search/presentation/search_settings_controller.dart` — Guarded `_loadFromRepository()` with `_disposed` and `_hasLocalUpdate` to prevent startup overwrite races.
4. `lib/core/ai/mode_chat_state.dart`:
   - Added `lastSearchError` and `lastFailedSearchQuery` to `ModeChatState`.
   - Added `_generationId` epoch counter guarding stream `onData`, `onError`, and `onDone` callbacks against stale-request clobbering.
   - Added `retryLastSearch()` to cleanly re-run a failed search without restarting ARIA.
5. `lib/shared/widgets/app_search_status_indicator.dart` — Added `detailMessage`, `onRetry`, and `onOpenSearchMob` compact actions when `searchUnavailable`.
6. `lib/features/settings/presentation/screens/settings_screen.dart` — Fixed `'com.searchmob.app'` → `'org.searchmob'`.
7. `lib/features/companion/presentation/screens/companion_screen.dart` & `lib/features/ai_chat/presentation/screens/ai_chat_screen.dart` — Wired `detailMessage`, `Retry`, `Open SearchMob`, and automatic non-blocking connectivity re-check on `AppLifecycleState.resumed` when returning from SearchMob.
8. `test/aria_searchmob_real_device_fix_test.dart` — Added 9 real-`HttpServer` loopback & state-recovery regression tests.

---

## D. Real SearchMob Connection Contract

- **Host:** Strictly `127.0.0.1` (phone-local loopback; never `10.0.2.2`).
- **Default Port:** `8787` (configurable 1024–65535, persisted in `search_settings.json`).
- **Health Endpoint:** `GET http://127.0.0.1:<port>/healthz` → expects HTTP 200 with body `ok`.
- **Search Endpoint:** `GET http://127.0.0.1:<port>/api/search?q=<URL-encoded>` → expects HTTP 200 JSON with `query`, `results[]` (`title`, `url`, `snippet`, `engine`, `publishedMillis`), `didYouMean`, `showingResultsFor`.

---

## E. Android Compatibility & Network Security

- **Merged Manifest Verified:** `build/app/intermediates/merged_manifest/debug/processDebugMainManifest/AndroidManifest.xml` includes:
  - `android.permission.INTERNET` and `android.permission.ACCESS_NETWORK_STATE`.
  - `android:networkSecurityConfig="@xml/network_security_config"` (NO global `usesCleartextTraffic`).
  - `<queries>` with `ACTION_PROCESS_TEXT`, `TTS_SERVICE`, and `<package android:name="org.searchmob"/>`.
- **Network Security Config (`android/app/src/main/res/xml/network_security_config.xml`):** Narrowest loopback-only cleartext allowance (`127.0.0.1` and `localhost` with `includeSubdomains="false"`); all external domains remain strictly HTTPS.

---

## F. Search State Lifecycle

- `searchingWeb` → `searchCompleted` / `noUsefulResults` / `searchUnavailable` / `searchCancelled` / `blockedByStrictPrivacy` / `searchDisabled`.
- Every turn increments `_generationId`; `cancelGeneration()`, `startNewChat()`, and `onError`/`onDone` guarantee `isGenerating` terminates cleanly and stale stream callbacks are ignored.
- On `searchUnavailable`, `lastSearchError` surfaces the exact loopback port and failure reason (`unreachable` vs `timed out`), and `Retry` calls `retryLastSearch()` without restarting ARIA.

---

## G. Search-to-Gemma Flow

1. `SearchIntentRouter` detects current-information intent (e.g. `"I want to know the full name of the tamilnadu CM"`).
2. `SearchMobClient.search()` queries `127.0.0.1:<port>/api/search` (blocked if `strictOnDeviceOnly == true`).
3. `SearchResult.parseList()` validates HTTPS public URLs, titles, snippets, and `publishedMillis`.
4. `SearchEvidenceBuilder` builds a bounded, prompt-injection-resistant evidence block.
5. `SearchAnswerGuard.validate()` validates citations before committing display text and before `MultilingualSpeechFormatter` prepares TTS `speechText`.

---

## H. Automated Verification Results

| Check | Command | Status | Execution Notes |
| :--- | :--- | :--- | :--- |
| **Dart Formatting** | `dart format --output=none --set-exit-if-changed lib test` | **PASS** | 152 files checked, 0 changed (fresh) |
| **Dart Static Analysis** | `dart analyze lib test` | **PASS** | 0 issues (fresh) |
| **New SearchMob Real-HTTP Tests** | `flutter test --no-pub test/aria_searchmob_real_device_fix_test.dart` | **PASS** | 9 / 9 passed against real `dart:io` loopback `HttpServer` (fresh) |
| **Full Flutter Test Suite** | `flutter test --no-pub` | **PASS** | **583 / 583** passed, 0 failed, 0 skipped (+9 over Phase 4 baseline of 574) (fresh) |
| **Android Manifest & Unit Tests** | `.\gradlew.bat :app:testDebugUnitTest` | **PASS** | `:app:processDebugMainManifest` / `:app:processDebugManifest` **freshly executed**; **19 / 19** Kotlin JVM unit tests `UP-TO-DATE` (no `.kt` files modified) |

---

## I. Actual Physical-Device Validation

- **Status:** **NOT YET EXECUTED** (no Android device was connected via ADB to this workstation).
- **Exact Device Diagnosis & Verification Steps (Once Connected via USB/ADB or Manually on Phone):**
  1. Verify SearchMob (`org.searchmob`) is installed and its foreground service is running on port `8787` (disable OEM battery optimization for SearchMob).
  2. On the phone browser (or via ADB `adb forward tcp:18787 tcp:8787` then `Invoke-WebRequest http://127.0.0.1:18787/healthz`), confirm `ok` is returned.
  3. Install updated `A:\app\build\app\outputs\flutter-apk\app-debug.apk` over existing ARIA (`adb install -r` to preserve app data, conversations, and models).
  4. In ARIA Settings → SearchMob → tap **Test Connection** (confirm green connected status on port `8787`).
  5. Ask `"I want to know the full name of the tamilnadu CM"` and confirm: SearchMob results arrive, source links appear, Gemma answers accurately from evidence, and TTS speaks cleanly without `[1]` citation brackets.
  6. Stop SearchMob → repeat query → confirm red banner shows `"SearchMob isn't running or is unreachable on 127.0.0.1:8787..."` with working **Open SearchMob** and **Retry** buttons, and `"Aria is typing..."` terminates cleanly.
  7. Tap **Open SearchMob**, start its service, return to ARIA, tap **Retry** → confirm live search succeeds without restarting ARIA.

---

## J. Flutter Debug APK Build Results

- **Command:** `flutter build apk --debug`
- **Build Status:** **PASS** (`BUILD SUCCESSFUL` in 50.2s)
- **Verified Output Path:** `A:\app\build\app\outputs\flutter-apk\app-debug.apk`
- **Build Timestamp:** `2026-11-19 23:27:27`
- **File Size:** `317,050,369` bytes (~302.36 MB)
- **Delta vs Previous Phase 4 APK (`317,044,323` bytes):** `+6,046` bytes (+5.9 KB)
- **Included Fixes:** Android `<queries><package android:name="org.searchmob"/></queries>` manifest entry, `SearchMobClient` 12s/15s mobile timeouts + clean `/healthz` + bounded retry + diagnostics, `SearchSettingsNotifier` race guard, `ModeChatNotifier` `_generationId` + `retryLastSearch()`, and `AppSearchStatusIndicator` Retry/Open SearchMob controls.

---

## K. Remaining Limitations

- Physical-device SearchMob connectivity, real mobile-network latency, real Gemma 4 E2B grounding quality, and OEM battery-restriction behavior on `org.searchmob` cannot be proven until tested on the physical Android phone.
- If the phone has SearchMob configured on a non-default port (not `8787`), the user must match that port in ARIA's SearchMob Settings.

---

## L. Final Verdict

**Code fixed; physical retest pending.**
