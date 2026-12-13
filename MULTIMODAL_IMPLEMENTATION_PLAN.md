# Multimodal Implementation Plan: AI Companion

**Document Version**: 1.0.0  
**Phase**: Phase 6 — Multimodal AI Capabilities  
**Status**: Implementation Roadmap & Phased Architecture Plan  
**Target Runtime**: Google LiteRT-LM Android SDK `0.19.0` (`com.google.ai.edge.litertlm:litertlm-android:0.19.0`)  
**Target Model**: `gemma-4-E2B-it.litertlm` (PLE Architecture, Int4 Quantized, On-Device Vision Transformer)  

---

## 1. Overview & Phased Roadmap

Phase 6 introduces multimodal perception to our Android AI Companion. To ensure stability, zero regressions, and strict adherence to memory limits, the implementation is divided into four dedicated, sequential prompts following this architecture phase:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│ PHASE 6 EXECUTION ROADMAP                                                   │
├─────────────────────────────────────────────────────────────────────────────┤
│ Prompt 1: Multimodal Capability Audit and Architecture Design [COMPLETED]   │
│   ├── Factual bytecode verification of LiteRT-LM 0.19.0                     │
│   ├── Memory & OOM risk evaluation for 8 GB Android devices                 │
│   ├── Complete abstract contract design & processing pipeline specification │
│   └── Verification of zero regressions across Phase 1–5 codebase            │
├─────────────────────────────────────────────────────────────────────────────┤
│ Prompt 2: Image Understanding Pipeline (Camera, Gallery & Visual Dialogue)  │
│           [COMPLETED]                                                       │
│   ├── Image selection (Camera & Gallery) with EXIF privacy stripping        │
│   ├── Normalization & downscaling engine (max 768px, JPEG 85)               │
│   ├── Native Kotlin bridge: Contents.of(Content.ImageFile) streaming        │
│   ├── Dual-mode integration: AI Chat visual analysis vs Companion photos    │
│   └── UI Attachment preview bar, thumbnail chips & dismiss actions          │
├─────────────────────────────────────────────────────────────────────────────┤
│ Prompt 3: Document Processing (PDF & Plain Text Ingestion) [NEXT - PENDING] │
│   ├── Local text extraction for digital PDFs, Markdown, TXT, and JSON       │
│   ├── Scanned PDF detection & key page rasterization to vision images       │
│   ├── Token budget guarding (12,000 char / ~3,000 token context limit)      │
│   └── AI Chat collapsible document viewer & source citation headers         │
├─────────────────────────────────────────────────────────────────────────────┤
│ Prompt 4: Video Frame Sampling (Temporal Keyframe Extraction)               │
│   ├── Video file probe & 120-second duration gatekeeper                     │
│   ├── Native Android MediaMetadataRetriever keyframe extractor (1–4 frames) │
│   ├── Frame normalization (512x512) & chronological prompt synthesis        │
│   └── Automatic private cache cleanup upon response completion              │
├─────────────────────────────────────────────────────────────────────────────┤
│ Prompt 5: Companion Visual Integration & Visual Memory                      │
│   ├── Multimodal integration with Phase 5 Three-Layer Memory System         │
│   ├── Visual memory extraction (remembering pets, friends, drawings)        │
│   ├── Emotionally expressive visual prompts (English, Tamil, Tanglish)      │
│   └── End-to-end integration verification on physical device                │
└─────────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Detailed Prompt Breakdowns

### Prompt 2: Image Understanding Pipeline
*Focus: Still images from camera and gallery; native LiteRT-LM vision integration.*

