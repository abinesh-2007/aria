# Project Status — AI Companion

**Current Phase**: ARIA Phase 1: Conversational Intelligence — Prompt 1.1: Multilingual Conversation Quality Fix  
**Status**: ARIA Phase 1 Prompt 1.1 Implemented & Verified (175 Flutter Tests Passing, Native Android Unit Tests Passing, Debug APK Built; Physical Hardware Verification Pending for Phase 6 Prompts 3, 4, 5 and Phase 7 Prompts 2, 3, 4)  
**Last Updated**: 2026-11-17  

---

## 1. Project Overview

The AI Companion project is an Android-first, commercial-grade application designed to power an autonomous physical AI companion robot. Phase 6 introduces multimodal perception into our on-device edge architecture. Following the completion and hardware verification of the image understanding pipeline, vision executor lifecycle fix, and initial PDF document understanding, Prompt 3.1 addresses critical token overflow issues discovered during physical hardware testing with a 137-page engineering textbook (`Input token ids are too long. Exceeding the maximum number of tokens allowed: 5486 >= 4096`). We implemented a centralized `ContextBudgetManager` that enforces a strict 3,384 effective input token ceiling (reserving 512 tokens for model response generation and 200 tokens safety margin under Gemma 4 E2B's 4,096 hard token limit), page-aware paragraph chunking (`DocumentChunk`, 1,000–1,400 chars, outline and heading detection), intelligent question-directed retrieval in `DocumentContextRetriever` (exact page routing, unit/chapter targeting with question keyword boosts, comparative topic splitting, and representative multi-unit sampling with explicit coverage disclosure), robust model readiness guards preventing loss of user questions and attachments when the engine is unloaded, and native recovery in `GemmaLocalAiEngine.kt` to reset KV sessions and prevent raw C++ exception leaks. All 80 Flutter tests and all 8 native Android Kotlin unit tests pass with zero regressions.

---

## 2. Environment & Toolchain

| Component | Specification |
| :--- | :--- |
| **Flutter Version** | 3.38.9 (Channel stable) |
| **Dart Version** | 3.10.8 |
| **Android SDK Version** | 36.0.0 (Platform android-36, build-tools 36.0.0) |
| **Java / JDK** | OpenJDK 21.0.6 (Android Studio bundled JBR) |
| **Kotlin Version** | 2.2.20 (with `-Xskip-metadata-version-check`) |
| **Android Gradle Plugin (AGP)** | 8.11.1 |
| **Gradle Distribution** | 8.14 |
| **Minimum Android SDK** | 26 (Android 8.0 Oreo) |
| **Target Android SDK** | API 34 / 35 / 36 |
| **Native AI Engine** | Google LiteRT-LM Android SDK `0.19.0` |
| **Model Format** | `.litertlm` (Gemma 4 E2B Int4 quantized weights) |

---

## 3. Installed Dependencies

### Flutter & Dart Dependencies
- `flutter`: Flutter SDK
- `flutter_riverpod`: `^3.3.2` — Reactive state management (`Notifier`, `NotifierProvider`)
- `go_router`: `^17.5.0` — Declarative routing with `StatefulShellRoute`
- `cupertino_icons`: `^1.0.8` — Standard iOS/Cupertino icon assets
- `syncfusion_flutter_pdf`: `^33.2.13` — Pure-Dart local PDF document parsing and page-by-page text extraction

### Android Native Dependencies
- `androidx.core:core-ktx:1.13.1`: AndroidX core utilities for Foreground Service, NotificationCompat, and system capabilities
- `com.google.ai.edge.litertlm:litertlm-android:0.19.0`: Official Google LiteRT-LM Android inference runtime for `.litertlm` models
- `org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1`: Asynchronous coroutines and reactive `Flow` token streaming

### Development & Test Dependencies
- `flutter_test`: Flutter SDK testing harness
- `flutter_lints`: `^6.0.0` — Official Flutter static analysis linter rules

---

## 4. Completed Tasks

### Phase 1: Project Foundation
- [x] Initialized fresh Flutter project with Kotlin support in Android directory (`com.aicompanion.app.ai_companion`).
- [x] Verified local toolchains: Flutter 3.38.9, Dart 3.10.8, Android SDK 36, OpenJDK 21.
- [x] Configured Android build specifications (`minSdk = 26`, AGP 8.11.1, Kotlin 2.2.20).
- [x] Created clean feature-based and layer-based directory structure (`lib/app`, `lib/core`, `lib/features`, `lib/shared`).
- [x] Implemented global error logging (`AppLogger`) and unhandled exception interception (`GlobalErrorHandler`).
- [x] Configured Material 3 theme system with dark and light palettes and dynamic theme toggling via Riverpod (`ThemeModeNotifier`).
- [x] Implemented minimal launch/home screen.

### Phase 2: Complete UI and Application Screens
- [x] **Design System & Theme**:
  - Configured Dark Theme as the application default (`ThemeMode.dark`).
  - Added reusable `AppStatusBadge`, `AppTextField`, `AppChatBubble`, `AppConfirmDialog`, and `AppEmptyState`.
- [x] **Splash & Onboarding**:
  - Implemented animated `SplashScreen` with logo, app name placeholder, and auto-progression timer.
  - Implemented 3-stage `OnboardingScreen` featuring carousel slides, page indicators, "Skip" option, and "Get Started" actions.
- [x] **Stateful Navigation Shell**:
  - Built `MainShell` using GoRouter's `StatefulShellRoute.indexedStack` with a 5-item Material 3 `NavigationBar` (Home, Companion, AI Chat, Tools, Contacts).
- [x] **Home Dashboard**:
  - Implemented greeting header, dynamic avatar, and user profile integration.
  - Added Companion Robot Status Card with BLE connection badge and quick launch triggers.
  - Added AI Model Status Card linking directly to Model Manager.
  - Added horizontal AI Tools quick access strip.
  - Added Recent Conversations history list.
- [x] **Companion Mode Screen**:
  - Created dedicated companion chat interface with online/local Gemma status indicator.
  - Implemented message input, send action, and UI-only microphone control with Phase 6 preview notice.
  - Integrated popup menu for robot gestures and conversation reset with confirmation dialog.
  - Connected interactive chat state with simulated companion responses.
- [x] **AI Chat Screen**:
  - Designed distinct intellectual / analytical assistant interface.
  - Added multiline input with image/telemetry attachment bottom sheet and attachment preview chip.
  - Added "New Chat" and "Chat History" bottom sheet actions.
- [x] **Contacts & Social Screen**:
  - Built real-time search field dynamically filtering contacts.
  - Added segmented tabs: "All", "Companion Bots", "Human Friends".
  - Implemented "Add Friend/Bot" dialog and "Pending Pair Requests" banner.
  - Created detailed Contact Profile preview bottom sheet.
- [x] **AI Tools Screen**:
  - Created tools dashboard showcasing cards for Web Search (SearchMob), Image Understanding, Video Understanding, Document Analysis, Translation, Summarisation, and Calculator.
  - Added preview sheets indicating target phases.
- [x] **AI Model Manager Screen**:
  - Designed on-device model management interface for Gemma 4 E2B, Gemma 2B Mini, and Gemini Cloud Fallback.
  - Built interactive model download demonstration with live progress bar and cancellation.
  - Added on-device storage allocation gauge (used vs free space).
  - Added model deletion confirmation dialog and custom model weight importer sheet.
- [x] **Settings & Profile**:
  - Built comprehensive `SettingsScreen` with User Profile card, Theme Mode selector (Dark, Light, System), Language selector, Voice pitch/speed sliders, On-device only toggle, and Cache purge dialog.
  - Built editable `ProfileScreen` for Name, Email, Nickname, and Bio.
  - Built `CompanionCustomizationScreen` for Companion Call Name, Persona Tone, and Avatar selection.
- [x] **Testing & Verification**:
  - Ran `dart format lib test` across all files.
  - Ran `flutter analyze` with 0 warnings or errors.
  - Ran `flutter test` with 9 passing widget tests.
  - Compiled and verified debug APK via `flutter build apk --debug`.

### Phase 3: Gemma 4 E2B – Local AI Integration
- [x] **Compatibility Verification**:
  - Investigated official Google Gemma 4 E2B architecture: 2.3B parameter footprint, Per-Layer Embeddings, packaged in `.litertlm` bundles.
  - Verified official Android runtime: Google LiteRT-LM Android SDK (`com.google.ai.edge.litertlm:litertlm-android:0.19.0`).
  - Added `-Xskip-metadata-version-check` compiler argument to resolve Kotlin 2.4 metadata compatibility in AGP.
- [x] **Native Android Inference Engine (`GemmaLocalAiEngine`)**:
  - Implemented full native Kotlin lifecycle: model file validation, `EngineConfig`, `Backend.CPU()` / `Backend.GPU()`, and `ConversationConfig`.
  - Added native memory monitoring via `Debug.getNativeHeapAllocatedSize()`.
  - Implemented real-time token streaming using Kotlin Coroutines and `Flow<String>`.
- [x] **Platform Channels (`GemmaPlatformChannel`)**:
  - Built MethodChannel (`com.aicompanion.app/ai_engine`) for model initialization, model unloading, single-shot generation, and storage telemetry via Android `StatFs`.
  - Built EventChannel (`com.aicompanion.app/ai_stream`) for reactive, cancellation-aware token streaming directly to Flutter.
  - Linked native engine inside `MainActivity.kt` with clean resource disposal on activity destruction.
- [x] **Flutter Domain & Runtime Service**:
  - Created standardized `AiResponse` and `ModelMetadata` domain entities.
  - Implemented abstract `AiRuntimeService` contract and concrete `GemmaEngine` bridge with desktop/mock test fallbacks.
  - Implemented `ModelStorageManager` managing private files and deletion.
  - Implemented `ModelDownloader` with chunk streaming to temporary `.part` files before atomic rename to protect against corrupt partially downloaded weights.
- [x] **State Management & UI Integration**:
  - Refactored `ModelManagerNotifier` and `ModelManagerScreen` to display live native memory usage, real storage partition usage via `StatFs`, real weight paths, and real load/unload state.
  - Refactored `AIChatNotifier` and `AIChatScreen` to stream real tokens via `GemmaEngine`, support stopping active generation, and display clear, honest unmounted guidance when weights are not loaded.
  - Updated Home Dashboard AI model status card reflecting live model availability.
- [x] **Testing & Verification**:
  - Ran `dart format lib test` across all files.
  - Ran `flutter analyze` with 0 warnings or errors.
  - Ran `flutter test` with 12 passing widget and unit tests.
  - Built and verified debug APK: `build\app\outputs\flutter-apk\app-debug.apk` (220.87 MB with embedded native C++ inference runtimes).

### Phase 4: Two Independent AI Modes
- [x] **Prompt Management Architecture (`lib/core/ai/`)**:
  - Created `AiMode`, `CompanionPersonality` (`Cheerful`, `Calm`, `Analytical`, `Playful`), `CompanionSystemPrompt`, `AiChatSystemPrompt`, and `AiPromptManager`.
  - Companion prompt adapts to companion call name, selected personality, and supports English, Tamil, Tanglish, and Hindi.
  - AI Chat prompt stays professional, structured, and completely isolated from companion personality settings.
- [x] **Independent Conversation Persistence & Context Management**:
  - Created `ConversationSession` and `LocalConversationRepository` storing Companion and AI Chat histories in separate JSON files (`companion_conversations.json` and `ai_chat_conversations.json`) with in-memory test fallback.
  - Created `ContextManager` with safe oldest-first truncation to stay within Gemma 4 E2B context limits while preserving system prompts and restoring mode context across switches.
- [x] **Shared Inference Engine & Native Session Switching**:
  - Updated `GemmaLocalAiEngine.kt` (`ensureConversation`) and `GemmaPlatformChannel.kt` to switch `Conversation` sessions on the already-loaded LiteRT-LM `Engine` using mode-specific `sessionKey` and `systemPrompt` without reloading model weights.
  - Connected both `CompanionChatNotifier` and `AIChatNotifier` via `BaseModeChatNotifier` to the shared `aiRuntimeServiceProvider`, preserving streaming, cancellation, and honest model-not-loaded handling.
- [x] **UI & Mode Differentiation**:
  - Updated `CompanionScreen` with personality badge, companion history sheet, new chat button, streaming/cancel controls, and model-not-loaded banner.
  - Updated `AIChatScreen` with "Pro Mode" assistant badge and live session history restoration/deletion.
  - Wired `CompanionCustomizationScreen` and `SettingsScreen` (including Tamil, Tanglish, Hindi, English) to `currentUserProvider`.
- [x] **Testing & Verification**:
  - Added `test/phase4_two_modes_test.dart` (8 tests) alongside all 12 existing tests (20/20 passing).
  - Ran `dart format .` and `flutter analyze` with 0 issues.
  - Built Phase 4 debug APK (`flutter build apk --debug`).
  - *Pending*: Physical-device Gemma 4 E2B inference verification (awaiting model download completion).

### Phase 5: Intelligent Local Memory System
- [x] **Three-Layer Memory Architecture (`lib/core/memory/`)**:
  - **Short-term memory**: Mode-isolated `ContextManager` and `ModeChatState` preserving recent messages and context-window limits.
  - **Long-term memory**: Structured `MemoryItem` records with categories, scopes (`shared`, `companionOnly`, `aiChatOnly`), approval status, importance, confidence, timestamps, expiration, and `MemoryRevision` audit history.
  - **Personalization memory**: Integrated with `UserProfile` and `MemorySettings` (response length, explanation style, language, companion persona) without duplicating profile data.
- [x] **Privacy-Filtered Extraction, Consent & Conflict Handling**:
  - `MemoryExtractor` blocks passwords, PINs, OTPs, API keys, financial numbers, and sensitive medical records.
  - Suggests facts/preferences as `pendingReview` by default (`requireApproval = true`) and links conflicting updates (`conflictWithId`) so user approval updates the existing record instead of duplicating.
- [x] **Scope-Isolated Retrieval & Context Integration**:
  - `MemoryRetriever` ranks only approved, non-expired memories within the active mode's allowed scopes and enforces strict `maxItems` / `maxMemoryChars` budgets.
  - `MemoryContextBuilder` injects relevant approved memories and personalization into `BaseModeChatNotifier` while respecting `memoryEnabled == false`.
- [x] **Memory Management UI**:
  - Built `MemoryManagerScreen` (`/memory`) accessible from Settings, Companion Mode, and AI Chat Mode, supporting search, category filtering, manual add, edit, delete, clear all, pending review/conflict approval, and always-visible privacy controls.
- [x] **Testing & Verification**:
  - Added `test/phase5_memory_system_test.dart` (8 tests) alongside all 20 existing tests (28/28 passing).
  - Ran `dart format .` and `flutter analyze` with 0 issues.
  - Built Phase 5 debug APK (`flutter build apk --debug`).
  - *Pending*: Physical-device Gemma 4 E2B inference & end-to-end memory-augmented generation verification.

### Reliable Android Background Model Downloads (Pre-Phase 6)
- [x] **Native Foreground Service (`ModelDownloadService`)**:
  - Implemented Android Foreground Service with `foregroundServiceType="dataSync"` surviving screen locks, app backgrounding, and Flutter activity disposal.
  - Persistent Android notification with real-time progress (downloaded/total size, percentage, rolling speed in MB/s, and ETA), plus contextual Pause, Resume, and Cancel actions.
- [x] **HTTP Range Resumable Downloading & Integrity Protection**:
  - Implemented streaming downloads with HTTP `Range: bytes=` headers, safely appending to temporary `.part` files on HTTP 206 responses.
  - Device storage pre-verification checking free space via `StatFs` before starting download.
  - Exponential backoff retry on transient network errors.
  - Artifact validation (> 1 GB threshold) and atomic rename from `.part` to final `.litertlm` destination upon completion.
- [x] **Persistent State & Network Handling**:
  - SharedPreferences-backed `DownloadStateStore` persisting download state, offsets, speed, and status across process lifecycles.
  - `ConnectivityManager.NetworkCallback` automatically pausing and transitioning to `WAITING_FOR_NETWORK` when Wi-Fi is lost with Wi-Fi only mode enabled, and auto-resuming upon reconnection.
- [x] **UI & Flutter Architecture Integration**:
  - Platform channels (`com.aicompanion.app/model_download` and `com.aicompanion.app/model_download_stream`) bridging native state to Riverpod.
  - Interactive background download card on `ModelManagerScreen` with live progress, speed, ETA, Wi-Fi only toggle switch, and pause/resume/cancel controls.
- [x] **Testing & Verification**:
  - Added `test/background_download_test.dart` (8 tests) alongside existing tests (36/36 passing).
  - Native Kotlin compilation verified via `./gradlew compileDebugKotlin`.
  - Debug APK built and verified.

### Phase 6: Multimodal AI Capabilities — Prompt 1: Capability Audit & Architecture Design
- [x] **Bytecode & API Compatibility Audit**:
  - Directly disassembled installed `litertlm-android-0.19.0-api.jar` via `javap`, identifying official public contracts:
    - `Content.ImageFile(path)` and `Content.ImageBytes(bytes)`
    - `Content.AudioFile(path)` and `Content.AudioBytes(bytes)`
    - `Content.Text(text)`
    - `Contents.of(...)`
    - `Conversation.sendMessage(Contents)` and `Conversation.sendMessageAsync(Contents): Flow<Message>`
    - `ModelInfo.from(path).inputModalities()`, `maxVisionTokenBudget()`, `maxContextTokens()`
  - Verified Gemma 4 E2B topology: Per-Layer Embeddings (PLE) architecture with variable aspect ratio vision transformer loaded into active memory on demand.
- [x] **Truth-in-Architecture Media Audits**:
  - **Still Images**: Verified natively supported; optimal resolution clamped to 512×512–768×768 (max 1024×1024) to avoid mobile OOM.
  - **Documents**: Established distinction between digital PDFs (direct text extraction into prompt context) and scanned PDFs (rasterizing first 1–3 pages as vision images).
  - **Videos**: Confirmed no native raw video container decoding in LiteRT-LM or Gemma 4 E2B; verified keyframe sampling algorithm (1–4 chronological frames tagged with timestamps) as the sole viable edge strategy.
  - **Hardware & Memory**: Formulated 8 GB RAM allocation budget (~5.2–6.5 GB peak working memory during vision turns), with single-inference mutex and immediate cache disposal.
- [x] **Architecture Deliverables Created**:
  - [`MULTIMODAL_CAPABILITY_AUDIT.md`](file:///A:/app/MULTIMODAL_CAPABILITY_AUDIT.md): Detailed evidence-based audit, compatibility matrix, bytecode signatures, and hardware memory budgets.
  - [`MULTIMODAL_ARCHITECTURE.md`](file:///A:/app/MULTIMODAL_ARCHITECTURE.md): Full modular contract definitions (`MediaInput`, `MediaAttachment`, `ImageProcessor`, `DocumentProcessor`, `VideoFrameExtractor`, `MultimodalRequest`, `MultimodalResponse`), mode-differentiated visual behaviors (AI Chat technical analysis vs Companion warm banter), and privacy/cleanup design.
  - [`MULTIMODAL_IMPLEMENTATION_PLAN.md`](file:///A:/app/MULTIMODAL_IMPLEMENTATION_PLAN.md): 4-prompt implementation roadmap (Prompt 2: Image Pipeline, Prompt 3: Document Processing, Prompt 4: Video Frame Sampling, Prompt 5: Companion Visual Integration), dependency evaluation, risk matrix, and physical device test protocol.
- [x] **Zero Code Changes & Full Regression Safety**:
  - Phase 1–5 codebases preserved with zero modifications in Prompt 1.
  - Static analysis, unit/widget tests (36/36), and debug APK build verified cleanly.

### Phase 6: Multimodal AI Capabilities — Prompt 2: Image Understanding Pipeline
- [x] **Native Android Verification & Bridge Implementation**:
  - Built `ImageInferenceApiTest.kt` verifying `Content.ImageFile`, `Contents.of(...)`, `SupportedModalities`, and `ModelInfo` method availability.
  - Extended `GemmaLocalAiEngine.kt` with `checkModelModalities(modelPath)` and multimodal streaming (`streamTokens(prompt, imagePaths)` using `Contents.of(Content.ImageFile(path)..., Content.Text(prompt))`).
  - Extended `GemmaPlatformChannel.kt` with `checkModelModalities` and `imagePaths` handling across `prepareStreamPrompt` and `generateResponse`.
- [x] **Image Processing Layer (`lib/core/multimodal/`)**:
  - Implemented `MediaInput`, `MediaAttachment`, and `MultimodalRequest` models in `media_models.dart`.
  - Implemented `DefaultImageProcessor` in `image_processor.dart` with:
    - Image format validation (.jpg, .jpeg, .png, .webp, max 25 MB).
    - EXIF orientation baking (`bakeOrientation`) to ensure upright capture from any camera orientation.
    - Bilinear downscaling to 768px (Companion) or 1024px (AI Chat) preserving aspect ratio.
    - JPEG compression (quality 85) stripping sensitive GPS/device metadata.
    - Sandboxed caching in `cache/multimodal_images/` with deterministic `disposeAttachment()` and `clearCache()`.
    - PLE vision token budget estimation (~256–576 tokens).
  - Implemented `MediaPickerService` in `media_picker_service.dart` wrapping `image_picker` for camera and system Photo Picker without requiring legacy storage permissions.
- [x] **Dual-Mode Visual Integration**:
  - **AI Chat Mode**: Supports up to 3 image attachments for technical analysis, diagram breakdown, and code inspection; displays preview strip and thumbnail chips.
  - **Companion Mode**: Supports 1 image attachment per turn for natural photo sharing; prompts companion with personality-aligned warm reactions.
  - **Shared Engine Preserved**: Text-only prompts bypass image processing; single-inference mutex and honest model-not-loaded notices maintained.
- [x] **UI & Attachment Management**:
  - Created `AppAttachmentPreview` with thumbnail cards, file size badges, processing progress indicator, and remove (X) actions.
  - Updated `AppChatBubble` to render local image thumbnails with rounded borders and error fallbacks.
  - Wired attachment pickers to `AIChatScreen` and `CompanionScreen`.
- [x] **Testing & Verification**:
  - Added `test/phase6_image_understanding_test.dart` (10 tests) covering validation, resizing, invalid input handling, temporary media cleanup, serialization, mode limits, message association, and widget rendering.
  - All 46 Flutter tests passing (`flutter test`).
  - Android unit tests passing (`:app:testDebugUnitTest`).
  - `flutter analyze` passing with 0 warnings or errors.
  - Debug APK built successfully: `build\app\outputs\flutter-apk\app-debug.apk` (232.86 MB).

### Critical Bug Fix: Gemma 4 Image Inference (Vision Executor Lifecycle)
- [x] **Root Cause Diagnosis via Bytecode & JNI Analysis**:
  - Disassembled `Engine.class`, `EngineConfig.class`, `ModelInfo.class`, and `LiteRtLmJni.class` in `litertlm-android-0.19.0.aar`.
  - Identified that omitting `visionBackend` in `EngineConfig` passed an empty string to JNI `nativeCreateEngine(...)`, causing native C++ to bypass allocating `vision_executor_`.
  - Calling multimodal `sendMessage` or `sendMessageAsync` with `Content.ImageFile` subsequently caused C++ to throw `Status Code: 3: Vision executor should not be null, please TryLoadingVisionExecutor() first`.
- [x] **Native Kotlin Vision Initialization Sequence (`GemmaLocalAiEngine.kt`)**:
  - Dynamically inspects `ModelInfo.from(modelPath).inputModalities().vision` and `supportedBackends(Modality.VISION)`.
  - Configures `EngineConfig` with `visionBackend` (GPU preferred if supported and requested, CPU fallback), `maxNumImages = 3`, and dedicated `cacheDir` (`litertlm_cache/`).
  - Implements multi-tier fallback cascade: `GPU Vision -> CPU Vision -> Text-Only Engine (Vision FAILED)`.
  - Tracks discrete states: `ModelLifecycleState` (`UNINITIALIZED`, `MODEL_LOADING`, `TEXT_READY`, `MODEL_UNLOADING`) and `VisionState` (`UNINITIALIZED`, `VISION_INITIALIZING`, `VISION_READY`, `VISION_FAILED`, `VISION_UNSUPPORTED`).
  - Prevents concurrent or duplicate initialization via `Mutex.withLock`.
  - Protects text chat: if vision initialization fails, the engine falls back to text-only mode with `isTextReady = true` and `isVisionReady = false`, keeping text chat 100% operational without application crashes.
  - Adds structured logging (`[Lifecycle]`) for hardware diagnostics.
- [x] **Platform Channel & Flutter Guard Layer**:
  - Extended `GemmaPlatformChannel.kt` with `isVisionReady`, `getVisionState`, and guarded `prepareStreamPrompt` and `generateResponse` against uninitialized vision.
  - Added `isVisionReady`, `visionState`, and `visionFailureReason` to `AIRuntimeService` and `GemmaEngine`.
  - Updated `BaseModeChatNotifier.sendMessage`: verifies `runtime.isVisionReady` before dispatching image turns; returns clear, actionable guidance if vision is unavailable while keeping text functional.
  - Updated `BaseModeChatNotifier.attachMedia`: informs user in `attachmentError` strip if vision executor is not ready upon attaching an image.
  - Updated `ModelManagerController` status message to report multimodal vision readiness upon loading model.
- [x] **Comprehensive Testing & Verification**:
  - Extended `ImageInferenceApiTest.kt` with 7 native tests covering `Content.ImageFile`, `Contents`, `SupportedModalities`, `ModelInfo`, `ModelLifecycleState`, `VisionState`, and `EngineConfig` vision backend construction.
  - Added tests 11, 12, 13, and 14 to `test/phase6_image_understanding_test.dart` verifying text chat operation during vision failure, user-facing error interception, `GemmaEngine` vision state transitions, and attachment preview warnings.
  - All 50 Flutter tests passing (`50/50`).
  - All 7 Android native unit tests passing (`:app:testDebugUnitTest`).
  - `flutter analyze` passing with 0 warnings and 0 errors.
  - Debug APK rebuilt successfully: `build\app\outputs\flutter-apk\app-debug.apk` (232.86 MB).

### Phase 6: Prompt 3 — Local PDF Document Understanding
- [x] **Native Storage & PDF Channel (`DocumentPlatformChannel.kt`)**:
  - Built channel `"com.aicompanion.app/document_engine"` using Android Storage Access Framework (`Intent.ACTION_OPEN_DOCUMENT` for `application/pdf`).
  - Requires zero runtime storage permissions; 100% compliant with Scoped Storage across Android 10–15 (API 29–36).
  - Copies selected files safely into app-private cache directory (`context.cacheDir/documents/`).
  - Implemented `renderPdfPage` using native `android.graphics.pdf.PdfRenderer`: hardware-accelerated page rendering to bitmap, scaling to Gemma vision limits (max 1024px), white canvas backing to eliminate transparency artifacts, JPEG compression (quality 85), bitmap recycling, and `SecurityException` password detection.
  - Registered channel with activity provider and activity result forwarding in `MainActivity.kt`.
- [x] **Local Text Extraction Service (`DocumentProcessingService.dart`)**:
  - Pure-Dart text extraction via `syncfusion_flutter_pdf` preserving page numbers (1-indexed) and formatting.
  - Magic byte validation (`%PDF-`) and corrupt/malformed PDF detection with `DocumentProcessingException.malformed()`.
  - Password-protected PDF detection with clear, user-friendly exception `DocumentProcessingException.passwordProtected()`.
  - Scanned PDF detection: evaluates character count per page; pages with < 40 characters are classified as scanned.
  - Scanned page rasterization: triggers native `renderPdfPage` on scanned pages up to a configurable cap (`maxScannedPagesToRender = 3`) to prevent memory exhaustion and token overflow.
  - Deterministic cleanup: `disposeDocument` immediately unlinks temporary rasterized page images upon attachment removal.
- [x] **Context Ranking & Token Budget Management (`DocumentContextRetriever.dart`)**:
  - Page-aware scoring using term frequency matching against user query keywords (with English stopwords filtering).
  - Summarization / overview query detection: automatically includes all pages in sequential order.
  - Strict token budget guard: enforces `maxChars = 12000` (~3,000 tokens) to guarantee Gemma 4 E2B context limits are never breached.
  - Formats output with structured `<document_context file="..." total_pages="...">` XML tags, `[Page X]` headings, and chronological page ordering.
- [x] **Dual-Mode Integration (AI Chat vs. Companion Mode)**:
  - **AI Chat Mode**: Analytical, factual prompt guidance with mandatory `[Page X]` citations and explicit anti-hallucination instruction ("state that the information is not mentioned in the document rather than speculating").
  - **Companion Mode**: Warm, conversational, friendly prompt guidance while citing pages naturally.
  - Attachment replacement: selecting a new PDF automatically replaces any previously pending document and disposes of stale cache files.
  - Attachment removal: removing the PDF clears the composer and cleans up rasterized image files.
- [x] **UI & User Experience (`AppAttachmentPreview` & `AppChatBubble`)**:
  - Dedicated PDF document card: red/crimson PDF badge (`Icons.picture_as_pdf_rounded`), filename, page count (`X pages`), file size (`X KB`), and dismiss button.
  - Scanned document indicator badge when document contains scanned pages.
  - Interactive processing state: shows real-time progress message while extracting or rasterizing.
  - In-chat document badge in `AppChatBubble` displaying file icon, filename, and page count above the chat bubble.
  - Added "Attach PDF Document" to both `AIChatScreen` and `CompanionScreen` attachment bottom sheets.
- [x] **Automated Test Suite & Verification**:
  - Added `test/phase6_pdf_document_test.dart` (18 tests) covering magic bytes, page text extraction, scanned page detection, password protection, malformed files, empty page handling, resource disposal, context retriever keyword ranking, overview inclusion, character cap truncation, AI Chat prompt injection, Companion prompt injection, attachment replacement, and widget rendering.
  - Added native test `DocumentProcessingApiTest.kt` verifying channel constants and reflection signatures.
  - All 68 Flutter tests passing (`flutter test`).
  - All 8 native Android Kotlin unit tests passing (`:app:testDebugUnitTest`).
  - `flutter analyze` passing with 0 warnings and 0 errors.
  - Debug APK built successfully: `build\app\outputs\flutter-apk\app-debug.apk` (226.15 MB / 237,140,170 bytes).

### Phase 6: Prompt 3.1 — Fix PDF Token Overflow and Document Retrieval
- [x] **Root Cause Investigation**:
  - In Prompt 3, `DocumentContextRetriever` used a character cap of 12,000 characters (~3,500–4,000 tokens) and greedy whole-page inclusion.
  - For broad queries ("summarize", "all important questions"), it accumulated entire pages of dense textbook text.
  - When combined with full conversation history (~1,200 tokens), system prompt (~500–800 tokens), and user instructions, total prompt tokens reached 5,486 tokens, triggering LiteRT-LM's hard limit: `Input token ids are too long. Exceeding the maximum number of tokens allowed: 5486 >= 4096`.
  - Furthermore, `ModeChatState.sendMessage` cleared `pendingAttachments` before validating `runtime.isModelLoaded`, causing users to lose their attached PDF and draft when the model was not yet loaded.
- [x] **Page-Aware Document Chunking & Indexing (`DocumentProcessingService.dart` & `media_models.dart`)**:
  - Introduced `DocumentChunk` model containing unique `id` (e.g. `chunk_p60_0`), 1-indexed `pageNumber`, `chunkIndex`, chunk `text`, `characterCount`, `estimatedTokens`, and detected `heading`.
  - Introduced `DocumentOutlineEntry` (`title`, `startPage`, `endPage`) and `DocumentIndex` (`fileName`, `totalPages`, `chunks`, `outline`).
  - Implemented `_chunkPage` in `DocumentProcessingService`: divides extracted text into paragraph-aware chunks (~1,000–1,400 characters) preserving sentence boundaries.
  - Detects section headings (`Unit`, `Chapter`, `Module`, `Part`, `Section`) and attaches them to chunks and outline entries.
  - Stored `documentIndex` directly on `MediaAttachment` for instant retrieval across subsequent conversational turns without re-extracting text.
- [x] **Intelligent Page-Aware Context Retriever (`DocumentContextRetriever.dart`)**:
  - Implemented specialized query intent classifiers:
    1. **Specific Page Query (`_retrieveForSpecificPage`)**: Patterns like `page 25` or `p. 42` retrieve the exact target page chunks directly.
    2. **Comparative Query (`_retrieveComparative`)**: Patterns like `Compare topic A and topic B` split the query into sub-topics, score candidates independently, and combine representative chunks from both sections.
    3. **Unit / Chapter Query (`_retrieveForUnit`)**: Patterns like `What are the important questions in Unit 3?` prioritize the matching unit (+50.0 boost) with keyword boosts (+25.0) for question keywords (`question`, `review`, `exercise`, `part a`, `part b`, `mark`, `exam`).
    4. **Global Overview / Summary Query (`_retrieveGlobalOverview`)**: Evenly samples representative chunks across all document units (or syllabus modules) and includes an explicit coverage disclosure notice.
  - Chunk deduplication (`deduplicateChunks`): eliminates redundant/overlapping chunks on the same page.
  - Graceful fallback: when no document chunks match the query keywords, returns `DocumentRetrievalResult.empty` with a helpful message listing available document units and sections instead of dumping random chunks.
- [x] **Centralized Context Budget Manager (`ContextBudgetManager.dart`)**:
  - Enforces Gemma 4 E2B's strict limits:
    - Model Hard Limit: `4,096` tokens.
    - Reserved Output Tokens: `512` tokens.
    - Safety Margin: `200` tokens.
    - Max Effective Input Tokens: `3,384` tokens.
    - Default Document Quota: `1,800` tokens (~7,200 characters).
  - Upper-bound conservative token estimator `estimateTokens(text)`: computes `max(words * 1.35, chars / 3.2)` plus conservative multipliers for non-ASCII UTF-8 sequences (`* 1.2`) and Unicode punctuation/symbols (`* 0.4`).
  - Dynamic budget allocation: computes fixed quotas (system prompt + user query + mode guidance), splits available space between candidate chunks and conversation history, and executes hard guarantee loops that systematically shed oldest history turns and excess chunks to ensure `totalEstimatedTokens <= 3,384`.
- [x] **Model Readiness Guard & UX Improvements (`mode_chat_state.dart`)**:
  - Guarded `sendMessage`: `userMsg` is appended to the chat and saved, but `pendingAttachments` is preserved and inference is blocked if `!runtime.isModelLoaded`.
  - Displays user-friendly instruction: `"Local Gemma 4 E2B model is not loaded in memory. Your attached document and question have been preserved. Please open AI Model Manager to install and load the model weights, then tap send."`
  - Added warning banner upon attaching media when model is unloaded.
  - Dynamic real-time stage updates in chat: `"Finding relevant pages..."` -> `"Preparing context..."` -> `"Generating answer..."`.
  - Exception interception: maps native token overflow exceptions (`Exceeding the maximum number of tokens allowed`) to a clear, actionable message advising the user to ask unit-specific or page-specific questions.
- [x] **Native Exception Interception & Context Recovery (`GemmaLocalAiEngine.kt`)**:
  - Wrapped streaming token collection in `try-catch`: if a context overflow exception occurs, closes active native `Conversation`, sets `conversation = null`, and resets `activeSessionKey = ""` to flush oversized KV cache from memory.
- [x] **Comprehensive Testing & Verification**:
  - Created `test/phase6_pdf_token_overflow_test.dart` (12 tests) verifying 137-page PDF index construction, unit-specific targeting, page 25 targeting, cross-chapter comparative queries, global overview sampling with coverage disclosure, empty retrieval fallback, upper-bound token estimator, strict 3,384 token ceiling enforcement, chunk deduplication, unloaded model attachment preservation, native exception mapping, and regression confirmation that no request exceeds model limits.
  - Verified all 80 Flutter tests passing (`80/80`).
  - Verified all native Android Kotlin unit tests passing (`:app:testDebugUnitTest`).
  - Verified `dart format .` and `flutter analyze` with 0 issues.
  - Built updated debug APK: `build\app\outputs\flutter-apk\app-debug.apk` (226.18 MB / 237,170,414 bytes).

### Phase 6: Prompt 4 — Video Understanding & Keyframe Analysis
- [x] **Native Video Channel & Keyframe Sampling (`VideoPlatformChannel.kt`)**:
  - Built channel `"com.aicompanion.app/video_engine"` using Android SAF (`Intent.ACTION_OPEN_DOCUMENT` for `video/mp4` and `video/quicktime`).
  - Copies selected video safely into `cacheDir/videos/` with `StatFs` storage validation and 0-byte file rejection.
  - Uses `android.media.MediaMetadataRetriever` to validate video tracks, enforce the **120-second duration limit**, extract **1–4 chronological keyframes** (`[10%, 35%, 65%, 90%]`), suppress nearly identical frames via `16x16` grayscale Mean Absolute Difference (`MAD < 6.0`), scale frames proportionally to max **768 px**, compress to JPEG (85%), recycle every `Bitmap`, and release `MediaMetadataRetriever` deterministically.
  - Supports mid-extraction cancellation (`AtomicBoolean`) and cache cleanup (`cleanupVideoFrames`).
- [x] **Native Engine Support (`GemmaLocalAiEngine.kt`)**:
  - Updated `EngineConfig(..., maxNumImages = 4)` so Gemma 4 E2B accepts up to 4 sampled video keyframes in a single multimodal turn.
- [x] **Flutter Video Service & Budget Integration (`video_processing_service.dart`, `context_budget_manager.dart`)**:
  - Added `VideoKeyframe`, `VideoProcessingStage`, and video support on `MediaAttachment` & `MultimodalRequest`.
  - Implemented `DefaultVideoProcessingService` enforcing `.mp4`/`.mov` validation, 150 MB size cap, 120s duration cap, typed `VideoProcessingException` mapping, and `buildVideoPromptContext` generating chronological frame timestamps (`Frame 1 — 00:03`, etc.).
  - Extended `ContextBudgetManager.enforceBudget` with `reservedVisionTokens` (`imagePaths.length * 256`, up to 1,024 tokens for 4 frames) so total input never breaches Gemma's 4,096 token ceiling.
- [x] **Dual-Mode Integration & UI (`mode_chat_state.dart`, `AppAttachmentPreview`, `AppChatBubble`, `AIChatScreen`, `CompanionScreen`)**:
  - Added **"Attach Video (MP4 / MOV)"** to both AI Chat and Companion Mode attachment sheets.
  - Rendered rich video preview card (thumbnail, filename, `MM:SS` duration, file size, keyframe readiness badge, remove action) and in-chat video badge.
  - Preserved separate mode personalities (objective detailed analysis in AI Chat vs warm conversational tone in Companion Mode) and separate histories.
  - Prevented duplicate concurrent inference requests (`if (state.isGenerating) return;`), preserved attachments on unloaded model state, and automatically cleaned up temporary keyframes on completion, error, or cancellation.
- [x] **Automated Testing & Documentation**:
  - Added `test/phase6_video_understanding_test.dart` (15 tests) and `VideoProcessingApiTest.kt` (3 native tests).
  - Created `VIDEO_PROCESSING.md` documenting the end-to-end keyframe architecture.
  - All 95 Flutter tests and all Android native unit tests passing.

---

### Phase 6: Prompt 3 (Completion) — PDF & Text File Understanding, Page Range, Preview, & Follow-Up Context
- [x] **Plain Text File Support (`.txt`, `.md`, `.csv`, `.json`, `.log`)**:
  - Extended `DocumentPlatformChannel.kt` (`pickTextDocument` via Android SAF `Intent.ACTION_OPEN_DOCUMENT`), `MediaPickerService.pickTextDocument()`, and `DefaultDocumentProcessingService._processTextFile` to validate UTF-8 text files (up to 10 MB), split into logical sections, and index chunks under `ContextBudgetManager`.
  - Added **"Attach Text File (TXT / MD)"** option to both `AIChatScreen` and `CompanionScreen`.
- [x] **Extracted Text Preview & Page-Range Selector (`showDocumentPreviewSheet`)**:
  - Tapping a pending PDF or TXT attachment card in `AppAttachmentPreview` opens a modal sheet showing the extracted text preview and a `RangeSlider` to restrict analysis to specific pages (e.g. `Pages 10–20`).
- [x] **Follow-Up Document Context Preservation (`ConversationSession.activeDocument`)**:
  - Persists `activeDocument` on `ConversationSession` (strictly isolated per mode and per conversation thread) so follow-up questions in the same chat automatically query the previously attached document without re-attaching.
- [x] **Staged Whole-Document Analysis (`_runStagedDocumentAnalysis`)**:
  - Groups whole-document requests into sequential token-bounded batches (up to 4 batches under `ContextBudgetManager`'s 3,384 token cap), generates compact intermediate summaries, and combines them with explicit coverage disclosure.

### Phase 6: Prompt 4 (Follow-Up & Inference Pipeline Hardening)
- [x] **Root Cause Diagnosis & Fix for Video Context Delivery**:
  - Identified that `ConversationSession` did not persist `activeVideo` across turns and `onDone` deleted all temporary keyframe JPEGs immediately after Turn 1, causing follow-up video questions to send `imagePaths = []` (text-only) so Gemma asked *"Please provide the video."*
  - Added `ConversationSession.activeVideo` persistence (isolated per conversation and per mode) and `disposeSourceVideoCopy()` (deleting the large `.mp4`/`.mov` copy after Turn 1 while retaining the 4 small keyframe JPEGs until `startNewChat()`, replacement, or error).
  - Added `inferenceMutex` in `GemmaLocalAiEngine.kt` to serialize multimodal `Content.ImageFile` requests on LiteRT-LM and added `[Multimodal]` frame dispatch logging.
  - Added explicit pre-inference frame existence and `isVisionReady` checks for both initial and follow-up video turns.

### Phase 6: Prompt 5 — Companion Visual Integration & Visual Memory
- [x] **Companion Visual Understanding (`mode_chat_state.dart`)**:
  - Added warm, conversational Companion image guidance supporting Tamil, Tanglish, Hindi, and English without long formal descriptions, prompting natural follow-up questions while strictly grounding descriptions in visible evidence.
  - Added pre-inference missing/expired temporary image file verification so the app never pretends to see an unavailable image.
- [x] **Visual Memory Architecture (`memory_category.dart`, `memory_settings.dart`, `memory_item.dart`, `memory_extractor.dart`, `memory_retriever.dart`, `memory_context_builder.dart`, `memory_manager.dart`)**:
  - Added `MemoryCategory.visualMemory`, `MemorySettings.visualMemoryEnabled`, and lightweight metadata fields (`visualEntities`, `sourceAttachmentName`, `isVisualMemory`) on `MemoryItem` without storing permanent raw images.
  - `MemoryExtractor.extractVisualMemoryCandidate` proposes visual memories only for personally meaningful shared photos, blocks sensitive credentials/OTPs/personal attributes, and always requires explicit user approval (`MemoryStatus.pendingReview`).
  - `MemoryRetriever` indexes `visualEntities` alongside `content`, respects `visualMemoryEnabled`, and enforces strict scope isolation (`companionOnly` visual memories never leak into AI Chat).
- [x] **UI & Lifecycle Integration (`CompanionScreen`, `MemoryManagerScreen`, `ModeChatState`)**:
  - Added inline **Visual Memory Approval Card** (`Save` / `Dismiss`) in `CompanionScreen`.
  - Added **Visual Memory** toggle switch in `MemoryManagerScreen`.
  - Updated `deleteConversation` and `startNewChat` to dispose temporary media files cleanly without affecting approved long-term visual memories.
- [x] **Automated Tests**:
  - Added `test/phase6_companion_visual_memory_test.dart` (9 tests) covering Companion image flow, warm prompt + Tanglish integration, approval/rejection, retrieval, scope isolation, disabled toggle, missing image guard, conversation deletion, and UI widgets.

---

### Phase 7: Prompt 1 — Voice Capability Audit & Architecture Design
- [x] **Technical Audit (`PHASE7_VOICE_CAPABILITY_AUDIT.md`)**:
  - Inspected hardware and memory constraints, audio codecs, on-device STT/TTS trade-offs for Tamil, Tanglish, Hindi, and English.
- [x] **Voice Architecture Specification (`PHASE7_VOICE_ARCHITECTURE.md`)**:
  - Designed isolated voice pipelines for Companion Mode and AI Chat Mode.
- [x] **Implementation Plan (`PHASE7_IMPLEMENTATION_PLAN.md`)**:
  - Laid out 5 sequential prompts with clear deliverables, interfaces, and test suites.

### Phase 7: Prompt 2 — Native Audio Capture & Playback Foundation
- [x] **Microphone Permission Management**:
  - Added `android.permission.RECORD_AUDIO` and `MODIFY_AUDIO_SETTINGS` to `AndroidManifest.xml`.
  - Implemented runtime permission request, granted/denied/permanentlyDenied detection, and user guidance in `AudioPlatformChannel.kt` and `AudioPermissionService.dart`.
- [x] **Native Android Audio Capture (`NativeAudioRecorder.kt`)**:
  - Implemented 16 kHz mono 16-bit PCM capture via Android `AudioRecord` with 44-byte standard RIFF WAV header generation.
  - Background coroutine loop emitting real-time duration and RMS amplitude (0.0–1.0) progress events.
  - Max duration watchdog (default 60s cap with auto-completion).
  - Clean temporary file deletion on cancel (`cancelRecording()`) and batch cleanup utility (`cleanTemporaryRecordings()`).
- [x] **Native Android Audio Playback (`NativeAudioPlayer.kt`)**:
  - Implemented Android `AudioTrack` playback in streaming mode (`MODE_STREAM`), enabling both streaming PCM chunk writing and file playback.
  - Handled `AudioManager` audio focus requests and listener events (`AUDIOFOCUS_LOSS`, `AUDIOFOCUS_LOSS_TRANSIENT`, `AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK`, `AUDIOFOCUS_GAIN`).
  - Added offline 440 Hz sine tone generator (`generateTestToneWav`) to verify speaker hardware without STT/TTS dependencies.
- [x] **Provider-Independent Expressive TTS Contract (`tts_interface.dart`)**:
  - Created provider-decoupled interface (`ExpressiveTtsProvider`) supporting emotional intonation (`VoiceEmotion`), speaking style (`SpeakingStyle`), pitch, speed, word emphasis, and pause insertion (`PauseInstruction`) for natural Tamil, Tanglish, Hindi, and English synthesis.
  - Strictly decoupled from Piper, Sherpa-ONNX, or any single TTS engine.
- [x] **Voice State Management & Mode Isolation (`voice_state_manager.dart`)**:
  - Created `companionVoiceProvider` and `aiChatVoiceProvider` ensuring complete mode isolation between Companion Mode and AI Chat Mode.
- [x] **Voice UI & Feedback (`AppVoicePanel`, `AppVoiceMicButton`)**:
  - Replaced dummy microphone control with functional mic buttons in `CompanionScreen` and `AIChatScreen`.
  - Added interactive voice panel featuring live recording indicator, elapsed duration counter, amplitude gauge bar, stop/cancel controls, and speaker test trigger.
- [x] **Verification & Test Coverage**:
  - 10 new unit/widget tests in `test/phase7_audio_foundation_test.dart` (122 total Flutter tests passing).
  - Native Kotlin unit tests in `android/app/src/test/kotlin/.../AudioFoundationApiTest.kt` passing.
  - Verified `flutter analyze` zero issues and `flutter build apk --debug` succeeded.

### Phase 7: Prompt 3 — Integrate Local Speech-to-Text (STT)
- [x] **STT Architecture & Engine Selection**:
  - Integrated `sherpa_onnx: ^2.0.1` (Sherpa-ONNX with ONNX Runtime C++ backend) alongside existing native audio pipeline.
  - Selected official Whisper Multilingual Int8 ONNX models: Whisper Tiny Int8 (`csukuangfj/sherpa-onnx-whisper-tiny`: `tiny-encoder.int8.onnx`, `tiny-decoder.int8.onnx`, `tiny-tokens.txt` ~98.8 MB, ~180 MB RAM) as default commercial offline model, and Whisper Base Int8 (~151 MB, ~350 MB RAM) as balanced option.
  - Verified commercial licensing: OpenAI Whisper weights are **MIT** licensed; Sherpa-ONNX / ONNX Runtime are **Apache 2.0** licensed. 100% commercially permissible and on-device redistributable with zero royalty fees.
- [x] **Decoupled STT Interface (`stt_interface.dart`)**:
  - Implemented provider-agnostic interface (`SttProvider`, `SttModelConfig`, `SttTranscriptionResult`, `SttLanguage`, `SttEngineStatus`) allowing hot-swapping or mock testing without coupling to any specific engine.
- [x] **Sherpa-ONNX Provider (`sherpa_stt_provider.dart`)**:
  - Implemented `SherpaSttProvider` wrapping `sherpa.readWave` and `sherpa.OfflineRecognizer` for 16 kHz mono WAV transcription.
  - Supports multi-language hint decoding (`en`, `ta`, `hi`, `auto`), cancellation flags, accurate audio/transcription duration timing, and explicit native resource cleanup (`free()`).
- [x] **Mock STT Provider (`mock_stt_provider.dart`)**:
  - Created zero-dependency mock provider for unit and widget testing without native C++ libraries, supporting English, Tamil, Hindi, and Tanglish mixed-language transcripts.
- [x] **STT Model Management & Verification (`stt_model_manager.dart`)**:
  - Managed model files, installation status, checksum definitions, and fallback storage handling.
  - Test-environment guard to bypass path_provider platform channels in hermetic widget tests.
- [x] **Voice State Workflow & Mode Isolation (`voice_state_manager.dart`, `voice_state_models.dart`)**:
  - Automatic STT trigger upon recording stop, transitioning into `VoiceRecordingStatus.previewingTranscript`.
  - Added user transcript editing (`updatePendingTranscript`), cancellation, retry, and discard.
  - `sendApprovedTranscript()` deletes the temporary WAV recording and dispatches approved text directly to the active conversation notifier (`onSendMessage`).
  - Strict mode isolation: Companion Mode and AI Chat Mode voice states remain completely segregated.
- [x] **Privacy & Memory Architecture**:
  - 100% on-device speech processing with zero cloud transmission.
  - Temporary audio recordings automatically deleted upon message send, cancel, or discard.
  - Sequential pipeline: STT runs and finishes before Gemma 4 E2B inference starts, avoiding GPU/RAM contention and keeping peak RAM well under 3.5 GB on an 8 GB device.
- [x] **Multilingual & Tanglish Strategy**:
  - Supports English (`en`), Tamil (`ta`), Hindi (`hi`), and auto-detection.
  - Tanglish speech decoded using auto language hint; editable preview box allows users to review and refine phonetic or mixed-script words before submitting to Gemma 4 E2B.
- [x] **Voice UI Panel & Screen Integration (`app_voice_panel.dart`, `companion_screen.dart`, `ai_chat_screen.dart`)**:
  - Added transcribing loading indicator with cancel button.
  - Added editable transcript preview box (`TextFormField`) with detected language badge, audio review playback button, Discard, Retry, and Send buttons.
  - Connected `onSendTranscript` in both Companion Mode and AI Chat Mode to send the message and auto-scroll to the bottom.
- [x] **Automated Tests & APK Verification**:
  - Added `test/phase7_stt_test.dart` (15 unit and widget tests covering provider lifecycle, cancellation, audio validation, multilingual decoding, Tanglish, missing model guidance, mode isolation, and UI preview).
  - All 137 Flutter tests pass with 0 failures (`flutter test`).
  - Native Kotlin unit tests pass (`gradlew.bat :app:testDebugUnitTest`).
  - `flutter analyze` reports 0 issues.
  - Built debug APK: `build\app\outputs\flutter-apk\app-debug.apk` (302 MB).

### Phase 7: Prompt 4 — Natural and Expressive Offline Text-to-Speech
- [x] **TTS Engine Research & Multi-Engine Architecture**:
  - Evaluated Piper VITS, Sherpa-ONNX, Mithi/Indic TTS, and Android Native TTS against commercial quality, memory, licensing, and multilingual criteria.
  - Implemented provider-independent multi-engine architecture routing neural VITS voices through Sherpa-ONNX (`SherpaTtsProvider`) and zero-download multilingual Indic speech (Tamil/Hindi/English) through Android OS Speech Services (`AndroidNativeTtsProvider`).
  - Strict provider decoupling: UI and coordinators talk exclusively to `ExpressiveTtsProvider` contract without hardcoding any single engine.
- [x] **Verified Commercial Licensing**:
  - Piper VITS English voices (`en_US-amy-medium`, `en_US-lessac-medium`): **MIT License**.
  - Piper VITS Hindi voice (`hi_IN-priyamvada-medium`): **MIT / Apache 2.0 License**.
  - Android Native TTS: Built-in Android OS framework capability, **100% royalty-free and permissible** for commercial distribution.
  - Sherpa-ONNX / ONNX Runtime: **Apache 2.0 / MIT License**.
- [x] **Conversational Speech Preprocessing (`TtsTextPreprocessor`)**:
  - Companion Mode: Strips raw markdown, code blocks, and emojis (preventing mechanical unicode symbol reading); expands abbreviations (`e.g.` $\rightarrow$ `for example`, `i.e.` $\rightarrow$ `that is`, `API` $\rightarrow$ `A P I`); splits text into natural sentence-sized chunks for low-latency streaming without modifying displayed chat bubbles.
  - AI Chat Mode: Summarizes code blocks (`Here is the code snippet.`), formats numbered lists/steps with natural pauses, expands abbreviations.
- [x] **Natural Expressiveness & Acoustic Prosody**:
  - Maps `VoiceEmotion` (`neutral`, `happy`, `excited`, `sad`, `calm`, `playful`, `empathetic`) and `SpeakingStyle` (`conversational`, `storytelling`, `informative`, `formal`) to VITS acoustic parameters (`speed`, `lengthScale`, `noiseScale`, `noiseScaleW`).
- [x] **Native Android TextToSpeech (`NativeAndroidTts.kt`, `AudioPlatformChannel.kt`)**:
  - Offline-only Android `TextToSpeech` integration (`KEY_FEATURE_NETWORK_SYNTHESIS = false`).
  - Full native speech synthesis support for Tamil (`ta-IN`), Hindi (`hi-IN`), and English (`en-US`/`en-IN`).
- [x] **Streaming & Sentence Playback Pipeline (`TtsService`, `AudioPlaybackService`)**:
  - Sentence-chunked progressive synthesis and playback.
  - Seamless pause, resume, stop, and cancellation.
  - Automatic interruption: starting microphone recording immediately halts TTS playback.
- [x] **Voice Personality & Mode Isolation (`companionVoiceConfigProvider`, `aiChatVoiceConfigProvider`)**:
  - Companion Mode: Warm, conversational, playful Aria (`aria_warm`).
  - AI Chat Mode: Clear, articulate, neutral Assistant (`assistant_clear`).
  - Strict mode isolation: Voice configs and active speech states do not cross between modes.
- [x] **Memory Management (8 GB RAM target)**:
  - Only ONE voice model loaded in RAM at any given time (~120 MB RAM).
  - Unload model capability (`unloadModel()`).
  - Memory coordination: TTS never runs simultaneously with STT recording.
- [x] **UI Integration**:
  - `AppChatBubble`: Added "Listen" / "Stop" button on AI and Companion message bubbles.
  - `AppVoicePanel`: Added active Speaking Indicator bar with stop button.
  - `VoiceSettingsSheetContent` (`app_voice_settings_sheet.dart`): Bottom sheet for voice catalog selection, speed slider, pitch slider, emotion picker, voice preview test button, and auto-speak toggle.
- [x] **Automated Tests & APK Verification**:
  - Added `test/phase7_tts_test.dart` (15 tests covering preprocessor, catalog, MockTtsProvider, AndroidNativeTtsProvider, TtsService, mode isolation, speech lifecycle, cancellation, and UI widgets).
  - All 152 Flutter tests pass with 0 failures (`flutter test`).
  - Native Android Kotlin unit tests pass (`gradlew.bat :app:testDebugUnitTest`).
  - `flutter analyze` reports 0 issues.
  - Built debug APK: `build\app\outputs\flutter-apk\app-debug.apk`.

### ARIA Phase 1: Conversational Intelligence
- [x] **Multilingual Conversation Intelligence & Dialect Adaptation (`lib/core/ai/language_style_detector.dart`)**:
  - Built offline, pure-Dart conversational dialect detector `LanguageStyleDetector` supporting 5 distinct language styles:
    1. **Tanglish** (Tamil written in English letters / mixed with English) — **HIGHEST PRIORITY**.
    2. **Tamil script** (Native தமிழ் Unicode `[\u0B80-\u0BFF]`).
    3. **English** (Standard natural conversational English).
    4. **Hindi script** (Native हिन्दी Devanagari Unicode `[\u0900-\u097F]`).
    5. **Hinglish** (Hindi written in English letters / mixed with English).
  - Implemented comprehensive lexical dictionaries, colloquial particles (`da`, `di`, `machan`, `mapla`, `pa`, `aiyo`, `seri`, `super da`, `bhai`, `yaar`, `accha`), multi-word idioms (`enna panra`, `bore adikuthu`, `innaiku college`, `feeling tired`, `kya chal raha hai`), and morphological suffix detection (`...kku`, `...oda`, `...itu`, `...chu`, `...lam`).
  - Added conversational style continuity: short neutral acknowledgments ("ok", "super", "haha", "sure", "done") inherit the active conversation's dialect style without abruptly falling back to English.
  - Seamless turn-by-turn language switching support without manual language toggle or background translation.
- [x] **Companion Mode Personality & Prompt Architecture (`lib/core/ai/companion_system_prompt.dart`)**:
  - Emphasized warm, empathetic, witty, and lovable friend persona.
  - Added explicit few-shot conversational examples in Tanglish:
    - `"Enna panra?"` $\rightarrow$ `"Naan un kooda pesitu iruken! Nee enna panra?"`
    - `"Innaiku college poitiya?"` $\rightarrow$ `"Aama! Innaiku college epdi irundhuchu?"`
    - `"I'm feeling tired da"` $\rightarrow$ `"Aiyo, romba tired ah? Konjam rest edu da!"`
    - `"Bore adikuthu enna panlam?"` $\rightarrow$ `"Aiyo bore adikidha? Namma edhavadhu fun ah pesalama, illa oru nalla movie recommend pannava?"`
  - Strict Negative Constraints: Never use robotic customer-support phrases (`"How can I assist you today?"`, `"As an AI assistant"`).
  - Strict Name Rule: Never repeat the user's name mechanically in every message; address naturally like close friends.
  - Strict Conciseness Rule: Casual greetings and short check-ins receive brief, lively responses (1–3 sentences).
- [x] **AI Chat Mode Technical & Business Assistance (`lib/core/ai/ai_chat_system_prompt.dart`)**:
  - Structured, capable general-purpose assistant for programming, engineering, math, startup/business ideas, and exams.
  - Fluent multilingual explanations: explains code and business models in Tanglish/Hinglish while retaining standard English technical terminology and clean markdown code blocks.
  - Strict Mode Isolation: zero companion playful persona, zero roleplay, zero companion slang ("da/machan").
- [x] **Dynamic Inference Pipeline & Token Budget (`mode_chat_state.dart`, `ContextBudgetManager`)**:
  - Dynamically detects the turn's language style from user query and recent history before prompt creation.
  - Injects `[Language Directive: ...]` guidance into engine prompts right before conversation history and user query.
  - Integrates approved long-term memories safely without token budget overflow under Gemma 4 E2B's 4,096-token hardware ceiling.
  - Preserves user input text 100% unaltered in chat messages and local database.
- [x] **Deterministic Test Suite (`test/aria_multilingual_intelligence_test.dart`)**:
  - 11 comprehensive automated tests covering:
    - Scenario A: Tanglish casual conversation & directives.
    - Scenario B: Native Tamil script detection & guidance.
    - Scenario C: English conversation & friend guidelines.
    - Scenario D: Native Hindi script detection & guidance.
    - Scenario E: Hinglish conversation & guidance.
    - Scenario F: Mid-conversation language switching turn-by-turn.
    - Scenario G: Casual slang & short continuation style inheritance.
    - Scenario H: Technical programming questions in Tanglish (AI Chat Mode).
    - Scenario I: Business ideas in Tanglish (AI Chat Mode).
    - Scenario J: Strict mode isolation (Companion vs AI Chat).
    - Scenario K: Context budget, memory builder, and end-to-end Notifier inference flow.
  - All 163 Flutter tests passing (`flutter test`).
  - Native Android Kotlin unit tests passing (`gradlew.bat :app:testDebugUnitTest`).
  - `flutter analyze` reports 0 issues.
  - Debug APK built: `build\app\outputs\flutter-apk\app-debug.apk` (302 MB).

### ARIA Phase 1: Prompt 1.1 — Multilingual Conversation Quality Fix
- [x] **Root Cause Investigation of Hardware Test Failures**:
  - **Problem A (Failure to follow explicit language instructions)**: User requests with explicit instructions (e.g. `hey what the fuck i want thirukural in tamil language`, `எனக்குத் தமிழில் திருக்குறள் சொல்லு.`) resulted in English apologies or filler. Found that `LanguageStyleDetector` mapped `"tamil"` or `"in tamil"` to Tanglish instead of native Tamil script, and the English system prompt preamble declared English as the primary default. Furthermore, Gemma apologized for profanity instead of fulfilling the request.
  - **Problem B (Tanglish detection failure & English fallback)**: User queries like `yenna tamil thirukural list pandriya` were falling back to English because key high-frequency Tanglish verbs/question words (`yenna`, `pandriya`) were missing from `_tanglishLexicon`, causing the vocabulary ratio to skew toward English.
  - **Problem C (Repeated responses on short continuation messages)**: User sending `tell`, `continue`, or `more` caused Aria to echo the previous response verbatim. Traced to LiteRT-LM's native `Conversation` session key caching past turns while `ContextBudgetManager` also injected conversation history into the prompt (quadratic repetition). Additionally, continuation intents did not link back to the preceding substantive user request.
  - **Problem D (Unnecessary follow-up stalling questions)**: Aria responded with canned stalling questions (e.g. asking which Thirukkural or how to help) instead of directly reciting the verse or answering the question. Traced to the system prompt instructing Gemma to "Ask natural, relevant follow-up questions to keep conversations engaging".
- [x] **Language Priority Hierarchy & Lexicon Overhaul (`lib/core/ai/language_style_detector.dart`)**:
  - Implemented 4-tier language priority hierarchy:
    1. **Explicit Language Instruction** in current message (`detectExplicitInstruction`): regex matching patterns like `in tamil`, `tamil la`, `speak in english`, `hindi mein batao`, `tanglish la pesu`. Directs strictly to target dialect regardless of other token counts.
    2. **Script / Lexical Detection** in current message: native Tamil script (`[\u0B80-\u0BFF]`), native Devanagari script (`[\u0900-\u097F]`), Tanglish lexicon, Hinglish lexicon.
    3. **Continuation / Short Message Context Inheritance** (`isContinuationIntent`): keywords like `tell`, `continue`, `next`, `yes`, `more`, `sollu`, `batao`, `padu` inherit the language style of the preceding substantive request.
    4. **Default Language Fallback**: Defaults cleanly without hardcoded English bias.
  - Expanded Tanglish lexicon with phonetic variations: `yenna`, `enna`, `pandriya`, `pannu`, `solra`, `thirukural`, `thirukkural`, `kural`, `kavithai`, `thamizh`, `kooda`, `irukken`, etc.
  - Added English stopword disambiguation to eliminate false positives in Hinglish/Tanglish detection.
- [x] **System Prompt Hardening (`lib/core/ai/companion_system_prompt.dart`, `ai_chat_system_prompt.dart`)**:
  - **Direct Answer Rule**: When user asks for a Thirukkural, poem, story, quote, fact, or definition, provide it immediately in the first response without stalling or asking unnecessary clarifying questions.
  - **No Canned Apologies Rule**: Never apologize repeatedly or lecture the user about frustration, tone, or profanity; remain calm, warm, and immediately answer the core request.
  - **No Stalling Follow-up Rule**: Eliminate generic "What else would you like to know?" questions when a direct answer is demanded.
  - Mode-specific active turn language instructions placed dynamically at the highest attention position in prompt construction.
- [x] **Continuation & Repetition Guard Pipeline (`lib/core/ai/mode_chat_state.dart`, `context_budget_manager.dart`)**:
  - Added continuation intent resolution: When `isContinuationIntent` triggers on a short turn (`tell`, `continue`), `ModeChatState` inspects recent conversation history, retrieves the previous substantive user request, and injects `[Continuation Directive: User previously asked for '...'. Continue or fulfill this request directly.]`.
  - Added repetition guard: Detects previous assistant response and injects `[Repetition Guard: Do NOT repeat the previous response verbatim.]`.
  - Isolated LiteRT-LM conversation session keys (`$aiModeId:$activeConversationId:$assistantMsgId`), preventing native C++ KV-cache accumulation and eliminating duplicate turn history in prompt generation.
  - Re-positioned `[Guidance: ...]` in `ContextBudgetManager` to immediately precede `User: ${userQuery}` so Gemma prioritizes the active turn directive over older history.
  - Fixed non-ASCII character stripping in `MemoryRetriever.dart` (`_tokenize`), enabling accurate Unicode Indic text matching.
- [x] **Comprehensive Quality Test Suite (`test/aria_multilingual_quality_test.dart`)**:
  - Added 12 rigorous automated tests covering all 12 reported edge cases and failure modes:
    1. Explicit Tamil instruction with frustration/profanity $\rightarrow$ Tamil script.
    2. Explicit Tamil script request $\rightarrow$ Tamil script.
    3. Tanglish request with colloquial syntax (`yenna tamil thirukural list pandriya`) $\rightarrow$ Tanglish.
    4. Short continuation message (`tell`) inherits context and generates substantive continuation without repeating.
    5. Direct answer directive prevents stalling follow-up questions.
    6. Mid-conversation language switch from Tamil to English.
    7. Hindi query with Devanagari script $\rightarrow$ Hindi script.
    8. Hinglish query $\rightarrow$ Hinglish style.
    9. Repetition guard and session isolation on repeated short prompts.
    10. AI Chat mode technical Tanglish explanation with clean code block.
    11. AI Chat mode business concept explanation in Tanglish.
    12. Preserved memory retrieval with Tamil Unicode text.
- [x] **Verification**:
  - All 175 Flutter tests passing (`flutter test` across entire project).
  - Native Android Kotlin unit tests passing (`gradlew.bat :app:testDebugUnitTest`).
  - `flutter analyze` reports 0 issues.
  - Debug APK built successfully: `build\app\outputs\flutter-apk\app-debug.apk` (302 MB / 316,783,463 bytes).

---

## 5. Pending Fixes & Physical Verification

1. **137-page PDF token overflow:** Retest the document chunking and token-budget implementation on a physical device.
2. **Video understanding:** Physical-device inference for keyframe analysis still needs verification on hardware.
3. **Document and video physical testing:** Both remain pending until tested on a physical Android device.
4. **Companion visual memory physical testing:** Verify photo sharing and visual memory approval/recall with live Gemma 4 E2B inference on hardware.
5. **Native audio capture and playback physical testing:** Test microphone recording, speaker playback, and audio focus ducking/pause on physical Android hardware.
6. **Local STT offline voice recognition physical testing:** Test Tamil, Tanglish, Hindi, and English transcription accuracy with real microphone input on a physical Android device.
7. **Local TTS natural speech synthesis physical testing:** Test speech naturalness, emotional tone, and Tamil/Hindi/English pronunciation on physical Android hardware.

---

## 6. Pending & Deferred Tasks (Phase 7 & Beyond)

- [ ] **Phase 6 Physical Hardware Verification**: Execute physical-device tests for Prompt 3 (137-page PDF & TXT), Prompt 4 (MP4/MOV video keyframes), and Prompt 5 (Companion visual memory).
- [ ] **Phase 7 Prompt 2 Physical Hardware Verification**: Verify microphone recording and AudioTrack speaker playback on a physical Android device.
- [ ] **Phase 7 Prompt 3 Physical Hardware Verification**: Verify offline Whisper/Sherpa-ONNX transcription on a physical Android device.
- [ ] **Phase 7 Prompt 4 Physical Hardware Verification**: Verify offline Piper VITS and native Android TTS speech quality on a physical Android device.
- [ ] **Phase 7 Prompt 5**: Conversational Voice Pipeline & Persona Integration.
