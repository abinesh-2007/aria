# Multimodal Architecture Design: AI Companion

**Document Version**: 1.0.0  
**Phase**: Phase 6 — Multimodal AI Capabilities  
**Status**: Architecture Design (Audit & Design Phase Only — Zero Implementation)  
**Target Runtime**: Google LiteRT-LM Android SDK `0.19.0`  
**Target Model**: `gemma-4-E2B-it.litertlm` (PLE Architecture, Int4 Quantized, On-Device Vision Transformer)  
**Host Platform**: Android API 26+ (Optimized for 8 GB Physical Devices)  

---

## 1. Architectural Principles & System Goals

The Multimodal Architecture extends the existing AI Companion application to process visual, document, and video-derived inputs without compromising on-device privacy, inference speed, or memory stability.

### Core Architectural Principles:
1. **100% Offline Edge Execution**: No media bytes, image hashes, extracted document text, or frame caches are ever transmitted off the device.
2. **Zero Breaking Changes to Phase 1–5 Foundations**: The existing text-only paths (`GemmaEngine`, `GemmaLocalAiEngine.kt`, `ContextManager`, Riverpod controllers) remain intact. Multimodal capabilities wrap and extend these interfaces.
3. **Strict Resource Governance (OOM Defense)**: On-device mobile inference operates near physical RAM thresholds (~5.5 GB peak on 8 GB devices). Every media artifact is resized, validated, memory-budgeted, and deterministically garbage-collected.
4. **Differentiated Mode Personas**: Visual comprehension behaves fundamentally differently between **AI Chat Mode** (technical analysis, OCR, document querying) and **Companion Mode** (friendly banter, emotional reactions, personal photo sharing, visual memory).
5. **Adapter Isolation**: LiteRT-LM 0.19.0 bytecode contracts (`Content.ImageFile`, `Content.ImageBytes`, `Contents.of(...)`) are isolated behind native Kotlin adapters and Dart platform channel interfaces, ensuring future runtime updates (e.g. LiteRT-LM 0.20+) require zero UI or domain layer rewrites.

---

## 2. High-Level System Architecture

```mermaid
flowchart TD
    subgraph UI_Layer["UI Presentation Layer"]
        AIChatScreen["AI Chat Screen<br/>(Camera, Gallery, File Attachment)"]
        CompanionScreen["Companion Screen<br/>(Photo Share, Visual Banter)"]
    end

    subgraph Domain_Layer["Multimodal Domain Layer (Dart)"]
        MediaPickerHandler["Media Attachment Coordinator"]
        
        subgraph Processors["Media Processing Pipelines"]
            ImageProc["ImageProcessor<br/>(Resize, Strip EXIF, Normalize)"]
            DocProc["DocumentProcessor<br/>(Text Extraction, Scanned Raster)"]
            VideoProc["VideoFrameExtractor<br/>(Keyframe Extraction, Timestamps)"]
        end
        
        MultimodalReq["MultimodalRequest Builder<br/>(Budget Guard & Prompt Synthesis)"]
        ContextMgr["ContextManager & MemoryLayer<br/>(Mode Persona & Memory Injection)"]
    end

    subgraph Bridge_Layer["Platform Channel Bridge (Flutter <-> Kotlin)"]
        MethodChan["MethodChannel: com.aicompanion.app/gemma_multimodal"]
        StreamChan["EventChannel: com.aicompanion.app/gemma_multimodal_stream"]
    end

    subgraph Native_Layer["Android Native Runtime (Kotlin + LiteRT-LM 0.19)"]
        Engine["GemmaLocalAiEngine.kt"]
        Adapter["MultimodalRuntimeAdapter.kt"]
        LiteRT["LiteRT-LM 0.19.0 Engine<br/>(Contents.of: Text + ImageFile)"]
        VisionEnc["Gemma 4 E2B Vision Encoder<br/>(On-Demand Ple Weights)"]
    end

    AIChatScreen --> MediaPickerHandler
    CompanionScreen --> MediaPickerHandler
    MediaPickerHandler --> ImageProc
    MediaPickerHandler --> DocProc
    MediaPickerHandler --> VideoProc

    ImageProc --> MultimodalReq
    DocProc --> MultimodalReq
    VideoProc --> MultimodalReq

    ContextMgr --> MultimodalReq
    MultimodalReq --> MethodChan
    MethodChan --> Engine
    Engine --> Adapter
    Adapter --> LiteRT
    LiteRT --> VisionEnc
    LiteRT -.-> StreamChan
    StreamChan -.-> AIChatScreen
    StreamChan -.-> CompanionScreen
```

---

