# P15 Connection Workflow (`P15_CONNECTION_WORKFLOW.md`)

## 1. Robot Startup
`ARIA_Orbit_Companion.ino` initializes `DisplayDriver`, starts the non-blocking `birth_of_intelligence` sequence, calls `I2sAudioEngine.begin()` & `VoiceLinkTransport.begin()`, and immediately starts BLE advertising (`ARIA-Orbit`). TFT failure never blocks BLE or Serial audio diagnostics.

## 2. Automatic Phone Connection & Reconnection
1. `CompanionBleManager` reconnects with bounded backoff to the saved device address (`lastDeviceAddress`).
2. On GATT ready: negotiates MTU (`185`), subscribes to `b3a10004`, receives `0x81 RESP_CAP` + `0x84 RESP_BLE_CHALLENGE`, authenticates via `VL|AUTH|<hmac64>`, restores theme/concept/halo/brightness/clock/battery/media/navigation, and auto-connects `VL02` AES-256-GCM Wi-Fi audio when `0x83` reports an active IP.
3. UI readiness (`userFacingReadinessLabel`) strictly separates `Robot Connected (BLE)` from `Voice Ready` (BLE + Wi-Fi + AEAD auth).
