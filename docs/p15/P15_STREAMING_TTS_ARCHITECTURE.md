# P15 Streaming TTS Architecture (`P15_STREAMING_TTS_ARCHITECTURE.md`)

- `IncrementalSpeechSegmenter` (`lib/core/voice/incremental_speech_segmenter.dart`) extracts complete English, Tamil, Hindi (`।`), and mixed-language phrases from streaming Gemma output while filtering unfinished markdown code fences and hidden markers (`<|...|>`, `[SEARCH:...]`).
- Bounded queue (`_streamingPhraseQueue`, max 8 phrases) drains sequentially through `TtsService` (`Sherpa-ONNX`, `IndicTiny`, `AndroidNativeTts.synthesizeStream`) -> `VoiceLinkAudioRouter.sendRobotSpeakerPcm` -> `VoiceLinkTransportClient.resampleMono16To16k` -> ESP32 `I2sAudioEngine` ring buffer (320 ms / 10,240 B).
- `stopSpeaking()` and `cancelTurn()` immediately reset the segmenter, clear `_streamingPhraseQueue`, increment `_turnEpoch`, and send `VL|CANCEL` + `PKT_CANCEL`.