- **Scope & Objectives**:
  1. Add vetted image acquisition dependencies (`image_picker` or Android intent bridge).
  2. Implement `ImageProcessor` in Dart:
     - EXIF privacy scrubbing (removing GPS coordinates and device serials).
     - Bilinear downscaling to 768px maximum dimension (clamps peak bitmap RAM to < 3 MB uncompressed).
     - Quality 85 JPEG compression into `cache/multimodal_images/`.
  3. Extend `GemmaLocalAiEngine.kt` and `GemmaPlatformChannel.kt`:
     - Implement `executeMultimodalStream(prompt, imagePaths)` method.
     - Construct `Contents.of(Content.ImageFile(path), Content.Text(prompt))`.
     - Stream tokens via EventChannel.
  4. Extend `GemmaEngine.dart` and `AiRuntimeService`:
     - Add `generateMultimodalStream(MultimodalRequest request)`.
  5. UI Implementation:
     - Attachment preview strip in `AiChatScreen` and `CompanionScreen`.
     - Camera capture button and Gallery picker button.
     - Image removal chip before sending.
     - Render user image thumbnails in chat message bubbles.
  6. Mode Differences:
     - AI Chat Mode: Allows up to 3 images per turn for comparison / multi-chart queries.
     - Companion Mode: Allows 1 photo per turn; prompts for warm, natural reaction.

---

### Prompt 3: Document Processing
*Focus: PDF parsing, plain text files, and scanned page rasterization.*

- **Scope & Objectives**:
  1. Add vetted document parser dependency or implement native Android `PdfRenderer` bridge.
  2. Implement `DocumentProcessor`:
     - File type detector (.pdf, .txt, .md, .csv, .json).
     - Direct text reader for plain text files.
     - Digital PDF text extractor with page chunking (`Page 1`, `Page 2`).
     - Scanned PDF fallback detector: if text output < 50 chars, rasterize first 1–3 pages as 768px JPEG images.
  3. Budget Enforcer:
     - Truncate extracted document text at 12,000 characters (~3,000 tokens) to ensure room for Gemma's response.
     - Prepend structured document header `[Document: filename (N pages)]`.
  4. UI Implementation:
     - Document attachment chip in `AiChatScreen`.
     - Collapsible document preview accordion showing extracted text preview.
     - Disabled in Companion Mode with friendly diversion ("Let's review documents in AI Chat!").

---

### Prompt 4: Video Frame Sampling
*Focus: Short video clip understanding via chronological keyframes.*

- **Scope & Objectives**:
  1. Add native video probe via `MediaMetadataRetriever` in Kotlin.
  2. Implement `VideoFrameExtractor`:
     - Enforce 120-second maximum duration limit.
     - Sampling schedule:
       - < 15s: 2 frames (25%, 75%).
       - 15s–60s: 3 frames (15%, 50%, 85%).
       - 60s–120s: 4 frames (10%, 35%, 65%, 90%).
     - Scale each frame to 512×512 pixels.
     - Store in `cache/video_frames/{sessionId}/`.
  3. Temporal Prompt Construction:
     - Inject timestamps: `[Keyframe 1 at 00:04]`, `[Keyframe 2 at 00:18]`.
  4. Lifecycle & Storage Cleanup:
     - Register `dispose()` hook ensuring all frames in `cache/video_frames/{sessionId}/` are wiped immediately when generation completes or user navigates away.

---

### Prompt 5: Companion Visual Integration & Visual Memory
*Focus: Personal memory formation from shared visual experiences.*

- **Scope & Objectives**:
  1. Integrate visual events into Phase 5 Local Memory Architecture:
     - `FactCategory.preference` or `FactCategory.relationship` memory extraction from photos.
     - Example: User shares photo of their golden retriever -> AI proposes memory fact: "User has a golden retriever named Leo" -> stored in `local_memories.db` after consent.
  2. Persona Tuning:
     - Companion reacts with affection, humor, or empathy rather than analytical OCR.
     - Multilingual prompt support: Natural English, Tamil, and Tanglish ("Enna azhaga irukku!", "Aww, romba cute-ah irukku!").
  3. End-to-End Validation:
     - Regression tests across all 5 phases.
     - Memory persistence verification with attached visual context.

---

## 3. Dependency Selection & Compatibility Evaluation

To maintain zero Gradle build breaks and avoid NDK conflicts, all potential dependencies are evaluated against our exact toolchain:
- **Flutter**: 3.38.9
- **Kotlin**: 2.2.20
- **Android SDK**: 36.0.0
- **Java**: 21 (JBR)
- **Min Android SDK**: 26 (Android 8.0 Oreo)

