# P15 Cancellation & Recovery (`P15_CANCELLATION_AND_RECOVERY.md`)

## 1. Coordinated Cancellation (`AriaExperienceOrchestrator.cancelAllActiveWork`)
1. Stops `VoiceStateManager` recording and TTS (`companionVoiceProvider`, `aiChatVoiceProvider`).
2. `VoiceConversationController.cancelTurn()` increments `_turnEpoch`, resets `IncrementalSpeechSegmenter`, clears `_streamingPhraseQueue`, cancels Whisper/Gemma/SearchMob.
3. Sends `VL|CANCEL` + `PKT_CANCEL` to ESP32-C3, flushing `I2sAudioEngine` ring buffer and uninstalling I2S RX/TX immediately.
4. Emits `Y|interrupted` after local teardown so stale `idle` updates do not overwrite the interrupted reaction.

## 2. Reconnection Recovery
- BLE disconnect immediately cancels active mic/speaker sessions on ESP32 (`BleCompanionV3.cpp`) and clears stale battery/media/navigation state.
- On reconnect, `CompanionSyncService` re-authenticates via `0x84 RESP_BLE_CHALLENGE` -> `VL|AUTH`, restores preferences/clock/battery/media/navigation, and never resumes old mic recordings or stale TTS audio.
