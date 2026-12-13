# P14 TTS Output Routing (`P14_TTS_OUTPUT_ROUTING.md`)

## 1. Preserving the Recognizable ARIA Voice
`TtsService.speakText(...)` accepts optional `externalPcmSink` and `onExternalStop` callbacks:
- **Sherpa-ONNX (Piper VITS English)** & **IndicTiny (Tamil/Hindi)**: stream synthesized PCM chunks (`22,050 Hz` / `16,000 Hz`) directly into `externalPcmSink` (`VoiceLinkAudioRouter.sendRobotSpeakerPcm`) instead of `AudioPlaybackService`.
- **Android Native TTS Fallback**: when `externalPcmSink != null`, `TtsService` routes through `AndroidNativeTtsProvider.synthesizeStream(request)` (`synthesizeToFile` -> WAV -> PCM) rather than `speak(request)`, preventing simultaneous phone-speaker playback.
- `VoiceLinkTransportClient.resampleMono16To16k` resamples any non-16 kHz TTS PCM to 16,000 Hz mono s16le before encrypted transmission (`PKT_SPK_PCM`, `PKT_SPK_END`).
- `VoiceLinkAudioRouter` awaits `PKT_SPK_ACK_DONE` from the ESP32-C3 (plus a `250 ms` half-duplex acoustic decay guard) before allowing mic re-arming.
- Calling `stopSpeaking()` invokes `onExternalStop` -> `VL|CANCEL` + `PKT_CANCEL`, immediately flushing the ESP32 speaker ring buffer.
