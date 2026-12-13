# P14 Audio Security & Privacy (`P14_AUDIO_SECURITY.md`)

## 1. Threat Mitigations
- **Authenticated Local Transport**: TCP port `8765` rejects any client that fails the `HMAC-SHA256(voiceLinkKey, serverNonce)` challenge-response (`AUTH_TIMEOUT = 4000 ms`, constant-time MAC compare).
- **Encrypted Audio Stream**: All PCM frames, session IDs, and control packets use `AES-256-CTR` with per-connection derived keys and independent `C2S` / `S2C` IVs (`mbedtls_aes` on ESP32-C3, `javax.crypto.Cipher` on Android).
- **No Hardcoded Credentials**: Zero personal Wi-Fi SSIDs/passwords in source code; NVS and `CompanionPreferences` never log credentials or keys to Serial/Logcat.
- **Privacy Controls**:
  - Tap-to-Speak only (no always-on wake-word recording).
  - Automatic mic session cancellation on BLE disconnect, TCP disconnect, or `15 s` idle timeout.
  - Explicit `Mic Mute` and `Spk Mute` controls.
  - Explicit Robot Mic routing never silently falls back to the phone microphone.
