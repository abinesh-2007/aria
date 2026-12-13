# P15.1 ARIA Link — Manual Voice Workflow

1. **Explicit Source Selection**: User picks Microphone (`Phone` or `Robot`) and Speaker (`Phone` or `Robot`). Selectors lock while a turn or test is active; silent fallback is disabled.
2. **Start Listening**: Validates selected mic & speaker availability, snapshots sources, sends `listening` expression, and starts capture (60s app cap inside 65s firmware cap) with live waveform and timer. No VAD auto-submit or wake-word trigger.
3. **Stop & Send to AI**: Stops capture, rejects empty/short (`<200 ms`) recordings, runs Whisper.cpp STT, submits transcript to `companionChatProvider` (Gemma + SearchMob + Chat History), and routes TTS strictly to the snapshotted speaker.
4. **Cancel / Stop Speaking**: `Cancel` stops capture, discards temporary audio, and skips STT/AI. `Stop Speaking` halts TTS and clears the ESP32 speaker queue.
