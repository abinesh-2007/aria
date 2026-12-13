# ARIA P13 — Audio Integration Readiness (`P13_AUDIO_INTEGRATION_READINESS.md`)

- **Reserved Hardware**: INMP441 I2S Mic (`SCK=GPIO0, WS=GPIO1, SD=GPIO5, L/R=GND`) + MAX98357A I2S Amp (`BCLK=GPIO0, LRCLK=GPIO1, DIN=GPIO10`) driving an 8Ω 0.5W speaker across `SPK+`/`SPK−`.
- **Capability Truthfulness**: [`AudioCapability.h`](file:///a:/app/firmware/ARIA_Orbit_Companion/src/audio/AudioCapability.h) reports `micPinReserved=true, spkPinReserved=true, micInitialized=false, spkInitialized=false` in `0x81 RESP_CAP` byte 12 (`audioCapFlags`).
- **Mouth Animation**: Driven via `A|<0..100>` envelope over `b3a10002` during `talking` (clearly amplitude-driven, not claimed as true phoneme lip-sync).
- **Deferred Voice Phase**: Full-duplex ESP32-C3 I2S mic capture and phone->ESP32 audio streaming over Wi-Fi/BLE codec will be implemented in the dedicated Voice Integration phase.
