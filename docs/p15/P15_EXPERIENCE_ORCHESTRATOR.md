# P15 Experience Orchestrator (`P15_EXPERIENCE_ORCHESTRATOR.md`)

`AriaExperienceOrchestrator` (`lib/features/robot/application/aria_experience_orchestrator.dart`) coordinates 6 state dimensions with monotonic revision IDs (`ExperienceState` in `lib/features/robot/domain/experience_orchestrator_state.dart`):
1. **Connection**: `disconnected` -> `scanning` -> `connecting` -> `bleReady` -> `audioConnecting` -> `authenticating` -> `audioReady` / `degraded` / `reconnecting` / `failed`.
2. **AI Readiness**: `uninitialized` -> `loading` -> `ready` / `busy` / `unavailable` / `failed`.
3. **Conversation**: `idle` -> `activatingMicrophone` -> `listening` -> `speechDetected` -> `recognizing` -> `thinking` -> `searching` -> `synthesizing` -> `buffering` -> `speaking` -> `completed` / `cancelled` / `failed`.
4. **Emotion**: current emotion, intensity, temporary reaction, previous emotion, transition flag.
5. **Display**: `startup` / `face` / `music` / `navigation` / `charging` / `clock` / `sleep` / `error`.
6. **Audio**: `inactive` / `recording` / `transferring` / `prebuffering` / `playing` / `draining` / `muted` / `stopped` / `failed`.

`companionAiSyncBridgeProvider` delegates exclusively to `ariaExperienceOrchestratorProvider` so only one owner emits BLE activity/expression commands.
