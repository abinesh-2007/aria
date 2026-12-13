# P15.1 ARIA Link — Source Audit

## 1. Root Cause of `ENETUNREACH` on SoftAP (`192.168.4.1:8765`)
- `VoiceLinkTransport::startSoftAp()` in `firmware/ARIA_Orbit_Companion/src/audio/VoiceLinkTransport.cpp` started a local SoftAP (`ARIA-Orbit-Audio`, `192.168.4.1`) with a MAC-derived WPA2 passphrase, but never transmitted the passphrase to the Android app.
- `CompanionSyncService.kt` immediately attempted `VoiceLinkTransportClient.connect("192.168.4.1", 8765, ...)` when `netState == 3`, before the phone had joined `ARIA-Orbit-Audio`. With the phone on 5G/mobile data, `createWifiScopedSocket()` found no `TRANSPORT_WIFI` network, throwing `ENETUNREACH`.
- `AndroidManifest.xml` was missing `CHANGE_NETWORK_STATE` and `ACCESS_WIFI_STATE` required by Android 10+ `ConnectivityManager.requestNetwork(WifiNetworkSpecifier)`.

## 2. Reused P15 Subsystems
- **Orchestration**: `AriaExperienceOrchestrator` (`lib/features/robot/application/aria_experience_orchestrator.dart`)
- **Voice Capture & TTS**: `VoiceStateManager`, `VoiceLinkAudioRouter`, `SttService` (Whisper.cpp), `TtsService` (Sherpa-ONNX / IndicTiny / Android TTS)
- **Companion AI**: `CompanionChatNotifier` (`companionChatProvider`) & `BaseModeChatNotifier` (Gemma + SearchMob + Chat History)
- **BLE & Audio**: `CompanionBleManager.kt`, `CompanionSyncService.kt`, `VoiceLinkTransportClient.kt`, `I2sAudioEngine.cpp`, `BleCompanionV3.cpp`
