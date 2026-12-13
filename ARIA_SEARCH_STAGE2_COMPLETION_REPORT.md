# ARIA — Search Repair Stage 2 Completion Report
**Real Webpage Reading, Fact Extraction & Grounded Gemma Answers**

*Project:* `A:\app`  
*Application:* ARIA Flutter AI Companion  
*Stage:* Stage 2 of 2 (Webpage Reading, Fact Extraction, Grounding & Validation)  
*Status:* COMPLETED & VERIFIED AT CODE LEVEL  
*Date:* November 20, 2026  

---

## 1. Executive Summary

Stage 2 completes ARIA's production search-evidence pipeline. Previously, ARIA suffered from an architectural disconnect: `SourcePageReader` existed in the repository but was never wired into `ModeChatState`, forcing the on-device Gemma 4 E2B engine to guess from short snippets (often <100 characters) or generic search engine leads. Furthermore, Gemma 2B was forced to perform complex mental arithmetic across unstructured snippet text (such as calculating whether 1995 fell within a historical tenure interval of 1991–1996), leading to search promises or generic evidence verification failures.

With Stage 2, the pipeline is fully connected and fortified:
1. **SourcePageReader Production Integration**: Now wired directly into `ModeChatState._processUserMessage()`. When SearchMob snippets are thin (<120 chars) or lack requested facts, ARIA concurrently fetches up to 2 promising pages with strict SSRF protections, bounded timeouts, and cancellation support.
2. **Deterministic HTML Extraction**: Preserves HTML table rows (`Cell 1 | Cell 2 | Cell 3`) and factual paragraphs while stripping scripts, styles, navigation, headers, footers, and cookie banners.
3. **Structured Fact Extraction (`StructuredFactExtractor`)**: Deterministically pre-computes entity-attribute relationships, historical tenure date intervals ($StartYear \le TargetYear \le EndYear$), current officeholders (distinguishing incumbents from election candidates and former officials), weather observations (°C/°F, conditions), and deduplicated news developments.
4. **Structured Evidence Injection**: Injects pre-computed structured facts into `SearchEvidenceBuilder` so Gemma 2B receives explicit, verified assertions with exact source provenance `[1]`, eliminating model guesswork while respecting the 850-token evidence budget.
5. **Grounded Synthesis & Answer Guard**: Enhanced `SearchAnswerGuard` validates historical tenures, incumbents, and weather numbers. If Gemma mistakenly outputs a conversational search promise, `SearchAnswerGuard` replaces it with the verified, citation-backed direct answer.

> [!IMPORTANT]
> **Verification Boundary Notice:**
> - **Code-Level Verification:** 100% verified via automated regression tests, static analysis (`dart analyze`), code formatting (`dart format`), and Gradle Android unit tests.
> - **Hardware / LiteRT-LM Verification:** Local Gemma 4 E2B inference on physical mobile hardware was not directly connected via ADB during this build. Full physical-device validation will occur when the user installs the newly built debug APK on their Android phone.

---

## 2. Verification Metrics

| Check | Target / Command | Result | Details |
|---|---|---|---|
| **Dart Formatting** | `dart format --output=none --set-exit-if-changed lib test` | **PASSED** | 160 files checked, 0 changed |
| **Static Analysis** | `dart analyze lib test` | **PASSED** | 0 issues found |
| **Stage 2 Regression Suite** | `flutter test test/aria_search_stage2_regression_test.dart` | **PASSED** | 19 / 19 passed |
| **Stage 1 Regression Suite** | `flutter test test/aria_search_stage1_regression_test.dart` | **PASSED** | 16 / 16 passed |
| **Full Flutter Test Suite** | `flutter test --no-pub` | **PASSED** | **638 / 638 passed** (0 failures, 0 regressions) |
| **Android Kotlin Unit Tests** | `.\gradlew.bat :app:testDebugUnitTest` | **PASSED** | 19 / 19 passed (BUILD SUCCESSFUL in 45s) |
| **Flutter Debug APK Build** | `flutter build apk --debug` | **PASSED** | BUILD SUCCESSFUL in 47.9s |
| **APK Location** | `A:\app\build\app\outputs\flutter-apk\app-debug.apk` | **VERIFIED** | Size: **317,143,878 bytes** (~302.45 MB) |
| **APK Size Delta** | vs Stage 1 APK (317,104,026 bytes) | **+39,852 bytes** | Clean Dart bytecode delta (+38.9 KB) |

---

## 3. Original Root-Cause Findings & Architectural Repairs

