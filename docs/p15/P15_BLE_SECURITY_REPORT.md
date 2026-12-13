# P15 BLE & Audio Security Report (`P15_BLE_SECURITY_REPORT.md`)

## 1. BLE Control Channel Authentication (Added in P15)
- On every BLE connection, ESP32-C3 generates a fresh 16-byte random `sBleNonce` (`0x84 RESP_BLE_CHALLENGE`).
- Android computes `HMAC-SHA256(voiceLinkKey, sBleNonce)` and sends `VL|AUTH|<64-hex>` (`CompanionProtocol.encodeVoiceLinkBleAuth`).
- ESP32-C3 verifies the HMAC in constant time (`VoiceLinkTransport::verifyBleAuthHex`) before permitting `VL|WIFI|`, `VL|NET|AP`, `VL|NET|OFF`, `VL|MIC|START`, `VL|SPK|START`, `VL|VOL`, `VL|MUTE`, `VL|TEST|MIC`, or `VL|TEST|SPK`.
- `VL|KEY|<64-hex>` is write-once when NVS is empty; re-provisioning requires physical Serial `audio_reset_key`.

## 2. Data Plane (`VL02` AES-256-GCM AEAD)
- Directional keys & 4-byte salts (`VL02-C2S`, `VL02-S2C`), unique 12-byte nonces (`salt4 || counter8`), 16-byte AAD over header, 16-byte GCM tag, monotonic replay rejection, and 30-min session expiration.
- `voiceLinkKey` is wrapped at rest in Android Keystore (`AES/GCM/NoPadding`) in `CompanionPreferences.kt`.
