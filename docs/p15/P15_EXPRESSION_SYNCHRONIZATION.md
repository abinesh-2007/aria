# P15 Expression Synchronization (`P15_EXPRESSION_SYNCHRONIZATION.md`)

- `AriaExperienceOrchestrator` maps conversation stages cleanly: `listening` -> `listening`, `speechDetected` -> `attentive_listening`, `recognizing`/`synthesizing`/`buffering` -> `processing` (mouth closed), `thinking` -> `thinking`, `searching` -> `searching`, `speaking` -> `talking`, `cancelled` -> `interrupted`.
- On ESP32-C3 (`VoiceLinkTransport.cpp`), real-time `I2sAudioEngine` mic & speaker RMS drives `state.speechAmplitude` (`0..100`) locally at zero extra BLE round-trip cost; `ChoreographyEngine` + `SentientRenderer` layer activity, emotion, blink, breathing, halo, and mouth closure on silence.
- Note: Mouth movement is **RMS-amplitude-driven**, not phoneme-level viseme lip-sync.