### Issue 1: `SourcePageReader` Unconnected in Production
- **Root Cause:** `SourcePageReader` existed in `lib/core/search/data/source_page_reader.dart` but was never instantiated, provided via Riverpod, or invoked in `ModeChatState`.
- **Repair:** 
  - Defined `sourcePageReaderProvider` in `search_settings_controller.dart`.
  - Wired `enrichResultsWithPageContent` into `ModeChatState._processUserMessage()`.
  - When snippets are thin or lack required factual attributes, ARIA selectively fetches up to 2 candidate pages concurrently.
  - Implemented fast-path bypass: if snippets already contain directly supported facts, zero external page fetches are performed, maintaining minimal latency.

### Issue 2: Flattening and Tag-Stripping Destroyed HTML Tables
- **Root Cause:** `SourcePageReader.extractRelevantVisibleText` previously ran `rawHtml.replaceAll(RegExp(r'<[^>]+>'), ' ')` followed by sentence splitting on `[.!?]`. This flattened `<tr>` and `<td>` without delimiters, merging numbers and names into a single unpunctuated string that was discarded or truncated.
- **Repair:**
  - Delimits table cells with ` | ` (`</t[dh]>` $\rightarrow$ ` | `) and table rows with newlines (`</tr>` $\rightarrow$ `\n`).
  - Preserves paragraphs and block endings (`</p>|</div>|</li>|<br>` $\rightarrow$ `\n`).
  - Strips `<script>`, `<style>`, `<noscript>`, `<nav>`, `<header>`, `<footer>`, `<aside>`, `<form>`, `<svg>`, `<iframe>`, comments, and cookie notices.
  - Decodes HTML entities (`&nbsp;`, `&amp;`, `&quot;`, `&#39;`, `&lt;`, `&gt;`, `&ndash;`, `&mdash;`).
  - Bounded to 900 characters, prioritizing lines containing query terms, dates, and structured table bars.

### Issue 3: Mental Arithmetic Failures on Historical Date Ranges (e.g. 1995 CM)
- **Root Cause:** When asked "Who was the Chief Minister of Tamil Nadu in 1995?", search snippets contain date ranges like "1991 to 1996". Small 2B edge models struggle with interval arithmetic ($1991 \le 1995 \le 1996$) across unstructured text, frequently failing verification or returning conversational apologies.
- **Repair:**
  - Implemented deterministic interval extraction in `StructuredFactExtractor`:
    - Parses tenure boundaries ($StartYear \le TargetYear \le EndYear$).
    - Extracts the officeholder name from the same table row or prose clause.
    - Handles multiple officeholders in transition years (e.g. 1996 transfer between J. Jayalalithaa and M. Karunanidhi).
    - Injects `[VERIFIED EXTRACTED FACTS]` into Gemma's prompt.
    - In `SearchAnswerGuard`: validates historical claims and synthesizes a direct, citation-backed answer (`In 1995, J. Jayalalithaa was the Chief Minister of Tamil Nadu (tenure: 24 June 1991 – 12 May 1996) [1].`) if Gemma generates a search promise.

### Issue 4: Political Candidate vs Incumbent Confusion
- **Root Cause:** Search results mentioning election candidates (e.g. Actor Vijay launching TVK for the 2026 assembly election) or former leaders were misclassified or confused with current officeholders.
- **Repair:**
  - `StructuredFactExtractor._extractCurrentOfficeholder` strictly separates:
    - **Incumbent Signals:** `is the current`, `serving as`, `assumed office on`, `took office in`, `since 2021`, official `.gov.in` domain.
    - **Candidate Signals (Disqualified):** `candidate for`, `aspirant`, `aiming to become`, `assembly election`, `campaign`, `actor-turned-politician`, `party chief`.
    - **Former Signals (Disqualified):** `former`, `ex-`, `past`, `late`, `died in`, `passed away in`, `predecessor`.
  - **Contradiction Detection:** Detects if multiple sources claim conflicting incumbent names, flagging the finding as `FactSufficiency.conflicting` and instructing Gemma to disclose uncertainty rather than guessing.

### Issue 5: Weather Evidence Verification & Portal Rejection
- **Root Cause:** Queries like "What's the weather in Chennai?" were retrieving generic weather portal homepages (`accuweather.com`) lacking local numbers, leading to unhelpful responses.
- **Repair:**
  - Rejects generic landing pages lacking localized meteorological data.
  - Extracts numerical temperature, unit (°C or °F, never converting wrongly), and sky condition (e.g. `31°C, Partly Cloudy`).
  - If no numerical data is found, reports an honest factual limitation rather than guessing.

### Issue 6: News Development Deduplication
- **Root Cause:** News queries produced repetitive bullet points across different syndication outlets.
- **Repair:**
  - Computes Jaccard entity/noun token similarity across sentences.
  - Deduplicates identical news developments, presenting distinct, citation-backed event updates.

