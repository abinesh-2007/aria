# Known Issues — AI Companion

**Last Updated**: 2026-11-17  
**Phase**: Phase 6: Multimodal AI Capabilities — Critical Bug Fix: Gemma 4 Image Inference  

---

## 1. Resolved Issues

| Issue ID | Component | Description | Resolution | Status |
| :--- | :--- | :--- | :--- | :--- |
| **BUG-P6-001** | Multimodal Vision Inference | Physical device runtime error: `PlatformException(INFERENCE_ERROR, Status Code: 3, Message: Vision executor should not be null, please TryLoadingVisionExecutor() first)`. Occurred when submitting images in Companion and AI Chat modes. | **Resolved**: Root cause diagnosed via LiteRT-LM 0.19.0 bytecode disassembly. `EngineConfig` previously omitted `visionBackend`, `maxNumImages`, and `cacheDir`, leaving C++ `vision_executor_` unallocated. Fixed by checking `ModelInfo.from(modelPath).inputModalities().vision` and `supportedBackends(Modality.VISION)`, configuring `EngineConfig(visionBackend = ...)`, implementing a GPU -> CPU -> Text-only fallback cascade with Mutex synchronization, discrete lifecycle tracking (`ModelLoading`, `TextReady`, `VisionInitializing`, `VisionReady`, `VisionFailed`, `ModelUnloading`), and Flutter-side readiness guards. | **Resolved & Tested** |
| **BUG-P6-002** | PDF Document Retrieval & Token Overflow | Physical device error when attaching a 137-page PDF: `Input token ids are too long. Exceeding the maximum number of tokens allowed: 5486 >= 4096`. Additionally, unloaded model state silently cleared attached PDFs and composer draft. | **Resolved**: Replaced brute-force page dumping with page-aware text chunking (`DocumentChunk`, 1,000–1,400 chars, heading detection) and hierarchical retrieval in `DocumentContextRetriever` (specific page routing, unit/chapter scoring with question boosts, comparative query splitting, and representative unit sampling with explicit coverage notice). Created centralized `ContextBudgetManager` that strictly caps prompt components under `maxEffectiveInputTokens = 3384`, dynamically shedding oldest history turns and excess chunks to guarantee headroom for 512 reserved output tokens. Guarded model readiness in `ModeChatState.sendMessage` so pending attachments and text drafts are never cleared when model is unloaded. Intercepted native token overflow exceptions in `GemmaLocalAiEngine.kt` to reset native conversation session and display friendly guidance instead of raw C++ exceptions. | **Resolved & Tested** |

---

## 2. Active & Monitored Notes

| Issue ID | Severity | Component | Description | Workaround / Resolution |
| :--- | :--- | :--- | :--- | :--- |
| KI-P6-001 | Note (Hardware & Token Guard) | PDF Document Processing | Scanned PDF page rendering is capped at max 3 pages per document (`maxScannedPagesToRender = 3`). | Each rendered page consumes 256 vision tokens in Gemma 4 E2B. Capping at 3 pages ensures total vision tokens remain within safe budgets (≤ 768 tokens) and prevents high memory consumption on devices with 6 GB RAM. |
| KI-P6-002 | Note | PDF Security | Password-protected / encrypted PDF files are rejected upfront with a clear `DocumentProcessingException.passwordProtected()` message. | Expected behavior. Users are advised to provide an unencrypted PDF for local on-device analysis. |
| KI-DL-001 | Advisory (OS Policy) | Background Download | If a user explicitly selects "Force Stop" in Android OS Application Settings, Android terminates all application processes including foreground services. | By design in Android OS; the download state is persisted in SharedPreferences and the partial `.part` file is kept, allowing the user to resume seamlessly upon reopening the application. |
| KI-P5-001 | Note | Memory System | Memory-augmented prompt responses and deterministic memory extraction are verified via automated test suites. | All memory operations, privacy filtering, approval workflows, conflict resolution, and relevance ranking are 100% local and automated. |
| KI-P2-001 | Low (Advisory) | Dependencies | Transitive packages report newer versions on pub.dev (e.g. go_router 18.x, riverpod 3.5.0). | Kept at pinned, verified stable versions compatible with Flutter 3.38.9 to guarantee toolchain stability. |
| KI-P3-001 | Note (Hardware Req) | Local AI Runtime | Gemma 4 E2B Int4 model weights require ~2.4 GB flash storage and ~2.5–3.2 GB working RAM during active inference. | Physical test devices should have at least 6 GB total system RAM (8 GB+ recommended) to prevent Android Low Memory Killer (LMK) from reclaiming app heap. |
| KI-P3-002 | Note (Model Staging) | Model Storage | Official `.litertlm` model file can be downloaded directly inside Model Manager or pushed via ADB to the app's private files directory. | ADB push command: `adb push gemma-4-E2B-it.litertlm /data/data/com.aicompanion.app.ai_companion/files/models/`. |
| KI-P2-003 | Note | Hardware & Voice | Microphone button, robot wave gestures, and BLE pairings remain UI demonstrations. | Expected behavior; native BLE communication and speech engines will be wired in Phases 6 and 7. |
