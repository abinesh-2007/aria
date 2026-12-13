# SearchMob implementation and verification report

Date: 19 November 2026. Scope: SearchMob only. No physical-device testing, personality development, or TTS changes.

## 1. Existing architecture

The shared `ModeChatNotifier` drives separate AI Chat and Companion provider states. `SearchIntentRouter` and the search-domain `ConversationContextResolver` classify fresh-information requests and resolve follow-ups. `SearchSettingsNotifier` supplies routing, loopback port, result count, and strict privacy preferences. `SearchMobClient` performs bounded Dart HTTP requests. `SearchResult` validates HTTPS citations and deduplicates URLs. `SearchEvidenceBuilder` creates turn-local evidence; `ContextBudgetManager` reserves its estimated tokens alongside system instructions, history, documents, and vision. Gemma synthesizes the answer. Message-owned `searchSources` feed the existing collapsible source UI; search progress uses `AppSearchStatusIndicator`.

The suggested `lib/core/ai/conversation_context_resolver.dart` does not exist; the relevant resolver is `lib/core/search/domain/conversation_context_resolver.dart`.

## 2. Upstream contract and problems found

Verified against [FlintWave/SearchMob](https://github.com/FlintWave/SearchMob), pinned commit `e9ee5a414f4781a0b95b153bb3347bed1d9ba5a2`:

- [SearchServer.kt](https://github.com/FlintWave/SearchMob/blob/e9ee5a414f4781a0b95b153bb3347bed1d9ba5a2/app/src/main/java/org/searchmob/server/SearchServer.kt): default IPv4 loopback is `127.0.0.1:8787`; the server can choose another free port if occupied. ARIA's configurable port is therefore necessary. `/healthz` returns plain text `ok`; `/api/search?q=...` returns JSON. `/search` is primarily HTML, not a guaranteed JSON compatibility route.
- [SearchResult.kt](https://github.com/FlintWave/SearchMob/blob/e9ee5a414f4781a0b95b153bb3347bed1d9ba5a2/app/src/main/java/org/searchmob/server/SearchResult.kt): envelope contains `query`, `results`, optional correction metadata; result fields include title, URL, snippet, engine, and nullable epoch-millisecond `publishedMillis`.
- SearchMob queries online engines. Local serving and local inference do not make web search internet-free.

ARIA previously sent a `ping` search to test connectivity, ignored `publishedMillis`, treated schema-invalid JSON as empty results, followed HTTP redirects, and could cache an HTML fallback endpoint before validating its payload. The overall Future timeout did not itself close stalled IO. Search cancellation did not own a request token; a late response could pass the `isGenerating` check after another turn started. Search indicators survived cancellation/conversation changes. Evidence instructions could consume nearly the entire 3,400-character allowance, and truncation could cut sources and exceed that allowance. Deduplication could renumber evidence independently of UI source IDs. Successful native sessions could retain old retrieved evidence. Disabled search could leave freshness questions without an explicit no-verification instruction.

## 3. Changes implemented

- Replaced the connectivity search with `/healthz`; a new healthy result means local service availability only, not verified online search.
- Added request-owned cancellation and forced socket closure on cancellation and overall deadline. Redirect following is disabled on primary and compatibility requests.
- Added envelope validation and strict UTF-8 decoding. Malformed-JSON errors do not echo response text. Fallback preference changes only after a valid list envelope.
- Parsed bounded `publishedMillis` as UTC publication metadata, separately from retrieval time.
- Shortened evidence instructions while retaining grounding, uncertainty, synthesis, verified-link, and citation rules. Removed the unsupported fixed recommendation count. Whole sources and the closing boundary must fit the budget; source fields cannot forge bracketed evidence markers through newlines.
- Preserved source IDs and attached only the sources actually included in evidence to each answer.
- Added per-turn cancellation checks, cleared stale source/status state on turn/conversation transitions, and reset native sessions after evidence-bearing turns as well as failures. Existing P0 native session mechanics remain in place; no Kotlin inference changes.
- Added explicit disabled-search disclosure for freshness requests and a generating-answer processing message after search.
- Added cancelled and disabled indicators. Ordinary generation cancellation does not claim a search was cancelled. Health-check generations prevent stale results after reset/disposal.

## 4. Exact modified and added application/test files

Production:

- `lib/core/search/data/search_mob_client.dart`
- `lib/core/search/domain/search_cancellation.dart` — added
- `lib/core/search/domain/search_mob_result.dart`
- `lib/core/search/domain/search_result.dart`
- `lib/core/search/domain/search_evidence_builder.dart`
- `lib/core/search/domain/search_state.dart`
- `lib/core/search/presentation/search_settings_controller.dart`
- `lib/core/ai/mode_chat_state.dart`
- `lib/shared/widgets/app_search_status_indicator.dart`

Tests:

- `test/searchmob_contract_test.dart` — added
- `test/aria_d2_searchmob_foundation_test.dart`
- `test/aria_d3_search_integration_test.dart`
- `test/aria_p0_native_session_and_search_loop_test.dart`
- `test/aria_conversation_intelligence_and_ui_test.dart`

This report is `SEARCHMOB_COMPLETION_REPORT.md`. Supporting upstream snapshots, edit scripts, temporary test files, and verification logs are under `.searchmob-audit/`; generated Android artifacts are under `build/`. No Git metadata was present in the workspace, so no commit or Git diff was created.

## 5. Intent, evidence, and answer behavior

Existing deterministic multilingual routing was retained. Existing tests cover news, officeholders, weather, sports, prices, recent technology, timeless knowledge, casual conversation, manual routing, and contextual follow-ups. Manual-only routing does not automatically search. The execution gate honors disabled search and strict privacy even for forced search. Freshness classification in the turn pipeline remains available when disabled so the model receives a no-verification instruction instead of silently treating old knowledge as current.

Sources retain titles, links, engine information, publication date, and retrieval time in the domain model. Evidence distinguishes publication time from freshness and does not assign today's date to undated sources. URL validation and deduplication remain enforced. The existing source panel remains separate from answer text and the existing speech pipeline; TTS code was not modified.

## 6. Error recovery and privacy

Empty results, invalid responses, timeout, unavailable service, disabled search, and strict privacy lead to explicit bounded turn-local guidance. Cancelled turns return before submitting old evidence to inference. Failure directives are not persisted as user message text. Resetting native sessions after searched turns prevents retrieved directives from persisting in a warm session. Mode-specific providers and message-owned citations remain separate.

Strict-privacy tests use fake clients to assert zero search/health invocations. HTTP tests bind local test servers, not production internet sources. Redirect tests assert a redirect does not generate a second request. The client retains 2.5-second connection, 5-second header, 8-second overall deadlines and a 256-KB response cap.

## 7. Automated tests added or updated

New contract tests cover health-without-search, four malformed response shapes, redirect refusal, cancellation during a stalled request, pre-cancelled zero-request behavior, stalled-body deadline, epoch publication metadata, complete bounded evidence, and forged source delimiters. A new P0 regression completes an old search after cancellation and a new conversation turn, then checks that stale evidence never reaches inference or source state.

Updated existing expectations distinguish health from an online search, retain citation IDs after deduplication, and require evidence-supported recommendation counts. Existing P0, two-mode, privacy, search UI, and failure-recovery regressions were retained.

## 8. Verification

Installed tools: Flutter 3.38.9 / Dart 3.10.8 (the SDK directory name contains an older version).

- Formatting: `dart format --output=none --set-exit-if-changed` over changed Dart files and the search directory passed: 19 files checked, zero changes.
- Static analysis: `flutter analyze --no-pub` passed with no issues; `.searchmob-audit/analyze-verified.log`.
- Full Flutter suite: `flutter test --no-pub --reporter expanded` passed, 512 tests; `.searchmob-audit/full-tests-verified.log`.
- Separate SearchMob/P0 suite: passed, 107 tests across five files comprising D2, D3, complete integration, P0, and the new contract tests; `.searchmob-audit/search-tests-verified.log`.
- Android: `gradlew.bat :app:testDebugUnitTest :app:assembleDebug --no-daemon`. Build passed. The unit-test task was UP-TO-DATE; cached XML reports 19 tests, zero failures/errors/skips. This is not a fresh native test execution. Final build log: `.searchmob-audit/android-verified.log`.
- Debug APK: `build/app/outputs/flutter-apk/app-debug.apk`.

Initial Flutter execution encountered C: temporary-storage exhaustion. Successful verification uses `TEMP` and `TMP` under `A:\app\.searchmob-audit\tmp`. Gradle reports deprecated features for future Gradle 9 compatibility; the current configured build succeeds.

Tests with names mentioning physical-device scenarios are still simulated tests. No device, emulator, live Gemma model, or production SearchMob search was exercised.

## 9. Remaining limitations

- Grounding instructions and sanitization reduce risk; they do not prove that Gemma obeys evidence or never hallucinates, copies snippets, or follows malicious retrieved instructions. Actual model-answer quality remains unverified.
- No speculative semantic relevance filter was introduced. ARIA validates/deduplicates sources and delegates relevance ranking to upstream SearchMob plus evidence-constrained synthesis. An unrelated but syntactically valid source can still enter evidence. Multilingual entity-aware relevance needs measured fixtures/model evaluation before a safe implementation can be claimed.
- Upstream correction metadata (`didYouMean`, `showingResultsFor`) is not surfaced in ARIA. Corrected-query results may need explicit user-visible qualification. Upstream empty arrays also do not distinguish no matches from every online engine failing.
- Token accounting remains the existing characters/4 estimate, not Gemma tokenizer-exact accounting, particularly for multilingual text. Extreme overall input combinations remain subject to the existing context-budget system.
- Legacy JSON `/search` fallback is retained for compatibility; upstream's HTML response is rejected. A wrong port needs user configuration; ARIA does not scan other ports or silently contact non-loopback hosts.
- A health success proves the local server is listening, not internet availability or reliable current facts.
- No new native-resource instrumentation was introduced. Automated regressions and the debug build cannot establish device memory behavior or repeated native-inference performance.

## 10. Readiness assessment

The implemented transport, evidence-budget, cancellation, metadata, and state-recovery fixes are ready for code review with automated regression coverage. SearchMob is not yet proven complete against the full answer-quality acceptance criteria: semantic relevance, corrected-query presentation, real Gemma grounding, and device behavior remain explicit limitations. Review this phase before starting Companion personality or TTS development. Neither later phase was started.

