# Technical Decisions — AI Companion

This document tracks foundational architectural, library, and platform decisions made during Phase 1 and Phase 2.

---

## 1. Feature-Based Architecture with Clean Boundaries

### Decision
Organize the codebase into four high-level domains:
1. `lib/app/`: Application-level bootstrapping, routing (`GoRouter`), and visual design tokens (`AppTheme`, `AppColors`).
2. `lib/core/`: Foundation services, structured logging (`AppLogger`), error handling (`GlobalErrorHandler`, `AppException`), constants, and abstract hardware/AI service contracts.
3. `lib/features/`: Isolated feature modules (`home`, `companion`, `ai_chat`, `ai_models`, `memory`, `robot`, `voice`, `contacts`, `ai_tools`, `settings`, `onboarding`, `navigation`).
4. `lib/shared/`: Cross-cutting reusable UI elements (`AppButton`, `AppCard`, `AppChatBubble`, `AppTextField`, `AppStatusBadge`, `AppConfirmDialog`, `AppEmptyState`, `AppLoadingIndicator`), common models, and shared providers.

### Rationale
- AI companion robotics applications integrate complex, heterogeneous subsystems: edge AI runtimes, Bluetooth Low Energy protocols, audio pipelines, computer vision, and cloud synchronization.
- Feature folders prevent coupling between distinct domains (e.g., changes to Gemma inference models will not destabilize robot servo communication).
- Modular contracts allow mock implementations during testing and seamless swapping of native Android plugins.

---

## 2. StatefulShellRoute for Bottom Navigation

### Decision
Utilize `GoRouter`'s `StatefulShellRoute.indexedStack` with independent `StatefulShellBranch` trees for the 5 main destinations (Home, Companion, AI Chat, Tools, Contacts).

### Rationale
- `indexedStack` preserves state, scroll positions, and text input drafts across tab switches without reloading screens or losing chat progress.
- Modal screens (`/models`, `/settings`, `/settings/profile`, `/settings/companion`) are declared outside the shell using `parentNavigatorKey: rootNavigatorKey` to smoothly overlay the bottom navigation bar.

---

## 3. Dark Theme as Default Material 3 Surface

### Decision
Set `ThemeMode.dark` as default in `ThemeModeNotifier`, while offering full Light and System theme toggling via `themeModeProvider`.

### Rationale
- Physical AI companions and robotics dashboards are frequently operated in ambient/low-light living environments.
- Deep dark slate surfaces (`#0B0F17` background, `#111827` surface) minimize battery drain on OLED screens and provide high contrast for technical and companion status indicators.

---

## 4. Modern Riverpod 3.x Notifier Architecture

### Decision
Adopt `flutter_riverpod` (v3.3.2) utilizing `Notifier` and `NotifierProvider` across all feature controllers:
- `themeModeProvider`: `ThemeModeNotifier`
- `currentUserProvider`: `CurrentUserNotifier`
- `companionChatProvider`: `CompanionChatNotifier`
- `aiChatProvider`: `AIChatNotifier`
- `contactsProvider`: `ContactsNotifier`
- `modelManagerProvider`: `ModelManagerNotifier`
- `onboardingCompletedProvider`: `OnboardingCompletedNotifier`

### Rationale
- Eliminates boilerplate and avoids deprecated `StateNotifier` / `StateProvider` patterns.
- Enables synchronous state reads and pure unit testing without requiring Flutter widget harnesses.

---

## 5. UI Demonstration States & Clear Mock Identification

### Decision
All Phase 2 interactive features (companion simulated responses, model weight download progress, attachment picker, and contact additions) are explicitly labelled as demonstrations (`isSimulated: true`, "Mock Demo", "Phase X Preview").

### Rationale
- Conforms to product requirements: provides a complete tactile preview of the application without pretending that on-device Gemma weights or external BLE servos are operational before their respective phases.

---

## 6. Official LiteRT-LM Android SDK for Gemma 4 E2B Inference

### Decision
Integrate Google's official `com.google.ai.edge.litertlm:litertlm-android:0.19.0` Android runtime rather than generic GGUF, llama.cpp, or TFLite converters.

### Rationale
- Gemma 4 E2B is an edge model architecture (~2.3B parameter footprint) optimized by Google with Per-Layer Embeddings and quantized into `.litertlm` bundle files.
- LiteRT-LM provides Google's production C++ inference engine with first-class CPU (XNNPACK) and GPU (OpenCL/Vulkan) acceleration specifically tailored for Gemma architectures.
- It exposes coroutine-based `Flow<String>` token streaming, stateful conversation management, and native memory tracking.

---

## 7. Native Kotlin Platform Channels over Experimental Dart FFI

### Decision
Implement local AI inference in native Kotlin (`GemmaLocalAiEngine` and `GemmaPlatformChannel`), communicating with Flutter via standard `MethodChannel` (`com.aicompanion.app/ai_engine`) and `EventChannel` (`com.aicompanion.app/ai_stream`).

### Rationale
- The Dart `litertlm` wrapper on pub.dev enforces Dart SDK `>=3.12.1`, which is incompatible with current Flutter 3.38.9 (Dart 3.10.8).
- Google's official Android SDK is distributed as an AAR containing precompiled `.so` shared libraries. Wrapping it natively in Kotlin gives direct access to Android's memory management (`Debug.getNativeHeapAllocatedSize()`), file system storage (`StatFs`), and Kotlin Coroutine dispatchers (`Dispatchers.IO`).
- Flutter tests run cleanly on desktop/CI environments by falling back to mock runtime contracts without failing on missing Android JNI symbols.

---

## 8. Kotlin Compiler Metadata Flag for Toolchain Interoperability

