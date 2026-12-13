# P14 Speech Recognition Integration (`P14_SPEECH_RECOGNITION_INTEGRATION.md`)

## 1. End-to-End Robot Mic -> Whisper -> Gemma Flow
1. User taps Speak -> `VoiceConversationController.startVoiceTurn()` -> `VoiceStateManager.startVoiceRecording()`.
2. `VoiceLinkAudioRouter.resolveInputRoute()` checks `AudioRoutePreference`:
   - `robot` (explicit): starts `VoiceLinkTransportClient` + BLE `VL|MIC|START|<sid>`; **never** falls back to phone mic if disconnected or muted.
   - `auto`: selects robot mic when VoiceLink Wi-Fi is connected, else phone mic.
3. ESP32-C3 INMP441 captures 16 kHz mono s16le PCM in 640-byte (20 ms) chunks and streams them over AES-256-CTR TCP.
4. `VoiceLinkTransportClient` computes live RMS for UI waveform/VAD and writes a standard 44-byte RIFF WAV file (`robot_mic_<sid>_<ts>.wav`).
5. On Stop, `VoiceStateManager._processRecordedFile()` passes the WAV path to `SttService.transcribeAudioFile()` -> `WhisperCppEngine` (100% offline `whisper.cpp`, EN/TA/HI/mixed).
6. The transcript is submitted to the existing `BaseModeChatNotifier` (Gemma 4 E2B + SearchMob + existing personality & chat history).
