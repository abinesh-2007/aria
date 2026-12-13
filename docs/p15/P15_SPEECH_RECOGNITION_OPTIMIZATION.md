# P15 Speech Recognition Optimization (`P15_SPEECH_RECOGNITION_OPTIMIZATION.md`)

- Robot mic audio streams as 16,000 Hz mono signed 16-bit little-endian PCM in 640-byte (20 ms) chunks over `VL02` AES-256-GCM.
- `VoiceLinkTransportClient.kt` writes directly to a standard 44-byte RIFF WAV file (`robot_mic_<sid>_<ts>.wav`) for `WhisperCppEngine.kt` (`libaria_whisper.so`), avoiding intermediate transcoding.
- `VoiceStateManager` enforces `maxDurationSeconds` (60s) on Robot Mic matching `NativeAudioRecorder`, while ESP32-C3 enforces a hard `65,000 ms` capture ceiling (`kMaxMicDurationMs`).