## 3. Abstract Multimodal Contracts (Dart)

The following contract interfaces define the boundaries between user input, media processing, context synthesis, and inference invocation.

### A. MediaInput & MediaAttachment
```dart
/// Represents the raw user-selected media before validation or processing.
enum MediaSourceType { camera, gallery, fileSystem }
enum MediaType { image, documentText, documentPdf, video }

class MediaInput {
  final String sourcePath;
  final MediaType type;
  final MediaSourceType sourceType;
  final String? mimeType;
  final int rawFileSizeBytes;
  final DateTime capturedAt;

  const MediaInput({
    required this.sourcePath,
    required this.type,
    required this.sourceType,
    this.mimeType,
    required this.rawFileSizeBytes,
    required this.capturedAt,
  });
}

/// A sanitized, downscaled, and verified media asset ready for inference or UI rendering.
class MediaAttachment {
  final String id;
  final MediaType type;
  final String normalizedPath; // Sandboxed in app cache
  final int fileSizeBytes;
  final int? width;
  final int? height;
  final Duration? duration; // For video
  final double? timestampSeconds; // For extracted video keyframes
  final String? extractedText; // For digital documents
  final int estimatedVisionTokens; // Projected vision budget consumption

  const MediaAttachment({
    required this.id,
    required this.type,
    required this.normalizedPath,
    required this.fileSizeBytes,
    this.width,
    this.height,
    this.duration,
    this.timestampSeconds,
    this.extractedText,
    required this.estimatedVisionTokens,
  });
}
```

### B. Media Processors
```dart
abstract class ImageProcessor {
  /// Validates format, strips EXIF (GPS, device info), resizes to max dimension
  /// (default 768px, max 1024px), compresses to JPEG quality 85, saves to private cache.
  Future<MediaAttachment> processImage(MediaInput input, {int maxDimension = 768});
  
  /// Cleans up temporary normalized image files from private cache.
  Future<void> disposeAttachment(MediaAttachment attachment);
}

abstract class DocumentProcessor {
  /// Analyzes document. If plain text or digital PDF, extracts text within character budget.
  /// If scanned PDF, rasterizes up to [maxPagesToRasterize] as images.
  Future<DocumentProcessingResult> processDocument(
    MediaInput input, {
    int maxCharacterBudget = 12000,
    int maxPagesToRasterize = 3,
  });
}

class DocumentProcessingResult {
  final bool isTextExtracted;
  final String? extractedText;
  final List<MediaAttachment> rasterizedPages; // Populated if scanned PDF
  final int pageCount;

  const DocumentProcessingResult({
    required this.isTextExtracted,
    this.extractedText,
    this.rasterizedPages = const [],
    required this.pageCount,
  });
}

abstract class VideoFrameExtractor {
  /// Inspects video duration, extracts 1–4 representative keyframes at calculated intervals,
  /// normalizes each frame to 512x512, and tags them with timestamp metadata.
  Future<List<MediaAttachment>> extractKeyframes(
    MediaInput input, {
    int maxFrames = 4,
  });
  
  /// Purges cached frame bitmaps for a completed video turn.
  Future<void> purgeFrameCache(String videoSessionId);
}
```

### C. MultimodalRequest & MultimodalResponse
```dart
enum AiInteractionContext { companion, aiChat }

class MultimodalRequest {
  final String requestId;
  final String userTextPrompt;
  final AiInteractionContext context;
  final List<MediaAttachment> attachments;
  final List<ChatMessage> conversationHistory;
  final String? systemPromptOverride;
  final int maxGenerationTokens;

  const MultimodalRequest({
    required this.requestId,
    required this.userTextPrompt,
    required this.context,
    this.attachments = const [],
    this.conversationHistory = const [],
    this.systemPromptOverride,
    this.maxGenerationTokens = 1024,
  });
}

class MultimodalResponseChunk {
  final String requestId;
  final String token;
  final bool isComplete;
  final int? promptTokenCount;
  final int? generationTokenCount;

  const MultimodalResponseChunk({
    required this.requestId,
    required this.token,
    required this.isComplete,
    this.promptTokenCount,
    this.generationTokenCount,
  });
}
```

---

## 4. Media Processing Strategies

### 1. Still Image Processing Strategy
```mermaid
flowchart LR
    RawFile["User Image<br/>(Camera / Gallery)"] --> ExifScrub["Privacy Filter<br/>(Strip GPS & Metadata)"]
    ExifScrub --> DimensionCheck{"Dimension ><br/>1024x1024?"}
    DimensionCheck -- Yes --> Downscale["Bilinear Downscale<br/>(Target: 768px max side)"]
    DimensionCheck -- No --> Compress["JPEG Compression<br/>(Quality 85)"]
    Downscale --> Compress
    Compress --> CacheStore["App Private Cache<br/>(cache/multimodal_images/)"]
    CacheStore --> NativeIngest["Native LiteRT-LM Ingest<br/>(Content.ImageFile)"]
```