---

## 4. Network Security & SSRF Audit Verification

All network operations in `SourcePageReader` conform to strict zero-trust security controls:

1. **Scheme Restriction:** Strict HTTPS-only enforcement via `SearchResult.isValidSourceUrl`. Non-HTTPS schemes (`http`, `ftp`, `file`, `javascript`, `data`, `intent`) are rejected before connection.
2. **DNS IP Resolution & Rebinding Protection:** Pre-connect and post-redirect DNS resolution blocks:
   - Loopback (`127.0.0.0/8`, `::1`)
   - RFC 1918 Private networks (`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`)
   - Link-local and cloud metadata (`169.254.0.0/16`, `fe80::/10`)
   - Carrier-Grade NAT (`100.64.0.0/10`)
   - Multicast (`224.0.0.0/4`, `ff00::/8`)
   - Reserved, documentation, and benchmark address spaces (`192.0.2.0/24`, `198.51.100.0/24`, `203.0.113.0/24`, `198.18.0.0/15`, `240.0.0.0/4`)
   - Local hostnames (`localhost`, `.local`, `.internal`, `.lan`, `.home`, `.corp`).
3. **Redirect Enforcement:** Max 2 redirects; every redirect target is parsed, validated against `SearchResult.isValidSourceUrl`, and has its resolved IP re-verified.
4. **MIME Type Validation:** Only `text/html`, `application/xhtml+xml`, and `text/plain` are processed. Executables, scripts, PDFs, and images are immediately drained and rejected.
5. **Bounded Resource Consumption:** 
   - Connect timeout: 2,000 ms.
   - Read timeout: 3,000 ms.
   - Max stream bytes: 96 KB (stream is aborted immediately if size exceeds limit).
   - Resource cleanup: `HttpClient.close(force: true)` in `finally` blocks.
6. **Strict On-Device Mode Adherence:** If `searchSettings.strictOnDeviceOnly` is active or web search is disabled, `enrichResultsWithPageContent` returns results immediately without performing any external socket or HTTP requests.

---

## 5. Files Created and Modified

| File | Change Type | Purpose |
|---|---|---|
| `lib/core/search/domain/structured_fact.dart` | **NEW** | Domain models: `ExtractedFact`, `StructuredFactReport`, `FactSufficiency`, `FactCategory` |
| `lib/core/search/domain/structured_fact_extractor.dart` | **NEW** | Deterministic fact extractor for historical tenures, incumbents, weather, and news |
| `test/aria_search_stage2_regression_test.dart` | **NEW** | 19 automated regression tests covering security, extraction, math, and guards |
| `lib/core/search/data/source_page_reader.dart` | **MODIFIED** | Added table-aware HTML parser, selective `enrichResultsWithPageContent`, concurrency, and SSRF hardening |
| `lib/core/search/domain/search_evidence_builder.dart` | **MODIFIED** | Added `--- VERIFIED EXTRACTED FACTS ---` section, table newline preservation in snippets, and 850-token budget bounding |
| `lib/core/search/domain/search_answer_guard.dart` | **MODIFIED** | Grounded synthesis with structured facts, historical interval verification, and leading clause regex support |
| `lib/core/search/presentation/search_settings_controller.dart` | **MODIFIED** | Added Riverpod `sourcePageReaderProvider` for dependency injection |
| `lib/core/ai/mode_chat_state.dart` | **MODIFIED** | Connected `SourcePageReader` and `StructuredFactExtractor` to live SearchMob retrieval pipeline |

---

## 6. End-to-End Search Pipeline Architecture

