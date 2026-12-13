# Video Understanding & Keyframe Analysis — Architecture & Specification

**Phase**: Phase 6 — Prompt 4  
**Status**: Implemented & Verified (Unit, Integration, Widget, and Native Tests Passing; Physical Hardware Testing Pending)  
**Model & Runtime**: Gemma 4 E2B Int4 (`.litertlm`) via Google LiteRT-LM Android SDK `0.19.0`  
**Last Updated**: 2026-11-17  

---

## 1. Overview

Gemma 4 E2B does not accept raw video streams directly. To enable private, local video understanding on Android without cloud uploads, the application implements an on-device **Video Keyframe Sampling Pipeline** backed by Android's hardware-accelerated `MediaMetadataRetriever`.

Users can attach short videos (**MP4** and Android-decodable **MOV**, up to **120 seconds** / **150 MB**) in both **AI Chat Mode** and **Companion Mode**, preview the extracted video thumbnail, duration, file size, and keyframe readiness before submission, ask custom questions, and receive streamed responses grounded in chronological frame evidence.

---

## 2. Architecture Flow

1. **SAF Video Acquisition (`MediaPickerService` $\rightarrow$ `VideoPlatformChannel.kt`)**:
   - Uses `Intent.ACTION_OPEN_DOCUMENT` (`video/mp4`, `video/quicktime`) requiring zero runtime storage permissions.
   - Copies the selected URI safely into `context.cacheDir/videos/`, validating available storage space via `StatFs` and rejecting empty (0-byte) files immediately.
2. **Pre-Extraction Validation (`DefaultVideoProcessingService`)**:
   - Validates extension (`.mp4`, `.mov`) and MIME type (`video/mp4`, `video/quicktime`).
   - Enforces the 150 MB file size cap and file readability before invoking native extraction.
3. **Native Keyframe Extraction (`VideoPlatformChannel.kt`)**:
   - Opens the local video via `android.media.MediaMetadataRetriever`.
   - Verifies `METADATA_KEY_HAS_VIDEO == "yes"` and `METADATA_KEY_DURATION > 0`.
   - Enforces the **120-second** duration limit (`DURATION_EXCEEDED` error if exceeded).
   - Computes 1–4 chronological sample timestamps based on video length:
     - `< 2s`: 1 frame (`20%`)
     - `2s – 5s`: 2 frames (`20%`, `75%`)
     - `5s – 15s`: 3 frames (`15%`, `50%`, `85%`)
     - `15s – 120s`: 4 frames (`10%`, `35%`, `65%`, `90%`)
   - **Duplicate Frame Suppression**: Downscales each candidate frame to a `16x16` luminance signature and compares Mean Absolute Difference (`MAD`) against the prior frame. Frames with `MAD < 6.0` are probed `+1.5s` ahead or skipped to avoid redundant frames.
   - **Proportional Resizing**: Scales frames to a max longest edge of **768 px** and compresses as JPEG (quality 85) into `context.cacheDir/video_frames/<session>/`.
   - **Memory Hygiene**: Recycles every `Bitmap` immediately in `finally` blocks and releases `MediaMetadataRetriever` deterministically.
   - **Cancellation**: Checks `AtomicBoolean isCancelled` between frames; cleans up partial frame directories immediately upon cancellation.
4. **Prompt & Vision Token Budgeting (`ContextBudgetManager` & `ModeChatState`)**:
   - `GemmaLocalAiEngine.kt` configures `EngineConfig(..., maxNumImages = 4)` so up to 4 keyframes can be passed in a single multimodal turn.
   - Each keyframe consumes ~256 vision tokens (up to 1,024 tokens for 4 frames).
   - `ContextBudgetManager.enforceBudget` subtracts `reservedVisionTokens` (`imagePaths.length * 256`) from Gemma's 3,384 effective input token ceiling, ensuring total tokens stay strictly under the 4,096 hard limit.
   - Formats the chronological prompt block:
     ```text
     Video duration: 00:45

     Frame 1 — 00:03
     Frame 2 — 00:15
     Frame 3 — 00:28
     Frame 4 — 00:41

     Analyze these frames in chronological order and answer the user's question. Clearly distinguish visible evidence from assumptions.
     Do not invent events between sampled frames.
     ```
5. **Mode Differentiation**:
   - **AI Chat Mode**: Detailed, objective analysis of visible activities, objects, and environments.
   - **Companion Mode**: Warm, natural, conversational responses without unnecessarily verbose descriptions.
6. **Deterministic Cleanup**:
   - Temporary keyframe JPEGs and cached video copies are deleted automatically when inference finishes (`onDone`), errors (`onError`), is cancelled (`cancelGeneration`), or when the attachment is removed.

---

## 3. Error Handling & Edge Cases

| Condition | Handling |
| :--- | :--- |
| Unsupported format (`.avi`, `.mkv`, etc.) | Rejected upfront with `VideoProcessingException.unsupportedFormat` |
| Empty (0-byte) or inaccessible file | Rejected with clear user message |
| Corrupted video / unplayable codec | Caught via `MediaMetadataRetriever`, mapped to `VideoProcessingException.corruptedVideo` |
| Duration > 120 seconds | Rejected before frame extraction with formatted actual duration |
| Insufficient device storage | Detected via `StatFs` / `ENOSPC`, mapped to `insufficientStorage` |
| User cancellation | Aborts native loop and deletes partial frames |
| Model unloaded or vision executor unavailable | Preserves pending video attachment and user question; prompts user to load model in Model Manager |
| Raw `PlatformException` / C++ errors | Intercepted and translated into user-friendly guidance |