- **Validation**: Accepts PNG, JPEG, WebP. Rejects corrupted or 0-byte images.
- **Privacy Enforcement**: Strips EXIF headers (GPS coordinates, camera model, user timestamp) in Dart/Android prior to model input.
- **Resolution Control**:
  - Raw smartphone cameras produce 12 MP to 108 MP (4000×3000 to 12000×9000). Passing this to LiteRT-LM causes instant OOM or massive allocation stalls.
  - Pre-scaler clamps the longest edge to **768 pixels** (with 1024 pixels as ceiling for detailed documents/charts).
- **Format Normalization**: Standardized as `.jpg` at 85% quality, yielding ~100–250 KB files that decode quickly into hardware-backed native buffers.
- **Lifecycle Cleanup**: Once the native inference session concludes, the temporary scaled cache file is marked for recycling or immediately deleted.

---

### 2. Document Processing Strategy
```mermaid
flowchart TD
    DocInput["User Document<br/>(.pdf, .txt, .md, .json)"] --> CheckType{"File Type"}
    
    CheckType -- Plain Text --> ReadDirect["Direct Dart Read<br/>(File.readAsString)"]
    CheckType -- PDF --> CheckTextLayer{"Has Extractable<br/>Text Layer?"}
    
    CheckTextLayer -- Yes (Digital PDF) --> ExtractText["Extract Text Layer<br/>(Android PdfRenderer / Dart Parser)"]
    CheckTextLayer -- No (Scanned PDF) --> Rasterize["Rasterize First 1–3 Pages<br/>to 768px Bitmaps"]
    
    ReadDirect --> BudgetClamp["Budget Truncation<br/>(Max 12,000 characters)"]
    ExtractText --> BudgetClamp
    BudgetClamp --> TextContext["Append to Prompt Context<br/>[Document Content: ...]"]
    
    Rasterize --> PassImages["Pass as MediaAttachment Images<br/>to Vision Encoder"]
```

- **Plain Text Files (.txt, .md, .csv, .json)**:
  - Bypasses vision encoder entirely (0 vision tokens used).
  - Truncated at 12,000 characters (~3,000 tokens) to preserve Gemma 4 E2B's active working memory.
  - Injected as structured contextual framing:
    ```
    [Attached Document: quarterly_summary.md]
    ---
    <Extracted document content>
    ---
    User Question: Summarize the main risks.
    ```
- **Digital PDFs**:
  - Extracted using native Android `PdfRenderer` text extraction or a pure-Dart extractor.
  - Page boundaries are marked: `--- Page 1 ---`, `--- Page 2 ---`.
- **Scanned / Handwritten PDFs**:
  - When extracted text length is < 50 characters across 3 pages, the engine flags the document as scanned.
  - The first 1–3 pages are rendered to 768×1024 bitmaps and forwarded to the vision encoder as image attachments.

---

### 3. Video Processing Strategy (Keyframe Sampling)
```mermaid
flowchart TD
    VideoInput["User Video<br/>(.mp4, .mov, max 120s)"] --> Probe["Video Metadata Probe<br/>(Duration & Resolution)"]
    Probe --> DurationGuard{"Duration <= 120s?"}
    DurationGuard -- No --> Reject["Reject: Video Exceeds 2-Minute Limit"]
    DurationGuard -- Yes --> CalcIntervals["Compute Sampling Timestamps<br/>(e.g., 00:02, 00:15, 00:30)"]
    CalcIntervals --> ExtractBitmaps["Native MediaMetadataRetriever<br/>Extract 2–4 Still Frames"]
    ExtractBitmaps --> DownscaleFrames["Downscale Frames to 512x512<br/>(Saves Vision Token Budget)"]
    DownscaleFrames --> CacheFrames["Save to cache/video_frames/{sessionId}/"]
    CacheFrames --> SynthesizePrompt["Synthesize Temporal Context Prompt<br/>[Frame 1 @ 00:02], [Frame 2 @ 00:15]"]
    SynthesizePrompt --> LiteRT["LiteRT-LM Ingest<br/>(Multiple Content.ImageFile)"]
    LiteRT --> Cleanup["Purge Video Frames from Cache"]
```