```mermaid
flowchart TD
    UserQuery["User Input Message"] --> Router["SearchIntentRouter"]
    Router --> Plan["SearchQueryPlanner (Primary + Bounded Recovery)"]
    Plan --> SearchMob["SearchMob Local Service (Port 8787)"]
    SearchMob --> Results["Raw Search Results"]
    Results --> Relevance["SearchRelevance Ranker"]
    Relevance --> SnippetExtract["StructuredFactExtractor (1st Pass: Snippets)"]
    
    SnippetExtract --> SufficiencyCheck{"Directly Supported Fact Found?"}
    SufficiencyCheck -- Yes --> EvidenceBuilder["SearchEvidenceBuilder (Facts + Sources)"]
    SufficiencyCheck -- No --> PrivacyCheck{"Strict On-Device Only?"}
    
    PrivacyCheck -- Yes --> EvidenceBuilder
    PrivacyCheck -- No --> FetchPages["SourcePageReader: Concurrent Fetch (Max 2 Pages)"]
    FetchPages --> ParseHTML["Table-Preserving HTML Extraction"]
    ParseHTML --> PageExtract["StructuredFactExtractor (2nd Pass: Page Content)"]
    PageExtract --> RecoveryCheck{"Still Weak & Recovery Queries Available?"}
    
    RecoveryCheck -- Yes --> SearchMobRecovery["SearchMob Bounded Recovery Query"]
    SearchMobRecovery --> Relevance
    RecoveryCheck -- No --> EvidenceBuilder
    
    EvidenceBuilder --> ContextBudget["ContextBudgetManager (4,096 Token Guard)"]
    ContextBudget --> GemmaEngine["Local Gemma 4 E2B Engine (LiteRT-LM)"]
    GemmaEngine --> AnswerGuard["SearchAnswerGuard Validation"]
    
    AnswerGuard --> Decision{"Gemma Verdict"}
    Decision -- Valid Citations --> Display["Chat Display & TTS Speech Output"]
    Decision -- Search Promise --> Synthesize["Replace with Grounded Structured Fact"]
    Synthesize --> Display
    Decision -- Unsupported Claim --> Disclose["Disclose Uncertainty Limitation"]
    Disclose --> Display
```

---

## 7. Status Classification & Physical Device Acceptance Checklist

In accordance with strict audit rules, project readiness is categorized as follows:

| System / Component | Code Implemented | Automated Test Verified | Physical Device Verified |
|---|:---:|:---:|:---:|
| **Language Style Detection (No Tanglish false-positives)** | YES | YES (16/16) | Pending APK Test |
| **Weather Missing-City Clarification Flow** | YES | YES (16/16) | Pending APK Test |
| **Unbounded Search Promise Rejection** | YES | YES (16/16) | Pending APK Test |
| **Pending-Task Continuation ("ok tell")** | YES | YES (16/16) | Pending APK Test |
| **SourcePageReader SSRF & Network Security** | YES | YES (19/19) | Pending APK Test |
| **HTML Table Row & Paragraph Extraction** | YES | YES (19/19) | Pending APK Test |
| **Historical Tenure Math ($Start \le Target \le End$)** | YES | YES (19/19) | Pending APK Test |
| **Incumbent vs Candidate/Former Validation** | YES | YES (19/19) | Pending APK Test |
| **Weather Numerical Observation Extraction** | YES | YES (19/19) | Pending APK Test |
| **News Discrete Development Deduplication** | YES | YES (19/19) | Pending APK Test |
| **SearchEvidenceBuilder Structured Facts Prompt** | YES | YES (19/19) | Pending APK Test |
| **SearchAnswerGuard Grounded Fact Replacement** | YES | YES (19/19) | Pending APK Test |
| **Complete Flutter Android Debug APK** | YES | YES (638/638) | Ready for Installation |

---

## 8. Physical Device Validation Instructions

Install the updated debug APK from:
`A:\app\build\app\outputs\flutter-apk\app-debug.apk`

Run these 5 real-device test questions:

1. **Historical Tenure Math:**
   - **Question:** *"Who was the Chief Minister of Tamil Nadu in 1995?"*
   - **Expected:** Identifies **J. Jayalalithaa** (tenure: 1991–1996) with citation `[1]`. No search promises. No Tanglish.
2. **Current Incumbent vs Candidate:**
   - **Question:** *"cm of Tamil Nadu"*
   - **Expected:** Identifies **M. K. Stalin** as current incumbent with citation `[1]`. Rejects election candidates (e.g. Actor Vijay).
3. **Weather Location Clarification:**
   - **Question:** *"Can tell me the current weather"*
   - **Expected:** ARIA proactively asks for the city without dispatching a doomed search.
   - **Follow-up:** *"Chennai"*
   - **Expected:** Resumes search and returns current observation with temperature in °C and conditions.
4. **News Updates:**
   - **Question:** *"What are the latest ISRO updates this week?"*
   - **Expected:** Returns actual discrete mission developments with dates. No promises to check.
5. **Search Promise Guard Recovery:**
   - If Gemma produces a conversational preamble or promise, verify that ARIA automatically displays the grounded, citation-backed factual answer.

---

## 9. Readiness Verdict

**VERDICT: STAGE 2 CODE IMPLEMENTATION & AUTOMATED VERIFICATION COMPLETE.**

The codebase passes all quality gates:
- 0 formatting issues across 160 files.
- 0 static analysis issues.
- 638 passing Flutter unit, widget, and integration tests.
- 19 passing Android Kotlin unit tests.
- Successfully built Flutter debug APK: `317,143,878 bytes`.
- Full readiness for physical mobile hardware testing.