### Decision
Add `freeCompilerArgs.add("-Xskip-metadata-version-check")` to `kotlin.compilerOptions` in `android/app/build.gradle.kts`.

### Rationale
- LiteRT-LM 0.19.0 was built using Kotlin 2.4 compiler metadata.
- The project toolchain utilizes Kotlin 2.2.20 with Android Gradle Plugin 8.11.1. Passing `-Xskip-metadata-version-check` instructs the Kotlin compiler to read LiteRT-LM's binary metadata safely without requiring an aggressive upgrade of the entire project toolchain.

---

## 9. Atomic Model Weight Downloader with Integrity Protection

### Decision
Implement `ModelDownloader` to stream HTTP chunks into a `.part` temporary file before atomically renaming to `gemma-4-E2B-it.litertlm` upon 100% completion.

### Rationale
- 2.4 GB model downloads can be interrupted by network drops or app restarts.
- Writing directly to the target model path would lead to corrupted, unmountable model files that crash the native LiteRT engine during loading.
- Temporary `.part` files prevent partial weight files from ever being indexed by `ModelStorageManager`.

---

## 10. Honest Local Runtime Policy

### Decision
When model weights are not loaded into memory or not installed, the application explicitly reports "Model not loaded" with action links to the Model Manager, refusing to fake AI responses.

### Rationale
- Guarantees true edge AI integrity and transparency for testing and production deployment on physical companion robots.

---

## 11. Two-Mode Prompt & Context Isolation Architecture (Phase 4)

### Decision
Separate prompt construction (`AiPromptManager`, `CompanionSystemPrompt`, `AiChatSystemPrompt`), context truncation (`ContextManager`), and local conversation persistence (`LocalConversationRepository`) by `AiMode` (`companion` vs `aiChat`).

### Rationale
- Companion Mode requires playful, warm, personality-driven phrasing with multilingual support (English, Tamil, Tanglish, Hindi), whereas AI Chat Mode requires structured, technical, professional responses unaffected by companion personality presets.
- Storing histories in separate files (`companion_conversations.json` and `ai_chat_conversations.json`) guarantees zero cross-mode leakage across app restarts and mode switches.
- `ContextManager` enforces an oldest-first truncation budget (`maxContextChars = 4800`, `maxHistoryMessages = 12`) while always preserving the mode's system prompt and latest user turn.

---

## 12. Session-Scoped LiteRT-LM Conversation Switching on a Shared Engine

### Decision
Pass `sessionKey` (`modeId:conversationId:systemPromptHash`) and `systemPrompt` to `GemmaLocalAiEngine`, recreating only the lightweight `Conversation` object on the already-loaded `Engine` when switching modes or sessions.

### Rationale
- Reloading the 2.4 GB `.litertlm` `Engine` on every tab switch between Companion Mode and AI Chat Mode would introduce multi-second latency and memory spikes.
- Keeping a single `Engine` in RAM while swapping only the active `Conversation` preserves memory on 6 GB devices and prevents KV-cache prompt/context bleeding between modes.
- When `runtime.activeSessionKey != sessionKey`, Flutter's `ContextManager` prepends the truncated recent turns for the target mode so context is seamlessly restored upon switching back.

---

## 13. Three-Layer Local Memory & Privacy-First Persistence (Phase 5)

### Decision
Implement `lib/core/memory/` using private JSON persistence (`memory_store.json` with `schemaVersion: 1`, safe migration, and corrupted-record skipping) rather than adding heavy native SQLite/vector database dependencies before physical-device benchmarking.

### Rationale
- Avoids unnecessary third-party binary bloat while keeping storage 100% local, inspectable, and zero-dependency.
- `MemoryItem.tryFromJson` gracefully discards malformed entries without crashing app startup.
- Deterministic `MemoryExtractor` + `SensitiveContentFilter` ensures memory extraction, duplicate detection, and conflict linking (`conflictWithId` -> `MemoryRevision`) work reliably even when the Gemma 4 E2B weights are unloaded.
- `MemoryRetriever` enforces strict mode-scope isolation (`companionOnly` vs `aiChatOnly` vs `shared`) and `maxItems`/`maxMemoryChars` budgets so prompts remain compact.

---

## 14. Native Android Foreground Service for Large Model Downloads

### Decision
Implement `ModelDownloadService` as an Android native `ForegroundService` with `foregroundServiceType="dataSync"` and ongoing notification controls, communicating with Flutter via `MethodChannel` (`com.aicompanion.app/model_download`) and `EventChannel` (`com.aicompanion.app/model_download_stream`).

### Rationale
- **Android Background Execution Limits**: Ordinary Dart background tasks or isolate HTTP clients are throttled or killed by Android's Low Memory Killer / Doze Mode when the user locks the phone, presses Home, or switches apps.
- **Foreground Service Guarantee**: Declaring `android:foregroundServiceType="dataSync"` with a persistent notification gives the download process foreground priority on Android 8.0 (API 26) through Android 15/16 (API 34–36), allowing uninterrupted multi-gigabyte transfers (~2.4 GB).
- **Resumable HTTP Range Streaming**: When interrupted or paused, the service retains the `.part` file and issues `Range: bytes={existingBytes}-` requests. Servers returning HTTP 206 (Partial Content) allow resuming without wasting user bandwidth.
- **Persistent State Store**: `DownloadStateStore` (`SharedPreferences`) tracks downloaded bytes, total bytes, status, speed, and ETA independently of Flutter, allowing the UI to instantly recover and display real download progress after app restarts.
- **Connectivity & Wi-Fi Management**: `ConnectivityManager.NetworkCallback` automatically pauses and transitions to `WAITING_FOR_NETWORK` when Wi-Fi is lost with Wi-Fi only mode enabled, and seamlessly resumes when connectivity returns.