- **Truth-in-Architecture**: LiteRT-LM does **not** ingest video containers. Video understanding is accomplished strictly via **temporal keyframe sampling**.
- **Sampling Rules**:
  - Video duration limited to 120 seconds.
  - `< 15 seconds`: 2 keyframes (25% and 75% marks).
  - `15 – 60 seconds`: 3 keyframes (15%, 50%, 85% marks).
  - `60 – 120 seconds`: 4 keyframes (10%, 35%, 65%, 90% marks).
- **Resolution**: Video frames are scaled down to **512×512** to prevent multi-image vision token exhaustion.
- **Prompt Framing**:
  ```
  The user has provided a video clip (duration: 32 seconds). 
  The following 3 chronological keyframes have been extracted:
  [Keyframe 1 at 00:04]
  [Keyframe 2 at 00:16]
  [Keyframe 3 at 00:28]
  User Question: What is happening in this clip?
  ```
- **Cleanup Guarantee**: Frame files are tied to a `videoSessionId` and purged immediately upon response completion or cancellation.

---

## 5. Mode-Differentiated Multimodal Behaviors

To maintain the architectural independence of our two AI modes, multimodal inputs trigger distinct personality, context injection, and memory behaviors.

| Dimension | AI Chat Mode | Companion Mode |
| :--- | :--- | :--- |
| **Primary Purpose** | Technical analysis, OCR, document digestion, problem solving. | Friendly photo sharing, emotional connection, visual banter, shared life moments. |
| **Tone & Style** | Objective, analytical, precise, structured, code/bullet-point ready. | Warm, cute, empathetic, humorous, casual, Tamil/Tanglish friendly. |
| **Visual OCR Focus** | Transcribes exact text, tables, mathematical formulas, and code snippets. | Notices vibe, environment, user's mood, pet antics, food appeal, or aesthetic. |
| **Document Support** | Full digital PDF, plain text, and scanned PDF comprehension. | Disabled or redirected ("That looks like a lot of paperwork! Let's check that in AI Chat"). |
| **Max Image Attachments** | Up to 3 images (comparison / multiple diagrams). | Strictly 1 image at a time (intimate, conversational photo sharing). |
| **Memory Retention** | Temporary session memory only; technical docs not saved to personal long-term memory. | Significant visual moments recorded into Long-term Memory (e.g. user's pet, drawing, vacation spot). |
| **System Prompt Adaptation** | "You are a precise technical AI assistant. Analyze the attached visual/document evidence thoroughly..." | "You are an affectionate, playful AI companion. The user is showing you something from their life. React naturally..." |

### Persona Prompting Templates:

#### AI Chat Multimodal Prompt Structure:
```
System: You are a helpful, accurate, and technical AI assistant.
When analyzing images, charts, code, or documents:
1. Provide accurate and factual descriptions of what is visible.
2. Quote relevant text or data points directly.
3. If details are ambiguous or low-resolution, state the ambiguity clearly.

[Context Documents / Extracted Text]
[Conversation History]
User: <user prompt> + [ImageFile attachments]
```

#### Companion Mode Multimodal Prompt Structure:
```
System: You are a cute, caring, and humorous AI companion. You have a close, natural bond with the user.
You understand English, Tamil, and Tanglish.
When the user shares a picture or moment with you:
1. React warmly and naturally, as a friend looking at a shared photo.
2. Compliment creations, express empathy for problems, or joke playfully about funny details.
3. Do not act like a cold OCR scanner or machine vision model. Never say 'The image depicts...'.
4. Keep responses concise, conversational, and emotionally engaging.

[Personal Memories: User's name, preferences, past shared topics]
[Conversation History]
User: <user prompt> + [ImageFile attachment]
```

---

## 6. Native Android Bridge & LiteRT-LM 0.19 Adapter Design

### Kotlin Class Architecture (`android/app/src/main/kotlin/com/aicompanion/app/ai_companion/`)

```kotlin
// 1. Adapter translating Flutter platform channel payloads to LiteRT-LM Contents
class MultimodalRuntimeAdapter(private val context: Context) {

    fun buildContents(
        promptText: String,
        imagePaths: List<String>
    ): Contents {
        val contentList = mutableListOf<Content>()
        
        // Add image content items
        for (path in imagePaths) {
            val file = File(path)
            require(file.exists() && file.canRead()) { "Media file not accessible: $path" }
            contentList.add(Content.ImageFile(file.absolutePath))
        }
        
        // Add prompt text
        contentList.add(Content.Text(promptText))
        
        return Contents.of(contentList)
    }
}

// 2. Extension to GemmaLocalAiEngine for streaming multimodal responses
class GemmaLocalAiEngine(private val context: Context) {
    // Existing fields: conversation, model, etc.
    private val multimodalAdapter = MultimodalRuntimeAdapter(context)
    private val inferenceMutex = Mutex()

    fun generateMultimodalStream(
        prompt: String,
        imagePaths: List<String>,
        onToken: (String) -> Unit,
        onError: (String) -> Unit,
        onComplete: () -> Unit
    ): Job {
        return CoroutineScope(Dispatchers.Default).launch {
            inferenceMutex.withLock {
                try {
                    val contents = multimodalAdapter.buildContents(prompt, imagePaths)
                    
                    // Call verified LiteRT-LM 0.19 API
                    val responseFlow = conversation.sendMessageAsync(contents)
                    
                    responseFlow.collect { message ->
                        val token = message.text ?: ""
                        if (token.isNotEmpty()) {
                            withContext(Dispatchers.Main) {
                                onToken(token)
                            }
                        }
                    }
                    
                    withContext(Dispatchers.Main) {
                        onComplete()
                    }
                } catch (e: Exception) {
                    withContext(Dispatchers.Main) {
                        onError(e.localizedMessage ?: "Multimodal inference error")
                    }
                }
            }
        }
    }
}
```

---

## 7. Memory & OOM Prevention Strategy (8 GB Android Baseline)

Physical Android devices with 8 GB RAM provide approximately **4.5 GB to 5.2 GB** of available RAM after the Android OS, system services, and background processes take their baseline allocation (~2.8–3.5 GB).

### RAM Allocation Budget Breakdown:
```
Total Device RAM: 8,192 MB
├── Android OS & System Services: ~2,800 MB (Reserved by OS)
├── Flutter Runtime & UI Heap: ~350 MB
├── Gemma 4 E2B Base Model (Int4 quantized, mmap): ~2,400 MB
├── LiteRT-LM Context KV-Cache (128K context window): ~450 MB
├── Vision Encoder Projection Weights (Active on-demand): ~550 MB
└── Working Bitmap Buffer (1–3 normalized images): ~150 MB
─────────────────────────────────────────────────────────────
Total Peak Allocated: ~6,700 MB (Safe headroom: ~1,492 MB)
```

### Safety Mitigations & Concurrency Guards:
1. **Single-Inference Mutex (`Mutex.withLock`)**: Concurrent text and multimodal inference is strictly forbidden. Any incoming request while the vision encoder is active is queued or rejected.
2. **Deterministic Temporary File Deletion**: Every resized image in `cache/multimodal/` and every extracted video frame in `cache/video_frames/` has an associated `AutoCloseable` or `dispose()` callback registered in the Dart turn lifecycle.
3. **Strict Ingestion Ceilings**:
   - Max 3 images in AI Chat.
   - Max 1 image in Companion Mode.
   - Max 4 keyframes for video.
   - Max 12,000 characters for document text.
4. **Graceful Degradation on Low-RAM Devices (6 GB RAM)**:
   - System queries `ActivityManager.MemoryInfo`.
   - If total RAM < 7 GB, maximum image dimension drops from 768px to 512px, and multi-image inputs are capped at 1 image per turn.

---

## 8. Temporary Storage & Privacy Isolation

```
/data/user/0/com.aicompanion.app.ai_companion/
├── app_flutter/
│   ├── gemma-4-E2B-it.litertlm          <-- Model weights (persistent)
│   ├── local_conversations.db           <-- Encrypted conversation history
│   └── local_memories.db                <-- Three-layer memory database
└── cache/
    ├── multimodal_images/               <-- Temporary resized user photos
    │   └── img_uuid_normalized.jpg      <-- Auto-purged after inference
    ├── video_frames/                    <-- Temporary video keyframes
    │   └── session_uuid/
    │       ├── frame_00_02.jpg
    │       └── frame_00_15.jpg
    └── doc_cache/                       <-- Temporary PDF text / raster cache
        └── doc_uuid_p1.jpg
```

- All caches reside inside Android's internal app sandbox (`Context.cacheDir`). No external storage permissions (`READ_EXTERNAL_STORAGE` / `MANAGE_EXTERNAL_STORAGE`) are requested or required.
- Android system low-space triggers automatically flush `cache/` without affecting the model artifact or conversation databases.
- The app explicitly purges files in `cache/multimodal_images/` and `cache/video_frames/` upon turn completion.

---

## 9. Conclusion & Validation Criteria

This architecture provides a scalable foundation for Phase 6 implementation. In Prompt 2, we will implement the foundational image handling layer based on these specifications. Zero implementation has been performed in this design phase, keeping the existing codebase stable and verified.
