# ARIA P13 — Source & Codex Handoff Audit (`P13_SOURCE_AUDIT.md`)

**Audit Date**: 2026-12-10  
**Project Root**: `A:\app`  
**Codex Design Studio Root**: `A:\our ff\aria-sentient`

---

## 1. Baseline ESP32-C3 Firmware Audit (`ARIA_Orbit_Companion.ino`)

- **File**: [`A:\app\firmware\ARIA_Orbit_Companion\ARIA_Orbit_Companion.ino`](file:///a:/app/firmware/ARIA_Orbit_Companion/ARIA_Orbit_Companion.ino) (1,003 lines)
- **Baseline Compilation (`arduino-cli 1.5.0`, FQBN `esp32:esp32:esp32c3`, ESP32 Core `2.0.14`)**:
  - **Program Storage (Flash)**: `1,017,292` bytes (`77%`) of `1,310,720` bytes max (`default` 1.25 MB app partition).
  - **Static RAM (Global Variables)**: `41,556` bytes (`12%`) of `327,680` bytes max, leaving `286,124` bytes for heap/stack.
  - **Runtime Heap**: Not measured (no physical ESP32-C3 connected to build host).
- **Current Hardware & Drivers**:
  - Display: `Adafruit_SSD1306` (`2.5.16`) + `Adafruit_GFX` (`1.12.6`) over I2C (`SDA=GPIO4`, `SCL=GPIO5`, `0x3C`/`0x3D`, `400 kHz`).
  - Audio: **None** (zero I2S/PDM/DAC/speaker drivers).
- **Current BLE Stack & Protocol (V2)**:
  - Library: ESP32 Arduino built-in `BLEDevice` (`BLEServer`, `BLEUtils`, `BLE2902`), `setMTU(185)`.
  - Device Name: `"ARIA-Orbit"`
  - Service UUID: `b3a10001-7c9b-4a28-9f6b-55e5f8020001`
  - `b3a10002-...` (`WRITE | WRITE_NR`): Text commands (`B|<pct>|<0|1>`, `M|<P|A|S>|<pos>|<dur>|<title>|<artist>`, `V|<A|F|M|C|N>`, `F|<expr>`, `A|<0..100>`).
  - `b3a10003-...` (`WRITE | WRITE_NR`): Binary MiniMap V2 (`0x01` Start, `0x02` Chunk, `0x03` Commit+CRC32, `0x04` Stop, `0x05` CapReq).
  - `b3a10004-...` (`READ | NOTIFY` + `BLE2902`): `0x81` CapResp, `0x82` Ack.
- **Current Expressions (16)**: `angry`, `confused`, `crying`, `excited`, `happy`, `listening`, `love`, `neutral`, `playful`, `sad`, `shy`, `sleeping`, `sleepy`, `surprised`, `talking`, `thinking`.
- **Current Display Modes (5)**: `MODE_AUTO` (`V|A`), `MODE_FACE` (`V|F`), `MODE_MUSIC_DASHBOARD` (`V|M`), `MODE_MUSIC_COMPANION` (`V|C`), `MODE_NAVIGATION` (`V|N`).
- **Timeouts**: `STALE_PHONE_MS = 15000`, `STALE_NAV_MS = 12000`, `NAV_RX_TIMEOUT_MS = 2500`, `AMPLITUDE_TIMEOUT_MS = 300`.
- **Security Limitations**: Legacy `ESP_BLE_SEC_ENCRYPT` / bonding is not enforced on GATT characteristics; any central within BLE range can write to `b3a10002`/`b3a10003` while disconnected/unpaired.

---

## 2. Codex SENTIENT Design Studio Handoff Audit (`A:\our ff\aria-sentient`)

### Verified Existing Files
- **Handoff Docs (`firmware-handoff/`)**:
  - `DESIGN_SYSTEM.md`, `EMBEDDED_RENDERING_GUIDE.md`, `ESP32_PORTING_GUIDE.md`, `PERFORMANCE_BUDGET.md`, `AUDIO_REACTIVE_ANIMATION_SPEC.md`, `ANTIGRAVITY_IMPLEMENTATION_PROMPT.md`
- **Renderer Modules (`renderer/`)**:
  - `types.ts` (Primitive schema, `StudioState`, `NavGeometry`, `Track`, `AudioFrame`)
  - `themes.ts` (10 RGB palettes + 8 character concepts: `pure_orbit` [first choice], `living_orbit`, `celestial_orbit`, `liquid_intelligence`, `quantum_companion`, `dream_spirit`, `kinetic_halo`, `paper_lantern`)
  - `catalog.ts` (**all 75 expressions** across 9 categories with exact `PoseKey` phases, durations, `Effect` bindings, and `legacyTextAliases`)
  - `eyeGeometry.ts` (`anatomy = [240,240]`, eyes at `(77,119)` and `(163,119)`, radius `[28,31]`, pupil `[10,13]`, optical carrier + dual luminous rings + iris + heart morph + catchlight)
  - `choreography.ts` (`performanceAt`, `idlePose` with deterministic hash `noise`, `lifeBlink`, `audioPose` with RMS/band/viseme support, `6.35s`–`7.7s` transitions)
  - `sequences.ts` (**13 cinematic sequences**: `birth_of_intelligence`, `neural_awakening`, `discovery`, `stardust_love`, `emotional_rain`, `dream_journey`, `joy_explosion`, `connection_ritual`, `farewell`, `birthday_celebration`, `surprise_reaction`, `wake_up_ritual`, `firefly_encounter` + `showcaseChapters`)
  - `accents.ts` (`signalRing`, `blush`, `candle`, `shock`, `tear`/`sweat`, `swirl`, `burst`, `spark`, `heart`, `ribbon`, `note`, `dream`, `motes`, `mouth`)
  - `dashboards.ts` & `instruments/`: `music.ts` (6 variants: `record`, `artwork`, `orbit`, `liquid`, `spectrum`, `type`), `navigation.ts` (5 styles: `dark`, `contrast`, `cockpit`, `day`, `night`), `routes.ts` (10 nav fixtures + coordinate validation), `power.ts` (6 battery variants), `system.ts` (24 system states: clocks, date, weather, BT, Wi-Fi, listening/thinking/searching/speaking/muted, sleep, DND, startup, shutdown, error, firmware_updating, success, reminder, alarm)
  - `raster.ts`, `port.ts`, `index.ts`

### Verified Gaps in Handoff
1. `renderer/index.ts:1` imports `./character`, which is absent in `A:\our ff\aria-sentient\renderer\` (causing `npm test` in `aria-sentient` to fail with `ERR_MODULE_NOT_FOUND` on `renderer/character`). All core pose/geometry/accent/sequence functions are present across `eyeGeometry.ts`, `choreography.ts`, `accents.ts`, and `sequences.ts`.
2. Requested JSON export files (`ANIMATION_TIMELINES.json`, `STATE_TRANSITION_MATRIX.json`, `RGB565_PALETTES.json`, `CHARACTER_ANATOMY.md`, `EXPRESSION_CATALOG.md`, `BLE_EXPRESSION_COMPATIBILITY.md`) were not exported separately—their authoritative values live directly in the TypeScript sources above.
3. `ANTIGRAVITY_IMPLEMENTATION_PROMPT.md:9` notes that `Pure Orbit` + `Arctic Cyan` is the primary design candidate, so both `Pure Orbit` (default) and the other approved concepts/themes remain selectable cleanly.

---

## 3. Android & Flutter Baseline Audit (`A:\app`)

- **Flutter / Riverpod / Navigation**:
  - `lib/main.dart`, `lib/app/app.dart`, `lib/app/router.dart`, `lib/features/navigation/presentation/main_shell.dart`
  - `flutter_riverpod: ^3.3.2`, `go_router: ^17.5.0`, `flutter_map: ^8.3.2`, `sherpa_onnx: ^2.0.1`
  - Existing `BluetoothCompanionScreen` (`lib/features/robot/presentation/screens/bluetooth_companion_screen.dart`), `CompanionController`, `CompanionRepository`, `CompanionState`.
  - Known bug in `bluetooth_companion_screen.dart:31-37`: quick expression chips include `'CURIOUS'` and `'WINK'`, which are rejected by `CompanionProtocol.kt:90-94`.
- **Native Kotlin Companion & Navigation Stack**:
  - `CompanionProtocol.kt` (V2 text + UUIDs), `CompanionBleManager.kt` (serialized 16-op GATT queue, MTU `185`, bounded reconnect backoff `[2,4,8,16,30]s`), `CompanionSyncService.kt` (foreground `connectedDevice`, 5s periodic snapshot), `CompanionPreferences.kt`, `CompanionPlatformChannel.kt`.
  - `PhoneBatteryMonitor.kt`, `MediaSessionMonitor.kt`, `CompanionNotificationListener.kt` (`com.google.android.apps.maps` + `MediaSessionManager`).
  - `NavigationSessionManager.kt`, `NavigationLocationService.kt`, `NavigationPlatformChannel.kt`, `GoogleMapsNavigationMonitor.kt`, `OsmRoadContextFetcher.kt`, `MiniMapRenderer.kt`, `NavigationFrameEncoder.kt`, `CompanionMapTransport.kt`, `RouteProgressTracker.kt`, `HeadingFilter.kt`.
- **AI & Voice Lifecycle (Currently Decoupled from BLE)**:
  - `GemmaLocalAiEngine.kt` + `lib/core/ai/mode_chat_state.dart` + `lib/core/voice/tts_service.dart` + `lib/core/voice/stt_service.dart` + `lib/core/voice/voice_conversation_controller.dart` do **not** yet emit activity/emotion/amplitude events to `CompanionController` / `CompanionSyncService`.
- **Baseline Checks**:
  - `flutter analyze --no-pub lib test`: **0 issues**
  - `flutter test` (39 tests across `companion_ble_test.dart`, `navigation_map_test.dart`, `navigation_golden_test.dart`, `aria_p10_redesign_ui_test.dart`, `widget_test.dart`): **39/39 passed**.
