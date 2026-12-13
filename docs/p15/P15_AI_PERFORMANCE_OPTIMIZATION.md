# P15 AI Performance Optimization (`P15_AI_PERFORMANCE_OPTIMIZATION.md`)

- `GemmaLocalAiEngine.kt` retains warm LiteRT-LM sessions (`activeSessionKey`) per conversation without cross-conversation KV-cache leakage, and integrates with `AdaptiveModelLifecycleManager` for memory/thermal eviction.
- `VoiceConversationController` now feeds streaming Gemma tokens directly into `IncrementalSpeechSegmenter` during `next.isGenerating == true`, beginning TTS synthesis on the first complete speakable phrase instead of waiting for full-response completion.
- `ExperienceLatencyTrace` records monotonic timestamps (interaction ID, STT, TTFT, first phrase, first PCM, playback start/done, cancellation) without logging private conversation text.
