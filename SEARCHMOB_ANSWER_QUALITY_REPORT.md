# ARIA SearchMob answer-quality verification

19 November 2026 — SearchMob scope only. No physical device or emulator was used. Companion personality, TTS engines, voices, and Kotlin inference code were not changed.

## 1. Problems discovered

- Routing used history that already contained the current user message. The new end-to-end fixture showed that “Search for that again” was sent literally to SearchMob instead of resolving the previous Chennai weather question.
- SearchMob correction metadata was discarded. Results for a changed entity or location could therefore be treated as evidence for the original question.
- Search results were validated and deduplicated but obvious lexical distractors were not screened.
- Search failure guidance depended entirely on the model obeying the prompt. A simulated model could still publish invented live facts after an empty or failed search.
- Search answers streamed before citation validation. Nonexistent source numbers and invented URLs could reach the UI.
- Grounding rules were included in the evidence prompt but lacked a dedicated trusted system instruction for searched turns. Retrieved model role delimiters were not removed.
- Search citations and URLs could remain in the existing speech-text projection. A source-only answer also needs a nonempty spoken alternative so the message does not fall back to speaking the raw URL.
- Existing desktop Gemma execution is a simulation, not a real-model harness.

## 2. Exact application and test files changed in this task

Production:

- `lib/core/search/data/search_mob_client.dart`: parse bounded original/corrected query metadata, including empty-result envelopes.
- `lib/core/search/domain/search_mob_result.dart`: preserve `query`, `didYouMean`, and `showingResultsFor`; detect changed result queries.
- `lib/core/search/domain/search_evidence_builder.dart`: relevance screening, explicit current/publication date distinction, contradictory/old-source guidance, role-delimiter removal, exact URI rendering.
- `lib/core/search/domain/search_relevance.dart` — new: conservative lexical distractor screening.
- `lib/core/search/domain/search_answer_guard.dart` — new: structural citation/URL validation, deterministic failure overrides, search-specific speech projection.
- `lib/core/ai/mode_chat_state.dart`: prior-turn routing, correction handling, trusted grounding instruction, buffered search output, final validation, metadata attachment, speech projection.
- `lib/shared/models/chat_message.dart`: persist message-owned correction/suggestion notices.
- `lib/shared/widgets/app_chat_bubble.dart`: display correction notices separately from answer text and source cards.

Tests:

- `test/searchmob_answer_quality_test.dart` — new: 20 deterministic tests.
- `test/aria_p0_native_session_and_search_loop_test.dart`: update one expected historical failure sentence to the newly enforced fallback; retain recovery and session assertions.

This report: `SEARCHMOB_ANSWER_QUALITY_REPORT.md`. Logs and temporary edit scripts are under `.searchmob-audit/`; generated APK/build output remains under `build/`. No Git metadata exists in this workspace, so no commit was created.

## 3. Improvements implemented

**Original intent and corrections.** The actual user question is unchanged in chat history and the model's user turn. `didYouMean` is treated only as a suggestion. If SearchMob actually used a different query (`showingResultsFor`, or an unexpected echoed query), its results are withheld from inference and the user is asked to send the intended wording again. The UI shows both queries separately. Only casing and whitespace differences are accepted automatically. This intentionally avoids assuming that edit distance preserves meaning: Iran/Iraq is a one-letter change. Typo corrections also require restatement rather than silently changing intent. Notices survive serialization and are not appended to spoken answer text.

**Relevance and competing evidence.** When an ASCII query has at least two meaningful terms and a source matches at least two, zero-overlap distractors are removed. Source indices are preserved, including gaps after filtering. Weak-overlap and non-ASCII queries are left intact to avoid treating an English word matcher as a multilingual semantic model. Contradictory and old evidence remains available with source dates and explicit uncertainty guidance; publication time is not represented as today's date.

**Answer boundary.** Search output is buffered until inference completion. Failure, privacy restriction, disabled search, empty evidence, and unconfirmed corrections use a deterministic uncertainty response even if the simulated model supplies an invented current fact. A successful-search answer is rejected if it has missing citations/verified links, unknown numeric citations, unsupported numeric citation ranges, or an HTTP(S) URL outside the normalized retrieved source URLs. This is a structural check, not a factual entailment checker. Raw rejected text is not published during streaming.

**Trusted instructions.** Search turns add grounding instructions to the system prompt. Evidence fields are treated as data, model role tags are stripped from source text fields, and source dates/conflicts are explicitly described. These measures do not prove immunity to prompt injection.

**Conversation and speech preparation.** Ordinary conversation retains existing streaming and KV-cache reuse. Searched turns retain the P0 evidence/session isolation and use their augmented system prompt. Existing source cards keep display citations/links; the search speech projection removes numeric citations and URLs, preserves natural date wording, and supplies a spoken fallback for a source-only answer. This changes search output preparation only, not the TTS engine or companion personality.

## 4. Relevant cases and results

The new integration tests bind a loopback HTTP server and exercise the actual intent router, SearchMob HTTP parsing, evidence builder, mode notifier, message persistence, and final speech/display handling. Only the inference runtime is scripted. Fixtures are synthetic, including Exampleland politicians and a fictional Android version; they are not claims about current real-world facts.

New cases cover:

