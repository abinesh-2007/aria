# P15 Latency Measurement Guide (`P15_LATENCY_MEASUREMENT_GUIDE.md`)

- **Android Monotonic Trace**: `ExperienceLatencyTrace` (`lib/features/robot/domain/experience_orchestrator_state.dart`) and `VoiceTurnLatencyMetrics` (`lib/core/voice/voice_turn_latency_metrics.dart`) record relative monotonic timestamps per interaction ID (`sttDurationMs`, `gemmaTtftMs`, `firstAudibleResponseMs`, `playbackCompleteMs`) without logging private speech or response text.
- **Clock Discipline**: Never subtract Android `SystemClock.elapsedRealtime()` from ESP32 `millis()`. Measure transport RTT via `PKT_PING` / `PKT_PONG` (`Ping RTT` in VoiceLink UI).
- **Engineering Targets (To Measure on Physical Hardware)**:
  - Local ESP32 mouth/RMS reaction: `< 100 ms`
  - BLE expression command response: `< 200 ms`
  - Robot mic activation: `< 300 ms`
  - Playback prebuffer: `100–250 ms`
  - Warm-model first audible response: `2–4 s` target on supported phones.
