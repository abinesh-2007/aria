# P15.1 ARIA Link — Architecture

- **Route**: `/settings/aria-link` (`AppConstants.routeAriaLink`), accessible from Settings and Bluetooth Companion.
- **Controller**: `AriaLinkController` (`lib/features/robot/presentation/controllers/aria_link_controller.dart`) coordinates `CompanionController`, `VoiceLinkAudioRouter`, `AudioRecordingService`, `SttService`, `CompanionChatNotifier`, `TtsService`, and `AriaExperienceOrchestrator`.
- **UI Modules**:
  - `AriaLinkScreen`: Simulated circular SENTIENT preview (explicitly labeled simulated) + consolidated cards.
  - `AriaLinkConnectionCard`: BLE Connect/Disconnect/Retry, 3-method Wi-Fi selector (Direct / Hotspot / Same Wi-Fi), readiness badges, friendly error banner.
  - `AriaLinkVoiceTestCard`: Explicit Phone/Robot Mic & Speaker selectors (no silent fallback), `Start Listening` -> `Stop & Send to AI` + `Cancel`, live waveform, 9-stage timeline, latency metrics, `Stop Speaking`, and `Firmware-limited volume` slider.
  - `AriaLinkSyncCard`: Independent sync toggles & `Sync All Now`.
  - `AriaLinkDiagnosticsScreen`: Phase 7 Independent Hardware Test Lab & Phase 12 Diagnostics + `Copy Diagnostics`.