| Candidate Dependency | Purpose | Compatibility Assessment | Recommendation |
| :--- | :--- | :--- | :--- |
| `image_picker: ^1.1.2` | Camera & gallery photo/video selection | Official Flutter plugin; pure Android Intent implementation; 0 NDK conflicts; supports API 21+. | **Recommended for Prompt 2** |
| `image: ^4.5.2` | Pure Dart image decoding, EXIF stripping & bilinear resize | Pure Dart library; zero native dependencies; zero NDK conflicts; platform agnostic; thread-safe via `compute()`. | **Recommended for Prompt 2** |
| `syncfusion_flutter_pdf: ^28.2.9` | PDF text extraction & document parsing | Pure Dart implementation; no native C++ or JNI code; zero Kotlin version conflicts. | **Recommended for Prompt 3** |
| Native `android.graphics.pdf.PdfRenderer` | Scanned PDF page rasterization | Built into Android SDK (API 21+); zero external dependencies; hardware-accelerated bitmap rendering. | **Recommended for Prompt 3** |
| Native `android.media.MediaMetadataRetriever` | Video frame extraction | Built into Android SDK (API 10+); hardware accelerated; zero external libraries needed. | **Recommended for Prompt 4** |

---

## 4. Risk Matrix & Mitigation Plan

| Risk Description | Probability | Severity | Mitigation Strategy |
| :--- | :--- | :--- | :--- |
| **Out Of Memory (OOM) on 8 GB devices** | Medium | Critical | 1. Hard-limit image resolutions to 768px (512px for video frames).<br/>2. Limit multi-image inputs to 3 in Chat, 1 in Companion.<br/>3. Execute inference under Mutex lock.<br/>4. Immediately recycle temporary bitmap caches. |
| **Model Vision Encoder Load Latency** | High | Low | LiteRT-LM loads vision projection weights on-demand (~1.2s first turn). Display an elegant "Analyzing image..." badge during initial vision token ingestion. |
| **Large Camera Photos Causing UI Janks** | Medium | Medium | Perform all image downscaling and EXIF scrubbing on a background Dart isolate using `compute()` before passing to main thread. |
| **Orphaned Temporary Media Files Filling Disk** | Medium | Medium | Maintain a strict temporary file registry in `cache/` with deterministic turn-completion pruning and app-startup cache clearing. |
| **User Attaches Scanned / Blank PDF** | Medium | Low | Implement auto-detection: if extracted characters < 50, fallback to page rasterization; if rasterization fails, return a friendly guidance message. |

---

## 5. Physical Device Testing Protocol (Prompt 2–5)

1. **Memory Baseline Verification**:
   - Run `adb shell dumpsys meminfo com.aicompanion.app.ai_companion` before, during, and after multimodal inference.
   - Verify that native heap and graphics allocations return to baseline within 2 seconds of turn completion.
2. **Thermal & Battery Profiling**:
   - Ensure consecutive 5-turn visual conversations do not trigger thermal throttling on Snapdragon 8 Gen 2 / Gen 3 test devices.
3. **Accuracy & Persona Check**:
   - Test AI Chat with a technical diagram, verifying factual extraction.
   - Test Companion Mode with a pet or scenery photo, verifying warm, non-robotic dialogue.
4. **Offline Isolation Verification**:
   - Run full visual inference in Airplane Mode with Wi-Fi and Cellular disabled to ensure 100% on-device operation.

---

## 6. Phase Gate & Next Steps

> [!IMPORTANT]
> **Prompt 1 is strictly an Audit and Architecture phase.**
> - Do not write feature code or add dependencies until the user has reviewed and approved:
>   1. `MULTIMODAL_CAPABILITY_AUDIT.md`
>   2. `MULTIMODAL_ARCHITECTURE.md`
>   3. `MULTIMODAL_IMPLEMENTATION_PLAN.md`
> - Awaiting explicit user approval before proceeding to Prompt 2.