- Current political officeholder, latest news, weather, sports results, and recent Android developments: correct query dispatch; evidence reaches the inference prompt; the original user question and trusted system grounding instruction are preserved.
- Competing stock/weather results: zero-overlap distractor removed, weather source still cited as `[2]` and linked to source 2.
- Conflicting old/new political reports: both source dates retained, no instruction to guess a winner, scripted uncertainty passes through.
- Follow-up search: the second HTTP request includes the previous Chennai topic.
- Typo-like and location-changing corrections: original text retained; corrected facts excluded from inference/final answer; UI notice persisted.
- Suggestion-only correction: original query/evidence retained.
- Failed and empty search: deliberately invented “99 degrees” model output replaced with uncertainty.
- Streaming invalid source `[999]`: absent from both interim display and final response.
- Embedded model role tags: removed from source framing while the trusted grounding instruction reaches the system prompt.
- Citation/URL validation, huge numeric citations, numeric ranges, source-only speech fallback, natural dates, UI correction notice, and the boundary between structural validity and semantic truth.

Fresh verification:

- Search/P0 suite: **127 passed**. Command: `flutter test --no-pub test/searchmob_answer_quality_test.dart test/searchmob_contract_test.dart test/aria_d2_searchmob_foundation_test.dart test/aria_d3_search_integration_test.dart test/aria_searchmob_complete_integration_test.dart test/aria_p0_native_session_and_search_loop_test.dart --reporter expanded`. Log: `.searchmob-audit/quality-search-final.log`.
- Full Flutter suite: **532 passed**, freshly executed. Command: `flutter test --no-pub --reporter expanded`. Log: `.searchmob-audit/quality-full-tests.log`.
- Formatting: **19 files checked, zero changes** using `dart format --output=none --set-exit-if-changed`. Log: `.searchmob-audit/quality-format.log`.
- Static analysis: **no issues** using `flutter analyze --no-pub`. Log: `.searchmob-audit/quality-analysis-final.log`.
- Android: **19 unit tests freshly executed**, zero failures/errors/skips. Command: `gradlew.bat :app:testDebugUnitTest --rerun :app:assembleDebug --no-daemon`. The log shows `:app:testDebugUnitTest` without UP-TO-DATE, and XML results were regenerated. Other unaffected Gradle tasks legitimately used caches. Log: `.searchmob-audit/quality-android.log`; XML: `build/app/test-results/testDebugUnitTest/`.
- Android debug build: **passed**. Artifact: `build/app/outputs/flutter-apk/app-debug.apk`.

Temporary files were placed on A: because C: had previously exhausted temporary storage. Gradle's existing deprecation warnings do not fail the configured build.

## 5. Remaining limitations

- **Real Gemma grounding is unverified.** `GemmaEngine` invokes Android platform channels. Its non-Android streaming branch explicitly simulates output (`gemma_engine.dart`, around line 345). No repository real-model harness/model artifact was found, and no `ollama`, `llama-cli`, or `litert-lm` command was available on PATH. No runtime or model was installed for this task.
- A valid citation does not prove its claim. A model could attach `[1]` to a temperature absent from source 1 and pass the structural guard. One test explicitly records this limitation rather than mistaking a scripted answer for model correctness.
- The relevance screen is lexical and deliberately conservative. It cannot resolve aliases, synonyms, all topic changes, source credibility, or arbitrary multilingual semantic relevance. It can also discard a semantically relevant zero-overlap result when other results overlap strongly.
- Real-model handling of conflicting/old sources and hostile prose remains unproven. Removing role delimiters and adding system instructions does not establish that natural-language prompt injection cannot influence Gemma.
- Source publication dates do not establish that an asserted state remains current. Undated or stale sources require uncertainty; enforcement of those semantic judgments still depends on model behavior.
- Search output now waits for completion before display. Structural rejection may replace a useful uncited answer with a conservative fallback. Deterministic fallback messages are currently English; richer localization is not part of this change.
- Query corrections that change wording require a new explicit user query. There is no new “accept correction” button or automatic semantic-equivalence classifier.
- Numeric citations and HTTP(S) URLs are the supported output conventions. Structural checks are not a general parser for every possible citation style or model-generated metadata format.
- No physical-device latency, native-memory stress, natural speech listening, or real online SearchMob search was tested.

## 6. Evidence for grounded-answer correctness

The tests establish that the right fixture evidence reaches the right inference turn, changed-query evidence is withheld, source IDs/links remain aligned, deterministic failure responses cannot be replaced by fabricated simulated live facts, invalid source references are blocked before publication, and display metadata is separated from speech text.

They do **not** establish that Gemma itself generates true, relevant, appropriately uncertain answers. The positive fixture answers are authored test outputs. The explicit negative boundary test accepts a factually unsupported claim with a structurally valid citation, demonstrating why a real-model evaluation remains necessary. There is no reported model-grounding accuracy percentage because no real model ran.

## 7. SearchMob acceptance status

**Deterministic integration and structural safety: PASS.** Relevant fixtures, P0 regressions, privacy/cancellation/isolation coverage, full Flutter suite, fresh Android tests, formatting, analysis, and build pass.

**Semantic and real-model grounded-answer acceptance: UNVERIFIED, not a full pass.** Current facts, conflict resolution, semantic relevance, and resistance to hostile prose cannot be signed off from the scripted inference tests.

## 8. Readiness for Companion AI improvements

The codebase is ready for review and subsequent Companion development at the integration level. It is not ready for unconditional grounded-answer sign-off. If complete SearchMob factual acceptance is the gate for beginning Companion work, that gate remains open until a real Gemma evaluation is available and authorized. No Companion personality or TTS development was begun.

