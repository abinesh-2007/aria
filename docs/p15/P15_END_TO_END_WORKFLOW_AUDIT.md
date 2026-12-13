# P15 End-to-End Workflow Audit (`P15_END_TO_END_WORKFLOW_AUDIT.md`)

## 1. Audited End-to-End Call Flow (Source-Verified)

```
[Tap Speak / VoiceStudioScreen]
  -> VoiceConversationController.startVoiceTurn()        [voice_conversation_controller.dart]
     -> SttModelManager.isModelDownloaded()             [stt_model_manager.dart]
     -> VoiceStateManager.startVoiceRecording()         [voice_state_manager.dart]
        -> VoiceLinkAudioRouter.resolveInputRoute()     [voice_link_audio_router.dart]
           -> CompanionPlatformService.startRobotMicSession()
              -> CompanionSyncService -> BleCompanionV3 (VL|MIC|START|<sid>)
              -> ESP32 I2sAudioEngine (I2S_NUM_0 RX, 16kHz 32->16bit)
              -> VoiceLinkTransport (VL02 AES-256-GCM TCP:8765) -> VoiceLinkTransportClient.kt
[Stop / Auto-VAD / Max Duration]
  -> VoiceLinkTransportClient.finishMicSessionToWav()   [16kHz mono WAV]
  -> SttService.transcribeAudioFile() -> WhisperCppEngine.kt (libaria_whisper.so)
  -> BaseModeChatNotifier.sendMessage()                 [mode_chat_state.dart]
     -> HybridSearchIntentClassifier -> SearchMobClient (when search needed)
     -> GemmaLocalAiEngine.kt (LiteRT-LM streaming Flow)
  -> VoiceConversationController -> IncrementalSpeechSegmenter -> TtsService
     -> SherpaTtsProvider / IndicTinyTtsProvider / AndroidNativeTtsProvider
     -> VoiceLinkAudioRouter.sendRobotSpeakerPcm() -> VoiceLinkTransportClient (16kHz resample + AES-256-GCM)
     -> ESP32 VoiceLinkTransport -> I2sAudioEngine (I2S_NUM_0 TX -> MAX98357A -> 0.5W speaker)
     -> Local RMS envelope drives SENTIENT mouth + halo in real time
```

## 2. Confirmed Source-Level Bottlenecks & Defects
1. **Whole-Response TTS Delay**: `VoiceConversationController.onChatStateChanged` waited for `!next.isGenerating` before starting TTS synthesis, adding the full Gemma generation time to first-audible-response latency.
2. **Unauthenticated BLE `VL|` Control Channel**: While Wi-Fi TCP audio used `VL02` AES-256-GCM, BLE `VL|WIFI|...`, `VL|MIC|START|...`, `VL|VOL|...`, and `VL|TEST|...` lacked BLE session authentication.
3. **Premature `talking` Expression**: `companion_ai_sync_bridge.dart` sent `Y|talking` as soon as `TtsService` began synthesizing rather than distinguishing `processing` (synthesis), `buffering`, and physical `talking` (`PKT_SPK_ACK_START`).
4. **Display Priority During Music + Voice**: In `ARIA_Orbit_Companion.ino`, `AUTO` mode kept the Music Dashboard visible even when a VoiceLink conversation (`listening`/`talking`) was active.
5. **Fragmented State Ownership**: No unified Experience Orchestrator tracked Connection, AI Readiness, Conversation, Emotion, Display, and Audio dimensions with monotonic session revisions and coordinated cancellation.
6. **Limited TFT Diagnostic Granularity**: `selftest` existed, but lacked isolated color/primitive/stripe/eyes modes and runtime SPI frequency switching (`20 MHz` vs `40 MHz`) to isolate the unverified physical GC9A01 issue.
